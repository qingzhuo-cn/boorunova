// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/eshuushuu/parser/eshuushuu_parser.dart';
import 'package:dio/dio.dart';

/// E-Shuushuu HTML 仓库：首页分页 `/ ?page=N`，搜索先 `POST /search/process/`
/// 获取重定向结果路径并缓存，翻页直接复用缓存路径。
class EshuushuuRepository extends BaseBooruRepository {
  EshuushuuRepository({
    required super.dio,
    required super.serverId,
  });

  static const int kMaxPageSize = 50;

  @override
  int get maxPageSize => kMaxPageSize;

  final Map<String, String> _searchPathCache = <String, String>{};

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final rawTags = query.tags
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !t.contains(':') && !t.startsWith('-'))
        .map((t) => t.replaceAll('_', ' '))
        .toList();

    String html;
    if (rawTags.isEmpty) {
      final resp = await dio.get(
        '/',
        queryParameters: query.page > 1 ? {'page': query.page} : null,
        options: Options(responseType: ResponseType.plain),
        cancelToken: query.cancelToken,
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
          cancelToken: query.cancelToken,
        );
        final location = procResp.headers.value('location');
        if (location != null && location.isNotEmpty) {
          resultPath = _normalizeResultPath(location);
          _searchPathCache[cacheKey] = resultPath;
          final pageResp = await dio.get(
            _appendPage(resultPath, query.page),
            options: Options(responseType: ResponseType.plain),
            cancelToken: query.cancelToken,
          );
          html = pageResp.data?.toString() ?? '';
        } else {
          // 某些镜像或测试桩直接 200 返回 HTML
          html = procResp.data?.toString() ?? '';
        }
      } else {
        final pageResp = await dio.get(
          _appendPage(resultPath, query.page),
          options: Options(responseType: ResponseType.plain),
          cancelToken: query.cancelToken,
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
  Future<List<String>> suggestTags(String query, {int limit = 10}) async => [];
}
