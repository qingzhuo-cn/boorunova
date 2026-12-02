// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/util/perceptual_hash.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 2.0 聚合搜索：一次查询多个已保存站点。
class AggregatedSearchPage extends ConsumerStatefulWidget {
  const AggregatedSearchPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  ConsumerState<AggregatedSearchPage> createState() =>
      _AggregatedSearchPageState();
}

class _AggregatedSearchPageState extends ConsumerState<AggregatedSearchPage> {
  static const int _perServerLimit = 20;

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _selectedServerIds = <String>{};
  final Set<String> _revealedBlockedKeys = <String>{};
  final Map<String, int> _visualHashes = <String, int>{};
  final Set<String> _visualHashAttempted = <String>{};
  List<PostSummary> _posts = const [];
  List<AggregatedServerStatus> _statuses = const [];
  String _lastQuery = '';
  String? _error;
  bool _searching = false;
  bool _loadingMore = false;
  bool _pagingFailed = false;
  bool _viewportFillQueued = false;
  bool _hasMore = false;
  bool _collapseDuplicates = true;
  int _page = 1;
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialQuery;
    _selectedServerIds.addAll(
      ref.read(userServerRepoProvider).getAll().map((s) => s.id),
    );
    _scrollController.addListener(_onScroll);
    if (widget.initialQuery.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) _loadMore();
  }

  void _queueViewportFill({bool force = false}) {
    if (_viewportFillQueued ||
        _searching ||
        _loadingMore ||
        _pagingFailed ||
        !_hasMore ||
        _error != null) {
      return;
    }
    final generation = _searchGeneration;
    _viewportFillQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportFillQueued = false;
      if (!mounted ||
          generation != _searchGeneration ||
          _searching ||
          _loadingMore ||
          _pagingFailed ||
          !_hasMore ||
          _error != null) {
        return;
      }
      if (force ||
          (_scrollController.hasClients &&
              _scrollController.position.extentAfter < 400)) {
        _loadMore();
      }
    });
  }

  List<BooruServer> get _selectedServers {
    final service = ref.read(aggregatedSearchServiceProvider);
    return ref
        .read(userServerRepoProvider)
        .getAll()
        .where((s) => _selectedServerIds.contains(s.id) && service.canSearch(s))
        .toList(growable: false);
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    final generation = ++_searchGeneration;
    _pagingFailed = false;
    if (query.isEmpty) {
      setState(() {
        _searching = false;
        _loadingMore = false;
        _posts = const [];
        _statuses = const [];
        _hasMore = false;
        _lastQuery = '';
        _error = null;
      });
      return;
    }
    if (!await EntitlementGate.checkMultiSiteAggregate(context)) return;
    if (!mounted) return;
    final servers = _selectedServers;
    if (servers.isEmpty) {
      final hasEligible = ref
          .read(userServerRepoProvider)
          .getAll()
          .any(ref.read(aggregatedSearchServiceProvider).canSearch);
      setState(() {
        _searching = false;
        _loadingMore = false;
        _posts = const [];
        _statuses = const [];
        _hasMore = false;
        _lastQuery = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hasEligible ? T.selectAtLeastOneServer : T.noSearchableServers,
          ),
        ),
      );
      return;
    }
    setState(() {
      _searching = true;
      _loadingMore = false;
      _error = null;
      _posts = const [];
      _statuses = const [];
      _page = 1;
      _hasMore = false;
      _lastQuery = query;
    });
    try {
      final result = await ref.read(aggregatedSearchServiceProvider).search(
            servers: servers,
            query: query,
            page: 1,
            perServerLimit: _perServerLimit,
          );

      if (!mounted || generation != _searchGeneration) return;
      _visualHashes.clear();
      _visualHashAttempted.clear();
      setState(() {
        _posts = result.posts;
        _error = result.failedCount > 0 && result.successCount == 0
            ? T.aggregateSearchFailed
            : null;
        _statuses = result.statuses;
        _hasMore = result.hasMore;
        _searching = false;
      });
      unawaited(_computeCachedVisualHashes(result.posts, generation));
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searching = false;
        _error = T.friendlyError(e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_searching || _loadingMore || _pagingFailed || !_hasMore) return;
    final generation = _searchGeneration;
    final servers = _selectedServers;
    if (servers.isEmpty || _lastQuery.isEmpty) return;
    final page = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final result = await ref.read(aggregatedSearchServiceProvider).search(
            servers: servers,
            query: _lastQuery,
            page: page,
            perServerLimit: _perServerLimit,
          );

      if (!mounted || generation != _searchGeneration) return;
      if (result.failedCount > 0 && result.successCount == 0) {
        setState(() {
          _statuses = result.statuses;
          _loadingMore = false;
          _pagingFailed = true;
        });
        return;
      }
      final merged = mergeAggregatedPosts([..._posts, ...result.posts]);
      setState(() {
        _page++;
        _statuses = result.statuses;
        _hasMore = result.hasMore && merged.length > _posts.length;
        _posts = merged;
        _pagingFailed = false;
        _loadingMore = false;
      });
      unawaited(_computeCachedVisualHashes(result.posts, generation));
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _loadingMore = false;
        _pagingFailed = true;
      });
    }
  }

  Future<void> _retryLoadMore() async {
    if (_searching || _loadingMore || !_pagingFailed) return;
    setState(() => _pagingFailed = false);
    await _loadMore();
  }

  void _onSafeModeChanged() {
    final shouldSearch = _lastQuery.isNotEmpty || _searching;
    ++_searchGeneration;
    _pagingFailed = false;
    setState(() {
      _searching = false;
      _loadingMore = false;
      _posts = const [];
      _statuses = const [];
      _hasMore = false;
      _lastQuery = '';
      _error = null;
    });
    if (shouldSearch) _search();
  }

  void _toggleServer(String id) {
    ++_searchGeneration;
    _pagingFailed = false;
    setState(() {
      _searching = false;
      _loadingMore = false;
      if (!_selectedServerIds.remove(id)) _selectedServerIds.add(id);
      // 选择变化后旧结果没有意义，清空等待重新搜索。
      _posts = const [];
      _statuses = const [];
      _hasMore = false;
      _lastQuery = '';
      _error = null;
    });
  }

  Future<void> _computeCachedVisualHashes(
    List<PostSummary> batch,
    int generation,
  ) async {
    var added = false;
    for (final post in batch) {
      if (!mounted || generation != _searchGeneration) return;
      final key = '${post.serverId}/${post.id}';
      if (!_visualHashAttempted.add(key)) continue;
      if (post.thumbnailUrl.isEmpty) continue;
      try {
        final file = await getCachedImageFile(post.thumbnailUrl);
        if (file != null && file.existsSync()) {
          final bytes = await file.readAsBytes();
          final h = await computeDHash64FromImageBytes(bytes);
          if (h != null) {
            _visualHashes[key] = h;
            added = true;
          }
        }
      } catch (_) {}
    }
    if (added && mounted && generation == _searchGeneration && _collapseDuplicates) {
      setState(() {});
    }
  }

  void _showMirrorsSheet(
    CollapsedAggregatedPost group,
    Map<String, String> serverNames,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '${T.aggregateMirrorsTitle} (${group.count})',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (var i = 0; i < group.mirrors.length; i++)
              ListTile(
                dense: true,
                leading: const Icon(Icons.public, size: 18),
                title: Text(
                  serverNames[group.mirrors[i].serverId] ??
                      group.mirrors[i].serverId,
                ),
                subtitle: Text(
                  '${group.mirrors[i].width > 0 ? '${group.mirrors[i].width}×${group.mirrors[i].height}' : '#${group.mirrors[i].id}'}'
                  ' · ★ ${group.mirrors[i].score}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.open_in_new, size: 16),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push(
                    '/post/${group.mirrors[i].id}',
                    extra: <String, dynamic>{
                      'posts': group.mirrors,
                      'initialIndex': i,
                    },
                  );
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      settingsProvider.select((settings) => settings.safeMode),
      (previous, next) {
        if (previous != next) _onSafeModeChanged();
      },
    );
    final servers = ref.watch(userServerRepoProvider).getAll();
    final serverNames = {for (final s in servers) s.id: s.name};
    final blacklistMode = ref.watch(
      settingsProvider.select((s) => s.blacklistMode),
    );
    final compiledBlacklist = ref.watch(compiledBlacklistProvider);
    final eligibleServers = servers
        .where((server) =>
            ref.watch(aggregatedSearchServiceProvider).canSearch(server))
        .toList(growable: false);
    final eligibleIds = eligibleServers.map((server) => server.id).toSet();
    final statuses = _statuses
        .where((status) => eligibleIds.contains(status.serverId))
        .toList();
    final partition = partitionPostsByBlacklist(
      _posts
          .where((post) => eligibleIds.contains(post.serverId))
          .toList(growable: false),
      compiledBlacklist,
      mode: blacklistMode,
    );
    final rawPosts = partition.visiblePosts;
    final blockedRulesByKey = partition.blockedRulesByKey;
    final collapsedGroups = _collapseDuplicates
        ? collapseAggregatedDuplicatesVisual(
            collapseAggregatedDuplicates(rawPosts),
            _visualHashes,
          )
        : [
            for (final p in rawPosts)
              CollapsedAggregatedPost(
                primary: p,
                mirrors: [p],
                matchReason: 'none',
              ),
          ];
    final posts = [for (final g in collapsedGroups) g.primary];
    final collapsedHiddenCount = rawPosts.length - posts.length;
    if (_lastQuery.isNotEmpty) {
      _queueViewportFill(force: posts.isEmpty);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(T.aggregateSearch),
        actions: [
          if (servers.length >= 2)
            IconButton(
              icon: Icon(
                Icons.merge_type_rounded,
                color: _collapseDuplicates
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              tooltip: T.aggregateDedupToggle,
              onPressed: () =>
                  setState(() => _collapseDuplicates = !_collapseDuplicates),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _controller,
              decoration: InputDecoration(
                hintText: T.searchTagHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: T.searchAction,
                  onPressed: _search,
                ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
            ),
          ),
          if (servers.length >= 2)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                children: [
                  for (final server in servers)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(server.name,
                            style: const TextStyle(fontSize: 12)),
                        selected: _selectedServerIds.contains(server.id) &&
                            eligibleIds.contains(server.id),
                        onSelected: eligibleIds.contains(server.id)
                            ? (_) => _toggleServer(server.id)
                            : null,
                        tooltip: eligibleIds.contains(server.id)
                            ? null
                            : T.safeModeUnsupportedChip,
                      ),
                    ),
                ],
              ),
            ),
          if (_statuses.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final status in statuses) _StatusChip(status: status),
                    if (collapsedHiddenCount > 0)
                      Chip(
                        avatar: const Icon(Icons.merge_type_rounded, size: 14),
                        label: Text(
                          T.aggregateDedupSaved(collapsedHiddenCount),
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: EmptyState(
                          icon: Icons.error_outline,
                          title: _error!,
                          action: TextButton(
                            onPressed: _search,
                            child: Text(T.retry),
                          ),
                        ),
                      )
                    : posts.isEmpty
                        ? Center(
                            child: EmptyState(
                              icon: Icons.hub_outlined,
                              title: _lastQuery.isEmpty
                                  ? T.aggregateSearchHint
                                  : _posts.isNotEmpty && posts.isEmpty
                                      ? T.allPostsBlocked
                                      : T.noContent,
                              hint: _pagingFailed
                                  ? T.loadMoreFailed
                                  : _lastQuery.isEmpty
                                      ? T.aggregateSearchSelectServers
                                      : null,
                              action: _pagingFailed
                                  ? TextButton(
                                      onPressed: _retryLoadMore,
                                      child: Text(T.retryLoadMore),
                                    )
                                  : null,
                            ),
                          )
                        : NotificationListener<ScrollMetricsNotification>(
                            onNotification: (_) {
                              _queueViewportFill();
                              return false;
                            },
                            child: RefreshIndicator(
                              onRefresh: _search,
                              child: CustomScrollView(
                                controller: _scrollController,
                                cacheExtent: kTimelineCacheExtent,
                                slivers: [
                                  Timeline(
                                    posts: posts,
                                    isLoading: _loadingMore && _posts.isEmpty,
                                    enablePeekPreview: true,
                                    blockedRulesByKey: blockedRulesByKey,
                                    revealedBlockedKeys: _revealedBlockedKeys,
                                    onRevealBlocked: (key) => setState(
                                        () => _revealedBlockedKeys.add(key)),
                                    captionBuilder: (index, _) {
                                      final group = collapsedGroups[index];
                                      if (group.count <= 1) return const SizedBox.shrink();
                                      return Text('×${group.count}');
                                    },
                                    onLongPress: (index) {
                                      final group = collapsedGroups[index];
                                      if (group.count > 1) {
                                        _showMirrorsSheet(group, serverNames);
                                      }
                                    },
                                    onPostTap: (index) {
                                      final target = buildViewerGalleryForTap(
                                        visiblePosts: posts,
                                        tappedIndex: index,
                                        blockedRulesByKey: blockedRulesByKey,
                                        revealedBlockedKeys:
                                            _revealedBlockedKeys,
                                      );
                                      context.push(
                                        '/post/${posts[index].id}',
                                        extra: <String, dynamic>{
                                          'posts': target.gallery,
                                          'initialIndex': target.index,
                                        },
                                      );
                                    },
                                  ),
                                  if (_hasMore)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Center(
                                          child: OutlinedButton.icon(
                                            onPressed: _pagingFailed
                                                ? _retryLoadMore
                                                : _loadMore,
                                            icon: const Icon(Icons.expand_more,
                                                size: 18),
                                            label: Text(_pagingFailed
                                                ? T.retryLoadMore
                                                : T.loadMore),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final AggregatedServerStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = status.ok ? Colors.green : scheme.error;
    final text = status.ok
        ? '${status.serverName} ${status.count}'
        : '${status.serverName} ${T.aggregateSearchFailed}';
    return Tooltip(
      message: status.ok
          ? text
          : '${status.serverName}\n${T.friendlyError(status.error!)}',
      child: Chip(
        avatar: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        label: Text(text, style: const TextStyle(fontSize: 11)),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
