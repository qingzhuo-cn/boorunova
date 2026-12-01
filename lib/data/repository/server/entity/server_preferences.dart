// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/json_coerce.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:flutter/foundation.dart';

/// 站点级偏好（含单站反封杀与精细体验策略）。
///
/// 设计口径：
/// - **每一项都可以「跟随全局 / 智能默认」**（null / 空串），老数据与新加站点
///   零迁移成本；
/// - 安全模式**不受**这里的设置放宽——站点选了限制级，安全模式下仍然只取安全档。
@immutable
class ServerPreferences {
  const ServerPreferences({
    this.visibleRating,
    this.previewQuality,
    this.downloadQuality,
    this.downloadSubdir = '',
    this.defaultSort,
    this.uaMode,
    this.customUserAgent = '',
    this.customHeaders = const <String, String>{},
    this.proxyOverride,
    this.customProxyUrl = '',
    this.pageLimit,
    this.implicitTags = '',
  });

  factory ServerPreferences.fromJson(Map<String, dynamic> json) =>
      ServerPreferences(
        visibleRating: _rating(asStrOrNull(json['visibleRating'])),
        previewQuality: _quality(asStrOrNull(json['previewQuality'])),
        downloadQuality: _quality(asStrOrNull(json['downloadQuality'])),
        downloadSubdir:
            sanitizeSubdir(asStrOrNull(json['downloadSubdir']) ?? ''),
        defaultSort: _sort(asStrOrNull(json['defaultSort'])),
        uaMode: _uaMode(asStrOrNull(json['uaMode'])),
        customUserAgent:
            _sanitizeSingleLine(asStrOrNull(json['customUserAgent']) ?? ''),
        customHeaders: json['customHeaders'] is Map
            ? sanitizeCustomHeaders(
                (json['customHeaders'] as Map).map(
                  (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
                ),
              )
            : const <String, String>{},
        proxyOverride: _proxyOverride(asStrOrNull(json['proxyOverride'])),
        customProxyUrl:
            _sanitizeSingleLine(asStrOrNull(json['customProxyUrl']) ?? ''),
        pageLimit: _pageLimit(json['pageLimit']),
        implicitTags:
            _sanitizeSingleLine(asStrOrNull(json['implicitTags']) ?? ''),
      );

  /// 站点默认可见评级（`s` / `q` / `e`）；null = 跟随全局（含安全模式）。
  final String? visibleRating;

  /// 站点默认**预览**画质（`original` / `sample`）；null = 跟随全局。
  final String? previewQuality;

  /// 站点默认下载画质（`original` / `sample`）；null = 跟随全局。
  final String? downloadQuality;

  /// 下载子目录（相对全局下载目录）。空串 = 直接放全局目录。
  final String downloadSubdir;

  /// 站点默认排序（`score` / `date` / `rating`）；null = 用搜索页当前选择。
  final String? defaultSort;

  /// 单站 UA 策略：`smart`（默认智能分流）/ `browser`（移动端 Chrome）/ `app`（客户端标识）/ `custom`。
  final String? uaMode;

  /// `uaMode == 'custom'` 时使用的自定义 User-Agent。
  final String customUserAgent;

  /// 单站自定义附加请求头（已过滤换行防注入）。
  final Map<String, String> customHeaders;

  /// 单站网络代理分流：null（跟随全局）/ `direct`（强制直连）/ `custom`（使用 [customProxyUrl]）。
  final String? proxyOverride;

  /// `proxyOverride == 'custom'` 时的代理地址（如 `socks5://127.0.0.1:10808`）。
  final String customProxyUrl;

  /// 单页加载条数覆盖（`20` / `40` / `60` / `100`）；null = 跟随引擎默认。
  final int? pageLimit;

  /// 每次在该站点搜索或浏览时自动附加的默认隐式过滤词（如 `-ai_generated`）。
  final String implicitTags;

  static const List<String> ratingValues = ['s', 'q', 'e'];
  static const List<String> qualityValues = ['original', 'sample'];
  static const List<String> sortValues = ['score', 'date', 'rating'];
  static const List<String> uaModeValues = ['smart', 'browser', 'app', 'custom'];
  static const List<String> proxyOverrideValues = ['direct', 'custom'];
  static const List<int> pageLimitValues = [20, 40, 60, 100];

  static String? _rating(String? raw) =>
      raw != null && ratingValues.contains(raw) ? raw : null;

  static String? _quality(String? raw) =>
      raw != null && qualityValues.contains(raw) ? raw : null;

  static String? _sort(String? raw) =>
      raw != null && sortValues.contains(raw) ? raw : null;

  static String? _uaMode(String? raw) =>
      raw != null && uaModeValues.contains(raw) ? raw : null;

  static String? _proxyOverride(String? raw) =>
      raw != null && proxyOverrideValues.contains(raw) ? raw : null;

  static int? _pageLimit(Object? raw) {
    final v = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    return (v != null && pageLimitValues.contains(v)) ? v : null;
  }

  static String _sanitizeSingleLine(String raw) =>
      raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  static String sanitizeSubdir(String raw) => sanitizeSubdirName(raw);

  /// 将单站隐式附加词合并到用户查询串中（避免重复词）。
  String mergeImplicitTags(String userQuery) {
    final extra = implicitTags.trim();
    if (extra.isEmpty) return userQuery.trim();
    final baseTokens = userQuery
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final existingLower = baseTokens.map((t) => t.toLowerCase()).toSet();
    for (final token in extra.split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      if (existingLower.add(token.toLowerCase())) {
        baseTokens.add(token);
      }
    }
    return baseTokens.join(' ');
  }

  /// 是否等同于「全部跟随全局默认」。
  bool get isEmpty =>
      visibleRating == null &&
      previewQuality == null &&
      downloadQuality == null &&
      downloadSubdir.isEmpty &&
      defaultSort == null &&
      uaMode == null &&
      customUserAgent.isEmpty &&
      customHeaders.isEmpty &&
      proxyOverride == null &&
      customProxyUrl.isEmpty &&
      pageLimit == null &&
      implicitTags.isEmpty;

  bool get isNotEmpty => !isEmpty;

  ServerPreferences copyWith({
    String? visibleRating,
    String? previewQuality,
    String? downloadQuality,
    String? downloadSubdir,
    String? defaultSort,
    String? uaMode,
    String? customUserAgent,
    Map<String, String>? customHeaders,
    String? proxyOverride,
    String? customProxyUrl,
    int? pageLimit,
    String? implicitTags,
    bool clearVisibleRating = false,
    bool clearPreviewQuality = false,
    bool clearDownloadQuality = false,
    bool clearDefaultSort = false,
    bool clearUaMode = false,
    bool clearProxyOverride = false,
    bool clearPageLimit = false,
  }) =>
      ServerPreferences(
        visibleRating: clearVisibleRating
            ? null
            : (visibleRating ?? this.visibleRating),
        previewQuality: clearPreviewQuality
            ? null
            : (previewQuality ?? this.previewQuality),
        downloadQuality: clearDownloadQuality
            ? null
            : (downloadQuality ?? this.downloadQuality),
        downloadSubdir: downloadSubdir == null
            ? this.downloadSubdir
            : sanitizeSubdir(downloadSubdir),
        defaultSort:
            clearDefaultSort ? null : (defaultSort ?? this.defaultSort),
        uaMode: clearUaMode ? null : (uaMode ?? this.uaMode),
        customUserAgent: customUserAgent == null
            ? this.customUserAgent
            : _sanitizeSingleLine(customUserAgent),
        customHeaders: customHeaders == null
            ? this.customHeaders
            : sanitizeCustomHeaders(customHeaders),
        proxyOverride:
            clearProxyOverride ? null : (proxyOverride ?? this.proxyOverride),
        customProxyUrl: customProxyUrl == null
            ? this.customProxyUrl
            : _sanitizeSingleLine(customProxyUrl),
        pageLimit: clearPageLimit ? null : (pageLimit ?? this.pageLimit),
        implicitTags: implicitTags == null
            ? this.implicitTags
            : _sanitizeSingleLine(implicitTags),
      );

  Map<String, dynamic> toJson() => {
        if (visibleRating != null) 'visibleRating': visibleRating,
        if (previewQuality != null) 'previewQuality': previewQuality,
        if (downloadQuality != null) 'downloadQuality': downloadQuality,
        if (downloadSubdir.isNotEmpty) 'downloadSubdir': downloadSubdir,
        if (defaultSort != null) 'defaultSort': defaultSort,
        if (uaMode != null) 'uaMode': uaMode,
        if (customUserAgent.isNotEmpty) 'customUserAgent': customUserAgent,
        if (customHeaders.isNotEmpty) 'customHeaders': customHeaders,
        if (proxyOverride != null) 'proxyOverride': proxyOverride,
        if (customProxyUrl.isNotEmpty) 'customProxyUrl': customProxyUrl,
        if (pageLimit != null) 'pageLimit': pageLimit,
        if (implicitTags.isNotEmpty) 'implicitTags': implicitTags,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ServerPreferences &&
          visibleRating == other.visibleRating &&
          previewQuality == other.previewQuality &&
          downloadQuality == other.downloadQuality &&
          downloadSubdir == other.downloadSubdir &&
          defaultSort == other.defaultSort &&
          uaMode == other.uaMode &&
          customUserAgent == other.customUserAgent &&
          mapEquals(customHeaders, other.customHeaders) &&
          proxyOverride == other.proxyOverride &&
          customProxyUrl == other.customProxyUrl &&
          pageLimit == other.pageLimit &&
          implicitTags == other.implicitTags;

  @override
  int get hashCode => Object.hash(
        visibleRating,
        previewQuality,
        downloadQuality,
        downloadSubdir,
        defaultSort,
        uaMode,
        customUserAgent,
        Object.hashAll(
          customHeaders.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        proxyOverride,
        customProxyUrl,
        pageLimit,
        implicitTags,
      );
}
