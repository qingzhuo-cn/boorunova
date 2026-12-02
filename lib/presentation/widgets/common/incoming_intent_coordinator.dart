// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 外部系统分享或深链传入的待导入图源包原始负载，由 `ServerPage` 消费后清空。
final pendingSourcePackImportProvider = StateProvider<String?>((ref) => null);

/// 外部 Intent 解析后的路由动作类型。
enum IncomingIntentActionKind {
  reverseSearchImage,
  openBooruPost,
  scanServerUrl,
  importSourcePack,
  openRoute,
  openFavoritePost,
  switchServer,
  runSearch,
  toggleIncognito,
  none,
}

class IncomingIntentAction {
  const IncomingIntentAction._({
    required this.kind,
    this.imagePath,
    this.postTarget,
    this.url,
    this.sourcePackRaw,
    this.routePath,
    this.serverId,
    this.postId,
    this.searchQuery,
  });

  const IncomingIntentAction.none() : this._(kind: IncomingIntentActionKind.none);

  const IncomingIntentAction.reverseSearchImage(String path)
      : this._(
          kind: IncomingIntentActionKind.reverseSearchImage,
          imagePath: path,
        );

  const IncomingIntentAction.openBooruPost(BooruDeepLinkTarget target)
      : this._(
          kind: IncomingIntentActionKind.openBooruPost,
          postTarget: target,
        );

  const IncomingIntentAction.scanServerUrl(String url)
      : this._(
          kind: IncomingIntentActionKind.scanServerUrl,
          url: url,
        );

  const IncomingIntentAction.importSourcePack(String raw)
      : this._(
          kind: IncomingIntentActionKind.importSourcePack,
          sourcePackRaw: raw,
        );

  const IncomingIntentAction.openRoute(String routePath)
      : this._(
          kind: IncomingIntentActionKind.openRoute,
          routePath: routePath,
        );

  const IncomingIntentAction.openFavoritePost({
    required String serverId,
    required String postId,
  }) : this._(
          kind: IncomingIntentActionKind.openFavoritePost,
          serverId: serverId,
          postId: postId,
        );

  const IncomingIntentAction.switchServer(String serverId)
      : this._(
          kind: IncomingIntentActionKind.switchServer,
          serverId: serverId,
        );

  const IncomingIntentAction.runSearch(String query)
      : this._(
          kind: IncomingIntentActionKind.runSearch,
          searchQuery: query,
        );

  const IncomingIntentAction.toggleIncognito()
      : this._(kind: IncomingIntentActionKind.toggleIncognito);

  final IncomingIntentActionKind kind;
  final String? imagePath;
  final BooruDeepLinkTarget? postTarget;
  final String? url;
  final String? sourcePackRaw;
  final String? routePath;
  final String? serverId;
  final String? postId;
  final String? searchQuery;
}

const Set<String> _allowedShortcutRoutes = <String>{
  '/favorites',
  '/reverse-search',
  '/watchlist',
  '/search',
  '/downloads',
  '/servers',
};

