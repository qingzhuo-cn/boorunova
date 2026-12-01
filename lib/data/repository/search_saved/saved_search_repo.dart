// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final savedSearchRepoProvider = Provider<SavedSearchRepo>((ref) {
  return SavedSearchRepo();
});

/// 一条「保存的搜索」（同时承载画师 / 角色 / 标签关注订阅状态）。
///
/// `query` 存的是**最终查询串**（已含排序元标签），点击时原样提交。
/// 订阅追踪字段（[subscribed] / [lastSeenTopPostId] / [anchorPostIds] /
/// [unreadCount] / [lastCheckedAt] / [previewThumbUrl]）为默认值时省略序列化，
/// 保持与既有备份格式 100% 兼容。
class SavedSearch {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.query,
    this.rating,
    this.serverId = '',
    required this.createdAt,
    this.subscribed = false,
    this.lastSeenTopPostId,
    this.anchorPostIds = const [],
    this.unreadCount = 0,
    this.lastCheckedAt,
    this.previewThumbUrl,
  });

  final String id;
  final String name;
  final String query;

  /// 结构化评级短码（`s`/`q`/`e`/`any`），与 [SearchSubmission] 同一口径。
  final String? rating;

  /// 所属站点；空串表示「任意站点都能用」。
  final String serverId;

  final DateTime createdAt;

  /// 是否加入「关注订阅流（Watchlist）」追踪新作品。
  final bool subscribed;

  /// 上次已读/已检查时的最新帖子 ID。
  final String? lastSeenTopPostId;

  /// 上次检查顶部最多 5 条帖子 ID 锚点（防止最新帖被删导致整页误报未读）。
  final List<String> anchorPostIds;

  /// 未读新作品数。
  final int unreadCount;

  /// 最近一次检查更新时间。
  final DateTime? lastCheckedAt;

  /// 订阅卡片预览缩略图 URL。
  final String? previewThumbUrl;

  SavedSearch copyWith({
    String? id,
    String? name,
    String? query,
    String? rating,
    String? serverId,
    DateTime? createdAt,
    bool? subscribed,
    String? lastSeenTopPostId,
    List<String>? anchorPostIds,
    int? unreadCount,
    DateTime? lastCheckedAt,
    String? previewThumbUrl,
  }) =>
      SavedSearch(
        id: id ?? this.id,
        name: name ?? this.name,
        query: query ?? this.query,
        rating: rating ?? this.rating,
        serverId: serverId ?? this.serverId,
        createdAt: createdAt ?? this.createdAt,
        subscribed: subscribed ?? this.subscribed,
        lastSeenTopPostId: lastSeenTopPostId ?? this.lastSeenTopPostId,
        anchorPostIds: anchorPostIds ?? this.anchorPostIds,
        unreadCount: unreadCount ?? this.unreadCount,
        lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
        previewThumbUrl: previewThumbUrl ?? this.previewThumbUrl,
      );

  static SavedSearch create({
    required String name,
    required String query,
    String? rating,
    String serverId = '',
    bool subscribed = false,
    String? lastSeenTopPostId,
    List<String> anchorPostIds = const [],
    String? previewThumbUrl,
  }) =>
      SavedSearch(
        id: const Uuid().v4(),
        name: name.trim().isEmpty ? query : name.trim(),
        query: query,
        rating: rating,
        serverId: serverId,
        createdAt: DateTime.now(),
        subscribed: subscribed,
        lastSeenTopPostId: lastSeenTopPostId,
        anchorPostIds: anchorPostIds,
        previewThumbUrl: previewThumbUrl,
      );

  static SavedSearch? fromJson(Map<String, dynamic> json) {
    final query = json['query']?.toString() ?? '';
    if (query.isEmpty) return null;
    final id = json['id']?.toString() ?? '';
    final created = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    final lastChecked =
        DateTime.tryParse(json['lastCheckedAt']?.toString() ?? '');
    final rawAnchors = json['anchorPostIds'];
    final anchors = rawAnchors is List
        ? rawAnchors
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(5)
            .toList()
        : const <String>[];
    final topId = json['lastSeenTopPostId']?.toString().trim();
    final thumb = json['previewThumbUrl']?.toString().trim();
    final rawUnread = json['unreadCount'];
    final unread = rawUnread is num ? rawUnread.toInt().clamp(0, 999) : 0;
    return SavedSearch(
      id: id.isEmpty ? const Uuid().v4() : id,
      name: (json['name']?.toString().trim().isNotEmpty ?? false)
          ? json['name'].toString()
          : query,
      query: query,
      rating: json['rating']?.toString(),
      serverId: json['serverId']?.toString() ?? '',
      createdAt: created ?? DateTime.fromMillisecondsSinceEpoch(0),
      subscribed: json['subscribed'] == true,
      lastSeenTopPostId: (topId != null && topId.isNotEmpty) ? topId : null,
      anchorPostIds: anchors,
      unreadCount: unread,
      lastCheckedAt: lastChecked,
      previewThumbUrl: (thumb != null && thumb.isNotEmpty) ? thumb : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'query': query,
        'rating': rating,
        'serverId': serverId,
        'createdAt': createdAt.toIso8601String(),
        if (subscribed) 'subscribed': true,
        if (lastSeenTopPostId != null && lastSeenTopPostId!.isNotEmpty)
          'lastSeenTopPostId': lastSeenTopPostId,
        if (anchorPostIds.isNotEmpty) 'anchorPostIds': anchorPostIds,
        if (unreadCount > 0) 'unreadCount': unreadCount,
        if (lastCheckedAt != null)
          'lastCheckedAt': lastCheckedAt!.toIso8601String(),
        if (previewThumbUrl != null && previewThumbUrl!.isNotEmpty)
          'previewThumbUrl': previewThumbUrl,
      };

  bool get appliesToAnySite => serverId.isEmpty;
}

