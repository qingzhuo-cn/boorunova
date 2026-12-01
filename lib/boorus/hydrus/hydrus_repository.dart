// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/hydrus/parser/hydrus_parser.dart';

class _CachedIdList {
  const _CachedIdList({required this.ids, required this.savedAt});
  final List<int> ids;
  final DateTime savedAt;
}

/// Hydrus Client API 仓库：
/// 1) `GET /get_files/search_files` 拿到匹配文件 ID 列表（有界缓存 8 条 / 60s TTL）；
/// 2) 按页切片调用 `GET /get_files/file_metadata` 拉取该页元数据；
/// 3) 通过 [mediaHeaders] 把 `Hydrus-Client-API-Access-Key` 透传给缩略图与原图组件。
class HydrusRepository extends BaseBooruRepository {
  HydrusRepository({
    required super.dio,
    required super.serverId,
  });

  static const int kMaxPageSize = 100;
  static const int _maxCacheEntries = 8;
  static const Duration _cacheTtl = Duration(seconds: 60);

  final Map<String, _CachedIdList> _searchCache = <String, _CachedIdList>{};

  @override
  int get maxPageSize => kMaxPageSize;

  String? get _accessKey {
    final fromHeader = dio.options.headers['Hydrus-Client-API-Access-Key'];
    if (fromHeader is String && fromHeader.isNotEmpty) return fromHeader;
    final fromExtra = dio.options.extra['authApiKey'];
    if (fromExtra is String && fromExtra.isNotEmpty) return fromExtra;
    return null;
  }

  @override
  Map<String, String> get mediaHeaders {
    final key = _accessKey;
    if (key == null || key.isEmpty) return const {};
    return {'Hydrus-Client-API-Access-Key': key};
  }

  static List<String> _splitTags(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];
    return trimmed
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => t.replaceAll('_', ' '))
        .toList();
  }

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final tags = _splitTags(query.tags);
    final cacheKey = tags.join('\u0000');

    List<int>? fileIds;
    final cached = _searchCache[cacheKey];
    if (query.page > 1 &&
        cached != null &&
        DateTime.now().difference(cached.savedAt) < _cacheTtl) {
      fileIds = cached.ids;
    }

    if (fileIds == null) {
      final resp = await dio.get(
        '/get_files/search_files',
        queryParameters: {
          'tags': jsonEncode(tags),
          'file_sort_type': 0,
          'file_sort_asc': false,
        },
        cancelToken: query.cancelToken,
      );
      final data = resp.data;
      if (data is! Map || data['file_ids'] is! List) {
        return const BooruPageResult(posts: [], hasMore: false);
      }
      fileIds = [
        for (final id in (data['file_ids'] as List))
          if (id is int)
            id
          else if (id is num)
            id.toInt()
          else if (id is String && int.tryParse(id) != null)
            int.parse(id),
      ];
      while (_searchCache.length >= _maxCacheEntries) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = _CachedIdList(
        ids: fileIds,
        savedAt: DateTime.now(),
      );
    }

    final start = (query.page <= 1 ? 0 : query.page - 1) * limit;
    if (start >= fileIds.length) {
      return const BooruPageResult(posts: [], hasMore: false);
    }
    final end = (start + limit).clamp(0, fileIds.length);
    final slice = fileIds.sublist(start, end);
    if (slice.isEmpty) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final metaResp = await dio.get(
      '/get_files/file_metadata',
      queryParameters: {
        'file_ids': jsonEncode(slice),
      },
      cancelToken: query.cancelToken,
    );
    final metaData = metaResp.data;
    if (metaData is! Map || metaData['metadata'] is! List) {
      return const BooruPageResult(posts: [], hasMore: false);
    }
    final posts = HydrusParser.parseMetadata(
      serverId,
      dio.options.baseUrl,
      metaData['metadata'] as List,
    );
    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: end < fileIds.length,
    );
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final clean = query.trim();
    if (clean.isEmpty) return [];
    try {
      final resp = await dio.get(
        '/add_tags/search_tags',
        queryParameters: {'search': clean},
      );
      final data = resp.data;
      if (data is! Map || data['tags'] is! List) return [];
      return HydrusParser.parseTagSuggestions(data['tags'] as List)
          .take(limit)
          .toList();
    } catch (_) {
      return [];
    }
  }
}
