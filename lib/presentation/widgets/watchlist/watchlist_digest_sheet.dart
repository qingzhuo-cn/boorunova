// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/watchlist_state.dart';
import 'package:boorunova/presentation/widgets/common/batch_download_action.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 关注订阅未读精选速览面板：按订阅分组展示本次刷新拉到的最新未读作品。
Future<void> showWatchlistDigestSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _WatchlistDigestBody(),
  );
}

class _WatchlistDigestBody extends ConsumerWidget {
  const _WatchlistDigestBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(savedSearchRepoProvider).getSubscribed();
    final states = ref.watch(watchlistCheckProvider);
    final favRepo = ref.watch(userFavoritesRepoProvider);
    final cs = Theme.of(context).colorScheme;

    final sections = <(SavedSearch, WatchlistCheckEntryState)>[
      for (final e in entries)
        if ((states[e.id]?.unreadPreviewPosts.isNotEmpty ?? false) &&
            e.unreadCount > 0)
          (e, states[e.id]!),
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Icon(Icons.auto_stories_outlined, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    T.watchlistDigestTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: sections.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        T.watchlistDigestEmpty,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    itemCount: sections.length,
                    itemBuilder: (context, idx) {
                      final (entry, st) = sections[idx];
                      final posts = st.unreadPreviewPosts;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${entry.name} (+${entry.unreadCount})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    icon: const Icon(Icons.done, size: 16),
                                    label: Text(
                                      T.watchlistMarkRead,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () async {
                                      await ref
                                          .read(savedSearchRepoProvider)
                                          .markAsRead(
                                            entry.id,
                                            latestTopPostId: st.latestTopPostId,
                                            latestAnchors:
                                                st.latestAnchorIds.isNotEmpty
                                                    ? st.latestAnchorIds
                                                    : null,
                                          );
                                      ref.invalidate(savedSearchRepoProvider);
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 128,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: posts.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (context, i) {
                                    final post = posts[i];
                                    final isFav = favRepo.isFavorite(
                                      post.id,
                                      serverId: post.serverId,
                                    );
                                    return _DigestThumbCard(
                                      post: post,
                                      headers: mediaRequestHeaders(
                                        post,
                                        ref.read(
                                          mediaRepositoryProvider(
                                            post.serverId,
                                          ),
                                        ),
                                        post.thumbnailUrl,
                                      ),
                                      isFav: isFav,
                                      onTap: () {
                                        Navigator.of(context).pop();
                                        context.push(
                                          '/post/${post.id}',
                                          extra: <String, dynamic>{
                                            'posts': posts,
                                            'initialIndex': i,
                                          },
                                        );
                                      },
                                      onFavorite: () =>
                                          togglePostFavorite(context, ref, post),
                                      onDownload: () => downloadPostsBatch(
                                        context: context,
                                        ref: ref,
                                        posts: <PostSummary>[post],
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DigestThumbCard extends StatelessWidget {
  const _DigestThumbCard({
    required this.post,
    required this.isFav,
    required this.onTap,
    required this.onFavorite,
    required this.onDownload,
    this.headers,
  });

  final PostSummary post;
  final Map<String, String>? headers;
  final bool isFav;
  final VoidCallback onTap;
  final VoidCallback onFavorite;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 102,
        height: 128,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: onTap,
              child: post.thumbnailUrl.isNotEmpty
                  ? CachedBooruImage(
                      url: post.thumbnailUrl,
                      headers: headers,
                      fit: BoxFit.cover,
                      cacheWidth: 260,
                    )
                  : ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: const Icon(Icons.image_outlined),
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Colors.black54,
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: onFavorite,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          isFav ? Icons.favorite : Icons.favorite_border,
                          size: 16,
                          color: isFav ? Colors.pinkAccent : Colors.white,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: onDownload,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.download_outlined,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
