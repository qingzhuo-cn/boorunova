// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/philomena/parser/philomena_parser.dart';

/// Philomena（Derpibooru / Furbooru 等）REST JSON API v1 仓库。
class PhilomenaRepository extends BaseBooruRepository
    implements SinglePostRepository, PostCommentsRepository {
  PhilomenaRepository({
    required super.dio,
    required super.serverId,
  });

  /// Philomena 官方单页上限 `per_page <= 50`。
  static const int kMaxPageSize = 50;

  @override
  int get maxPageSize => kMaxPageSize;

  Map<String, dynamic> get _apiKeyParam {
    final key = dio.options.extra['authApiKey'];
    if (key is String && key.isNotEmpty) {
      return {'key': key};
    }
    return const {};
  }

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final q = _buildPhilomenaQuery(query.tags, query.rating);
    final sort = _extractSort(query.tags);

    final response = await dio.get(
      '/api/v1/json/search/images',
      queryParameters: {
        'q': q,
        'page': query.page,
        'per_page': limit,
        if (sort != null) 'sf': sort,
        if (sort != null) 'sd': 'desc',
        ..._apiKeyParam,
      },
      cancelToken: query.cancelToken,
    );

    final data = response.data;
    if (data is! Map) {
      return const BooruPageResult(posts: [], hasMore: false);
    }
    final images = data['images'];
    if (images is! List) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final posts = PhilomenaParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      images,
    );
    final total = data['total'] is num ? (data['total'] as num).toInt() : null;
    final hasMore = total != null
        ? ((query.page - 1) * limit + posts.length) < total
        : posts.length >= limit;

    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
    );
  }

  @override
  Future<PostSummary?> fetchPostById(String postId) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get(
      '/api/v1/json/images/$clean',
      queryParameters: _apiKeyParam.isEmpty ? null : _apiKeyParam,
    );
    final data = response.data;
    if (data is! Map || data['image'] is! Map) return null;
    final posts = PhilomenaParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      [data['image']],
    );
    return posts.isEmpty ? null : posts.first.toSummary(serverId);
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];
    final response = await dio.get(
      '/api/v1/json/search/tags',
      queryParameters: {
        'q': 'name:*$clean*',
        'per_page': limit.clamp(1, kMaxPageSize),
        ..._apiKeyParam,
      },
    );
    final data = response.data;
    if (data is! Map || data['tags'] is! List) return [];
    return PhilomenaParser.parseSuggestions(data['tags'] as List);
  }

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async {
    final response = await dio.get(
      '/api/v1/json/search/tags',
      queryParameters: {
        'q': '*',
        'sf': 'images',
        'sd': 'desc',
        'per_page': limit.clamp(1, kMaxPageSize),
        ..._apiKeyParam,
      },
    );
    final data = response.data;
    if (data is! Map || data['tags'] is! List) return [];
    return PhilomenaParser.parseSuggestions(data['tags'] as List);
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
      '/api/v1/json/search/comments',
      queryParameters: {
        'q': 'image_id:$clean',
        'page': page,
        'per_page': limit.clamp(1, kMaxPageSize),
        ..._apiKeyParam,
      },
    );
    final data = response.data;
    if (data is! Map || data['comments'] is! List) return const [];
    return PhilomenaParser.parseComments(
      data['comments'] as List,
      fallbackPostId: clean,
    );
  }

  /// Philomena 使用逗号分隔搜索条件；若用户输入带 `order:` 元标签则剥离并转为 `sf` 参数。
  static String _buildPhilomenaQuery(String rawTags, String? rating) {
    final parts = <String>[];
    final trimmed = rawTags.trim();
    if (trimmed.isNotEmpty) {
      final rawTerms = trimmed.contains(',')
          ? trimmed.split(',')
          : trimmed.split(RegExp(r'\s+'));
      for (final term in rawTerms) {
        final t = term.trim();
        if (t.isEmpty) continue;
        if (t.toLowerCase().startsWith('order:') ||
            t.toLowerCase().startsWith('-order:')) {
          continue;
        }
        parts.add(t);
      }
    }
    if (rating != null && rating.isNotEmpty) {
      switch (rating) {
        case 's':
          parts.add('safe');
        case 'q':
          parts.add('(suggestive OR questionable)');
        case 'e':
          parts.add('explicit');
      }
    }
    return parts.isEmpty ? '*' : parts.join(', ');
  }

  static String? _extractSort(String rawTags) {
    for (final token in rawTags.trim().split(RegExp(r'[\s,]+'))) {
      final lower = token.toLowerCase();
      if (!lower.startsWith('order:')) continue;
      return switch (lower.substring('order:'.length)) {
        'score' => 'score',
        'random' => 'random',
        'id_desc' || 'date' || 'id' => 'id',
        _ => null,
      };
    }
    return null;
  }
}
