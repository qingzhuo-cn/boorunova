// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/foundation/util/perceptual_hash.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 收藏夹重复项簇：保留最高分辨率代表项 [keep] 与可清理的低清/冗余副本 [duplicates]。
class FavoriteDuplicateCluster {
  const FavoriteDuplicateCluster({
    required this.keep,
    required this.duplicates,
    required this.reason,
  });

  final BooruPost keep;
  final List<BooruPost> duplicates;
  final String reason;
}

/// 纯函数：按 MD5、规范化 Source URL 以及可选本地缩略图 dHash 聚类收藏夹中的重复作品。
List<FavoriteDuplicateCluster> findFavoriteDuplicates(
  List<BooruPost> favorites, {
  Map<String, int> dHashesByPostKey = const {},
  int maxDistance = 8,
}) {
  if (favorites.length <= 1) return const [];
  final summaries = favorites.map(PostSummary.fromBooruPost).toList(growable: false);
  final byKey = <String, BooruPost>{
    for (final p in favorites) '${p.serverId}/${p.id}': p,
  };
  final base = collapseAggregatedDuplicates(summaries);
  final collapsed = dHashesByPostKey.isEmpty
      ? base
      : collapseAggregatedDuplicatesVisual(
          base,
          dHashesByPostKey,
          maxDistance: maxDistance,
        );

  final clusters = <FavoriteDuplicateCluster>[];
  for (final group in collapsed) {
    if (group.mirrors.length <= 1) continue;
    final keep = byKey['${group.primary.serverId}/${group.primary.id}'];
    if (keep == null) continue;
    final dups = <BooruPost>[];
    for (final m in group.mirrors.skip(1)) {
      final orig = byKey['${m.serverId}/${m.id}'];
      if (orig != null) dups.add(orig);
    }
    if (dups.isNotEmpty) {
      clusters.add(FavoriteDuplicateCluster(
        keep: keep,
        duplicates: dups,
        reason: group.matchReason,
      ));
    }
  }
  return clusters;
}

/// 弹出收藏夹去重扫描面板：零额外网络流量（仅读取本地已缓存缩略图计算 dHash + MD5/Source 匹配）。
Future<void> showFavoriteDuplicatesSheet(
  BuildContext context,
  WidgetRef ref,
  List<BooruPost> favorites,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _FavoriteDedupSheet(favorites: favorites),
  );
}

class _FavoriteDedupSheet extends ConsumerStatefulWidget {
  const _FavoriteDedupSheet({required this.favorites});

  final List<BooruPost> favorites;

  @override
  ConsumerState<_FavoriteDedupSheet> createState() =>
      _FavoriteDedupSheetState();
}

class _FavoriteDedupSheetState extends ConsumerState<_FavoriteDedupSheet> {
  bool _scanning = true;
  bool _cleaning = false;
  List<FavoriteDuplicateCluster> _clusters = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_scan());
    });
  }

  Future<void> _scan() async {
    final hashes = <String, int>{};
    // 仅从本地磁盘缓存读取缩略图，避免消耗用户流量
    for (final post in widget.favorites) {
      if (!mounted) return;
      final thumb = post.thumbnailUrl;
      if (thumb.isEmpty) continue;
      try {
        final file = await getCachedImageFile(thumb);
        if (file != null && file.existsSync()) {
          final bytes = await file.readAsBytes();
          final h = await computeDHash64FromImageBytes(bytes);
          if (h != null) {
            hashes['${post.serverId}/${post.id}'] = h;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final found = findFavoriteDuplicates(
      widget.favorites,
      dHashesByPostKey: hashes,
    );
    setState(() {
      _clusters = found;
      _scanning = false;
    });
  }

  Future<void> _cleanAll() async {
    if (_cleaning || _clusters.isEmpty) return;
    setState(() => _cleaning = true);
    final toRemove = <BooruPost>[
      for (final c in _clusters) ...c.duplicates,
    ];
    final favRepo = ref.read(userFavoritesRepoProvider);
    await favRepo.removeAll(toRemove);
    await ref.read(favoriteCollectionsRepoProvider).removePostsFromAll(
          toRemove.map((p) => favoriteCollectionPostKey(p.id, p.serverId)),
        );
    ref.invalidate(userFavoritesRepoProvider);
    ref.invalidate(favoriteCollectionsRepoProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.favoritesRemoved(toRemove.length))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalDups =
        _clusters.fold<int>(0, (sum, c) => sum + c.duplicates.length);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      T.favoritesFindDuplicates,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (!_scanning && _clusters.isNotEmpty)
                    FilledButton.tonal(
                      onPressed: _cleaning ? null : _cleanAll,
                      child: Text(T.favoritesKeepHighestRes(totalDups)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (_scanning) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text(
                  T.favoritesScanningDuplicates,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else if (_clusters.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      T.favoritesNoDuplicates,
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _clusters.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = _clusters[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: c.keep.thumbnailUrl.isNotEmpty
                                ? ExtendedImage.network(
                                    c.keep.thumbnailUrl,
                                    fit: BoxFit.cover,
                                    cache: true,
                                    cacheWidth: 120,
                                  )
                                : const Icon(Icons.image_outlined),
                          ),
                        ),
                        title: Text(
                          '${c.keep.width}×${c.keep.height} (+${c.duplicates.length})',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${c.reason.toUpperCase()} · ${c.duplicates.map((d) => '${d.width}×${d.height}').join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
