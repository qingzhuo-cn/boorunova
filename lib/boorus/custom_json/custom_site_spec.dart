// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:flutter/foundation.dart';

enum CustomPaginationMode {
  pageOneBased('page_1'),
  pageZeroBased('page_0'),
  offset('offset'),
  cursor('cursor');

  const CustomPaginationMode(this.value);
  final String value;

  static CustomPaginationMode fromValue(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    return CustomPaginationMode.values.firstWhere(
      (m) => m.value == norm,
      orElse: () => CustomPaginationMode.pageOneBased,
    );
  }
}

/// 字段点路径映射（支持 `a.b.c`、`items[0].url` 与 `|` 备选回退，如 `sample_url|file_url`）。
class CustomFieldMap {
  const CustomFieldMap({
    this.id = 'id',
    this.thumbnailUrl = 'preview_url|thumbnail_url|thumb',
    this.sampleUrl = 'sample_url|large_file_url|file_url',
    this.originalUrl = 'file_url|url|image',
    this.width = 'width|image_width',
    this.height = 'height|image_height',
    this.tags = 'tags|tag_string',
    this.rating = 'rating',
    this.score = 'score',
    this.source = 'source',
    this.postUrl = 'post_url',
    this.isVideo = 'is_video',
    this.md5 = 'md5',
    this.title = 'title',
  });

  factory CustomFieldMap.fromJson(Map<String, dynamic> json) => CustomFieldMap(
        id: _s(json['id'], 'id'),
        thumbnailUrl: _s(json['thumbnailUrl'], 'preview_url|thumbnail_url|thumb'),
        sampleUrl: _s(json['sampleUrl'], 'sample_url|large_file_url|file_url'),
        originalUrl: _s(json['originalUrl'], 'file_url|url|image'),
        width: _s(json['width'], 'width|image_width'),
        height: _s(json['height'], 'height|image_height'),
        tags: _s(json['tags'], 'tags|tag_string'),
        rating: _s(json['rating'], 'rating'),
        score: _s(json['score'], 'score'),
        source: _s(json['source'], 'source'),
        postUrl: _s(json['postUrl'], 'post_url'),
        isVideo: _s(json['isVideo'], 'is_video'),
        md5: _s(json['md5'], 'md5'),
        title: _s(json['title'], 'title'),
      );

  static String _s(Object? v, String fallback) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? fallback : s;
  }

  final String id;
  final String thumbnailUrl;
  final String sampleUrl;
  final String originalUrl;
  final String width;
  final String height;
  final String tags;
  final String rating;
  final String score;
  final String source;
  final String postUrl;
  final String isVideo;
  final String md5;
  final String title;

  Map<String, dynamic> toJson() => {
        'id': id,
        'thumbnailUrl': thumbnailUrl,
        'sampleUrl': sampleUrl,
        'originalUrl': originalUrl,
        'width': width,
        'height': height,
        'tags': tags,
        'rating': rating,
        'score': score,
        'source': source,
        'postUrl': postUrl,
        'isVideo': isVideo,
        'md5': md5,
        'title': title,
      };

  @override
  bool operator ==(Object other) =>
      other is CustomFieldMap &&
      id == other.id &&
      thumbnailUrl == other.thumbnailUrl &&
      sampleUrl == other.sampleUrl &&
      originalUrl == other.originalUrl &&
      width == other.width &&
      height == other.height &&
      tags == other.tags &&
      rating == other.rating &&
      score == other.score &&
      source == other.source &&
      postUrl == other.postUrl &&
      isVideo == other.isVideo &&
      md5 == other.md5 &&
      title == other.title;

  @override
  int get hashCode => Object.hash(
        id,
        thumbnailUrl,
        sampleUrl,
        originalUrl,
        width,
        height,
        tags,
        rating,
        score,
        source,
        postUrl,
        isVideo,
        md5,
        title,
      );
}