/// 保存的搜索仓库（Hive settings box 的独立键，走 [JsonListStore] 的串行事务）。
class SavedSearchRepo {
  static const String _key = 'saved_searches';
  static const int maxEntries = 50;

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  List<SavedSearch> getAll() {
    final items = _store
        .read()
        .map(SavedSearch.fromJson)
        .whereType<SavedSearch>()
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  List<SavedSearch> getSubscribed() =>
      getAll().where((e) => e.subscribed).toList(growable: false);

  Future<void> replaceAll(List<SavedSearch> entries) =>
      _store.write(entries.take(maxEntries).map((e) => e.toJson()).toList());

  Future<void> mergeAll(
    List<SavedSearch> Function(List<SavedSearch> current) merge,
  ) =>
      _store.update((_) {
        final current = getAll();
        return merge(current).take(maxEntries).map((e) => e.toJson()).toList();
      });

  /// 保存（同名/同查询去重：再次保存等于更新，并保留已有的订阅追踪状态）。
  Future<void> save(SavedSearch entry) => _store.update((items) {
        SavedSearch? matched;
        final next = <Map<String, dynamic>>[];
        for (final m in items) {
          final sameId = m['id']?.toString() == entry.id;
          final sameQuery = m['query']?.toString() == entry.query &&
              (m['rating']?.toString() ?? '') == (entry.rating ?? '') &&
              (m['serverId']?.toString() ?? '') == entry.serverId;
          if (sameId || sameQuery) {
            matched ??= SavedSearch.fromJson(m);
            continue;
          }
          next.add(m);
        }
        final merged = matched == null
            ? entry
            : entry.copyWith(
                subscribed: entry.subscribed || matched.subscribed,
                lastSeenTopPostId:
                    entry.lastSeenTopPostId ?? matched.lastSeenTopPostId,
                anchorPostIds: entry.anchorPostIds.isNotEmpty
                    ? entry.anchorPostIds
                    : matched.anchorPostIds,
                unreadCount: entry.unreadCount > 0
                    ? entry.unreadCount
                    : matched.unreadCount,
                lastCheckedAt: entry.lastCheckedAt ?? matched.lastCheckedAt,
                previewThumbUrl:
                    entry.previewThumbUrl ?? matched.previewThumbUrl,
              );
        next.insert(0, merged.toJson());
        if (next.length > maxEntries) {
          next.removeRange(maxEntries, next.length);
        }
        return next;
      });

  Future<void> remove(String id) => _store.update(
        (items) => items.where((m) => m['id']?.toString() != id).toList(),
      );

  Future<void> rename(String id, String name) => _store.update((items) {
        final trimmed = name.trim();
        if (trimmed.isEmpty) return items;
        return [
          for (final m in items)
            if (m['id']?.toString() == id) {...m, 'name': trimmed} else m,
        ];
      });

  /// 原地切换订阅开关（不改动 createdAt 排序）。
  Future<void> setSubscribed(String id, bool subscribed) =>
      _store.update((items) {
        return items.map((m) {
          if (m['id']?.toString() != id) return m;
          final parsed = SavedSearch.fromJson(m);
          if (parsed == null) return m;
          return parsed
              .copyWith(
                subscribed: subscribed,
                unreadCount: subscribed ? parsed.unreadCount : 0,
              )
              .toJson();
        }).toList();
      });

  /// 原地记录一次新帖巡检结果（不改变条目顺序）。
  Future<void> updateWatchCheck(
    String id, {
    required int unreadCount,
    String? lastSeenTopPostId,
    List<String>? anchorPostIds,
    String? previewThumbUrl,
    DateTime? checkedAt,
  }) =>
      _store.update((items) {
        return items.map((m) {
          if (m['id']?.toString() != id) return m;
          final parsed = SavedSearch.fromJson(m);
          if (parsed == null) return m;
          return parsed
              .copyWith(
                unreadCount: unreadCount.clamp(0, 999),
                lastSeenTopPostId:
                    lastSeenTopPostId ?? parsed.lastSeenTopPostId,
                anchorPostIds: anchorPostIds ?? parsed.anchorPostIds,
                previewThumbUrl: previewThumbUrl ?? parsed.previewThumbUrl,
                lastCheckedAt: checkedAt ?? DateTime.now(),
              )
              .toJson();
        }).toList();
      });

  /// 标记单条订阅已读，同时推进最新锚点。
  Future<void> markAsRead(
    String id, {
    String? latestTopPostId,
    List<String>? latestAnchors,
  }) =>
      _store.update((items) {
        return items.map((m) {
          if (m['id']?.toString() != id) return m;
          final parsed = SavedSearch.fromJson(m);
          if (parsed == null) return m;
          return parsed
              .copyWith(
                unreadCount: 0,
                lastSeenTopPostId: latestTopPostId ?? parsed.lastSeenTopPostId,
                anchorPostIds: latestAnchors ?? parsed.anchorPostIds,
              )
              .toJson();
        }).toList();
      });

  /// 全部标记已读。
  Future<void> markAllAsRead() => _store.update((items) {
        return items.map((m) {
          final parsed = SavedSearch.fromJson(m);
          if (parsed == null || parsed.unreadCount == 0) return m;
          return parsed.copyWith(unreadCount: 0).toJson();
        }).toList();
      });

  Future<void> clear() => _store.clear();
}
