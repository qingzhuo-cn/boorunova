// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';

/// 将任意外部 Booru 帖子 URL 解析为可站内直达的 [BooruDeepLinkTarget]：
/// 优先匹配用户已配置的站点，其次回退到出厂预置域名（严格按 host 边界，拒绝 `.evil.com` 伪造）。
BooruDeepLinkTarget? matchBooruPostUrl(
  Uri uri,
  List<BooruServer> configuredServers,
) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return null;

  BooruServer? matchedServer;
  for (final s in configuredServers) {
    final sHost = Uri.tryParse(s.baseUrl)?.host.toLowerCase() ?? '';
    if (sHost.isEmpty) continue;
    if (host == sHost || host.endsWith('.$sHost') || sHost.endsWith('.$host')) {
      matchedServer = s;
      break;
    }
  }

  BooruType? inferredType = matchedServer?.type;
  String baseUrl = matchedServer?.baseUrl ?? '${uri.scheme}://${uri.host}';
  if (uri.hasPort && matchedServer == null) {
    baseUrl = '${uri.scheme}://${uri.host}:${uri.port}';
  }

  if (inferredType == null) {
    for (final preset in kSitePresets) {
      final pHost = Uri.tryParse(preset.baseUrl)?.host.toLowerCase() ?? '';
      if (pHost.isEmpty) continue;
      if (host == pHost || host.endsWith('.$pHost')) {
        inferredType = preset.type;
        baseUrl = preset.baseUrl;
        break;
      }
    }
  }
  if (inferredType == null) {
    for (final entry in kPresetDomains.entries) {
      final d = entry.value;
      if (host == d || host.endsWith('.$d')) {
        inferredType = entry.key;
        break;
      }
    }
  }
  if (inferredType == null) return null;

  final postId = _extractPostId(uri, inferredType);
  if (postId == null || postId.isEmpty) return null;

  return BooruDeepLinkTarget(
    inferredType: inferredType,
    matchedServerId: matchedServer?.id,
    baseUrl: baseUrl,
    postId: postId,
    originalUrl: uri.toString(),
  );
}

String? _extractPostId(Uri uri, BooruType type) {
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();

  // Gelbooru / Rule34 / Safebooru: /index.php?page=post&s=view&id=12345
  final qId = uri.queryParameters['id']?.trim();
  if (qId != null &&
      RegExp(r'^\d+$').hasMatch(qId) &&
      (uri.queryParameters['page'] == 'post' ||
          type == BooruType.gelbooruV2 ||
          type == BooruType.rule34 ||
          type == BooruType.safebooru)) {
    return qId;
  }

  // Danbooru / e621 / Anime-Pictures: /posts/12345
  if (segs.length >= 2 &&
      segs[0].toLowerCase() == 'posts' &&
      RegExp(r'^\d+$').hasMatch(segs[1])) {
    return segs[1];
  }

  // Moebooru / Sankaku: /post/show/12345
  if (segs.length >= 3 &&
      segs[0].toLowerCase() == 'post' &&
      segs[1].toLowerCase() == 'show' &&
      RegExp(r'^\d+$').hasMatch(segs[2])) {
    return segs[2];
  }

  // Shimmie2 / Paheal: /post/view/12345
  if (segs.length >= 3 &&
      segs[0].toLowerCase() == 'post' &&
      segs[1].toLowerCase() == 'view' &&
      RegExp(r'^\d+$').hasMatch(segs[2])) {
    return segs[2];
  }

  // KVS 视频站: /videos/12345/slug/ 或 /video/12345/slug/
  if (segs.length >= 2 &&
      (segs[0].toLowerCase() == 'videos' || segs[0].toLowerCase() == 'video') &&
      RegExp(r'^\d+$').hasMatch(segs[1])) {
    return segs[1];
  }

  // Szurubooru: /post/12345
  if (segs.length >= 2 &&
      segs[0].toLowerCase() == 'post' &&
      RegExp(r'^\d+$').hasMatch(segs[1])) {
    return segs[1];
  }

  // Philomena (Derpibooru / Furbooru): /images/12345
  if (segs.length >= 2 &&
      segs[0].toLowerCase() == 'images' &&
      RegExp(r'^\d+$').hasMatch(segs[1])) {
    return segs[1];
  }

  // E-Shuushuu: /image/12345/
  if (segs.length >= 2 &&
      segs[0].toLowerCase() == 'image' &&
      RegExp(r'^\d+$').hasMatch(segs[1])) {
    return segs[1];
  }

  // Zerochan: /12345
  if (type == BooruType.zerochan &&
      segs.isNotEmpty &&
      RegExp(r'^\d+$').hasMatch(segs.first)) {
    return segs.first;
  }

  return null;
}