final RegExp _httpUrlPattern = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// 将外部传入的分享图片 / 文本 / 自定义 Scheme（含桌面快捷方式与画框小组件）解析成应用内路由动作。
IncomingIntentAction resolveIncomingIntent(
  IncomingIntentPayload payload,
  List<BooruServer> configuredServers,
) {
  if (payload.type == 'image') {
    final path = payload.filePath?.trim();
    if (path != null && path.isNotEmpty) {
      return IncomingIntentAction.reverseSearchImage(path);
    }
    return const IncomingIntentAction.none();
  }

  final raw = (payload.url ?? payload.text ?? '').trim();
  if (raw.isEmpty) return const IncomingIntentAction.none();

  Uri? candidateUri;
  final direct = Uri.tryParse(raw);
  if (direct != null && direct.scheme.toLowerCase() == 'boorunova') {
    final host = direct.host.toLowerCase();
    if (host == 'import') {
      final code = (direct.queryParameters['code'] ??
              direct.queryParameters['pack'] ??
              direct.queryParameters['url'] ??
              '')
          .trim();
      if (code.isNotEmpty) {
        return IncomingIntentAction.importSourcePack(code);
      }
      return const IncomingIntentAction.openRoute('/servers');
    }
    if (host == 'route') {
      final path = direct.path.trim();
      if (_allowedShortcutRoutes.contains(path)) {
        return IncomingIntentAction.openRoute(path);
      }
      return const IncomingIntentAction.none();
    }
    if (host == 'action' && direct.path == '/incognito') {
      return const IncomingIntentAction.toggleIncognito();
    }
    if (host == 'server') {
      final sid = direct.queryParameters['id']?.trim() ?? '';
      if (sid.isNotEmpty) {
        return IncomingIntentAction.switchServer(sid);
      }
      return const IncomingIntentAction.none();
    }
    if (host == 'search') {
      final q = direct.queryParameters['q']?.trim() ?? '';
      if (q.isNotEmpty) {
        return IncomingIntentAction.runSearch(q);
      }
      return const IncomingIntentAction.openRoute('/search');
    }
    if (host == 'widget' && direct.path == '/post') {
      final pid = direct.queryParameters['id']?.trim() ?? '';
      final sid = direct.queryParameters['serverId']?.trim() ?? '';
      if (pid.isNotEmpty) {
        return IncomingIntentAction.openFavoritePost(
          serverId: sid,
          postId: pid,
        );
      }
      return const IncomingIntentAction.none();
    }
    final embedded = direct.queryParameters['url']?.trim();
    if (embedded != null && embedded.isNotEmpty) {
      candidateUri = Uri.tryParse(embedded);
    }
  } else {
    // 优先提取分享文本中的 BN1$/BN0$ 口令（避免同消息附带的普通网址抢走路由）
    final shareCode = SourcePackCodec.extractShareCode(raw);
    if (shareCode != null) {
      return IncomingIntentAction.importSourcePack(shareCode);
    }
    if (direct != null &&
        (direct.scheme == 'http' || direct.scheme == 'https') &&
        direct.host.isNotEmpty) {
      candidateUri = direct;
    } else {
      final match = _httpUrlPattern.firstMatch(raw);
      if (match != null) {
        candidateUri = Uri.tryParse(match.group(0)!);
      }
    }
  }

  if (candidateUri == null ||
      (candidateUri.scheme != 'http' && candidateUri.scheme != 'https') ||
      candidateUri.host.isEmpty) {
    return const IncomingIntentAction.none();
  }

  final deepTarget = matchBooruPostUrl(candidateUri, configuredServers);
  if (deepTarget != null) {
    return IncomingIntentAction.openBooruPost(deepTarget);
  }
  return IncomingIntentAction.scanServerUrl(candidateUri.toString());
}

/// 隐私锁与开屏动画期间的 Intent 缓冲门禁：
/// 在 `locked == true` 或 `splashVisible == true` 时暂存最新一条外部 Intent，
/// 直到解锁并结束开屏后再一次性取出分发，避免绕过 `AppLockGate`。
class PendingIntentGate {
  IncomingIntentPayload? _pending;

  IncomingIntentPayload? get pending => _pending;

  /// 提交新 Intent：若当前就绪则立即返回该 Intent，否则暂存并返回 `null`。
  IncomingIntentPayload? submit(
    IncomingIntentPayload payload, {
    required bool locked,
    required bool splashVisible,
  }) {
    if (locked || splashVisible) {
      _pending = payload;
      return null;
    }
    return payload;
  }

  /// 状态变更（解锁或开屏结束）后尝试取出暂存的 Intent。
  IncomingIntentPayload? flushIfReady({
    required bool locked,
    required bool splashVisible,
  }) {
    if (locked || splashVisible) return null;
    final next = _pending;
    _pending = null;
    return next;
  }
}
