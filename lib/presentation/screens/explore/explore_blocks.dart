// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';

/// 收藏速览：最多取前 [limit] 条本地收藏，转成查看器可用的摘要。
///
/// 纯离线、不触网；抽成函数是为了把「最多 6 张」与字段映射一起钉死。
List<PostSummary> favoritePreviewPosts(
  Iterable<BooruPost> favorites, {
  int limit = 6,
}) {
  if (limit <= 0) return const [];
  return favorites
      .take(limit)
      .map(PostSummary.fromBooruPost)
      .toList(growable: false);
}
