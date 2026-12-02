// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/e621/parser/e621_parser.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';

class E621Repository extends BaseBooruRepository
    implements
        RelatedPostsRepository,
        SinglePostRepository,
        PostCommentsRepository,
        RemoteInteractionRepository {
  E621Repository({
    required super.dio,
    required super.serverId,
  });

  /// e621 的单页上限（官方 API 允许 1–320）。
  ///
  /// 与 danbooru 同理：站点超限会静默截断，hasMore 拿原始 limit 比会把满页
  /// 误判成末页。请求与 hasMore 共用夹持后的同一个值。
  static const int kMaxPageSize = 320;

  @override
  int get maxPageSize => kMaxPageSize;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    // e621 同样迁移到四档 g/s/q/e；「安全」查 rating:g（rating:safe 已过时，
    // 在现行站点上要么 0 结果、要么按 sensitive 口径返回）。
    final tags = buildTagsQuery(query, ratingMapFourTier);
    final limit = clampLimit(query.limit);

    final cursor = query.cursor?.trim();
    final pageParam =
        (cursor != null && cursor.isNotEmpty) ? cursor : query.page;

    final response = await dio.get(
      '/posts.json',
      queryParameters: {
        'tags': tags,
        'page': pageParam,
        'limit': limit,
      },
      cancelToken: query.cancelToken,
    );

    final data = response.data;
    // e926/e621 2026 新接口直接返回顶层 JSON 数组 `[{id, files, stats, tags}]`；
    // 旧版与兼容克隆站返回 `{"posts": [...]}`。两者同时兼容。
    final List<dynamic>? postsData;
    if (data is List) {
      postsData = data;
    } else if (data is Map && data['posts'] is List) {
      postsData = data['posts'] as List<dynamic>;
    } else {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final posts = E621Parser.parsePosts(serverId, postsData,
        baseUrl: dio.options.baseUrl);
    final hasMore = posts.length >= limit;
    final canCursor =
        hasMore && posts.isNotEmpty && !hasExplicitSortOrder(query.tags);
    final lastId = canCursor ? posts.last.id : '';
    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
      nextCursor: lastId.isNotEmpty ? 'b$lastId' : null,
    );
  }

  @override
  Future<PostSummary?> fetchPostById(String postId) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get('/posts/$clean.json');
    final data = response.data;
    final dynamic postObj =
        data is Map ? (data['post'] is Map ? data['post'] : data) : null;
    if (postObj is! Map || postObj['id'] == null) return null;
    final posts = E621Parser.parsePosts(
      serverId,
      [postObj],
      baseUrl: dio.options.baseUrl,
    );
    return posts.isEmpty ? null : posts.first.toSummary(serverId);
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    if (query.isEmpty) return [];
    try {
      final response = await dio.get(
        '/tags.json',
        queryParameters: {
          'search[name_matches]': '*${query.toLowerCase()}*',
          'search[order]': 'count',
          'limit': limit,
        },
      );
      final data = response.data;
      if (data is! Map) return [];
      final tags = data['tags'];
      if (tags is! List) return [];
      return tags
          .whereType<Map<String, dynamic>>()
          .map((t) => (t['name'] as String?) ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async {
    final response = await dio.get(
      '/tags.json',
      queryParameters: {
        'search[order]': 'count',
        'limit': limit,
      },
    );
    final data = response.data;
    // /tags.json 返回的是对象 {"tags": [...]}（与 suggestTags 一致），非数组。
    if (data is! Map) return [];
    final tags = data['tags'];
    if (tags is! List) return [];
    return tags
        .whereType<Map<String, dynamic>>()
        .map((e) => (e['name'] as String?) ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
  }

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async {
    // 网络/认证错误向上抛出，让 UI 显示真实原因；「暂不支持」由默认空实现表达
    final response = await dio.get(
      '/pools.json',
      queryParameters: {'page': page, 'limit': limit},
    );
    final data = response.data;
    // e621 的接口一律包一层对象（同文件 fetchTrendingTags 里的注释已经写明
    // `/tags.json` 返回 `{"tags": [...]}`）；`/pools.json` 同样是
    // `{"pools": [...]}`。此前只接受顶层数组 → 图集在 e621 上恒为空，
    // 而能力位又说支持，入口可见却永远空态。
    final raw = data is Map ? data['pools'] : data;
    if (raw is! List) return [];
    return raw.whereType<Map<String, dynamic>>().map((m) {
      final ids = (m['post_ids'] as List? ?? [])
          .map((i) => i.toString())
          .toList();
      return BooruPool(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        description: m['description']?.toString() ?? '',
        postCount: (m['post_count'] as int?) ?? ids.length,
        postIds: ids,
      );
    }).where((p) => p.id.isNotEmpty).toList();
  }

  @override
  Future<List<PostSummary>> fetchRelatedPosts(PostSummary post) async {
    final rootId =
        (post.parentId != null && post.parentId!.isNotEmpty)
            ? post.parentId!
            : post.id;
    if (rootId.isEmpty) return const [];
    final response = await dio.get(
      '/posts.json',
      queryParameters: {'tags': 'parent:$rootId', 'limit': 24},
    );
    final data = response.data;
    if (data is! Map || data['posts'] is! List) return const [];
    final parsed = E621Parser.parsePosts(
      serverId,
      data['posts'] as List,
      baseUrl: dio.options.baseUrl,
    ).map((p) => p.toSummary(serverId)).toList();
    parsed.sort((a, b) {
      if (a.id == rootId) return -1;
      if (b.id == rootId) return 1;
      return a.id.compareTo(b.id);
    });
    return parsed;
  }

  @override
  Future<List<PostComment>> fetchComments(
    String postId, {
    int page = 1,
    int limit = 20,
  }) async {
    final clean = postId.trim();
    if (clean.isEmpty) return const [];
    final response = await dio.get(
      '/comments.json',
      queryParameters: {
        'group_by': 'comment',
        'search[post_id]': clean,
        'page': page,
        'limit': limit.clamp(1, 50),
      },
    );
    return E621Parser.parseComments(response.data, fallbackPostId: clean);
  }

  @override
  bool get supportsRemoteFavorite => hasAuthCredentials;

  @override
  bool get supportsRemoteVote => hasAuthCredentials;

  @override
  Future<bool> setRemoteFavorite(String postId, {required bool favorite}) async {
    final clean = postId.trim();
    if (clean.isEmpty || !hasAuthCredentials) return false;
    if (favorite) {
      await dio.post('/favorites.json', queryParameters: {'post_id': clean});
    } else {
      await dio.delete('/favorites/$clean.json');
    }
    return true;
  }

  @override
  Future<RemotePostInteractionResult> votePost(
    String postId,
    RemoteVoteAction action,
  ) async {
    final clean = postId.trim();
    if (clean.isEmpty || !hasAuthCredentials) {
      return const RemotePostInteractionResult(success: false);
    }
    final score = switch (action) {
      RemoteVoteAction.up => 1,
      RemoteVoteAction.down => -1,
      RemoteVoteAction.clear => 0,
    };
    final resp = await dio.post(
      '/posts/$clean/votes.json',
      queryParameters: {'score': score, 'no_unvote': 'false'},
    );
    final delta = resp.data is Map && resp.data['our_score'] is num
        ? (resp.data['our_score'] as num).toInt()
        : score;
    return RemotePostInteractionResult(success: true, scoreDelta: delta);
  }
}
