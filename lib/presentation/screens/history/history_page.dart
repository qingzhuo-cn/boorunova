// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/batch_download_action.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/post_quick_actions.dart';
import 'package:boorunova/presentation/widgets/common/relative_time.dart';
import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:boorunova/presentation/widgets/media/post_inspector_pane.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 浏览历史页。
///
/// 与首页/探索/收藏共用 Timeline：同一套列数、圆角、语义与长按快捷菜单。
/// 支持实时多关键词倒排检索与评级过滤，万级历史记录也可瞬时定位。
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage>
    with SelectionModeMixin<HistoryPage> {
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<PostSummary?> _inspectedPost = ValueNotifier<PostSummary?>(null);
  Timer? _searchDebounce;
  String _query = '';
  String? _rating;

  Future<void> _favoriteSelected(List<PostSummary> posts) async {
    final selected =
        posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    final repo = ref.read(userFavoritesRepoProvider);
    for (final p in selected) {
      if (!repo.isFavorite(p.id, serverId: p.serverId)) {
        await repo.toggle(p.toPost());
      }
    }
    if (!mounted) return;
    ref.invalidate(userFavoritesRepoProvider);
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${T.addedToFavorites} ${selected.length}')),
    );
  }

  Future<void> _assignSelectedToCollection(List<PostSummary> posts) async {
    final selected =
        posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    final repo = ref.read(userFavoritesRepoProvider);
    for (final p in selected) {
      if (!repo.isFavorite(p.id, serverId: p.serverId)) {
        await repo.toggle(p.toPost());
      }
    }
    if (!mounted) return;
    ref.invalidate(userFavoritesRepoProvider);
    await showCollectionPickerSheet(
      context,
      ref,
      posts: selected.map((p) => p.toPost()).toList(growable: false),
    );
    if (mounted) exitSelection();
  }

  Future<void> _downloadSelected(List<PostSummary> posts) async {
    final selected =
        posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    await downloadPostsBatch(context: context, ref: ref, posts: selected);
  }

  Future<void> _pushHydrusSelected(List<PostSummary> posts) async {
    final selected =
        posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    await pushPostsToHydrusBatch(context, ref, selected);
    if (mounted) exitSelection();
  }

  Future<void> _removeSelected(
    UserHistoryRepo repo,
    List<HistoryEntry> entries,
  ) async {
    final selected = entries
        .where((e) => selectedKeys.contains(postKeyOf(e.toPostSummary())))
        .toList(growable: false);
    if (selected.isEmpty) return;
    for (final e in selected) {
      await repo.remove(e.postId, serverId: e.serverId);
    }
    if (!mounted) return;
    ref.invalidate(userHistoryRepoProvider);
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.historyRemovedSelected(selected.length))),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _inspectedPost.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value, int totalCount) {
    _searchDebounce?.cancel();
    if (value.isEmpty || totalCount < 500) {
      if (_query != value) setState(() => _query = value);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted || _query == value) return;
      setState(() => _query = value);
    });
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _query = '';
      _rating = null;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(userHistoryRepoProvider);
    final allEntries = repo.getAll();
    final hasFilter = _query.trim().isNotEmpty || _rating != null;
    final entries = hasFilter
        ? repo.searchIndexed(query: _query, rating: _rating)
        : allEntries;
    final posts = entries
        .map((entry) => entry.toPostSummary())
        .toList(growable: false);
    final showSplit = entries.isNotEmpty &&
        useMasterDetailLayout(
          width: MediaQuery.sizeOf(context).width,
          enabled: ref.watch(
            settingsProvider.select((s) => s.masterDetailSplit),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: selectionMode
            ? SelectionCountTitle(count: selectedKeys.length)
            : _searching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: T.historySearchHint,
                      border: InputBorder.none,
                    ),
                    onChanged: (value) =>
                        _onSearchChanged(value, allEntries.length),
                  )
                : Text(T.history),
        actions: selectionMode
            ? [
                SelectionActionBar(
                  onSelectAll: () => selectAllKeys(posts.map(postKeyOf)),
                  onClose: exitSelection,
                  actions: [
                    SelectionActionButton(
                      icon: Icons.favorite_outline,
                      tooltip: T.favoriteSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _favoriteSelected(posts),
                    ),
                    SelectionActionButton(
                      icon: Icons.collections_bookmark_outlined,
                      tooltip: T.collectionAssign,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _assignSelectedToCollection(posts),
                    ),
                    SelectionActionButton(
                      icon: Icons.download_outlined,
                      tooltip: T.downloadSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _downloadSelected(posts),
                    ),
                    if (configuredHydrusServers(ref).isNotEmpty)
                      SelectionActionButton(
                        icon: Icons.send_rounded,
                        tooltip: T.pushBatchToHydrus,
                        onPressed: selectedKeys.isEmpty
                            ? null
                            : () => _pushHydrusSelected(posts),
                      ),
                    SelectionActionButton(
                      icon: Icons.delete_outline,
                      tooltip: T.deleteSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _removeSelected(repo, entries),
                    ),
                  ],
                ),
              ]
            : [
          if (allEntries.isNotEmpty) ...[
            if (_searching)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: T.cancel,
                onPressed: _clearFilters,
              )
            else
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: T.searchAction,
                onPressed: () => setState(() => _searching = true),
              ),
            IconButton(
              icon: const Icon(Icons.checklist),
              tooltip: T.actionSelect,
              onPressed: () => setState(() => selectionMode = true),
            ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.filter_alt,
                color: _rating == null
                    ? null
                    : Theme.of(context).colorScheme.primary,
              ),
              tooltip: T.rating,
              onSelected: (value) => setState(() {
                _rating = value == 'all' ? null : value;
              }),
              itemBuilder: (_) => [
                for (final (label, value) in [
                  (T.all, 'all'),
                  (T.safe, 's'),
                  (T.questionable, 'q'),
                  (T.explicit, 'e'),
                ])
                  PopupMenuItem(
                    value: value,
                    child: Row(
                      children: [
                        if ((_rating ?? 'all') == value)
                          const Icon(Icons.check, size: 16)
                        else
                          const SizedBox(width: 16),
                        const SizedBox(width: 8),
                        Text(label, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: T.clearHistory,
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(T.clearHistoryTitle),
                    content: Text(T.clearHistoryContent),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: Text(T.cancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(T.clear),
                      ),
                    ],
                  ),
                );
                if (confirmed ?? false) {
                  await repo.clear();
                  ref.invalidate(userHistoryRepoProvider);
                }
              },
            ),
          ],
        ],
      ),
      body: allEntries.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.history,
                title: T.noHistory,
                hint: T.historyHint,
                action: FilledButton.icon(
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(T.browseNow),
                ),
              ),
            )
          : entries.isEmpty
              ? Center(
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: T.historyNoMatches,
                    hint: T.historyNoMatchesHint,
                    action: OutlinedButton(
                      onPressed: _clearFilters,
                      child: Text(T.clearFilters),
                    ),
                  ),
                )
              : MasterDetailScaffold(
                  showDetailPane: showSplit,
                  selectionListenable: _inspectedPost,
                  onDismissDetail: () => _inspectedPost.value = null,
                  detailBuilder: (_) => ValueListenableBuilder<PostSummary?>(
                    valueListenable: _inspectedPost,
                    builder: (ctx, inspected, _) {
                      final idx = inspected == null
                          ? -1
                          : posts.indexWhere(
                              (p) => postKeyOf(p) == postKeyOf(inspected),
                            );
                      return PostInspectorPane(
                        post: inspected,
                        onOpenViewer: inspected == null
                            ? null
                            : () => context.push(
                                  '/post/${inspected.id}',
                                  extra: <String, dynamic>{
                                    'posts': idx >= 0
                                        ? posts
                                        : <PostSummary>[inspected],
                                    'initialIndex': idx >= 0 ? idx : 0,
                                  },
                                ),
                        onClose: inspected == null
                            ? null
                            : () => _inspectedPost.value = null,
                        onTagTap: (tag) {
                          _searchController.text = tag;
                          setState(() {
                            _searching = true;
                            _query = tag;
                          });
                        },
                      );
                    },
                  ),
                  master: CustomScrollView(
                    cacheExtent: kTimelineCacheExtent,
                    key: historyScrollStorageKey,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                        sliver: Timeline(
                          posts: posts,
                          selectionMode: selectionMode,
                          selectedIds: selectedKeys,
                          onSelectionToggle: (index) =>
                              toggleSelection(postKeyOf(posts[index])),
                          enablePeekPreview: true,
                          captionBuilder: (index, _) => Text(
                            '${entries[index].rating.toUpperCase()} · '
                            '${formatRelativeTime(entries[index].viewedAt)}',
                          ),
                          onPostTap: (index) {
                            if (showSplit && !selectionMode) {
                              final current = _inspectedPost.value;
                              final tapped = posts[index];
                              if (current != null &&
                                  postKeyOf(current) == postKeyOf(tapped)) {
                                context.push(
                                  '/post/${entries[index].postId}',
                                  extra: <String, dynamic>{
                                    'posts': posts,
                                    'initialIndex': index,
                                  },
                                );
                              } else {
                                _inspectedPost.value = tapped;
                              }
                              return;
                            }
                            context.push(
                              '/post/${entries[index].postId}',
                              extra: <String, dynamic>{
                                'posts': posts,
                                'initialIndex': index,
                              },
                            );
                          },
                          onSecondaryTap: (index, _) => showPostQuickActions(
                            context,
                            ref,
                            post: posts[index],
                            onSelect: () =>
                                enterSelection(postKeyOf(posts[index])),
                            onDelete: () async {
                              await repo.remove(
                                entries[index].postId,
                                serverId: entries[index].serverId,
                              );
                              ref.invalidate(userHistoryRepoProvider);
                            },
                          ),
                          onLongPress: (index) => showPostQuickActions(
                            context,
                            ref,
                            post: posts[index],
                            onSelect: () =>
                                enterSelection(postKeyOf(posts[index])),
                            onDelete: () async {
                              await repo.remove(
                                entries[index].postId,
                                serverId: entries[index].serverId,
                              );
                              ref.invalidate(userHistoryRepoProvider);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}
