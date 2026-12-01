// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/database/sharded_record_store.dart';
import 'package:boorunova/foundation/database/sqlite_store.dart';
import 'package:boorunova/foundation/util/post_search_index.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

final userHistoryRepoProvider = Provider<UserHistoryRepo>((ref) {
  return UserHistoryRepo();
});

class HistoryEntry {
  const HistoryEntry({
    required this.postId,
    this.serverId = '',
    required this.thumbnailUrl,
    required this.sampleUrl,
    required this.originalUrl,
    required this.tags,
    required this.width,
    required this.height,
    required this.rating,
    required this.score,
    required this.viewedAt,
    this.postUrl,
    this.isVideo = false,
  });

  factory HistoryEntry.fromPost(PostSummary post) => HistoryEntry(
        postId: post.id,
        serverId: post.serverId,
        thumbnailUrl: post.thumbnailUrl,
        sampleUrl: post.sampleUrl,
        originalUrl: post.originalUrl,
        tags: post.tags,
        width: post.width,
        height: post.height,
        rating: post.rating,
        score: post.score,
        viewedAt: DateTime.now(),
        postUrl: post.postUrl,
        // 视频标记必须一起存：否则从历史重开视频帖又会被当成图片帖
        isVideo: post.isVideo,
      );

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        postId: json['postId']?.toString() ?? '',
        serverId: json['serverId']?.toString() ?? '',
        thumbnailUrl: json['thumbnailUrl']?.toString() ?? '',
        sampleUrl: json['sampleUrl']?.toString() ?? '',
        originalUrl: json['originalUrl']?.toString() ?? '',
        tags:
            json['tags'] is List ? List<String>.from(json['tags'] as List) : [],
        width: json['width'] is int ? json['width'] as int : 0,
        height: json['height'] is int ? json['height'] as int : 0,
        rating: json['rating']?.toString() ?? 'q',
        score: json['score'] is int ? json['score'] as int : 0,
        viewedAt: json['viewedAt'] != null
            ? DateTime.tryParse(json['viewedAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
        postUrl: json['postUrl']?.toString(),
        isVideo: json['isVideo'] == true,
      );

  /// 还原为 [PostSummary]，让历史记录能直接喂给查看器。
  /// 历史里已经存了查看所需的全部字段（缩略图/大图/标签/尺寸/分级），
  /// 不需要回站点重新拉取——历史页此前没有 onTap，等于这些字段白存。
  PostSummary toPostSummary() => PostSummary(
        id: postId,
        serverId: serverId,
        thumbnailUrl: thumbnailUrl,
        sampleUrl: sampleUrl,
        originalUrl: originalUrl,
        tags: tags,
        width: width,
        height: height,
        rating: rating,
        score: score,
        postUrl: postUrl,
        isVideo: isVideo,
        // 历史不存 aspectRatio；用真实像素兜底，避免退化成 1:1 拉伸。
        aspectRatio: (width > 0 && height > 0) ? width / height : 1.0,
      );
  final String postId;
  final String serverId;
  final String thumbnailUrl;
  final String sampleUrl;
  final String originalUrl;
  final List<String> tags;
  final int width;
  final int height;
  final String rating;
  final int score;
  final DateTime viewedAt;
  final String? postUrl;

  /// 视频帖标记：跟着历史一起存，重开时才知道该拉播放地址而不是当图片显示。
  final bool isVideo;

  Map<String, dynamic> toJson() => {
        'postId': postId,
        'serverId': serverId,
        'thumbnailUrl': thumbnailUrl,
        'sampleUrl': sampleUrl,
        'originalUrl': originalUrl,
        'tags': tags,
        'width': width,
        'height': height,
        'rating': rating,
        'score': score,
        'viewedAt': viewedAt.toIso8601String(),
        'postUrl': postUrl,
        'isVideo': isVideo,
      };
}

class UserHistoryRepo {
  static const _key = 'history';

  /// 默认历史保留上限（分片存储后可轻松承载 2000+ 条，并可在设置中调整）。
  static const int maxEntries = 2000;

  static JsonListStore get _legacyStore =>
      JsonListStore(HiveSetup.settingsBox, _key);

  static ShardedRecordStore? get _shardedStore {
    final shard = HiveSetup.historyBoxOrNull;
    if (shard == null) return null;
    return ShardedRecordStore(
      shardBox: shard,
      legacyBox: HiveSetup.settingsBox,
      legacyKey: _key,
      keyOf: _keyOfEntry,
    );
  }

  static String _keyFor(String postId, String serverId) => '$serverId|$postId';

  static String _keyOfEntry(Map<String, dynamic> entry) =>
      _keyFor('${entry['postId'] ?? ''}', '${entry['serverId'] ?? ''}');

