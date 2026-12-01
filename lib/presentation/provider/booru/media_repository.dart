// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c)2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

///收藏和历史可能来自另一个站点，媒体请求必须使用帖子的站点配置。
final mediaRepositoryProvider =
    Provider.autoDispose.family<BooruRepository?, String>((ref, serverId) {
  ref.watch(serverConfigRevisionProvider);
  ref.watch(
    booruPageStateProvider
        .select((state) => (state.serverId, state.repositoryGeneration)),
  );
  final active = ref.read(booruPageStateProvider.notifier).repository;
  if (active != null &&
      !isRepositoryDisposed(active) &&
      active.serverId == serverId) {
    return active;
  }
  final server = () {
    try {
      return ref.watch(userServerRepoProvider).getById(serverId);
    } catch (_) {
      return null;
    }
  }();
  if (server == null) return null;
  final repository = ref.read(booruRegistryProvider).createRepository(
        server.type,
        serverId: server.id,
        baseUrl: server.baseUrl,
        login: server.login,
        apiKey: server.apiKey,
        customSpec: server.customSpec,
        mirrorUrls: server.mirrorUrls,
        preferences: server.preferences,
      );
  ref.onDispose(repository.dispose);
  return repository;
});

/// 读取站点仓库自定义的媒体请求头；兼容仅实现子集接口的测试桩仓库。
Map<String, String>? safeRepositoryMediaHeaders(BooruRepository? repository) {
  if (repository == null) return null;
  try {
    final headers = repository.mediaHeaders;
    return headers.isEmpty ? null : headers;
  } on NoSuchMethodError {
    return null;
  }
}

Map<String, String> mediaRequestHeaders(
  PostSummary post,
  BooruRepository? repository,
  String url,
) =>
    {
      ...?safeRepositoryMediaHeaders(repository),
      if (permalinkOf(post).isNotEmpty) 'Referer': permalinkOf(post),
      ...?cloudflareHeadersForUrl(url),
    };

/// 同一帖子的解析请求共享一个 Future，查看器预取与实际显示因此不会重复抓详情页。
/// 按 LRU 限制容量，防止长会话无界增长。
const int _maxImageResolutionCache = 200;
final _imageResolutionCache = <String, Future<String?>>{};

Future<String?> resolveImageMedia(
  PostSummary post,
  BooruRepository? repository, {
  bool force = false,
  int configRevision = 0,
}) {
  final pageUrl = post.postUrl;
  if (repository == null ||
      pageUrl == null ||
      pageUrl.isEmpty ||
      (post.serverId.isNotEmpty && repository.serverId != post.serverId)) {
    return Future<String?>.value();
  }
  final key = '${post.serverId}#$configRevision/${post.id}';
  if (force) unawaited(_imageResolutionCache.remove(key));
  final cached = _imageResolutionCache.remove(key);
  if (cached != null) {
    _imageResolutionCache[key] = cached;
    return cached;
  }
  late final Future<String?> future;
  future = () async {
    try {
      final resolved = await repository.resolveMediaUrl(pageUrl);
      return (resolved == null || resolved.isEmpty)
          ? post.thumbnailUrl
          : resolved;
    } catch (_) {
      if (identical(_imageResolutionCache[key], future)) {
        unawaited(_imageResolutionCache.remove(key));
      }
      rethrow;
    }
  }();
  while (_imageResolutionCache.length >= _maxImageResolutionCache) {
    unawaited(_imageResolutionCache.remove(_imageResolutionCache.keys.first));
  }
  _imageResolutionCache[key] = future;
  return future;
}