/// 声明式自定义 JSON 站点规范（绝不存凭据：凭据始终由 SecureCredentialStore 保管）。
class CustomSiteSpec {
  const CustomSiteSpec({
    this.id = '',
    this.name = '',
    this.schemaVersion = 1,
    required this.searchPathTemplate,
    this.suggestPathTemplate,
    this.suggestItemPath = 'name',
    this.suggestItemsPath = '',
    this.paginationMode = CustomPaginationMode.pageOneBased,
    this.maxPageSize = 40,
    this.itemsPath = '',
    this.nextCursorPath,
    this.totalCountPath,
    this.postPermalinkTemplate,
    this.fields = const CustomFieldMap(),
    this.ratingQueryParam,
    this.ratingMap = const {},
    this.headers = const {},
    this.authHeaderName = '',
    this.authHeaderPrefix = '',
    this.authQueryParam,
  });

  factory CustomSiteSpec.fromJson(Map<String, dynamic> json) {
    final rawMax = json['maxPageSize'];
    final maxPage = rawMax is num
        ? rawMax.toInt().clamp(1, 100)
        : (int.tryParse(rawMax?.toString() ?? '') ?? 40).clamp(1, 100);
    return CustomSiteSpec(
      id: json['id']?.toString().trim() ?? '',
      name: json['name']?.toString().trim() ?? '',
      schemaVersion: json['schemaVersion'] is num
          ? (json['schemaVersion'] as num).toInt()
          : 1,
      searchPathTemplate:
          json['searchPathTemplate']?.toString().trim() ?? '/posts.json?tags={tags}&page={page}&limit={limit}',
      suggestPathTemplate: _optStr(json['suggestPathTemplate']),
      suggestItemPath: _optStr(json['suggestItemPath']) ?? 'name',
      suggestItemsPath: json['suggestItemsPath']?.toString().trim() ?? '',
      paginationMode:
          CustomPaginationMode.fromValue(json['paginationMode']?.toString()),
      maxPageSize: maxPage,
      itemsPath: json['itemsPath']?.toString().trim() ?? '',
      nextCursorPath: _optStr(json['nextCursorPath']),
      totalCountPath: _optStr(json['totalCountPath']),
      postPermalinkTemplate: _optStr(json['postPermalinkTemplate']),
      fields: json['fields'] is Map
          ? CustomFieldMap.fromJson(
              Map<String, dynamic>.from(json['fields'] as Map),
            )
          : const CustomFieldMap(),
      ratingQueryParam: _optStr(json['ratingQueryParam']),
      ratingMap: _strMap(json['ratingMap']),
      headers: sanitizeCustomHeaders(_strMap(json['headers'])),
      authHeaderName: sanitizeHeaderToken(json['authHeaderName']?.toString() ?? ''),
      authHeaderPrefix:
          (json['authHeaderPrefix']?.toString() ?? '').replaceAll(RegExp(r'[\r\n]'), ''),
      authQueryParam: _optStr(json['authQueryParam']),
    );
  }