  /// 读取用户在设置里配置的历史上限（缺键或异常时回退默认 [maxEntries]）。
  static int configuredMaxEntries() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      if (raw is Map) {
        final v = raw['historyMaxEntries'];
        if (v is num && v.toInt() >= 200 && v.toInt() <= 5000) {
          return v.toInt();
        }
      }
    } catch (_) {}
    return maxEntries;
  }

  static Box? _cacheBox;
  static List<HistoryEntry>? _cache;
  static PostSearchIndex<HistoryEntry>? _index;

  static List<HistoryEntry> _load() {
    final activeBox = HiveSetup.historyBoxOrNull ?? HiveSetup.settingsBox;
    if (!identical(_cacheBox, activeBox)) {
      _cacheBox = activeBox;
      _cache = null;
      _index = null;
    }
    final cached = _cache;
    if (cached != null) return cached;
    final sharded = _shardedStore;
    final loaded = sharded != null ? sharded.readAll() : _legacyStore.read();
    _adopt(loaded, syncSqlite: false);
    if (BooruSqliteDatabase.isOpen &&
        BooruSqliteDatabase.getMeta('hist_migrated') != '1') {
      try {
        BooruSqliteDatabase.replaceAllHistory(loaded);
        BooruSqliteDatabase.setMeta('hist_migrated', '1');
      } catch (_) {}
    }
    return _cache!;
  }

  static void _adopt(
    List<Map<String, dynamic>> items, {
    bool syncSqlite = true,
  }) {
    if (syncSqlite && BooruSqliteDatabase.isOpen) {
      try {
        BooruSqliteDatabase.replaceAllHistory(items);
        BooruSqliteDatabase.setMeta('hist_migrated', '1');
      } catch (_) {}
    }
    final list = items
        .map((m) {
          try {
            return HistoryEntry.fromJson(m);
          } catch (_) {
            return null;
          }
        })
        .whereType<HistoryEntry>()
        .toList();
    _cache = list;
    final idx = PostSearchIndex<HistoryEntry>();
    idx.rebuild(
      list,
      (e) => PostSearchDocument(
        key: _keyFor(e.postId, e.serverId),
        tags: e.tags,
        rating: e.rating,
        serverId: e.serverId,
        postUrl: e.postUrl,
      ),
    );
    _index = idx;
  }

  /// 返回缓存内容的**不可变副本**。
  List<HistoryEntry> getAll() => List.unmodifiable(_load());

  /// 使用 SQLite FTS5（优先）或内存倒排索引按标签/站点/评级实时检索浏览历史。
  List<HistoryEntry> searchIndexed({
    String query = '',
    String? rating,
  }) {
    _load();
    if (BooruSqliteDatabase.isOpen) {
      try {
        final rawRows = BooruSqliteDatabase.searchHistory(
          query: query,
          rating: rating,
        );
        return rawRows
            .map((m) {
              try {
                return HistoryEntry.fromJson(m);
              } catch (_) {
                return null;
              }
            })
            .whereType<HistoryEntry>()
            .toList(growable: false);
      } catch (_) {}
    }
    return _index!.search(query: query, rating: rating);
  }

  Future<void> add(PostSummary post) =>
      addWithLimit(post, limit: configuredMaxEntries());

  Future<void> addWithLimit(PostSummary post, {required int limit}) async {
    final cap = limit;
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.upsertFront(
        HistoryEntry.fromPost(post).toJson(),
        maxEntries: cap,
      );
      _adopt(written);
      return;
    }
    final written = await _legacyStore.update((items) {
      final next = items
          .where((m) =>
              !('${m['postId'] ?? ''}' == post.id &&
                  '${m['serverId'] ?? ''}' == post.serverId))
          .toList();
      next.insert(0, HistoryEntry.fromPost(post).toJson());
      if (next.length > cap) {
        next.removeRange(cap, next.length);
      }
      return next;
    });
    _adopt(written);
  }

  /// 按新的历史上限裁剪尾部旧记录。
  Future<void> trimTo(int limit) async {
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.trimTo(limit);
      _adopt(written);
      return;
    }
    final written = await _legacyStore.update((items) {
      if (items.length <= limit) return items;
      return items.sublist(0, limit);
    });
    _adopt(written);
  }

  /// 删除单条历史。[serverId] 传入时按 postId + serverId 精确定位——
  /// 不同站点的 post id 会重复，只按 postId 删会误伤同名条目。
  /// 传 null 则删除所有站点下该 id 的条目。
  Future<void> remove(String postId, {String? serverId}) async {
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = serverId != null
          ? await sharded.removeKeys(<String>{_keyFor(postId, serverId)})
          : await sharded.removeWhere((m) => '${m['postId'] ?? ''}' == postId);
      _adopt(written);
      return;
    }
    final written = await _legacyStore.update((items) {
      return items.where((m) {
        if ('${m['postId'] ?? ''}' != postId) return true;
        if (serverId == null) return false;
        return '${m['serverId'] ?? ''}' != serverId;
      }).toList();
    });
    _adopt(written);
  }

  Future<void> clear() async {
    final sharded = _shardedStore;
    if (sharded != null) {
      await sharded.clear();
    } else {
      await _legacyStore.clear();
    }
    _adopt(const []);
  }

  /// 覆盖写入（备份导入用）。
  Future<void> replaceAll(List<HistoryEntry> entries) async {
    final encoded = entries.map((e) => e.toJson()).toList();
    final sharded = _shardedStore;
    if (sharded != null) {
      final written = await sharded.replaceAll(encoded);
      _adopt(written);
      return;
    }
    await _legacyStore.write(encoded);
    _adopt(encoded);
  }

  int get count => _load().length;
}
