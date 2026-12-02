// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/hydrus/hydrus_push_service.dart';
import 'package:boorunova/data/repository/favorites/favorite_sync_coordinator.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 统一收藏切换入口：本地立即写入并刷新 UI，随后按用户设置与引擎能力可选同步至远端。
Future<FavoriteToggleResult> togglePostFavorite(
  BuildContext context,
  WidgetRef ref,
  PostSummary post,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final favRepo = ref.read(userFavoritesRepoProvider);
  final alreadyFav = favRepo.isFavorite(post.id, serverId: post.serverId);
  if (!alreadyFav) {
    final allowed = await EntitlementGate.checkAddFavorite(
      context,
      currentCount: favRepo.getAll().length,
    );
    if (!allowed) {
      return const FavoriteToggleResult(
        isFavorited: false,
        remoteAttempted: false,
        remoteSucceeded: true,
      );
    }
  }
  final result = await toggleFavoriteWithOptionalRemoteSync(
    favRepo: favRepo,
    settings: ref.read(settingsProvider),
    post: post,
    repo: ref.read(mediaRepositoryProvider(post.serverId)),
  );
  if (!context.mounted) return result;
  ref.invalidate(userFavoritesRepoProvider);
  if (result.remoteFailed) {
    messenger?.showSnackBar(
      SnackBar(content: Text(T.remoteSyncFailed)),
    );
  }
  return result;
}

/// 返回用户已配置的所有 Hydrus Client 站点实例。
List<BooruServer> configuredHydrusServers(WidgetRef ref) {
  return ref
      .read(userServerRepoProvider)
      .getAll()
      .where((s) => s.type == BooruType.hydrus)
      .toList(growable: false);
}

/// 将选中的多个帖子批量推送至 Hydrus Client（多实例时弹出目标选择器）。
Future<HydrusBatchPushResult?> pushPostsToHydrusBatch(
  BuildContext context,
  WidgetRef ref,
  List<PostSummary> posts,
) async {
  if (posts.isEmpty) return null;
  if (!await EntitlementGate.checkCustomJsonOrHydrus(context)) return null;
  if (!context.mounted) return null;
  final hydrusList = configuredHydrusServers(ref);
  if (hydrusList.isEmpty) return null;

  BooruServer? target;
  if (hydrusList.length == 1) {
    target = hydrusList.first;
  } else {
    target = await showModalBottomSheet<BooruServer>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                T.selectHydrusTarget,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final s in hydrusList)
              ListTile(
                leading: const Icon(Icons.send_rounded),
                title: Text(s.name),
                subtitle: Text(
                  s.baseUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(ctx).pop(s),
              ),
          ],
        ),
      ),
    );
  }
  if (target == null || !context.mounted) return null;

  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await HydrusPushService.addUrls(
    server: target,
    posts: posts,
  );
  if (context.mounted) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          T.pushBatchToHydrusResult(result.succeeded, posts.length),
        ),
      ),
    );
  }
  return result;
}
