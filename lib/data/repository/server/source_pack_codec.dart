// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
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
    this.isHeuristic = false,
    this.requiresApiKey = false,
  });

  factory SourcePackEntry.fromJson(Map<String, dynamic> json) {
    final rawUrl = _extractUrlFromJson(json);
    final normalizedUrl = _normalizeHttpUrl(rawUrl);
    if (normalizedUrl == null) {
      throw const FormatException('Invalid source baseUrl');
    }
    final type = _parseBooruType(json, normalizedUrl);
    if (type == BooruType.unknown) {
      throw FormatException(
        'Unsupported source engine type: ${json['type'] ?? json['engine'] ?? json['booruType']}',
      );
    }
    final rawName = (json['name'] ?? json['title'] ?? '').toString().trim();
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

  /// 运行期预览提示：该条目来自离线 URL 路径骨架推断（尚未通过在线探测验证）。
  final bool isHeuristic;

  /// 运行期预览提示：该站点探测到 DAPI `Missing authentication`，导入后需配置 API Key。
  final bool requiresApiKey;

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

  static String _extractUrlFromJson(Map<String, dynamic> json) {
    final direct =
        (json['baseUrl'] ?? json['url'] ?? json['siteUrl'] ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;
    // Flexbooru 备份格式：scheme + host
    final host = (json['host'] ?? '').toString().trim();
    if (host.isNotEmpty) {
      final scheme = (json['scheme'] ?? 'https').toString().trim().toLowerCase();
      return '${scheme.isEmpty ? 'https' : scheme}://$host';
    }
    return '';
  }

  static BooruType _parseBooruType(
    Map<String, dynamic> json,
    String normalizedUrl,
  ) {
    final rawType = json['type'] ?? json['engine'] ?? json['booruType'];
    if (rawType is int) {
      return _mapNumericBackupType(rawType);
    }
    if (rawType != null) {
      final str = rawType.toString().trim();
      final asInt = int.tryParse(str);
      if (asInt != null) {
        return _mapNumericBackupType(asInt);
      }
      final parsed = _parseTypeAlias(str);
      if (parsed != BooruType.unknown) return parsed;
    }

    // Boorusama / 第三方备份若携带 booruTypeName / engineName
    final altName =
        (json['booruTypeName'] ?? json['engineName'] ?? '').toString().trim();
    if (altName.isNotEmpty) {
      final parsed = _parseTypeAlias(altName);
      if (parsed != BooruType.unknown) return parsed;
    }

    // 零敏感域名硬编码兜底：尝试 URL 路径骨架推断
    final uri = Uri.tryParse(normalizedUrl);
    if (uri != null) {
      final guessed = inferBooruTypeFromUrlPath(uri);
      if (guessed != null) return guessed;
    }
    return BooruType.unknown;
  }

  /// Flexbooru 经典数字协议枚举映射（纯协议 ID，零敏感域名硬编码）。
  static BooruType _mapNumericBackupType(int id) => switch (id) {
        0 => BooruType.danbooru, // Danbooru
        1 => BooruType.danbooru, // Danbooru v1 / Legacy
        2 => BooruType.moebooru, // Moebooru
        3 => BooruType.gelbooruV2, // Gelbooru
        4 => BooruType.gelbooruV2, // Gelbooru Legacy / v0.2
        5 => BooruType.shimmie2, // Shimmie2
        6 => BooruType.szurubooru, // Szurubooru
        7 => BooruType.e621, // e621 / e926
        _ => BooruType.unknown,
      };

  static BooruType _parseTypeAlias(String raw) {
    final direct = BooruType.fromValue(raw);
    if (direct != BooruType.unknown) return direct;
    return switch (raw.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '')) {
      'danbooru' || 'danbooru2' || 'danbooruv2' => BooruType.danbooru,
      'moebooru' || 'moebooru1' => BooruType.moebooru,
      'gelbooru' || 'gelbooruv2' || 'gelbooru2' || 'gelbooru02' =>
        BooruType.gelbooruV2,
      'rule34' || 'r34' => BooruType.rule34,
      'safebooru' => BooruType.safebooru,
      'e621' || 'e926' => BooruType.e621,
      'zerochan' => BooruType.zerochan,
      'shimmie' || 'shimmie2' => BooruType.shimmie2,
      'philomena' => BooruType.philomena,
      'szurubooru' => BooruType.szurubooru,
      'animepictures' => BooruType.animePictures,
      'eshuushuu' => BooruType.eshuushuu,
      'hydrus' => BooruType.hydrus,
      'kvs' => BooruType.kvs,
      'customjson' => BooruType.customJson,
      _ => BooruType.unknown,
    };
  }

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

/// 从浏览器书签 HTML 或任意杂乱文本中提取出的候选站点条目。
class SourceUrlCandidate {
  const SourceUrlCandidate({
    required this.rootBaseUrl,
    required this.originalUrl,
    this.title,
    this.heuristicType,
  });

  final String rootBaseUrl;
  final String originalUrl;
  final String? title;
  final BooruType? heuristicType;

  String get displayName {
    final cleanTitle = title?.trim() ?? '';
    if (cleanTitle.isNotEmpty) return cleanTitle;
    return Uri.tryParse(rootBaseUrl)?.host ?? rootBaseUrl;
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
/// 支持输入形态：
/// 1. 夹杂在任意聊天/评论文本中的压缩分享口令：`BN1$<base64url(zlib(json))>` 或 `BN0$<base64url(json)>`
/// 2. 标准 `BooruNova Source Spec v1` JSON 对象 `{"version":1,"sources":[...]}`（兼容 `schema`/`engine`/`url` 别名）
/// 3. 精简 JSON 数组 `[{"name":"...","baseUrl":"...","type":"..."}]`
/// 4. Boorusama / Flexbooru JSON 及 `.zip` 备份（严格剥离所有个人凭据，零敏感域名硬编码）
/// 5. 浏览器书签 `bookmarks.html` 与任意杂乱网页文本中的 URL 批量候选提取
class SourcePackCodec {
  SourcePackCodec._();

  /// 防压缩炸弹上限：解压后最大允许 512 KB，单次最多导入 200 个源。
  static const int maxDecodedBytes = 512 * 1024;
  static const int maxEntries = 200;

  static final RegExp _shareCodePattern =
      RegExp(r'BN([01])\$([A-Za-z0-9_-]{12,})');

  static final RegExp _htmlAnchorPattern = RegExp(
    r'''<a\b[^>]*href\s*=\s*["'](https?://[^"'\s<>]+)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );

  static final RegExp _plainUrlPattern = RegExp(
    r'https?://[^\s<>"\x27\)\]\},;]+',
    caseSensitive: false,
  );

  /// 明显非图源的通用社交/搜索/代码托管域名，避免误扫浪费探测并发。
  static const Set<String> _ignoredUtilityHosts = <String>{
    'github.com',
    'raw.githubusercontent.com',
    'gist.github.com',
    'google.com',
    'www.google.com',
    'bing.com',
    'www.bing.com',
    'baidu.com',
    'www.baidu.com',
    'youtube.com',
    'www.youtube.com',
    'youtu.be',
    'bilibili.com',
    'www.bilibili.com',
    'b23.tv',
    'twitter.com',
    'x.com',
    'wikipedia.org',
    'en.wikipedia.org',
    'zh.wikipedia.org',
    'reddit.com',
    'www.reddit.com',
    'afdian.com',
    'discord.com',
    'discord.gg',
    't.me',
    'telegram.org',
    'qq.com',
    'weixin.qq.com',
    'zhihu.com',
    'www.zhihu.com',
    'douban.com',
    'www.douban.com',
    'apple.com',
    'play.google.com',
    'f-droid.org',
  };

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

  /// 判断地址是否为本机 / 局域网私有地址（导出分享时默认取消勾选，防止隐私泄露）。
  static bool isPrivateOrLanUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    final host = (uri?.host ?? '').toLowerCase();
    if (host.isEmpty) return false;
    if (host == 'localhost' ||
        host == '::1' ||
        host.endsWith('.local') ||
        host.endsWith('.lan') ||
        host.endsWith('.internal')) {
      return true;
    }
    final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
        .firstMatch(host);
    if (ipv4 != null) {
      final a = int.tryParse(ipv4.group(1)!) ?? -1;
      final b = int.tryParse(ipv4.group(2)!) ?? -1;
      if (a == 127 || a == 10 || a == 0) return true;
      if (a == 192 && b == 168) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 169 && b == 254) return true;
    }
    return false;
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

  /// 生成自带导入说明引导语的分享消息，便于跨平台复制后直接引导新人打开导入。
  static String encodeShareMessageWithGuide(
    List<BooruServer> servers, {
    required String guideHeader,
    String name = 'BooruNova Sources',
  }) {
    final code = encodeShareCode(servers, name: name);
    return '$guideHeader\n$code';
  }

  /// 从二进制文件（如 `.zip` 备份或 UTF-8 文本文件）尝试解码结构化图源包。
  /// 若文件并非结构化包（例如 `bookmarks.html` 或纯网址列表），返回 `null` 并交由候选 URL 提取器处理。
  static SourcePack? tryDecodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return null;
    // 检测 ZIP 魔数 `PK\x03\x04`（Boorusama / 第三方客户端导出的 zip 备份）
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      return _tryDecodeZipBackup(bytes);
    }
    try {
      final text = utf8.decode(bytes, allowMalformed: true);
      return decode(text);
    } catch (_) {
      return null;
    }
  }

  /// 从 `.zip` 备份中收集全部文本/JSON 内容（用于当结构化 JSON 不含协议类型时回退到 URL 候选嗅探）。
  static String extractTextFromBytes(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      try {
        final archive = ZipDecoder().decodeBytes(bytes);
        final buf = StringBuffer();
        var total = 0;
        for (final file in archive) {
          if (!file.isFile) continue;
          final lower = file.name.toLowerCase();
          if (!lower.endsWith('.json') &&
              !lower.endsWith('.txt') &&
              !lower.endsWith('.html') &&
              !lower.endsWith('.htm')) {
            continue;
          }
          final content = file.content;
          if (content is! List<int>) continue;
          if (total + content.length > maxDecodedBytes * 2) continue;
          total += content.length;
          buf.writeln(utf8.decode(content, allowMalformed: true));
        }
        return buf.toString();
      } catch (_) {
        return '';
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static SourcePack? _tryDecodeZipBackup(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final allEntries = <SourcePackEntry>[];
      final seen = <String>{};
      for (final file in archive) {
        if (!file.isFile) continue;
        final lower = file.name.toLowerCase();
        if (!lower.endsWith('.json') && !lower.endsWith('.txt')) continue;
        final content = file.content;
        if (content is! List<int> || content.length > maxDecodedBytes) continue;
        final text = utf8.decode(content, allowMalformed: true);
        try {
          final pack = decode(text);
          for (final entry in pack.entries) {
            if (seen.add(entry.baseUrl.toLowerCase())) {
              allEntries.add(entry);
            }
          }
        } catch (_) {}
      }
      if (allEntries.isEmpty) return null;
      return SourcePack(
        name: 'Imported Backup',
        entries: allEntries.take(maxEntries).toList(growable: false),
      );
    } catch (_) {
      return null;
    }
  }

  /// 从浏览器 `bookmarks.html` 或任意杂乱文本中提取去重后的候选站点列表。
  /// 同步计算离线路径骨架预判（`heuristicType`），即使离线/未挂代理也能保留有效候选项。
  static List<SourceUrlCandidate> extractCandidateUrls(String rawText) {
    if (rawText.trim().isEmpty) return const <SourceUrlCandidate>[];
    final byRoot = <String, SourceUrlCandidate>{};

    void addCandidate(String rawUrl, {String? title}) {
      final cleaned = _trimTrailingPunctuation(rawUrl);
      final uri = Uri.tryParse(cleaned);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) return;
      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') return;
      final host = uri.host.toLowerCase();
      if (_ignoredUtilityHosts.contains(host)) return;

      final root = BooruRegistry.normalizeRootBaseUrl(cleaned);
      if (root.isEmpty) return;
      final key = root.toLowerCase();
      final guessed = inferBooruTypeFromUrlPath(uri);
      final cleanTitle = _stripHtmlTags(title ?? '').trim();

      final existing = byRoot[key];
      if (existing == null) {
        byRoot[key] = SourceUrlCandidate(
          rootBaseUrl: root,
          originalUrl: cleaned,
          title: cleanTitle.isEmpty ? null : cleanTitle,
          heuristicType: guessed,
        );
      } else {
        // 如果同域名后续链接携带更强的路径骨架特征或标题，优先保留更丰富的信息
        final nextType = existing.heuristicType ?? guessed;
        final nextTitle = existing.title ?? (cleanTitle.isEmpty ? null : cleanTitle);
        if (nextType != existing.heuristicType || nextTitle != existing.title) {
          byRoot[key] = SourceUrlCandidate(
            rootBaseUrl: root,
            originalUrl: guessed != null ? cleaned : existing.originalUrl,
            title: nextTitle,
            heuristicType: nextType,
          );
        }
      }
    }

    // 1. 优先解析浏览器书签 HTML 的 <A HREF="...">标题</A>
    for (final match in _htmlAnchorPattern.allMatches(rawText)) {
      addCandidate(match.group(1) ?? '', title: match.group(2));
      if (byRoot.length >= maxEntries) break;
    }

    // 2. 补充提取所有纯文本 / Markdown / JSON 中的 http(s) URL
    if (byRoot.length < maxEntries) {
      for (final match in _plainUrlPattern.allMatches(rawText)) {
        addCandidate(match.group(0) ?? '');
        if (byRoot.length >= maxEntries) break;
      }
    }

    return byRoot.values.toList(growable: false);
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
      final rawVersion = root['version'] ?? root['schema'];
      if (rawVersion is int) {
        version = rawVersion;
      }
      final nameVal = root['name']?.toString().trim();
      if (nameVal != null && nameVal.isNotEmpty) {
        packName = nameVal;
      }
      final listCandidate = root['sources'] ??
          root['servers'] ??
          root['boorus'] ??
          root['configs'] ??
          root['data'];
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

  static String _trimTrailingPunctuation(String raw) {
    var out = raw.trim();
    while (out.isNotEmpty &&
        const <String>{'.', ',', ')', ']', '}', ';', '!', '?', '。', '，', '）'}
            .contains(out[out.length - 1])) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static String _stripHtmlTags(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ');
  }
}