  static String? _optStr(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  static Map<String, String> _strMap(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      final ks = k.toString().trim();
      final vs = v?.toString().trim() ?? '';
      if (ks.isNotEmpty && vs.isNotEmpty) out[ks] = vs;
    });
    return out;
  }

  static const CustomSiteSpec defaultTemplate = CustomSiteSpec(
    id: 'default_json',
    name: 'Generic JSON Booru',
    searchPathTemplate: '/posts.json?tags={tags}&page={page}&limit={limit}',
    paginationMode: CustomPaginationMode.pageOneBased,
    maxPageSize: 40,
    itemsPath: '',
    postPermalinkTemplate: '/posts/{id}',
  );

  final String id;
  final String name;
  final int schemaVersion;
  final String searchPathTemplate;
  final String? suggestPathTemplate;
  final String suggestItemPath;
  final String suggestItemsPath;
  final CustomPaginationMode paginationMode;
  final int maxPageSize;
  final String itemsPath;
  final String? nextCursorPath;
  final String? totalCountPath;
  final String? postPermalinkTemplate;
  final CustomFieldMap fields;
  final String? ratingQueryParam;
  final Map<String, String> ratingMap;
  final Map<String, String> headers;
  final String authHeaderName;
  final String authHeaderPrefix;
  final String? authQueryParam;

  bool get supportsRatingFilter =>
      ratingMap.isNotEmpty &&
      ((ratingQueryParam?.isNotEmpty ?? false) ||
          searchPathTemplate.contains('{rating}'));

  CustomSiteSpec copyWith({
    String? id,
    String? name,
    String? searchPathTemplate,
    String? suggestPathTemplate,
    String? suggestItemPath,
    String? suggestItemsPath,
    CustomPaginationMode? paginationMode,
    int? maxPageSize,
    String? itemsPath,
    String? nextCursorPath,
    String? totalCountPath,
    String? postPermalinkTemplate,
    CustomFieldMap? fields,
    String? ratingQueryParam,
    Map<String, String>? ratingMap,
    Map<String, String>? headers,
    String? authHeaderName,
    String? authHeaderPrefix,
    String? authQueryParam,
  }) =>
      CustomSiteSpec(
        id: id ?? this.id,
        name: name ?? this.name,
        schemaVersion: schemaVersion,
        searchPathTemplate: searchPathTemplate ?? this.searchPathTemplate,
        suggestPathTemplate: suggestPathTemplate ?? this.suggestPathTemplate,
        suggestItemPath: suggestItemPath ?? this.suggestItemPath,
        suggestItemsPath: suggestItemsPath ?? this.suggestItemsPath,
        paginationMode: paginationMode ?? this.paginationMode,
        maxPageSize: (maxPageSize ?? this.maxPageSize).clamp(1, 100),
        itemsPath: itemsPath ?? this.itemsPath,
        nextCursorPath: nextCursorPath ?? this.nextCursorPath,
        totalCountPath: totalCountPath ?? this.totalCountPath,
        postPermalinkTemplate:
            postPermalinkTemplate ?? this.postPermalinkTemplate,
        fields: fields ?? this.fields,
        ratingQueryParam: ratingQueryParam ?? this.ratingQueryParam,
        ratingMap: ratingMap ?? this.ratingMap,
        headers: headers ?? this.headers,
        authHeaderName: authHeaderName ?? this.authHeaderName,
        authHeaderPrefix: authHeaderPrefix ?? this.authHeaderPrefix,
        authQueryParam: authQueryParam ?? this.authQueryParam,
      );

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        if (name.isNotEmpty) 'name': name,
        'schemaVersion': schemaVersion,
        'searchPathTemplate': searchPathTemplate,
        if (suggestPathTemplate != null && suggestPathTemplate!.isNotEmpty)
          'suggestPathTemplate': suggestPathTemplate,
        if (suggestItemPath != 'name') 'suggestItemPath': suggestItemPath,
        if (suggestItemsPath.isNotEmpty) 'suggestItemsPath': suggestItemsPath,
        'paginationMode': paginationMode.value,
        'maxPageSize': maxPageSize,
        if (itemsPath.isNotEmpty) 'itemsPath': itemsPath,
        if (nextCursorPath != null && nextCursorPath!.isNotEmpty)
          'nextCursorPath': nextCursorPath,
        if (totalCountPath != null && totalCountPath!.isNotEmpty)
          'totalCountPath': totalCountPath,
        if (postPermalinkTemplate != null && postPermalinkTemplate!.isNotEmpty)
          'postPermalinkTemplate': postPermalinkTemplate,
        'fields': fields.toJson(),
        if (ratingQueryParam != null && ratingQueryParam!.isNotEmpty)
          'ratingQueryParam': ratingQueryParam,
        if (ratingMap.isNotEmpty) 'ratingMap': ratingMap,
        if (headers.isNotEmpty) 'headers': headers,
        if (authHeaderName.isNotEmpty) 'authHeaderName': authHeaderName,
        if (authHeaderPrefix.isNotEmpty) 'authHeaderPrefix': authHeaderPrefix,
        if (authQueryParam != null && authQueryParam!.isNotEmpty)
          'authQueryParam': authQueryParam,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  @override
  bool operator ==(Object other) =>
      other is CustomSiteSpec &&
      id == other.id &&
      name == other.name &&
      schemaVersion == other.schemaVersion &&
      searchPathTemplate == other.searchPathTemplate &&
      suggestPathTemplate == other.suggestPathTemplate &&
      suggestItemPath == other.suggestItemPath &&
      suggestItemsPath == other.suggestItemsPath &&
      paginationMode == other.paginationMode &&
      maxPageSize == other.maxPageSize &&
      itemsPath == other.itemsPath &&
      nextCursorPath == other.nextCursorPath &&
      totalCountPath == other.totalCountPath &&
      postPermalinkTemplate == other.postPermalinkTemplate &&
      fields == other.fields &&
      ratingQueryParam == other.ratingQueryParam &&
      mapEquals(ratingMap, other.ratingMap) &&
      mapEquals(headers, other.headers) &&
      authHeaderName == other.authHeaderName &&
      authHeaderPrefix == other.authHeaderPrefix &&
      authQueryParam == other.authQueryParam;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        schemaVersion,
        searchPathTemplate,
        paginationMode,
        maxPageSize,
        itemsPath,
        fields,
        authHeaderName,
        authQueryParam,
      );
}

