// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/anime_pictures/parser/anime_pictures_parser.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';

/// Anime-Pictures API v3 仓库。
class AnimePicturesRepository extends BaseBooruRepository
    implements SinglePostRepository {
  AnimePicturesRepository({
    required super.dio,
    required super.serverId,
  });

  /// API v3 单页上限 `posts_per_page <= 80`。
  static const int kMaxPageSize = 80;

  @override
  int get maxPageSize => kMaxPageSize;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final parsed = _parseTags(query.tags);
    final erotics = switch (query.rating) {
      's' => 0,
      'q' => 1,
      'e' => 2,
      _ => null,
    };

    final response = await dio.get(
      '/api/v3/posts',
      queryParameters: {
        // API v3 页码从 0 起计
        'page': (query.page - 1).clamp(0, 100000),
        'posts_per_page': limit,
        if (parsed.searchTag.isNotEmpty) 'search_tag': parsed.searchTag,
        if (parsed.orderBy != null) 'order_by': parsed.orderBy,
        if (erotics != null) 'erotics': erotics,
      },
      cancelToken: query.cancelToken,
    );

    final data = response.data;
    if (data is! Map || data['posts'] is! List) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final posts = AnimePicturesParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      data['posts'] as List,
    );
    final total = data['posts_count'] is num
        ? (data['posts_count'] as num).toInt()
        : null;
    final hasMore = total != null
        ? ((query.page - 1) * limit + posts.length) < total
        : posts.length >= limit;

    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
    );
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];
    final response = await dio.get(
      '/api/v3/tags:autocomplete',
      queryParameters: {'tag': clean},
    );
    final data = response.data;
    final raw = data is Map ? data['tags'] : data;
    if (raw is! List) return [];
    return AnimePicturesParser.parseSuggestions(raw).take(limit).toList();
  }

  @override
  Future<PostSummary?> fetchPostById(String postId) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get('/api/v3/posts/$clean');
    final data = response.data;
    if (data is! Map) return null;
    final postMap = data['post'] is Map ? data['post'] : data;
    if (postMap is! Map) return null;
    final posts = AnimePicturesParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      [postMap],
    );
    return posts.isEmpty ? null : posts.first.toSummary(serverId);
  }

  static ({String searchTag, String? orderBy}) _parseTags(String raw) {
    String? orderBy;
    final kept = <String>[];
    for (final token in raw.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      final lower = token.toLowerCase();
      if (lower.startsWith('order:')) {
        final key = lower.substring('order:'.length);
        orderBy = switch (key) {
          'score' => 'rating',
          'date' || 'id_desc' || 'id' => 'date',
          _ => orderBy,
        };
        continue;
      }
      kept.add(token);
    }
    return (searchTag: kept.join('&&'), orderBy: orderBy);
  }
}
