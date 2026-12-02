// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:math';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/zerochan/parser/zerochan_parser.dart';
import 'package:dio/dio.dart';

class ZerochanRepository extends BaseBooruRepository
    implements SinglePostRepository {
  ZerochanRepository({
    required super.dio,
    required super.serverId,
  });

  /// zerochan 的单页上限（`l` 参数 ≤ 100）。
  ///
  /// 站点超限会静默截断，hasMore 若拿原始 limit 比就把满页误判成末页。
  static const int kMaxPageSize = 100;

  @override
  int get maxPageSize => kMaxPageSize;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    final limit = clampLimit(query.limit);
    // 剥离 order:* / date:* 等探索元标签并转为 Zerochan 原生排序参数（s=fav&t=1 / s=id），
    // 防止拼入路径导致 `/order%3Ascore` 404 而退回同一默认列表。
    String? sortMode;
    final cleanTokens = <String>[];
    for (final token in query.tags.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      final lower = token.toLowerCase();
      if (lower.startsWith('order:')) {
        sortMode = lower.substring('order:'.length);
      } else if (lower.startsWith('date:')) {
        continue;
      } else {
        cleanTokens.add(token);
      }
    }

    final path =
        cleanTokens.isEmpty ? '/' : '/${_encodeTags(cleanTokens.join(' '))}';
    final isRandom = sortMode == 'random';
    final effectivePage = isRandom
        ? (query.page == 1 ? 2 + Random().nextInt(25) : query.page + 25)
        : query.page;
    final queryParams = <String, dynamic>{
      // 用真实值而不是 null：Dio 可能丢弃 null 参数，导致请求不带 json 标志而返回 HTML。
      'json': '1',
      'p': effectivePage,
      'l': limit,
      if (sortMode == 'score') ...const {'s': 'fav', 't': '1'},
      if (sortMode == 'id_desc' || sortMode == 'id' || sortMode == 'date')
        's': 'id',
      if (isRandom) ...const {'s': 'fav', 't': '2'},
    };

    final response = await dio.get<dynamic>(
      path,
      queryParameters: queryParams,
      options: Options(
        // Zerochan 服务端 PHP 列表接口目前存在已知缺陷：在输出有效 `{"items":[...]}`
        // 前会多输出一个 `{` 并在尾部混入 HTML，同时返回 HTTP 500。
        // 用 plain 读取并定点提取 `{"items":...}` 对象；若无法提取且为 500，仍按真实错误抛出。
        responseType: ResponseType.plain,
        validateStatus: (status) => status == 200 || status == 500,
      ),
      cancelToken: query.cancelToken,
    );

    final map = decodeItemsPayload(response.data);
    if (map == null) {
      if (response.statusCode == 500) {
        throw DioException.badResponse(
          statusCode: 500,
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      return const BooruPageResult(posts: [], hasMore: false);
    }

    final posts = ZerochanParser.parsePosts(serverId, map,
        baseUrl: dio.options.baseUrl);
    final summaries = posts.map((p) => p.toSummary(serverId)).toList();
    if (isRandom && summaries.length > 1) {
      summaries.shuffle(Random());
    }

    // hasMore 用「本页是否满员」判定。列表响应实测并不含 total / pages
    // （只有 items 与 id/width/height/md5/thumbnail/source/tag/tags），
    // 旧实现读那两个键恒为 0/1 → hasMore 恒 false，无限滚动永远停在第 1 页
    // （最多 40 张），而且 `posts.isNotEmpty && ...` 曾被 `||` 短路掉，
    // 空页也可能被当成还有下一页，形成自驱请求。
    final hasMore = posts.isNotEmpty && posts.length >= limit;

    return BooruPageResult(
      posts: summaries,
      hasMore: hasMore,
    );
  }

  /// 从标准 JSON 或 Zerochan 混排响应（`{\n{"items":[...]}<p ...>`）中提取有效 JSON 对象。
  static Map<String, dynamic>? decodeItemsPayload(Object? raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Fall through to balanced JSON extraction for malformed Zerochan responses.
    }

    final itemsIdx = trimmed.indexOf('"items"');
    if (itemsIdx < 0) return null;
    final start = trimmed.lastIndexOf('{', itemsIdx);
    if (start < 0) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < trimmed.length; i++) {
      final ch = trimmed.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C /* \ */) {
          escaped = true;
        } else if (ch == 0x22 /* " */) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22 /* " */) {
        inString = true;
      } else if (ch == 0x7B /* { */) {
        depth++;
      } else if (ch == 0x7D /* } */) {
        depth--;
        if (depth == 0) {
          final slice = trimmed.substring(start, i + 1);
          try {
            final decoded = jsonDecode(slice);
            if (decoded is Map) return Map<String, dynamic>.from(decoded);
          } catch (_) {
            return null;
          }
          return null;
        }
      }
    }
    return null;
  }

  /// zerochan 的多标签分隔符是**逗号**：实测 `/Solo+Smile?json=1` 返回 404，
  /// `/Solo,Smile?json=1` 正常。此前用 `+` 拼接，导致任何 ≥2 标签的搜索
  /// （以及被拼进查询串的评级标签）在该站点全部失效。
  String _encodeTags(String tags) => tags
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .map(Uri.encodeComponent)
      .join(',');

  /// zerochan 无标签建议 API，返回空。
  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async {
    return [];
  }

  /// zerochan 无热门标签 API，返回空。
  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async {
    return [];
  }

  @override
  Future<PostSummary?> fetchPostById(String postId) async {
    final clean = postId.trim();
    if (clean.isEmpty) return null;
    final response = await dio.get(
      '/$clean',
      queryParameters: const {'json': '1'},
    );
    final data = response.data;
    if (data is! Map) return null;
    final map = Map<String, dynamic>.from(data);
    final id = map['id']?.toString().trim() ?? clean;
    final orig = map['full']?.toString().trim() ?? '';
    final sample = map['large']?.toString().trim() ??
        map['medium']?.toString().trim() ??
        orig;
    final thumb = map['small']?.toString().trim() ??
        map['thumbnail']?.toString().trim() ??
        sample;
    if (orig.isEmpty && sample.isEmpty && thumb.isEmpty) return null;
    final w = (map['width'] as num?)?.toInt() ?? 0;
    final h = (map['height'] as num?)?.toInt() ?? 0;
    final rawTags = map['tags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : const <String>[];
    final base = dio.options.baseUrl.replaceAll(RegExp(r'/+$'), '');
    return PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: thumb,
      sampleUrl: sample.isNotEmpty ? sample : thumb,
      originalUrl: orig.isNotEmpty ? orig : sample,
      tags: tags,
      width: w,
      height: h,
      aspectRatio: (w > 0 && h > 0) ? w / h : 1.0,
      rating: 's',
      score: 0,
      source: map['source']?.toString(),
      postUrl: base.isEmpty ? null : '$base/$id',
    );
  }
}
