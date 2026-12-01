// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';
import 'package:uuid/uuid.dart';

final favoriteCollectionsRepoProvider =
    Provider<FavoriteCollectionsRepo>((ref) {
  return FavoriteCollectionsRepo();
});

/// 与 `UserFavoritesRepo` 保持完全一致的跨站点收藏键格式：`serverId|postId`。
String favoriteCollectionPostKey(String postId, String serverId) =>
    '$serverId|$postId';

/// 自定义本地收藏画集：允许一帖同时归入多个画集，与 `favorites` 总表解耦存储。
class FavoriteCollection {
  const FavoriteCollection({
    required this.id,
    required this.name,
    this.postKeys = const [],
    required this.createdAt,
  });

  final String id;
  final String name;
  final List<String> postKeys;
  final DateTime createdAt;

  static FavoriteCollection create(String name) => FavoriteCollection(
        id: const Uuid().v4(),
        name: name.trim(),
        postKeys: const [],
        createdAt: DateTime.now(),
      );

  FavoriteCollection copyWith({
    String? id,
    String? name,
    List<String>? postKeys,
    DateTime? createdAt,
  }) =>
      FavoriteCollection(
        id: id ?? this.id,
        name: name ?? this.name,
        postKeys: postKeys ?? this.postKeys,
        createdAt: createdAt ?? this.createdAt,
      );

  static FavoriteCollection? fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    final id = json['id']?.toString().trim() ?? '';
    final rawKeys = json['postKeys'];
    final keys = rawKeys is List
        ? rawKeys.whereType<String>().where((k) => k.isNotEmpty).toSet().toList()
        : <String>[];
    final created = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    return FavoriteCollection(
      id: id.isEmpty ? const Uuid().v4() : id,
      name: name,
      postKeys: keys,
      createdAt: created ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'postKeys': postKeys,
        'createdAt': createdAt.toIso8601String(),
      };
}

class FavoriteCollectionsRepo {
  static const String _key = 'favorite_collections';
  static const int maxCollections = 60;

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  static Box? _cacheBox;
  static List<FavoriteCollection>? _cache;

  static List<FavoriteCollection> _load() {
    final box = HiveSetup.settingsBox;
    if (!identical(_cacheBox, box)) {
      _cacheBox = box;
      _cache = null;
    }
    final cached = _cache;
    if (cached != null) return cached;
    _adopt(_store.read());
    return _cache!;
  }

  static void _adopt(List<Map<String, dynamic>> raw) {
    _cache = raw
        .map(FavoriteCollection.fromJson)
        .whereType<FavoriteCollection>()
        .toList();
  }

  List<FavoriteCollection> getAll() => List.unmodifiable(_load());

  FavoriteCollection? getById(String id) {
    for (final c in _load()) {
      if (c.id == id) return c;
    }
    return null;
  }

  Set<String> collectionsContaining(String postKey) {
    final out = <String>{};
    for (final c in _load()) {
      if (c.postKeys.contains(postKey)) out.add(c.id);
    }
    return out;
  }

  Future<FavoriteCollection?> create(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    FavoriteCollection? created;
    final written = await _store.update((items) {
      final parsed = items
          .map(FavoriteCollection.fromJson)
          .whereType<FavoriteCollection>()
          .toList();
      final dup = parsed.where(
        (c) => c.name.toLowerCase() == trimmed.toLowerCase(),
      );
      if (dup.isNotEmpty) {
        created = dup.first;
        return items;
      }
      if (parsed.length >= maxCollections) return items;
      final next = FavoriteCollection.create(trimmed);
      created = next;
      return <Map<String, dynamic>>[...items, next.toJson()];
    });
    _adopt(written);
    return created;
  }

  Future<void> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final written = await _store.update((items) {
      return [
        for (final m in items)
          if (m['id']?.toString() == id) {...m, 'name': trimmed} else m,
      ];
    });
    _adopt(written);
  }

  Future<void> delete(String id) async {
    final written = await _store.update(
      (items) => items.where((m) => m['id']?.toString() != id).toList(),
    );
    _adopt(written);
  }

  Future<void> addPosts(String collectionId, Iterable<String> postKeys) async {
    final additions = postKeys.where((k) => k.isNotEmpty).toList();
    if (additions.isEmpty) return;
    final written = await _store.update((items) {
      return items.map((m) {
        if (m['id']?.toString() != collectionId) return m;
        final col = FavoriteCollection.fromJson(m);
        if (col == null) return m;
        final seen = col.postKeys.toSet();
        final nextKeys = <String>[
          for (final k in additions)
            if (seen.add(k)) k,
          ...col.postKeys,
        ];
        return col.copyWith(postKeys: nextKeys).toJson();
      }).toList();
    });
    _adopt(written);
  }

  Future<void> removePosts(
    String collectionId,
    Iterable<String> postKeys,
  ) async {
    final removals = postKeys.toSet();
    if (removals.isEmpty) return;
    final written = await _store.update((items) {
      return items.map((m) {
        if (m['id']?.toString() != collectionId) return m;
        final col = FavoriteCollection.fromJson(m);
        if (col == null) return m;
        final nextKeys =
            col.postKeys.where((k) => !removals.contains(k)).toList();
        return col.copyWith(postKeys: nextKeys).toJson();
      }).toList();
    });
    _adopt(written);
  }

  Future<void> setCollectionsForPost(
    String postKey,
    Set<String> collectionIds,
  ) async {
    if (postKey.isEmpty) return;
    final written = await _store.update((items) {
      return items.map((m) {
        final col = FavoriteCollection.fromJson(m);
        if (col == null) return m;
        final shouldContain = collectionIds.contains(col.id);
        final currentlyHas = col.postKeys.contains(postKey);
        if (shouldContain == currentlyHas) return m;
        final nextKeys = shouldContain
            ? <String>[postKey, ...col.postKeys]
            : col.postKeys.where((k) => k != postKey).toList();
        return col.copyWith(postKeys: nextKeys).toJson();
      }).toList();
    });
    _adopt(written);
  }

  Future<void> removePostsFromAll(Iterable<String> postKeys) async {
    final removals = postKeys.toSet();
    if (removals.isEmpty) return;
    final written = await _store.update((items) {
      return items.map((m) {
        final col = FavoriteCollection.fromJson(m);
        if (col == null) return m;
        final nextKeys =
            col.postKeys.where((k) => !removals.contains(k)).toList();
        return col.copyWith(postKeys: nextKeys).toJson();
      }).toList();
    });
    _adopt(written);
  }

  Future<void> replaceAll(List<FavoriteCollection> collections) async {
    final encoded =
        collections.take(maxCollections).map((c) => c.toJson()).toList();
    await _store.write(encoded);
    _adopt(encoded);
  }

  Future<void> clear() async {
    await _store.clear();
    _cache = [];
  }
}
