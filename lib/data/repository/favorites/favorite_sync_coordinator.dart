// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';

/// 本地收藏切换 + 可选远端账号同步的结果。
class FavoriteToggleResult {
  const FavoriteToggleResult({
    required this.isFavorited,
    required this.remoteAttempted,
    required this.remoteSucceeded,
  });

  final bool isFavorited;
  final bool remoteAttempted;
  final bool remoteSucceeded;

  bool get remoteFailed => remoteAttempted && !remoteSucceeded;
}

/// 统一收藏切换协调器：始终先完成本地 Hive 持久化，
/// 仅当用户显式开启 [AppSettings.syncRemoteFavorites]、仓库未释放、站点一致且引擎支持时，
/// 才尝试推送远端收藏；远端失败绝不回滚本地收藏。
Future<FavoriteToggleResult> toggleFavoriteWithOptionalRemoteSync({
  required UserFavoritesRepo favRepo,
  required AppSettings settings,
  required PostSummary post,
  BooruRepository? repo,
}) async {
  final wasFav = favRepo.isFavorite(post.id, serverId: post.serverId);
  final nextFav = !wasFav;
  await favRepo.toggle(post.toPost());

  final canRemote = settings.syncRemoteFavorites &&
      repo != null &&
      !isRepositoryDisposed(repo) &&
      post.serverId.isNotEmpty &&
      repo.serverId == post.serverId &&
      repo is RemoteInteractionRepository &&
      (repo as RemoteInteractionRepository).supportsRemoteFavorite;

  if (!canRemote) {
    return FavoriteToggleResult(
      isFavorited: nextFav,
      remoteAttempted: false,
      remoteSucceeded: false,
    );
  }

  try {
    final ok = await (repo as RemoteInteractionRepository)
        .setRemoteFavorite(post.id, favorite: nextFav);
    return FavoriteToggleResult(
      isFavorited: nextFav,
      remoteAttempted: true,
      remoteSucceeded: ok,
    );
  } catch (_) {
    return FavoriteToggleResult(
      isFavorited: nextFav,
      remoteAttempted: true,
      remoteSucceeded: false,
    );
  }
}
