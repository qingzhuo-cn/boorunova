// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

/// 智能动态画集分类：无需手动整理即可按画幅与媒体类型秒筛本地收藏。
enum SmartFavoriteFolder {
  all,
  portraitHd,
  landscapeHd,
  videos,
}

bool matchesSmartFavoriteFolder(BooruPost post, SmartFavoriteFolder folder) {
  switch (folder) {
    case SmartFavoriteFolder.all:
      return true;
    case SmartFavoriteFolder.portraitHd:
      final video = isVideoPost(PostSummary.fromBooruPost(post));
      if (video) return false;
      final ratio = (post.width > 0 && post.height > 0)
          ? post.width / post.height
          : post.aspectRatio;
      final tallEnough = post.height == 0 || post.height >= 1000;
      return ratio <= 0.78 && tallEnough;
    case SmartFavoriteFolder.landscapeHd:
      final video = isVideoPost(PostSummary.fromBooruPost(post));
      if (video) return false;
      final ratio = (post.width > 0 && post.height > 0)
          ? post.width / post.height
          : post.aspectRatio;
      final wideEnough = post.width == 0 || post.width >= 1000;
      return ratio >= 1.32 && wideEnough;
    case SmartFavoriteFolder.videos:
      return isVideoPost(PostSummary.fromBooruPost(post));
  }
}

/// 收藏筛选：支持自定义画集、智能动态画集、多标签 AND 查询与可选评级。
List<BooruPost> filterFavorites(
  List<BooruPost> favorites, {
  String query = '',
  String? rating,
  Set<String>? collectionPostKeys,
  SmartFavoriteFolder smartFolder = SmartFavoriteFolder.all,
}) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  final ratingFilter = (rating ?? '').trim().toLowerCase();
  return favorites.where((post) {
    if (collectionPostKeys != null) {
      final key = '${post.serverId}|${post.id}';
      if (!collectionPostKeys.contains(key)) return false;
    }
    if (!matchesSmartFavoriteFolder(post, smartFolder)) return false;
    if (ratingFilter.isNotEmpty && ratingFilter != 'all') {
      if (post.rating.toLowerCase() != ratingFilter) return false;
    }
    if (tokens.isEmpty) return true;
    final haystack = <String>[
      ...post.tags,
      if (post.source != null) post.source!,
      if (post.postUrl != null) post.postUrl!,
      post.serverId,
    ].map((v) => v.toLowerCase()).toList();
    return tokens.every((token) => haystack.any((v) => v.contains(token)));
  }).toList(growable: false);
}
