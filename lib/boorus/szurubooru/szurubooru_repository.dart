// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/szurubooru/parser/szurubooru_parser.dart';

/// Szurubooru REST API 仓库（offset 分页 + `safety:` 评级过滤 + Token 认证 + 图集）。
class SzurubooruRepository extends BaseBooruRepository
    implements
        SinglePostRepository,
        PostCommentsRepository,
        RemoteInteractionRepository {
  SzurubooruRepository({
    required super.dio,
    required super.serverId,
  });

  static const int kMaxPageSize = 100;

  @override
  int get maxPageSize => kMaxPageSize;

  static const Map<String, String> _safetyMap = {
    's': 'safety:safe',
    'q': 'safety:sketchy',
    'e': 'safety:unsafe',
  };

  static String buildSzuruQuery(String rawTags, String? rating) {
    final tokens = <String>[];
    for (final raw in rawTags.trim().split(RegExp(r'\s+'))) {
      if (raw.isEmpty) continue;
      final lower = raw.toLowerCase();
      if (lower == 'order:score') {
        tokens.add('sort:score');
      } else if (lower == 'order:random') {
        tokens.add('sort:random');
      } else if (lower == 'order:id_desc' ||
          lower == 'order:id' ||
          lower == 'order:date') {
        tokens.add('sort:id');
      } else {
        tokens.add(raw);
      }
    }
    if (rating != null && rating.isNotEmpty) {
      final mapped = _safetyMap[rating];
      if (mapped != null) tokens.add(mapped);
    }
    return tokens.join(' ');
  }

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final offset = (query.page <= 1 ? 0 : query.page - 1) * limit;
    final q = buildSzuruQuery(query.tags, query.rating);

    final response = await dio.get(
      '/api/posts',
      queryParameters: {
        'offset': offset,
        'limit': limit,
        if (q.isNotEmpty) 'query': q,
      },
      cancelToken: query.cancelToken,
    );

    final data = response.data;
    if (data is! Map || data['results'] is! List) {
      return const BooruPageResult(posts: [], hasMore: false);
    }
    final results = data['results'] as List;
    final posts = SzurubooruParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      results,
    );
    final total = data['total'] is num ? (data['total'] as num).toInt() : null;
    final hasMore =
        total != null ? (offset + results.length) < total : results.length >= limit;

    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
    );
  }

  @override
  Future<PostSummary?> fetchPostById(String postId) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get('/api/post/$clean');
    final data = response.data;
    if (data is! Map) return null;
    final posts = SzurubooruParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      [data],
    );
    return posts.isEmpty ? null : posts.first.toSummary(serverId);
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];
    final response = await dio.get(
      '/api/tags',
      queryParameters: {
        'query': '*$clean*',
        'limit': limit.clamp(1, kMaxPageSize),
      },
    );
    final data = response.data;
    if (data is! Map || data['results'] is! List) return [];
    return SzurubooruParser.parseSuggestions(data['results'] as List);
  }

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async {
    final response = await dio.get(
      '/api/tags',
      queryParameters: {
        'query': 'sort:usages',
        'limit': limit.clamp(1, kMaxPageSize),
      },
    );
    final data = response.data;
    if (data is! Map || data['results'] is! List) return [];
    return SzurubooruParser.parseSuggestions(data['results'] as List);
  }

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async {
    final clamped = clampLimit(limit);
    final offset = (page <= 1 ? 0 : page - 1) * clamped;
    final response = await dio.get(
      '/api/pools',
      queryParameters: {
        'offset': offset,
        'limit': clamped,
      },
    );
    final data = response.data;
    if (data is! Map || data['results'] is! List) return [];
    return SzurubooruParser.parsePools(data['results'] as List);
  }

  @override
  Future<List<PostComment>> fetchComments(
    String postId, {
    int page = 1,
    int limit = 20,
  }) async {
    final clean = postId.trim();
    if (clean.isEmpty) return const [];
    final clamped = clampLimit(limit);
    final offset = (page <= 1 ? 0 : page - 1) * clamped;
    final response = await dio.get(
      '/api/comments',
      queryParameters: {
        'query': 'post:$clean',
        'offset': offset,
        'limit': clamped,
      },
    );
    final data = response.data;
    if (data is! Map || data['results'] is! List) return const [];
    return SzurubooruParser.parseComments(
      data['results'] as List,
      fallbackPostId: clean,
    );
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
      await dio.post('/api/post/$clean/favorite');
    } else {
      await dio.delete('/api/post/$clean/favorite');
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
    await dio.put('/api/post/$clean/score', data: {'score': score});
    return RemotePostInteractionResult(success: true, scoreDelta: score);
  }
}
