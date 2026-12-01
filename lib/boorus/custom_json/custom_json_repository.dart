// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/custom_json/parser/custom_json_parser.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:dio/dio.dart';

/// 声明式自定义 JSON 站点仓库：按 [CustomSiteSpec] 渲染请求模板、处理 4 种分页模式并映射字段。
class CustomJsonRepository extends BaseBooruRepository {
  CustomJsonRepository({
    required super.dio,
    required super.serverId,
    CustomSiteSpec? spec,
  }) : spec = spec ??
            (dio.options.extra['customSiteSpec'] is CustomSiteSpec
                ? dio.options.extra['customSiteSpec'] as CustomSiteSpec
                : CustomSiteSpec.defaultTemplate);

  final CustomSiteSpec spec;

  @override
  int get maxPageSize => spec.maxPageSize.clamp(1, 100);

  @override
  Map<String, String> get mediaHeaders {
    final out = <String, String>{...spec.headers};
    final apiKey = dio.options.extra['authApiKey'];
    if (spec.authHeaderName.isNotEmpty && apiKey is String && apiKey.isNotEmpty) {
      out[spec.authHeaderName] = '${spec.authHeaderPrefix}$apiKey';
    }
    return out;
  }

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    final pageVal = switch (spec.paginationMode) {
      CustomPaginationMode.pageZeroBased => (query.page - 1).clamp(0, 1000000),
      _ => query.page <= 0 ? 1 : query.page,
    };
    final offsetVal = ((query.page <= 1 ? 0 : query.page - 1) * limit);
    final cursorVal = query.cursor ?? '';
    final ratingVal = (query.rating != null && spec.ratingMap.isNotEmpty)
        ? (spec.ratingMap[query.rating!] ?? '')
        : '';

    var path = spec.searchPathTemplate
        .replaceAll('{tags}', Uri.encodeQueryComponent(query.tags.trim()))
        .replaceAll('{page}', '$pageVal')
        .replaceAll('{offset}', '$offsetVal')
        .replaceAll('{limit}', '$limit')
        .replaceAll('{cursor}', Uri.encodeQueryComponent(cursorVal))
        .replaceAll('{rating}', Uri.encodeQueryComponent(ratingVal));

    final extraQuery = <String, dynamic>{};
    if (ratingVal.isNotEmpty &&
        (spec.ratingQueryParam?.isNotEmpty ?? false) &&
        !spec.searchPathTemplate.contains('{rating}')) {
      extraQuery[spec.ratingQueryParam!] = ratingVal;
    }
    final apiKey = dio.options.extra['authApiKey'];
    if ((spec.authQueryParam?.isNotEmpty ?? false) &&
        apiKey is String &&
        apiKey.isNotEmpty) {
      extraQuery[spec.authQueryParam!] = apiKey;
    }

    final response = await dio.get<dynamic>(
      path,
      queryParameters: extraQuery.isEmpty ? null : extraQuery,
      options: Options(responseType: ResponseType.plain),
      cancelToken: query.cancelToken,
    );

    final raw = response.data?.toString() ?? '';
    if (raw.trim().isEmpty) {
      return const BooruPageResult(posts: [], hasMore: false);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final posts = CustomJsonParser.parsePosts(
      serverId: serverId,
      baseUrl: dio.options.baseUrl,
      decodedJson: decoded,
      spec: spec,
    );

    String? nextCursor;
    if (spec.paginationMode == CustomPaginationMode.cursor &&
        (spec.nextCursorPath?.isNotEmpty ?? false)) {
      final nc = asStr(extractJsonPath(decoded, spec.nextCursorPath!));
      if (nc.isNotEmpty) nextCursor = nc;
    }

    bool hasMore;
    if (spec.paginationMode == CustomPaginationMode.cursor &&
        (spec.nextCursorPath?.isNotEmpty ?? false)) {
      hasMore = nextCursor != null && posts.isNotEmpty;
    } else if (spec.totalCountPath?.isNotEmpty ?? false) {
      final total = asInt(extractJsonPath(decoded, spec.totalCountPath!));
      hasMore = total > 0
          ? (offsetVal + posts.length) < total
          : posts.length >= limit;
    } else {
      hasMore = posts.length >= limit;
    }

    return BooruPageResult(
      posts: posts.map((p) => p.toSummary(serverId)).toList(),
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    final tpl = spec.suggestPathTemplate?.trim() ?? '';
    final clean = query.trim();
    if (tpl.isEmpty || clean.isEmpty) return [];
    final path = tpl
        .replaceAll('{query}', Uri.encodeQueryComponent(clean))
        .replaceAll('{limit}', '${limit.clamp(1, maxPageSize)}');
    final extraQuery = <String, dynamic>{};
    final apiKey = dio.options.extra['authApiKey'];
    if ((spec.authQueryParam?.isNotEmpty ?? false) &&
        apiKey is String &&
        apiKey.isNotEmpty) {
      extraQuery[spec.authQueryParam!] = apiKey;
    }
    try {
      final resp = await dio.get<dynamic>(
        path,
        queryParameters: extraQuery.isEmpty ? null : extraQuery,
        options: Options(responseType: ResponseType.plain),
      );
      final raw = resp.data?.toString() ?? '';
      if (raw.trim().isEmpty) return [];
      return CustomJsonParser.parseSuggestions(
        decodedJson: jsonDecode(raw),
        spec: spec,
      ).take(limit).toList();
    } catch (_) {
      return [];
    }
  }
}
