// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/foundation/network/mirror_failover.dart';

/// 外部源配置包条目（不含任何账号密码/API Key 机密）。
class SourcePackEntry {
  const SourcePackEntry({
    required this.name,
    required this.baseUrl,
    required this.type,
    this.description,
    this.networkHint,
    this.mirrorUrls = const <String>[],
    this.preferences = const ServerPreferences(),
    this.customSpec,
  });

  factory SourcePackEntry.fromJson(Map<String, dynamic> json) {
    final rawUrl = (json['baseUrl'] ?? json['url'] ?? '').toString().trim();
    final normalizedUrl = _normalizeHttpUrl(rawUrl);
    if (normalizedUrl == null) {
      throw const FormatException('Invalid source baseUrl');
    }
    final rawType = (json['type'] ?? '').toString().trim();
    final type = BooruType.fromValue(rawType);
    if (type == BooruType.unknown) {
      throw FormatException('Unsupported source engine type: $rawType');
    }
    final rawName = (json['name'] ?? '').toString().trim();
    final hostFallback = Uri.parse(normalizedUrl).host;

    CustomSiteSpec? spec;
    if (json['customSpec'] is Map) {
      try {
        spec = CustomSiteSpec.fromJson(
          Map<String, dynamic>.from(json['customSpec'] as Map),
        );
      } catch (_) {}
    }

    final prefs = json['preferences'] is Map
        ? ServerPreferences.fromJson(
            Map<String, dynamic>.from(json['preferences'] as Map),
          )
        : const ServerPreferences();

    final mirrors = json['mirrorUrls'] is List
        ? normalizeMirrorUrls(
            (json['mirrorUrls'] as List).map((e) => e.toString()),
            primaryBaseUrl: normalizedUrl,
          )
        : const <String>[];

    return SourcePackEntry(
      name: rawName.isEmpty ? hostFallback : rawName,
      baseUrl: normalizedUrl,
      type: type,
      description: json['description']?.toString(),
      networkHint: json['networkHint']?.toString(),
      mirrorUrls: mirrors,
      preferences: prefs,
      customSpec: spec,
    );
  }

  factory SourcePackEntry.fromServer(BooruServer server) => SourcePackEntry(
        name: server.name,
        baseUrl: server.baseUrl,
        type: server.type,
        mirrorUrls: server.mirrorUrls,
        preferences: server.preferences,
        customSpec: server.customSpec,
      );

  final String name;
  final String baseUrl;
  final BooruType type;
  final String? description;

  /// 可选网络提示：`proxy_required` | `doh_possible` | `direct`。
  final String? networkHint;
  final List<String> mirrorUrls;
  final ServerPreferences preferences;
  final CustomSiteSpec? customSpec;

  BooruServer toServer() => BooruServer.create(
        name: name,
        baseUrl: baseUrl,
        type: type,
        customSpec: customSpec,
        mirrorUrls: mirrorUrls,
      ).copyWith(preferences: preferences);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'baseUrl': baseUrl,
        'type': type.value,
        if (description != null && description!.isNotEmpty)
          'description': description,
        if (networkHint != null && networkHint!.isNotEmpty)
          'networkHint': networkHint,
        if (mirrorUrls.isNotEmpty) 'mirrorUrls': mirrorUrls,
        if (preferences.isNotEmpty) 'preferences': preferences.toJson(),
        if (customSpec != null) 'customSpec': customSpec!.toJson(),
      };

  static String? _normalizeHttpUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return trimmed;
  }
}

/// 解析后的源配置包。
class SourcePack {
  const SourcePack({
    required this.entries,
    this.version = 1,
    this.name = 'BooruNova Sources',
  });

  final int version;
  final String name;
  final List<SourcePackEntry> entries;
}

/// 外部源配置包与 `BN1$` 防吞评压缩口令编解码器。
///
/// 支持三种输入形态：
/// 1. 夹杂在任意聊天/评论文本中的压缩分享口令：`BN1$<base64url(zlib(json))>` 或 `BN0$<base64url(json)>`
/// 2. 标准 `BooruNova Source Spec v1` JSON 对象 `{"version":1,"sources":[...]}`
/// 3. 精简 JSON 数组 `[{"name":"...","baseUrl":"...","type":"..."}]`
class SourcePackCodec {
  SourcePackCodec._();

  /// 防压缩炸弹上限：解压后最大允许 512 KB，单次最多导入 200 个源。
  static const int maxDecodedBytes = 512 * 1024;
  static const int maxEntries = 200;

