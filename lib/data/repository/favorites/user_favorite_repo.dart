// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/database/sharded_record_store.dart';
import 'package:boorunova/foundation/database/sqlite_store.dart';
import 'package:boorunova/foundation/util/post_search_index.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

final userFavoritesRepoProvider = Provider<UserFavoritesRepo>((ref) {
  return UserFavoritesRepo();
});

class UserFavoritesRepo {
  static const _key = 'favorites';

  static JsonListStore get _legacyStore =>
      JsonListStore(HiveSetup.settingsBox, _key);

  static ShardedRecordStore? get _shardedStore {
    final shard = HiveSetup.favoritesBoxOrNull;
    if (shard == null) return null;
    return ShardedRecordStore(
      shardBox: shard,
      legacyBox: HiveSetup.settingsBox,
      legacyKey: _key,
      keyOf: _keyOfEntry,
    );
  }

  /// 内存缓存与倒排索引：`isFavorite` 会被瀑布流每格调用，收藏检索也可能面对万级条目。
  static Box? _cacheBox;
  static List<BooruPost>? _cache;
  static Set<String>? _keySet;
  static PostSearchIndex<BooruPost>? _index;

  static List<BooruPost> _load() {
    final activeBox = HiveSetup.favoritesBoxOrNull ?? HiveSetup.settingsBox;
    // box 换了（重启、测试里换临时目录）就丢掉旧缓存
    if (!identical(_cacheBox, activeBox)) {
      _cacheBox = activeBox;
      _cache = null;
      _keySet = null;
      _index = null;
    }
    final cached = _cache;
    if (cached != null) return cached;
    final sharded = _shardedStore;
    final loaded = sharded != null ? sharded.readAll() : _legacyStore.read();
    _adopt(loaded, syncSqlite: false);
    if (BooruSqliteDatabase.isOpen &&
        BooruSqliteDatabase.getMeta('fav_migrated') != '1') {
      try {
        BooruSqliteDatabase.replaceAllFavorites(loaded);
        BooruSqliteDatabase.setMeta('fav_migrated', '1');
      } catch (_) {}
    }
    return _cache!;
  }

  /// 用一份「存储格式」的列表重建缓存与倒排搜索索引，并同步写入 SQLite FTS5。
  static void _adopt(
    List<Map<String, dynamic>> items, {
    bool syncSqlite = true,
  }) {
    if (syncSqlite && BooruSqliteDatabase.isOpen) {
      try {
        BooruSqliteDatabase.replaceAllFavorites(items);
        BooruSqliteDatabase.setMeta('fav_migrated', '1');
      } catch (_) {}
    }
    final list = items
        .map((m) {
          try {
            return BooruPost.fromJson(m);
          } catch (_) {
            return null;
          }
        })
        .whereType<BooruPost>()
        .toList();
    _cache = list;
    _keySet = list.map((p) => _keyFor(p.id, p.serverId)).toSet();
    final idx = PostSearchIndex<BooruPost>();
    idx.rebuild(
      list,
      (p) => PostSearchDocument(
        key: _keyFor(p.id, p.serverId),
        tags: p.tags,
        rating: p.rating,
        serverId: p.serverId,
        source: p.source,
        postUrl: p.postUrl,
      ),
    );
    _index = idx;
  }

  List<BooruPost> getAll() => List.unmodifiable(_load());

  /// 使用 SQLite FTS5（优先）或内存倒排索引加速多关键词收藏筛选。
  List<BooruPost> searchIndexed({
    String query = '',
    String? rating,
    Set<String>? collectionPostKeys,
    bool Function(BooruPost post)? predicate,
  }) {
    _load();
    if (BooruSqliteDatabase.isOpen) {
      try {
        final rawRows = BooruSqliteDatabase.searchFavorites(
          query: query,
          rating: rating,
          allowedKeys: collectionPostKeys,
        );
        final posts = rawRows
            .map((m) {
              try {
                return BooruPost.fromJson(m);
              } catch (_) {
                return null;
              }
            })
            .whereType<BooruPost>();
        if (predicate == null) return posts.toList(growable: false);
        return posts.where(predicate).toList(growable: false);
      } catch (_) {}
    }
    return _index!.search(
      query: query,
      rating: rating,
      allowedKeys: collectionPostKeys,
      predicate: predicate,
    );
  }

  static String _keyFor(String postId, String serverId) => '$serverId|$postId';

  static String _keyOfEntry(Map<String, dynamic> entry) =>
      _keyFor('${entry['id'] ?? ''}', '${entry['serverId'] ?? ''}');

  /// [serverId] 必传：键是 `serverId|postId`，给个空串默认值会拼出一个
  /// 永远不存在的键，`isFavorite` 静默返回 false、`remove` 静默删不到，
  /// 而调用方看不到任何异常。漏传应该在编译期就报错。
  bool isFavorite(String postId, {required String serverId}) {
    _load();
    return _keySet!.contains(_keyFor(postId, serverId));
  }

  Future<void> toggle(BooruPost post) async {
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.toggleFront(post.toJson());
      _adopt(written);
      return;
    }
    final key = _keyFor(post.id, post.serverId);
    final written = await _legacyStore.update((items) {
      final exists = items.any((e) => _keyOfEntry(e) == key);
      if (exists) {
        return items.where((e) => _keyOfEntry(e) != key).toList();
      }
      // 新收藏放最前：收藏页按存储顺序展示，最近收藏应该在最上面
      return <Map<String, dynamic>>[post.toJson(), ...items];
    });
    _adopt(written);
  }

  Future<void> saveAll(List<BooruPost> posts) async {
    final encoded = posts.map((p) => p.toJson()).toList();
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.replaceAll(encoded);
      _adopt(written);
      return;
    }
    await _legacyStore.write(encoded);
    _adopt(encoded);
  }

  /// 一次事务批量删除收藏，身份与单条删除一致（serverId + id）。
  Future<void> removeAll(Iterable<BooruPost> posts) async {
    final keys = posts.map((p) => _keyFor(p.id, p.serverId)).toSet();
    if (keys.isEmpty) return;
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.removeKeys(keys);
      _adopt(written);
      return;
    }
    final written = await _legacyStore.update(
      (items) => items.where((e) => !keys.contains(_keyOfEntry(e))).toList(),
    );
    _adopt(written);
  }

  /// 同 [isFavorite]：`serverId` 必传，漏传会拼出空 serverId 的键而删不到。
  Future<void> remove(String postId, {required String serverId}) async {
    final key = _keyFor(postId, serverId);
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.removeKeys(<String>{key});
      _adopt(written);
      return;
    }
    final written = await _legacyStore.update(
      (items) => items.where((e) => _keyOfEntry(e) != key).toList(),
    );
    _adopt(written);
  }

  int get count => _load().length;
}
