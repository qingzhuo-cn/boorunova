// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 新建或重命名收藏画集弹窗。
Future<String?> showCollectionNameDialog(
  BuildContext context, {
  String initialName = '',
  bool isRename = false,
}) async {
  final controller = TextEditingController(text: initialName);
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isRename ? T.collectionRename : T.collectionCreate),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(
            hintText: T.collectionNameHint,
            counterText: '',
          ),
          onSubmitted: (v) {
            final trimmed = v.trim();
            if (trimmed.isNotEmpty) Navigator.of(ctx).pop(trimmed);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () {
              final trimmed = controller.text.trim();
              if (trimmed.isNotEmpty) Navigator.of(ctx).pop(trimmed);
            },
            child: Text(T.save),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}

/// 归入画集弹窗：支持单帖（多选复选同步所属画集）与批量帖子（追加到选定画集）。
///
/// 若帖子尚未在总收藏中，归入画集时会自动一并加入收藏，保持语义一致。
Future<void> showCollectionPickerSheet(
  BuildContext context,
  WidgetRef ref, {
  required List<BooruPost> posts,
}) async {
  if (posts.isEmpty) return;
  final collectionsRepo = ref.read(favoriteCollectionsRepoProvider);
  final favRepo = ref.read(userFavoritesRepoProvider);
  final isSingle = posts.length == 1;
  final singleKey = isSingle
      ? favoriteCollectionPostKey(posts.first.id, posts.first.serverId)
      : '';
  final selectedIds = isSingle
      ? collectionsRepo.collectionsContaining(singleKey)
      : <String>{};

  final saved = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setState) {
        final collections = collectionsRepo.getAll();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        T.collectionAssign,
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final name = await showCollectionNameDialog(ctx);
                        if (name == null || !ctx.mounted) return;
                        final created = await collectionsRepo.create(name);
                        if (created != null) {
                          ref.invalidate(favoriteCollectionsRepoProvider);
                          setState(() => selectedIds.add(created.id));
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(T.collectionCreate),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (collections.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      T.collectionEmptyHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: collections.length,
                      itemBuilder: (_, i) {
                        final c = collections[i];
                        final checked = selectedIds.contains(c.id);
                        return CheckboxListTile(
                          value: checked,
                          dense: true,
                          title: Text(c.name),
                          subtitle: Text('${c.postKeys.length}'),
                          onChanged: (v) => setState(() {
                            if (v ?? false) {
                              selectedIds.add(c.id);
                            } else {
                              selectedIds.remove(c.id);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(T.save),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  if (saved != true) return;
  final keys = posts
      .map((p) => favoriteCollectionPostKey(p.id, p.serverId))
      .toList(growable: false);

  if (selectedIds.isNotEmpty) {
    for (final p in posts) {
      if (!favRepo.isFavorite(p.id, serverId: p.serverId)) {
        await favRepo.toggle(p);
      }
    }
    ref.invalidate(userFavoritesRepoProvider);
  }

  if (isSingle) {
    await collectionsRepo.setCollectionsForPost(singleKey, selectedIds);
  } else {
    for (final cid in selectedIds) {
      await collectionsRepo.addPosts(cid, keys);
    }
  }
  ref.invalidate(favoriteCollectionsRepoProvider);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.collectionUpdated)),
    );
  }
}
