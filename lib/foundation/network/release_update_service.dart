// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:dio/dio.dart';

/// GitHub Release 最新版本信息（仅用户手动点击“检查更新”时按需拉取）。
class ReleaseInfo {
  const ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.publishedAt,
  });

  final String tagName;
  final String version;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
}

class _ParsedSemVer {
  const _ParsedSemVer({
    required this.major,
    required this.minor,
    required this.patch,
    required this.prerelease,
  });

  final int major;
  final int minor;
  final int patch;
  final String prerelease;
}

_ParsedSemVer _parseSemVer(String raw) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
    cleaned = cleaned.substring(1);
  }
  final plusIdx = cleaned.indexOf('+');
  if (plusIdx >= 0) cleaned = cleaned.substring(0, plusIdx);

  var prerelease = '';
  final dashIdx = cleaned.indexOf('-');
  if (dashIdx >= 0) {
    prerelease = cleaned.substring(dashIdx + 1).trim();
    cleaned = cleaned.substring(0, dashIdx);
  }

  final parts = cleaned.split('.');
  int partAt(int idx) {
    if (idx >= parts.length) return 0;
    final digits = RegExp(r'^\d+').firstMatch(parts[idx].trim())?.group(0);
    return int.tryParse(digits ?? '') ?? 0;
  }

  return _ParsedSemVer(
    major: partAt(0),
    minor: partAt(1),
    patch: partAt(2),
    prerelease: prerelease,
  );
}

/// 比较两个语义化版本号（支持 `v1.8.8` / `1.8.7+29` / `1.9.0-rc.1`）。
/// 返回正数表示 `a > b`，0 表示相等，负数表示 `a < b`。
int compareSemanticVersions(String a, String b) {
  final va = _parseSemVer(a);
  final vb = _parseSemVer(b);
  if (va.major != vb.major) return va.major.compareTo(vb.major);
  if (va.minor != vb.minor) return va.minor.compareTo(vb.minor);
  if (va.patch != vb.patch) return va.patch.compareTo(vb.patch);

  if (va.prerelease.isEmpty && vb.prerelease.isEmpty) return 0;
  // 正式版高于同号预发布版
  if (va.prerelease.isEmpty) return 1;
  if (vb.prerelease.isEmpty) return -1;
  return va.prerelease.compareTo(vb.prerelease);
}

/// 纯函数解析 GitHub Releases Latest API 响应 JSON。
ReleaseInfo? parseGitHubReleaseJson(Map<String, dynamic> json) {
  final tag = json['tag_name']?.toString().trim() ?? '';
  if (tag.isEmpty) return null;
  final htmlUrl = json['html_url']?.toString().trim() ?? '';
  if (htmlUrl.isEmpty) return null;
  final version = (tag.startsWith('v') || tag.startsWith('V'))
      ? tag.substring(1)
      : tag;
  final name = json['name']?.toString().trim();
  final body = json['body']?.toString().trim() ?? '';
  final publishedRaw = json['published_at']?.toString().trim();
  return ReleaseInfo(
    tagName: tag,
    version: version,
    name: (name == null || name.isEmpty) ? tag : name,
    body: body,
    htmlUrl: htmlUrl,
    publishedAt: publishedRaw == null ? null : DateTime.tryParse(publishedRaw),
  );
}

/// 手动版本检查服务：严禁启动自动联网，仅响应“关于页 -> 检查更新”点击，
/// 且只打开 GitHub Release 外部页面（绝不引入 `REQUEST_INSTALL_PACKAGES`）。
class ReleaseUpdateService {
  const ReleaseUpdateService();

  static const String defaultLatestReleaseEndpoint =
      'https://api.github.com/repos/qingzhuo-cn/boorunova/releases/latest';

  Future<ReleaseInfo?> checkLatest({
    Dio? dio,
    String endpoint = defaultLatestReleaseEndpoint,
    CancelToken? cancelToken,
  }) async {
    final ownsDio = dio == null;
    final client = dio ??
        DioFactory.createProbe(headers: const {
          'Accept': 'application/vnd.github+json',
        });
    try {
      final response = await client.get<dynamic>(
        endpoint,
        cancelToken: cancelToken,
        options: Options(
          headers: const {'Accept': 'application/vnd.github+json'},
          responseType: ResponseType.json,
        ),
      );
      final data = response.data;
      if (data is Map) {
        return parseGitHubReleaseJson(Map<String, dynamic>.from(data));
      }
      return null;
    } finally {
      if (ownsDio) client.close(force: true);
    }
  }
}
