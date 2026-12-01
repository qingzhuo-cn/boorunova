// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';

/// 一份离线帖子缓存：列表内容 + 写入时间。
class CachedFeed {
  const CachedFeed({required this.posts, required this.savedAt});

  final List<PostSummary> posts;
  final DateTime savedAt;
}

/// 离线缓存概览：设置页用于告诉用户「有多少查询/帖子可离线看」。
class FeedCacheStats {
  const FeedCacheStats({
    required this.feedCount,
    required this.postCount,
    this.newestSavedAt,
  });

  final int feedCount;
  final int postCount;
  final DateTime? newestSavedAt;

  bool get isEmpty => feedCount == 0;
}

/// 首页列表的离线快照（OPT B3 离线缓存浏览）。
///
/// 只存**元数据**，不复制图片：图片仍走 extended_image 的磁盘缓存，
/// 命中时离线也能显示；未命中时至少还能看到列表，而不是整页错误。
/// 每份快照按「站点 + 查询 + 评级」隔离，并限制份数与帖子数，避免把
/// 设置 box 撑大。
class FeedCacheRepo {
  static const String _key = 'feed_cache';

  /// 最多保留多少份不同查询的快照（最近使用的在前）。
  static const int maxFeeds = 12;

  /// 每份快照最多保留多少条帖子。
  static const int maxPosts = 80;

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  /// 写入/更新一份快照。
  ///
  /// 任何存储异常都静默吞掉：缓存是锦上添花，不能反过来让正常搜索失败。
  Future<void> save(String cacheKey, List<PostSummary> posts) async {
    if (cacheKey.isEmpty || posts.isEmpty) return;
    try {
      final encoded = [
        for (final post in posts.take(maxPosts)) post.toPost().toJson(),
      ];
      await _store.update((items) {
        final next =
            items.where((m) => m['key']?.toString() != cacheKey).toList()
              ..insert(0, <String, dynamic>{
                'key': cacheKey,
                'savedAt': DateTime.now().toIso8601String(),
                'posts': encoded,
              });
        if (next.length > maxFeeds) {
          next.removeRange(maxFeeds, next.length);
        }
        return next;
      });
    } catch (_) {
      // 设置 box 未就绪/已损坏：忽略，不影响在线结果
    }
  }

  /// 读取一份快照；没有或损坏时返回 null。
  CachedFeed? load(String cacheKey) {
    if (cacheKey.isEmpty) return null;
    try {
      for (final map in _store.read()) {
        if (map['key']?.toString() != cacheKey) continue;
        final rawPosts = map['posts'];
        if (rawPosts is! List) return null;
        final posts = <PostSummary>[];
        for (final raw in rawPosts) {
          try {
            if (raw is! Map) continue;
            final post = BooruPost.fromJson(Map<String, dynamic>.from(raw));
            posts.add(PostSummary.fromBooruPost(post));
          } catch (_) {
            // 单条坏数据只跳过它自己
          }
        }
        if (posts.isEmpty) return null;
        return CachedFeed(
          posts: posts,
          savedAt: DateTime.tryParse(map['savedAt']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
        );
      }
    } catch (_) {
      // 读不出来按没有缓存处理
    }
    return null;
  }

  /// 读取缓存概览；损坏条目跳过，读不出来按空缓存处理。
  FeedCacheStats statistics() {
    try {
      var feeds = 0;
      var posts = 0;
      DateTime? newest;
      for (final map in _store.read()) {
        final rawPosts = map['posts'];
        if (rawPosts is! List) continue;
        feeds++;
        posts += rawPosts.length;
        final at = DateTime.tryParse(map['savedAt']?.toString() ?? '');
        if (at != null && (newest == null || at.isAfter(newest))) newest = at;
      }
      return FeedCacheStats(
        feedCount: feeds,
        postCount: posts,
        newestSavedAt: newest,
      );
    } catch (_) {
      return const FeedCacheStats(feedCount: 0, postCount: 0);
    }
  }

  Future<void> clear() async {
    try {
      await _store.clear();
    } catch (_) {}
  }
}
