// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:math';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/eshuushuu/parser/eshuushuu_parser.dart';
import 'package:dio/dio.dart';

/// E-Shuushuu 仓库：优先使用新版 `/api/v1/images` + `/api/v1/tags` JSON API，
/// 遇到旧版 HTML 镜像时自动回退到传统 HTML 解析。
class EshuushuuRepository extends BaseBooruRepository {
  EshuushuuRepository({
    required super.dio,
    required super.serverId,
  });

  static const int kMaxPageSize = 50;

  @override
  int get maxPageSize => kMaxPageSize;

  final Map<String, String> _searchPathCache = <String, String>{};
  final Map<String, int?> _tagIdCache = <String, int?>{};
  bool _apiUnavailable = false;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    String? sortMode;
    final rawTags = <String>[];
    for (final token in query.tags.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      final lower = token.toLowerCase();
      if (lower.startsWith('order:')) {
        sortMode = lower.substring('order:'.length);
      } else if (!token.contains(':') && !token.startsWith('-')) {
        rawTags.add(token.replaceAll('_', ' '));
      }
    }

    if (!_apiUnavailable) {
      final apiResult = await _trySearchViaApi(
        rawTags: rawTags,
        page: query.page,
        limit: limit,
        sortMode: sortMode,
        cancelToken: query.cancelToken,
      );
      if (apiResult != null) return apiResult;
    }

