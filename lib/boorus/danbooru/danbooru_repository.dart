// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/danbooru/parser/danbooru_parser.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/util/ugoira_decoder.dart';

class DanbooruRepository extends BaseBooruRepository
    implements
        RelatedPostsRepository,
        PostNotesRepository,
        ArtistProfileRepository,
        SinglePostRepository,
        PostCommentsRepository,
        RemoteInteractionRepository,
        UgoiraRepository {
  DanbooruRepository({
    required super.dio,
    required super.serverId,
  });

  /// danbooru 的单页上限（官方 API 允许 1–200）。
  ///
  /// 不夹持的危害不只是「请求被拒」：站点会**静默截断**到上限，而 hasMore
  /// 若拿原始 limit 去比（`100 >= 200` 为假），明明还有下一页却判成末页。
  static const int kMaxPageSize = 200;

  @override
  int get maxPageSize => kMaxPageSize;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    // danbooru 2024 起是四档 g/s/q/e；UI 的「安全」对应 g（s 已是 sensitive）
    final tags = buildTagsQuery(query, ratingMapFourTier);
    // 请求与 hasMore 必须共用夹持后的同一个值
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
    if (data is! List) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final baseUrl = dio.options.baseUrl;
    final posts = DanbooruParser.parsePosts(serverId, baseUrl, data);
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
    if (data is! Map) return null;
    final posts = DanbooruParser.parsePosts(
      serverId,
      dio.options.baseUrl,
      [data],
    );
    return posts.isEmpty ? null : posts.first.toSummary(serverId);
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final response = await dio.get(
      '/tags.json',
      queryParameters: {
        'search[name_matches]': '*$query*',
        'search[order]': 'count',
        'limit': limit,
      },
    );

    final data = response.data;
    if (data is! List) return [];

    return DanbooruParser.parseSuggestions(data);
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
    if (data is! List) return [];
    return DanbooruParser.parseSuggestions(data);
  }

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async {
    // 网络/认证错误向上抛出，让 UI 显示真实原因；「暂不支持」由默认空实现表达
    final response = await dio.get(
      '/pools.json',
      queryParameters: {
        'page': page,
        'limit': limit,
        'search[order]': 'updated_at',
      },
    );
    final data = response.data;
    if (data is! List) return [];
    return data.whereType<Map<String, dynamic>>().map((m) {
      final ids = (m['post_ids'] as List? ?? [])
          .map((i) => i.toString())
          .toList();
      return BooruPool(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        description: m['description']?.toString() ?? '',
        postCount: m['post_count'] as int? ?? ids.length,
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
    if (data is! List) return const [];
    final parsed =
        DanbooruParser.parsePosts(serverId, dio.options.baseUrl, data)
            .map((p) => p.toSummary(serverId))
            .toList();
    parsed.sort((a, b) {
      if (a.id == rootId) return -1;
      if (b.id == rootId) return 1;
      return a.id.compareTo(b.id);
    });
    return parsed;
  }

  @override
  Future<List<PostNote>> fetchNotes(String postId) async {
    if (postId.isEmpty) return const [];
    final response = await dio.get(
      '/notes.json',
      queryParameters: {
        'search[post_id]': postId,
        'search[is_active]': 'true',
        'limit': 100,
      },
    );
    final data = response.data;
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((raw) {
          final m = Map<String, dynamic>.from(raw);
          if (m['is_active'] == false) return null;
          final body = m['body']?.toString() ?? '';
          if (body.trim().isEmpty) return null;
          return PostNote(
            id: m['id']?.toString() ?? '',
            x: (m['x'] as num?)?.toDouble() ?? 0,
            y: (m['y'] as num?)?.toDouble() ?? 0,
            width: (m['width'] as num?)?.toDouble() ?? 0,
            height: (m['height'] as num?)?.toDouble() ?? 0,
            body: body,
          );
        })
        .whereType<PostNote>()
        .where((n) => n.width > 0 && n.height > 0)
        .toList();
  }

  @override
  Future<ArtistProfile?> fetchArtistProfile(String artistTag) async {
    final trimmed = artistTag.trim();
    if (trimmed.isEmpty) return null;
    final response = await dio.get(
      '/artists.json',
      queryParameters: {
        'search[name]': trimmed,
        'only': 'id,name,other_names,urls',
        'limit': 1,
      },
    );
    final data = response.data;
    if (data is! List || data.isEmpty || data.first is! Map) return null;
    final m = Map<String, dynamic>.from(data.first as Map);
    final otherNames = m['other_names'] is List
        ? (m['other_names'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final urls = <String>[];
    if (m['urls'] is List) {
      for (final item in m['urls'] as List) {
        if (item is Map) {
          if (item['is_active'] == false) continue;
          final u = item['url']?.toString().trim() ?? '';
          if (u.startsWith('http://') || u.startsWith('https://')) {
            if (!urls.contains(u)) urls.add(u);
          }
        } else if (item is String &&
            (item.startsWith('http://') || item.startsWith('https://'))) {
          if (!urls.contains(item)) urls.add(item);
        }
      }
    }
    return ArtistProfile(
      name: m['name']?.toString().trim().isNotEmpty ?? false
          ? m['name'].toString().trim()
          : trimmed,
      otherNames: otherNames,
      urls: urls,
    );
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
        'search[is_deleted]': 'false',
        'only': 'id,post_id,creator_id,creator_name,creator[name],body,created_at,score,is_deleted',
        'page': page,
        'limit': limit.clamp(1, 50),
      },
    );
    final data = response.data;
    if (data is! List) return const [];
    return DanbooruParser.parseComments(data, fallbackPostId: clean);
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
    if (action == RemoteVoteAction.clear) {
      await dio.delete('/posts/$clean/votes.json');
      return const RemotePostInteractionResult(success: true, scoreDelta: 0);
    }
    final score = action == RemoteVoteAction.up ? 1 : -1;
    await dio.post(
      '/posts/$clean/votes.json',
      queryParameters: {'score': score},
    );
    return RemotePostInteractionResult(success: true, scoreDelta: score);
  }

  @override
  Future<UgoiraMetadata?> fetchUgoiraMetadata(
    String postId, {
    String? fallbackZipUrl,
  }) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get(
      '/posts/$clean.json',
      queryParameters: {
        'only': 'id,file_ext,file_url,media_asset,ugoira_frame_delays',
      },
    );
    final data = response.data;
    if (data is! Map) {
      return (fallbackZipUrl != null && fallbackZipUrl.isNotEmpty)
          ? UgoiraMetadata(zipUrl: fallbackZipUrl, frames: const [])
          : null;
    }
    return DanbooruParser.parseUgoiraMetadata(
      Map<String, dynamic>.from(data),
      baseUrl: dio.options.baseUrl,
      fallbackZipUrl: fallbackZipUrl,
    );
  }
}