  static final RegExp _shareCodePattern =
      RegExp(r'BN([01])\$([A-Za-z0-9_-]{12,})');

  /// 从任意剪贴板文本（可含中文安利文案）中提取首个 `BN1$` / `BN0$` 口令。
  static String? extractShareCode(String text) {
    if (text.isEmpty || text.length > 256 * 1024) return null;
    final match = _shareCodePattern.firstMatch(text);
    return match?.group(0);
  }

  /// 判断输入是否为远程订阅链接（`http://` 或 `https://` 单行 URL）。
  static Uri? tryParseRemoteSubscriptionUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.contains('\n') || trimmed.contains(' ')) {
      return null;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return uri;
  }

  /// 将站点列表编码为可公开分享的 JSON 字符串（严格剥离所有 API Key / 登录凭据）。
  static String encodeJson(
    List<BooruServer> servers, {
    String name = 'BooruNova Sources',
    bool pretty = true,
  }) {
    final payload = <String, dynamic>{
      'version': 1,
      'name': name,
      'sources': [
        for (final s in servers) SourcePackEntry.fromServer(s).toJson(),
      ],
    };
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(payload)
        : jsonEncode(payload);
  }

  /// 将站点列表压缩编码为不含任何明文网址与敏感词的 `BN1$` 短口令。
  static String encodeShareCode(
    List<BooruServer> servers, {
    String name = 'BooruNova Sources',
  }) {
    final compactJson = encodeJson(servers, name: name, pretty: false);
    final rawBytes = utf8.encode(compactJson);
    final compressed = zlib.encode(rawBytes);
    final b64 = base64UrlEncode(compressed).replaceAll('=', '');
    return 'BN1\$$b64';
  }

  /// 解码口令或 JSON 文本为 [SourcePack]。
  static SourcePack decode(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Empty source pack input');
    }

    final embeddedCode = extractShareCode(trimmed);
    if (embeddedCode != null) {
      return _decodeShareToken(embeddedCode);
    }

    return _decodeJsonString(trimmed);
  }

  static SourcePack _decodeShareToken(String token) {
    final match = _shareCodePattern.firstMatch(token);
    if (match == null) {
      throw const FormatException('Invalid BN share token');
    }
    final mode = match.group(1)!;
    final payloadB64 = match.group(2)!;
    final padded = base64Url.normalize(payloadB64);
    final bytes = base64Url.decode(padded);
    if (bytes.length > maxDecodedBytes) {
      throw const FormatException('Share token payload too large');
    }

    List<int> decodedBytes;
    if (mode == '1') {
      decodedBytes = zlib.decode(bytes);
    } else {
      decodedBytes = bytes;
    }
    if (decodedBytes.length > maxDecodedBytes) {
      throw const FormatException('Decompressed source pack exceeds limit');
    }
    final jsonText = utf8.decode(decodedBytes);
    return _decodeJsonString(jsonText);
  }

  static SourcePack _decodeJsonString(String jsonText) {
    final Object? root = jsonDecode(jsonText);
    String packName = 'BooruNova Sources';
    int version = 1;
    List<dynamic> rawList;

    if (root is List) {
      rawList = root;
    } else if (root is Map) {
      version = (root['version'] is int) ? root['version'] as int : 1;
      final nameVal = root['name']?.toString().trim();
      if (nameVal != null && nameVal.isNotEmpty) {
        packName = nameVal;
      }
      final listCandidate = root['sources'] ?? root['servers'];
      if (listCandidate is! List) {
        throw const FormatException('Missing "sources" list in JSON');
      }
      rawList = listCandidate;
    } else {
      throw const FormatException('Unsupported source pack format');
    }

    if (rawList.length > maxEntries) {
      rawList = rawList.sublist(0, maxEntries);
    }

    final entries = <SourcePackEntry>[];
    final seenUrls = <String>{};
    for (final item in rawList) {
      if (item is! Map) continue;
      try {
        final entry = SourcePackEntry.fromJson(Map<String, dynamic>.from(item));
        final key = entry.baseUrl.toLowerCase();
        if (seenUrls.add(key)) {
          entries.add(entry);
        }
      } catch (_) {
        // 单条脏数据跳过，避免一个坏条目拖垮整包导入
      }
    }

    if (entries.isEmpty) {
      throw const FormatException('No valid sources found in input');
    }

    return SourcePack(
      version: version,
      name: packName,
      entries: entries,
    );
  }
}