    return _searchViaLegacyHtml(
      rawTags: rawTags,
      page: query.page,
      limit: limit,
      cancelToken: query.cancelToken,
    );
  }

  Future<BooruPageResult?> _trySearchViaApi({
    required List<String> rawTags,
    required int page,
    required int limit,
    String? sortMode,
    CancelToken? cancelToken,
  }) async {
    try {
      final tagIds = <int>[];
      for (final tag in rawTags) {
        final id = await _resolveTagId(tag, cancelToken: cancelToken);
        if (id == null) {
          if (_apiUnavailable) return null;
          // 站点支持 API 但没有该标签：直接返回空页，不回退 HTML
          return const BooruPageResult(posts: [], hasMore: false);
        }
        tagIds.add(id);
      }

      final isRandom = sortMode == 'random' && tagIds.isEmpty;
      final effectivePage = isRandom
          ? (page == 1 ? 2 + Random().nextInt(160) : page + 160)
          : page;
      final params = <String, dynamic>{
        'page': effectivePage,
        'per_page': limit,
        if (tagIds.isNotEmpty) 'tags': tagIds.join(','),
        if (sortMode == 'score') 'sort_by': 'favorites',
      };
      final resp = await dio.get<dynamic>(
        '/api/v1/images',
        queryParameters: params,
        options: Options(
          headers: const {'Accept': 'application/json'},
          responseType: ResponseType.plain,
          validateStatus: (status) =>
              status == 200 || status == 404 || status == 405,
        ),
        cancelToken: cancelToken,
      );
      if (resp.statusCode != 200) {
        if (resp.statusCode == 404 || resp.statusCode == 405) {
          _apiUnavailable = true;
        }
        return null;
      }

      final map = _decodeJsonMap(resp.data);
      if (map == null || map['images'] is! List) {
        // 返回 HTML 或非 v1 JSON：标记回退旧版 HTML 解析
        _apiUnavailable = true;
        return null;
      }

      final posts = EshuushuuParser.parseApiList(
        serverId,
        dio.options.baseUrl,
        map,
        limit: limit,
      );
      final summaries = posts.map((p) => p.toSummary(serverId)).toList();
      if (isRandom && summaries.length > 1) {
        summaries.shuffle(Random());
      }
      final total = (map['total'] as num?)?.toInt();
      final hasMore = total != null
          ? (effectivePage * limit) < total && posts.isNotEmpty
          : posts.length >= limit;
      return BooruPageResult(
        posts: summaries,
        hasMore: hasMore,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      // 仅在 404/405 协议不支持时静默回退；网络错误或 WAF 挑战继续上抛。
      final code = e.response?.statusCode;
      if (code == 404 || code == 405) {
        _apiUnavailable = true;
        return null;
      }
      rethrow;
    }
  }

  Future<int?> _resolveTagId(String tag, {CancelToken? cancelToken}) async {
    final key = tag.trim().toLowerCase();
    if (_tagIdCache.containsKey(key)) return _tagIdCache[key];

    final resp = await dio.get<dynamic>(
      '/api/v1/tags',
      queryParameters: {'search': tag, 'per_page': 20},
      options: Options(
        headers: const {'Accept': 'application/json'},
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
      ),
      cancelToken: cancelToken,
    );
    if (resp.statusCode != 200) {
      if (resp.statusCode == 404 || resp.statusCode == 405) {
        _apiUnavailable = true;
      }
      return null;
    }
    final map = _decodeJsonMap(resp.data);
    final rawList = map?['tags'];
    if (rawList is! List) {
      _apiUnavailable = true;
      return null;
    }

    int? exactId;
    int exactUsage = -1;
    int? bestId;
    int bestUsage = -1;
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = (item['tag_id'] as num?)?.toInt();
      if (id == null) continue;
      final title = item['title']?.toString().trim().toLowerCase() ?? '';
      final usage = (item['usage_count'] as num?)?.toInt() ?? 0;
      if (title == key && usage > exactUsage) {
        exactId = id;
        exactUsage = usage;
      }
      if (usage > bestUsage) {
        bestId = id;
        bestUsage = usage;
      }
    }
    final resolved = exactId ?? bestId;
    _tagIdCache[key] = resolved;
    return resolved;
  }

  static Map<String, dynamic>? _decodeJsonMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<BooruPageResult> _searchViaLegacyHtml({
    required List<String> rawTags,
    required int page,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    String html;
    if (rawTags.isEmpty) {
      final resp = await dio.get(
        '/',
        queryParameters: page > 1 ? {'page': page} : null,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      html = resp.data?.toString() ?? '';
    } else {
      final tagExpr = rawTags.map((t) => '"$t"').join(' ');
      final cacheKey = rawTags.join(' ').toLowerCase();
      var resultPath = _searchPathCache[cacheKey];

      if (resultPath == null) {
        final procResp = await dio.post(
          '/search/process/',
          data: {'tags': tagExpr},
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            responseType: ResponseType.plain,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 400,
          ),
          cancelToken: cancelToken,
        );
        final location = procResp.headers.value('location');
        if (location != null && location.isNotEmpty) {
          resultPath = _normalizeResultPath(location);
          _searchPathCache[cacheKey] = resultPath;
          final pageResp = await dio.get(
            _appendPage(resultPath, page),
            options: Options(responseType: ResponseType.plain),
            cancelToken: cancelToken,
          );
          html = pageResp.data?.toString() ?? '';
        } else {
          // 某些镜像或测试桩直接 200 返回 HTML
          html = procResp.data?.toString() ?? '';
        }
      } else {
        final pageResp = await dio.get(
          _appendPage(resultPath, page),
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        html = pageResp.data?.toString() ?? '';
      }
    }

    if (html.isEmpty) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final sid = serverId;
    final baseUrl = dio.options.baseUrl;
    final posts = await runHeavyParse(
      html,
      () => EshuushuuParser.parseList(sid, baseUrl, html, limit: limit),
    );
    final hasMore = posts.isNotEmpty &&
        (EshuushuuParser.hasNextPage(html) || posts.length >= limit);
    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
    );
  }

  static String _normalizeResultPath(String location) {
    final uri = Uri.tryParse(location);
    if (uri != null && uri.hasScheme) {
      return uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    }
    return location.startsWith('/') ? location : '/$location';
  }

  static String _appendPage(String path, int page) {
    if (page <= 1) return path;
    final sep = path.contains('?') ? '&' : '?';
    return '$path${sep}page=$page';
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final clean = query.trim().replaceAll('_', ' ');
    if (clean.isEmpty || _apiUnavailable) return const [];
    try {
      final resp = await dio.get<dynamic>(
        '/api/v1/tags',
        queryParameters: {'search': clean, 'per_page': limit.clamp(1, 20)},
        options: Options(
          headers: const {'Accept': 'application/json'},
          responseType: ResponseType.plain,
          validateStatus: (status) =>
              status == 200 || status == 404 || status == 405,
        ),
      );
      if (resp.statusCode != 200) return const [];
      final map = _decodeJsonMap(resp.data);
      final raw = map?['tags'];
      if (raw is! List) return const [];
      final out = <String>[];
      final seen = <String>{};
      for (final item in raw) {
        if (item is! Map) continue;
        final title = item['title']?.toString().trim() ?? '';
        if (title.isEmpty) continue;
        final normalized = title.replaceAll(RegExp(r'\s+'), '_');
        if (seen.add(normalized.toLowerCase())) {
          out.add(normalized);
          if (out.length >= limit) break;
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
