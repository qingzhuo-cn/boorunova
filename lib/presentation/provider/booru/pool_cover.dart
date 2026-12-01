// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 图集列表封面：按第一帖 id 懒加载。
///
/// 图集 API 本身通常不返回封面 URL（danbooru/e621 只给 post_ids），
/// 所以只在瓦片真正可见时查一次 `id:<postId>`；站点不支持/查询失败就
/// 返回 null，UI 用占位图标，不阻塞图集列表。
final poolCoverProvider =
    FutureProvider.autoDispose.family<PostSummary?, String>((ref, postId) async {
  if (postId.isEmpty) return null;
  final serverId = ref.watch(booruPageStateProvider.select((s) => s.serverId));
  final repo = ref.read(booruPageStateProvider.notifier).repository;
  if (repo == null || repo.serverId != serverId) return null;
  final rating = effectiveRatingForServer(
    settings: ref.read(settingsProvider),
    preferences: ref.read(userServerRepoProvider).preferencesOf(serverId),
  );
  try {
    final result = await repo.searchPosts(BooruQuery(
      tags: 'id:$postId',
      limit: 1,
      rating: rating,
    ));
    return result.posts.isEmpty ? null : result.posts.first;
  } catch (_) {
    return null;
  }
});
