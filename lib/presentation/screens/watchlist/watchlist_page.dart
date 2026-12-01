// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/watchlist_state.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/relative_time.dart';
import 'package:boorunova/presentation/widgets/watchlist/watchlist_digest_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 关注订阅流：追踪用户订阅的画师、角色与标签组合，下拉并发检查新作品并标出未读增量。
class WatchlistPage extends ConsumerStatefulWidget {
  const WatchlistPage({super.key});

  @override
  ConsumerState<WatchlistPage> createState() => _WatchlistPageState();
}

class _WatchlistPageState extends ConsumerState<WatchlistPage> {
  Future<void> _addSubscription() async {
    final queryCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    try {
      final result = await showDialog<({String name, String query})>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(T.watchlistAdd),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: queryCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: T.searchTagHint,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: T.saveSearchHint,
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: () {
                final q = queryCtrl.text.trim();
                if (q.isEmpty) return;
                final n = nameCtrl.text.trim();
                Navigator.of(ctx).pop((name: n.isEmpty ? q : n, query: q));
              },
              child: Text(T.save),
            ),
          ],
        ),
      );
      if (result == null || !mounted) return;
      final serverId = ref.read(booruPageStateProvider).serverId ?? '';
      await ref.read(savedSearchRepoProvider).save(
            SavedSearch.create(
              name: result.name,
              query: result.query,
              serverId: serverId,
              subscribed: true,
            ),
          );
      ref.invalidate(savedSearchRepoProvider);
    } finally {
      queryCtrl.dispose();
      nameCtrl.dispose();
    }
  }

  Future<void> _openEntry(
    SavedSearch entry,
    WatchlistCheckEntryState? status,
  ) async {
    await ref.read(savedSearchRepoProvider).markAsRead(
          entry.id,
          latestTopPostId: status?.latestTopPostId,
          latestAnchors: (status?.latestAnchorIds.isNotEmpty ?? false)
              ? status!.latestAnchorIds
              : null,
        );
    ref.invalidate(savedSearchRepoProvider);

    if (!mounted) return;
    final serverRepo = ref.read(userServerRepoProvider);
    final targetServerId = entry.serverId.isNotEmpty
        ? entry.serverId
        : (ref.read(booruPageStateProvider).serverId ?? '');
    if (entry.serverId.isNotEmpty &&
        entry.serverId != ref.read(booruPageStateProvider).serverId) {
      ref.read(pendingServerSwitchProvider.notifier).state = entry.serverId;
    }
    final rating = effectiveRatingForServer(
      settings: ref.read(settingsProvider),
      preferences: serverRepo.preferencesOf(targetServerId),
      chosen: entry.rating,
    );
    await ref
        .read(booruPageStateProvider.notifier)
        .search(entry.query, rating: rating);
    if (mounted) context.go('/');
  }

  Future<void> _markAllRead(Map<String, WatchlistCheckEntryState> states) async {
    final repo = ref.read(savedSearchRepoProvider);
    for (final entry in repo.getSubscribed()) {
      final st = states[entry.id];
      await repo.markAsRead(
        entry.id,
        latestTopPostId: st?.latestTopPostId,
        latestAnchors:
            (st?.latestAnchorIds.isNotEmpty ?? false) ? st!.latestAnchorIds : null,
      );
    }
    ref.invalidate(savedSearchRepoProvider);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = ref.watch(savedSearchRepoProvider).getSubscribed();
    final checkStates = ref.watch(watchlistCheckProvider);
    final serverRepo = ref.watch(userServerRepoProvider);
    final anyChecking =
        checkStates.values.any((s) => s.status == WatchCheckStatus.checking);
    final totalUnread = entries.fold<int>(0, (sum, e) => sum + e.unreadCount);
    final hasDigestPreviews = entries.any(
      (e) =>
          e.unreadCount > 0 &&
          (checkStates[e.id]?.unreadPreviewPosts.isNotEmpty ?? false),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(T.watchlistTitle),
        actions: [
          if (hasDigestPreviews)
            IconButton(
              icon: const Icon(Icons.auto_stories_outlined),
              tooltip: T.watchlistDigestTitle,
              onPressed: () => showWatchlistDigestSheet(context),
            ),
          if (entries.isNotEmpty)
            IconButton(
              icon: anyChecking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
              tooltip: T.watchlistCheckNow,
              onPressed: anyChecking
                  ? null
                  : () => ref.read(watchlistCheckProvider.notifier).checkAll(),
            ),
          if (totalUnread > 0)
            IconButton(
              icon: const Icon(Icons.done_all_rounded),
              tooltip: T.watchlistMarkAllRead,
              onPressed: () => _markAllRead(checkStates),
            ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: T.watchlistAdd,
            onPressed: _addSubscription,
          ),
        ],
      ),
      body: entries.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.subscriptions_outlined,
                title: T.watchlistEmpty,
                hint: T.watchlistEmptySub,
                action: FilledButton.icon(
                  onPressed: _addSubscription,
                  icon: const Icon(Icons.add),
                  label: Text(T.watchlistAdd),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () =>
                  ref.read(watchlistCheckProvider.notifier).checkAll(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: entries.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final st = checkStates[entry.id];
                  final serverName = entry.serverId.isEmpty
                      ? T.all
                      : (serverRepo.getById(entry.serverId)?.name ??
                          entry.serverId);
                  final isChecking = st?.status == WatchCheckStatus.checking;
                  final statusNote = switch (st?.status) {
                    WatchCheckStatus.blockedSafeMode => T.safeModeBlockedTitle,
                    WatchCheckStatus.serverMissing => T.watchlistServerMissing,
                    WatchCheckStatus.error =>
                      T.friendlyError(st?.error ?? ''),
                    _ => entry.lastCheckedAt != null
                        ? '${T.watchlistLastChecked} ${formatRelativeTime(entry.lastCheckedAt!)}'
                        : T.watchlistPullHint,
                  };

                  return Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: entry.previewThumbUrl != null &&
                                  entry.previewThumbUrl!.isNotEmpty
                              ? CachedBooruImage(
                                  url: entry.previewThumbUrl!,
                                  headers: entry.serverId.isEmpty
                                      ? null
                                      : safeRepositoryMediaHeaders(
                                          ref.read(
                                            mediaRepositoryProvider(
                                              entry.serverId,
                                            ),
                                          ),
                                        ),
                                  fit: BoxFit.cover,
                                  cacheWidth: 144,
                                  errorBuilder: (_) => ColoredBox(
                                    color: theme
                                        .colorScheme.surfaceContainerHighest,
                                    child: const Icon(
                                      Icons.bookmark_outline,
                                      size: 20,
                                    ),
                                  ),
                                )
                              : ColoredBox(
                                  color: theme
                                      .colorScheme.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.notifications_active_outlined,
                                    size: 20,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isChecking)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              ),
                            )
                          else if (entry.unreadCount > 0)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '+${entry.unreadCount}${(st?.hasMoreUnread ?? false) ? '+' : ''}',
                                style: TextStyle(
                                  color: theme.colorScheme.onPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            '$serverName · ${entry.query}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            statusNote,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: st?.status == WatchCheckStatus.error
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.onSurfaceVariant
                                      .withOpacity(0.8),
                            ),
                          ),
                        ],
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) async {
                          final repo = ref.read(savedSearchRepoProvider);
                          switch (action) {
                            case 'read':
                              await repo.markAsRead(
                                entry.id,
                                latestTopPostId: st?.latestTopPostId,
                                latestAnchors:
                                    (st?.latestAnchorIds.isNotEmpty ?? false)
                                        ? st!.latestAnchorIds
                                        : null,
                              );
                            case 'unsubscribe':
                              await repo.setSubscribed(entry.id, false);
                            case 'delete':
                              await repo.remove(entry.id);
                          }
                          ref.invalidate(savedSearchRepoProvider);
                        },
                        itemBuilder: (_) => [
                          if (entry.unreadCount > 0)
                            PopupMenuItem(
                              value: 'read',
                              child: Text(T.watchlistMarkRead),
                            ),
                          PopupMenuItem(
                            value: 'unsubscribe',
                            child: Text(T.watchlistUnsubscribe),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(T.deleteAction),
                          ),
                        ],
                      ),
                      onTap: () => _openEntry(entry, st),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
