// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 侧栏检查面板里的画集归属芯片条：展示当前作品所属画集，并提供一键归入入口。
class InspectorCollectionsStrip extends ConsumerWidget {
  const InspectorCollectionsStrip({super.key, required this.post});

  final PostSummary post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(favoriteCollectionsRepoProvider);
    final key = favoriteCollectionPostKey(post.id, post.serverId);
    final matched = repo
        .getAll()
        .where((c) => c.postKeys.contains(key))
        .toList(growable: false);

    if (matched.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final col in matched)
          Chip(
            avatar: const Icon(Icons.folder_outlined, size: 14),
            label: Text(col.name, style: const TextStyle(fontSize: 11.5)),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 14),
          label: Text(
            T.collectionAssign,
            style: const TextStyle(fontSize: 11.5),
          ),
          visualDensity: VisualDensity.compact,
          onPressed: () => showCollectionPickerSheet(
            context,
            ref,
            posts: [post.toPost()],
          ),
        ),
      ],
    );
  }
}
