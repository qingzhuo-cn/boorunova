// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「每日热门」查询：按分数排序，只看最近一天。
const String kDailyHotQuery = 'order:score date:1d';

/// 探索页每日热门内容块。
///
/// 站点不支持 `date:1d` / `order:score` 时返回空列表，UI 直接隐藏整个模块，
/// 不把「不支持」显示成一个错误页。
final dailyHotProvider =
    FutureProvider.autoDispose<List<PostSummary>>((ref) async {
  final serverId = ref.watch(booruPageStateProvider.select((s) => s.serverId));
  if (serverId == null) return const [];
  final repo = ref.read(booruPageStateProvider.notifier).repository;
  if (repo == null || repo.serverId != serverId) return const [];
  final rating = effectiveRatingForServer(
    settings: ref.read(settingsProvider),
    preferences: ref.read(userServerRepoProvider).preferencesOf(serverId),
  );
  try {
    final result = await repo.searchPosts(BooruQuery(
      tags: kDailyHotQuery,
      limit: 12,
      rating: rating,
    ));
    return result.posts;
  } catch (_) {
    return const [];
  }
});