String sanitizeHeaderToken(String raw) =>
    raw.replaceAll(RegExp(r'[\r\n:]'), '').trim();

Map<String, String> sanitizeCustomHeaders(Map<String, String> raw) {
  final out = <String, String>{};
  raw.forEach((k, v) {
    final ck = sanitizeHeaderToken(k);
    final cv = v.replaceAll(RegExp(r'[\r\n]'), '').trim();
    if (ck.isNotEmpty && cv.isNotEmpty) out[ck] = cv;
  });
  return out;
}

/// 校验自定义站点规范是否合法；返回错误原因字符串列表（空列表表示通过）。
List<String> validateCustomSiteSpec(CustomSiteSpec spec) {
  final errors = <String>[];
  final tpl = spec.searchPathTemplate.trim();
  if (tpl.isEmpty) {
    errors.add('searchPathTemplate cannot be empty');
  } else if (tpl.contains('..')) {
    errors.add('searchPathTemplate must not contain ".."');
  } else if (!tpl.startsWith('/') &&
      !tpl.startsWith('http://') &&
      !tpl.startsWith('https://')) {
    errors.add('searchPathTemplate must start with "/" or http(s)://');
  }
  if (spec.maxPageSize < 1 || spec.maxPageSize > 100) {
    errors.add('maxPageSize must be between 1 and 100');
  }
  if (spec.fields.id.trim().isEmpty) {
    errors.add('fields.id cannot be empty');
  }
  for (final entry in spec.headers.entries) {
    if (entry.key.contains('\r') ||
        entry.key.contains('\n') ||
        entry.value.contains('\r') ||
        entry.value.contains('\n')) {
      errors.add('headers must not contain CR/LF');
      break;
    }
  }
  return errors;
}

/// 轻量 JSONPath-lite 求值器：
/// - `''` 或 `'$'` 返回根节点；
/// - 支持点路径 `a.b.c`、数组索引 `items[0].url`；
/// - 支持 `|` 备选链（按顺序返回第一个非空且非空串的值）。
Object? extractJsonPath(Object? root, String expr) {
  final trimmed = expr.trim();
  if (trimmed.isEmpty || trimmed == r'$') return root;
  final candidates = trimmed.split('|');
  for (final cand in candidates) {
    final val = _evalSinglePath(root, cand.trim());
    if (val != null) {
      if (val is String && val.trim().isEmpty) continue;
      return val;
    }
  }
  return null;
}

Object? _evalSinglePath(Object? root, String path) {
  if (root == null) return null;
  var p = path;
  if (p == r'$' || p.isEmpty) return root;
  if (p.startsWith(r'$.')) p = p.substring(2);

  Object? cur = root;
  final segRe = RegExp(r'([^\.\[\]]+)|\[(\d+)\]');
  for (final m in segRe.allMatches(p)) {
    if (cur == null) return null;
    final key = m.group(1);
    final idxStr = m.group(2);
    if (key != null) {
      if (cur is Map) {
        cur = cur[key];
      } else {
        return null;
      }
    } else if (idxStr != null) {
      final idx = int.tryParse(idxStr);
      if (cur is List && idx != null && idx >= 0 && idx < cur.length) {
        cur = cur[idx];
      } else {
        return null;
      }
    }
  }
  return cur;
}
