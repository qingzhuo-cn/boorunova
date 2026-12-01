// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';

/// 按 `serverId|postId` 键从当前列表取出选中项，保持列表顺序。
List<PostSummary> selectedPostsByKeys(
  List<PostSummary> posts,
  Set<String> keys,
) =>
    posts
        .where((post) => keys.contains(postKeyOf(post)))
        .toList(growable: false);
