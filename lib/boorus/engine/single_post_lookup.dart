// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';

class SinglePostLookupResult {
  const SinglePostLookupResult({
    this.post,
    this.blockedBySafeMode = false,
    this.error,
  });

  final PostSummary? post;
  final bool blockedBySafeMode;
  final Object? error;
}

/// 根据 [BooruDeepLinkTarget] 按需查询单帖详情，同时强制遵守安全模式约束。
class SinglePostLookupService {
  const SinglePostLookupService({required this.registry});

  final BooruRegistry registry;

  Future<SinglePostLookupResult> lookup({
    required BooruDeepLinkTarget target,
    required List<BooruServer> configuredServers,
    required bool safeMode,
  }) async {
    final server = target.matchedServerId != null
        ? configuredServers
            .where((s) => s.id == target.matchedServerId)
            .firstOrNull
        : null;

    final caps = server != null
        ? effectiveCapabilitiesFor(server, registry)
        : (registry.get(target.inferredType)?.booru.capabilities ??
            const BooruCapabilities(ratingFilter: false));

    if (safeModeBlocksBrowsing(safeMode: safeMode, capabilities: caps)) {
      return const SinglePostLookupResult(blockedBySafeMode: true);
    }

    if (!registry.isRegistered(target.inferredType)) {
      return const SinglePostLookupResult();
    }

    final repo = registry.createRepository(
      target.inferredType,
      baseUrl: server?.baseUrl ?? target.baseUrl,
      serverId: server?.id ?? target.inferredType.value,
      login: server?.login,
      apiKey: server?.apiKey,
      customSpec: server?.customSpec,
      mirrorUrls: server?.mirrorUrls ?? const <String>[],
    );
    try {
      PostSummary? post;
      if (repo is SinglePostRepository) {
        post = await (repo as SinglePostRepository).fetchPostById(target.postId);
      } else {
        final page = await repo.searchPosts(
          BooruQuery(tags: 'id:${target.postId}', limit: 1),
        );
        post = page.posts.firstOrNull;
      }
      if (post == null) return const SinglePostLookupResult();
      if (safeMode && post.rating != 's') {
        return SinglePostLookupResult(post: post, blockedBySafeMode: true);
      }
      return SinglePostLookupResult(post: post);
    } catch (e) {
      return SinglePostLookupResult(error: e);
    } finally {
      repo.dispose();
    }
  }
}
