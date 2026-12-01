// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math';

import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 随机一图/随机收藏的查询与分页策略。
///
/// 抽成纯函数是因为「随机」最容易写成不可测的一坨：这里只负责
/// 「查询串怎么拼、第几次回退该翻哪一页、下标怎么取」，网络与导航在调用方。
class RandomPostPlan {
  RandomPostPlan._();

  /// `order:random` 不被支持的站点会报错或返回 0 条，调用方据此回退到随机页号。
  static String queryFor(String tags) {
    final trimmed = tags.trim();
    return trimmed.isEmpty ? 'order:random' : '$trimmed order:random';
  }

  /// 第 [attempt] 次尝试的页码：先按排序元标签取第 1 页，失败后随机翻一页。
  /// [maxPage] 别设太大：站点普遍有「最多翻到第 1000 页」的上限。
  static int pageFor(int attempt, int maxPage, Random random) {
    if (attempt <= 0) return 1;
    return 1 + random.nextInt(maxPage);
  }

  static int indexFor(int length, Random random) {
    if (length <= 0) return 0;
    return random.nextInt(length);
  }
}

/// 随机一图：优先用站点自带的 `order:random`，失败/无结果时随机翻一页。
Future<void> openRandomPost(
  BuildContext context,
  WidgetRef ref, {
  String tags = '',
  Random? random,
}) async {
  final rng = random ?? Random();
  final repo = ref.read(booruPageStateProvider.notifier).repository;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (repo == null) {
    messenger?.showSnackBar(SnackBar(content: Text(T.noServerSelected)));
    return;
  }
  final serverId = ref.read(booruPageStateProvider).serverId;
  final rating = effectiveRatingForServer(
    settings: ref.read(settingsProvider),
    preferences: ref.read(userServerRepoProvider).preferencesOf(serverId),
  );

  var posts = <PostSummary>[];
  for (var attempt = 0; attempt < 2 && posts.isEmpty; attempt++) {
    try {
      final result = await repo.searchPosts(BooruQuery(
        tags: RandomPostPlan.queryFor(tags),
        page: RandomPostPlan.pageFor(attempt, 40, rng),
        limit: 30,
        rating: rating,
      ));
      posts = filterBlockedPosts(
        result.posts,
        ref.read(tagsBlockerStateProvider),
      );
    } catch (_) {
      // 排序元标签不被支持：交给下一次尝试（随机页号 + 同一标签）
    }
  }
  if (!context.mounted) return;
  if (posts.isEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text(T.noContent)));
    return;
  }
  final index = RandomPostPlan.indexFor(posts.length, rng);
  await context.push('/post/${posts[index].id}', extra: <String, dynamic>{
    'posts': posts,
    'initialIndex': index,
  });
}

/// 随机收藏：完全离线，从本地收藏里挑一条直接进查看器。
Future<void> openRandomFavorite(
  BuildContext context,
  WidgetRef ref, {
  Random? random,
}) async {
  final rng = random ?? Random();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final favorites = ref.read(userFavoritesRepoProvider).getAll();
  if (favorites.isEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text(T.noFavoritesYet)));
    return;
  }
  final posts = [
    for (final post in favorites)
      if (post.serverId.isNotEmpty) post.toSummary(post.serverId),
  ];
  if (posts.isEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text(T.noFavoritesYet)));
    return;
  }
  final index = RandomPostPlan.indexFor(posts.length, rng);
  await context.push('/post/${posts[index].id}', extra: <String, dynamic>{
    'posts': posts,
    'initialIndex': index,
  });
}
