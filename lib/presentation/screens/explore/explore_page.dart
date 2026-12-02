// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/daily_hot.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/trending_tags.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/explore/explore_blocks.dart';
import 'package:boorunova/presentation/screens/search/search_query.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/batch_download_action.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/desktop_smooth_scroll.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/post_quick_actions.dart';
import 'package:boorunova/presentation/widgets/common/random_post.dart';
import 'package:boorunova/presentation/widgets/common/safe_mode_blocked.dart';
import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:boorunova/presentation/widgets/media/post_inspector_pane.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:boorunova/presentation/widgets/timeline/video_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 探索页：热门 / 最新 / 随机 三种浏览方式。
/// 通过 searchPosts 加排序元标签实现，不支持的排序由站点自行兜底。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // 标签随当前语言在 build 时求值，因此不能是编译期常量。
  List<({String label, String query})> get _tabs => [
        (label: T.exploreHot, query: 'order:score'),
        (label: T.exploreLatest, query: 'order:id_desc'),
        (label: T.exploreRandom, query: 'order:random'),
      ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(T.explore),
        bottom: TabBar(
          controller: _tabController,
          tabs: [for (final t in _tabs) Tab(text: t.label)],
        ),
      ),
      body: Column(
        children: [
          if (MediaQuery.sizeOf(context).height >= 600)
            const ExploreQuickPanel(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                for (final t in _tabs)
                  _ExploreTab(key: ValueKey(t.query), query: t.query),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExploreTab extends ConsumerStatefulWidget {
  const _ExploreTab({super.key, required this.query});

  final String query;

  @override
  ConsumerState<_ExploreTab> createState() => _ExploreTabState();
}

class _ExploreTabState extends ConsumerState<_ExploreTab>
    with AutomaticKeepAliveClientMixin, SelectionModeMixin<_ExploreTab> {
  /// 单页条数。探索不是「翻到第几页」，只按声明上限拉，超出交给翻页。
  static const int _pageSize = 60;

  final _scrollController = SmoothScrollController();
  final _inspectedPost = ValueNotifier<PostSummary?>(null);
  final Set<String> _revealedBlockedKeys = <String>{};
  List<PostSummary> _posts = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _viewportFillQueued = false;
  bool _hasMore = true;
  int _page = 1;
  String? _error;
  String _effectiveQuery = '';
  bool _pagingFailed = false;
  int _requestGeneration = 0;
  StreamSubscription<Uri>? _cfVerifiedSub;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _cfVerifiedSub = CloudflareChallengeBus.verifiedStream.listen((uri) {
      if (!mounted) return;
      final sid = ref.read(booruPageStateProvider).serverId;
      final srv = sid == null ? null : ref.read(userServerRepoProvider).getById(sid);
      final srvHost = Uri.tryParse(srv?.baseUrl ?? '')?.host ?? '';
      if (srvHost.isEmpty ||
          CloudflareChallengeBus.isHostChallenged(srvHost, {uri.host.toLowerCase()})) {
        unawaited(_load());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    unawaited(_cfVerifiedSub?.cancel());
    _scrollController.dispose();
    _inspectedPost.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) _loadMore();
  }

  void _queueViewportFill({bool force = false}) {
    if (_viewportFillQueued ||
        _loading ||
        _loadingMore ||
        !_hasMore ||
        _error != null ||
        _pagingFailed) {
      return;
    }
    final generation = _requestGeneration;
    _viewportFillQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportFillQueued = false;
      if (!mounted ||
          generation != _requestGeneration ||
          _loading ||
          _loadingMore ||
          !_hasMore ||
          _error != null ||
          _pagingFailed) {
        return;
      }
      if (force ||
          (_scrollController.hasClients &&
              _scrollController.position.extentAfter < 400)) {
        _loadMore();
      }
    });
  }

  Future<void> _load() async {
    final generation = ++_requestGeneration;
    _effectiveQuery = widget.query;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _pagingFailed = false;
      _page = 1;
      _hasMore = true;
    });
    final repo = ref.read(booruPageStateProvider.notifier).repository;
    if (repo == null) {
      setState(() {
        _loading = false;
        _error = T.noServerSelected;
      });
      return;
    }
    try {
      // 排序元标签不是所有引擎都认：实测 safebooru（gelbooru DAPI）上
      // `order:id_desc` 命中 0 条，`order:score`/`order:random` 直接报错。
      // 所以排序查询为空时退回默认排序再取一页——宁可"排序没生效"，
      // 也不要给用户一个空白页。
      // 探索不走 page_state，需显式附带用户选择的安全评级。
      final rating = effectiveRatingForServer(
        settings: ref.read(settingsProvider),
        preferences: ref.read(userServerRepoProvider).preferencesOf(
              ref.read(booruPageStateProvider).serverId,
            ),
      );
      late BooruPageResult result;
      try {
        result = await repo.searchPosts(
          BooruQuery(tags: _effectiveQuery, limit: _pageSize, rating: rating),
        );
      } catch (_) {
        if (_effectiveQuery.isEmpty) rethrow;
        _effectiveQuery = '';
        result = await repo.searchPosts(
            BooruQuery(tags: '', limit: _pageSize, rating: rating));
      }
      if (result.posts.isEmpty && _effectiveQuery.isNotEmpty) {
        _effectiveQuery = '';
        result = await repo.searchPosts(
            BooruQuery(tags: '', limit: _pageSize, rating: rating));
      }
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _posts = result.posts;
        _loading = false;
        _hasMore = result.hasMore;
        _page = 1;
      });
    } catch (e) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _error = T.friendlyError(e);
      });
    }
  }

  /// 翻页。此前探索页只有一页（limit 60 拉完就没了），没有任何加载更多的入口。
  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _pagingFailed) return;
    final generation = _requestGeneration;
    final repo = ref.read(booruPageStateProvider.notifier).repository;
    if (repo == null) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final result = await repo.searchPosts(BooruQuery(
        tags: _effectiveQuery,
        page: next,
        limit: _pageSize,
        rating: effectiveRatingForServer(
          settings: ref.read(settingsProvider),
          preferences: ref.read(userServerRepoProvider).preferencesOf(
                ref.read(booruPageStateProvider).serverId,
              ),
        ),
      ));
      if (!mounted || generation != _requestGeneration) return;
      final seen = _posts.map(postKeyOf).toSet();
      final appended =
          result.posts.where((p) => seen.add(postKeyOf(p))).toList();
      setState(() {
        _posts = [..._posts, ...appended];
        _page = next;
        _loadingMore = false;
        _pagingFailed = false;
        // 与 page_state 同款熔断：这一页有内容但去重后没有新的，继续翻就是无限爬页
        _hasMore = result.hasMore && appended.isNotEmpty;
      });
    } catch (_) {
      if (!mounted || generation != _requestGeneration) return;
      // 保留已有结果并停止滚动重试；用户点按钮后再请求同一页。
      setState(() {
        _loadingMore = false;
        _pagingFailed = true;
      });
    }
  }

  Future<void> _retryLoadMore() async {
    if (_loading || _loadingMore || !_pagingFailed) return;
    setState(() => _pagingFailed = false);
    await _loadMore();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // 安全模式闸门与首页同口径：否则首页拦住了、探索页照样能刷到限制级内容。
    final capabilities = ref.watch(activeCapabilitiesProvider);
    final isVideoSite = capabilities.videoFirst;
    if (safeModeBlocksBrowsing(
      safeMode:
          ref.watch(settingsProvider.select((settings) => settings.safeMode)),
      capabilities: capabilities,
    )) {
      return SafeModeBlockedView(
        onSwitchServer: () => context.push('/servers'),
        onOpenSettings: () => context.push('/settings/content-source'),
      );
    }
    // 站点切换后必须重拉：否则 A 站的内容会一直留在页面上
    ref.listen<String?>(
      booruPageStateProvider.select((s) => s.serverId),
      (prev, next) {
        if (prev != next) {
          _posts = [];
          _load();
        }
      },
    );
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: EmptyState(
          icon: Icons.error_outline,
          title: _error!,
          action: OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: Text(T.retry),
          ),
        ),
      );
    }
    // 黑名单分区与首页同一口径（支持彻底隐藏或毛玻璃折叠）
    final blacklistMode = ref.watch(
      settingsProvider.select((s) => s.blacklistMode),
    );
    final partition = partitionPostsByBlacklist(
      _posts,
      ref.watch(compiledBlacklistProvider),
      mode: blacklistMode,
    );
    final posts = partition.visiblePosts;
    final blockedRulesByKey = partition.blockedRulesByKey;
    _queueViewportFill(force: posts.isEmpty);
    if (posts.isEmpty) {
      final action = _pagingFailed
          ? OutlinedButton.icon(
              onPressed: _retryLoadMore,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(T.retryLoadMore),
            )
          : OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(T.retry),
            );
      return Center(
        child: EmptyState(
          icon: Icons.image_not_supported_outlined,
          title: _posts.isEmpty ? T.noContent : T.allPostsBlocked,
          hint: _pagingFailed ? T.loadMoreFailed : null,
          action: action,
        ),
      );
    }
    final showSplit = useMasterDetailLayout(
      width: MediaQuery.sizeOf(context).width,
      enabled: ref.watch(settingsProvider.select((s) => s.masterDetailSplit)),
    );

    void openViewerAt(int index) {
      final target = buildViewerGalleryForTap(
        visiblePosts: posts,
        tappedIndex: index,
        blockedRulesByKey: blockedRulesByKey,
        revealedBlockedKeys: _revealedBlockedKeys,
      );
      context.push(
        '/post/${posts[index].id}',
        extra: <String, dynamic>{
          'posts': target.gallery,
          'initialIndex': target.index,
        },
      );
    }

    void handleTap(int index) {
      if (showSplit && !selectionMode) {
        final cur = _inspectedPost.value;
        final tapped = posts[index];
        if (cur != null && postKeyOf(cur) == postKeyOf(tapped)) {
          openViewerAt(index);
        } else {
          _inspectedPost.value = tapped;
        }
        return;
      }
      openViewerAt(index);
    }

    Future<void> batchFavorite() async {
      final selected =
          posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
      if (selected.isEmpty) return;
      final messenger = ScaffoldMessenger.of(context);
      final repo = ref.read(userFavoritesRepoProvider);
      for (final p in selected) {
        if (!repo.isFavorite(p.id, serverId: p.serverId)) {
          await repo.toggle(p.toPost());
        }
      }
      if (!mounted) return;
      ref.invalidate(userFavoritesRepoProvider);
      exitSelection();
      messenger.showSnackBar(
        SnackBar(content: Text('${T.addedToFavorites} ${selected.length}')),
      );
    }

    Future<void> batchAddToCollection() async {
      final selected =
          posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
      if (selected.isEmpty) return;
      final repo = ref.read(userFavoritesRepoProvider);
      for (final p in selected) {
        if (!repo.isFavorite(p.id, serverId: p.serverId)) {
          await repo.toggle(p.toPost());
        }
      }
      if (!mounted || !context.mounted) return;
      ref.invalidate(userFavoritesRepoProvider);
      await showCollectionPickerSheet(
        context,
        ref,
        posts: selected.map((p) => p.toPost()).toList(growable: false),
      );
      if (mounted) exitSelection();
    }

    Future<void> batchDownload() async {
      final selected =
          posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
      if (selected.isEmpty) return;
      await downloadPostsBatch(context: context, ref: ref, posts: selected);
    }

    Future<void> batchPushHydrus() async {
      final selected =
          posts.where((p) => selectedKeys.contains(postKeyOf(p))).toList();
      if (selected.isEmpty) return;
      await pushPostsToHydrusBatch(context, ref, selected);
      if (mounted) exitSelection();
    }

    return MasterDetailScaffold(
      showDetailPane: showSplit,
      selectionListenable: _inspectedPost,
      onDismissDetail: () => _inspectedPost.value = null,
      detailBuilder: (_) => ValueListenableBuilder<PostSummary?>(
        valueListenable: _inspectedPost,
        builder: (ctx, inspected, _) {
          final visible = inspected != null &&
                  (!blockedRulesByKey.containsKey(postKeyOf(inspected)) ||
                      _revealedBlockedKeys.contains(postKeyOf(inspected)))
              ? inspected
              : null;
          final idx = visible == null
              ? -1
              : posts.indexWhere((p) => postKeyOf(p) == postKeyOf(visible));
          return PostInspectorPane(
            post: visible,
            onOpenViewer: visible == null
                ? null
                : () => idx >= 0
                    ? openViewerAt(idx)
                    : context.push(
                        '/post/${visible.id}',
                        extra: <String, dynamic>{
                          'posts': <PostSummary>[visible],
                          'initialIndex': 0,
                        },
                      ),
            onClose: visible == null ? null : () => _inspectedPost.value = null,
            onTagTap: (tag) => context.push(
              '/search',
              extra: <String, dynamic>{'initialQuery': tag},
            ),
          );
        },
      ),
      master: Column(
        children: [
          if (selectionMode)
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                child: Row(
                  children: [
                    SelectionCountTitle(count: selectedKeys.length),
                    const Spacer(),
                    SelectionActionBar(
                      onSelectAll: () => selectAllKeys(posts.map(postKeyOf)),
                      onClose: exitSelection,
                      actions: [
                        SelectionActionButton(
                          icon: Icons.favorite_outline,
                          tooltip: T.favoriteSelected,
                          onPressed:
                              selectedKeys.isEmpty ? null : batchFavorite,
                        ),
                        SelectionActionButton(
                          icon: Icons.collections_bookmark_outlined,
                          tooltip: T.collectionAssign,
                          onPressed: selectedKeys.isEmpty
                              ? null
                              : batchAddToCollection,
                        ),
                        SelectionActionButton(
                          icon: Icons.download_outlined,
                          tooltip: T.downloadSelected,
                          onPressed:
                              selectedKeys.isEmpty ? null : batchDownload,
                        ),
                        if (configuredHydrusServers(ref).isNotEmpty)
                          SelectionActionButton(
                            icon: Icons.send_rounded,
                            tooltip: T.pushBatchToHydrus,
                            onPressed:
                                selectedKeys.isEmpty ? null : batchPushHydrus,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _queueViewportFill();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          cacheExtent: kTimelineCacheExtent,
          // 每个 tab 的查询串不同，位置也各自记住；切回 tab 或退出再回来
          // 不会从第一张重新找。
          key: PageStorageKey<String>(exploreScrollStorageKey(
            serverId: ref.read(booruPageStateProvider).serverId,
            query: widget.query,
          )),
          controller: _scrollController,
          slivers: [
            if (isVideoSite)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                sliver: VideoFeed(
                  posts: posts,
                  isLoading: _loadingMore && _posts.isEmpty,
                  blockedRulesByKey: blockedRulesByKey,
                  revealedBlockedKeys: _revealedBlockedKeys,
                  onRevealBlocked: (key) =>
                      setState(() => _revealedBlockedKeys.add(key)),
                  onFavorite: (index) =>
                      togglePostFavorite(context, ref, posts[index]),
                  onPostTap: handleTap,
                ),
              )
            else
              Timeline(
                posts: posts,
                isLoading: _loadingMore && _posts.isEmpty,
                selectionMode: selectionMode,
                selectedIds: selectedKeys,
                onSelectionToggle: (index) =>
                    toggleSelection(postKeyOf(posts[index])),
                enablePeekPreview: true,
                blockedRulesByKey: blockedRulesByKey,
                revealedBlockedKeys: _revealedBlockedKeys,
                onRevealBlocked: (key) =>
                    setState(() => _revealedBlockedKeys.add(key)),
                onPostTap: handleTap,
                onLongPress: (index) => showPostQuickActions(
                  context,
                  ref,
                  post: posts[index],
                  onSelect: () => enterSelection(postKeyOf(posts[index])),
                ),
                onSecondaryTap: (index, _) => showPostQuickActions(
                  context,
                  ref,
                  post: posts[index],
                  onSelect: () => enterSelection(postKeyOf(posts[index])),
                ),
              ),
            if (_pagingFailed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Column(
                    children: [
                      Text(T.loadMoreFailed, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _retryLoadMore,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(T.retryLoadMore),
                      ),
                    ],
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

/// 探索页顶部的快捷入口：随机一图 / 随机收藏 / 热门标签。
///
/// 这些动作不需要先「选一个 tab 再翻页」——随机一图直接从当前站点抽一张进
/// 查看器，随机收藏完全离线，热门标签点一下带着标签进搜索页。
class ExploreQuickPanel extends ConsumerWidget {
  const ExploreQuickPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trending = ref.watch(trendingTagsProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: () => openRandomPost(context, ref),
                icon: const Icon(Icons.casino_outlined, size: 18),
                label: Text(T.randomPost),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => openRandomFavorite(context, ref),
                icon: const Icon(Icons.shuffle, size: 18),
                label: Text(T.randomFavorite),
              ),
            ],
          ),
          trending.when(
            data: (tags) {
              if (tags.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: tags.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final tag = tags[index];
                      return ActionChip(
                        label: Text(tag,
                            style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          // 把热门标签接在当前查询后面，打开搜索页后仍是
                          // 可编辑草稿，不会直接提交。
                          final current = ref
                              .read(booruPageStateProvider.notifier)
                              .currentQuery;
                          context.push('/search', extra: {
                            'initialQuery': composeSearchQuery(current, tag),
                          });
                        },
                      );
                    },
                  ),
                ),
              );
            },
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
          const _DailyHotStrip(),
          const _FavoritePreviewStrip(),
        ],
      ),
    );
  }
}

/// 每日热门横向缩略图；不支持/为空/全被屏蔽时整块隐藏。
class _DailyHotStrip extends ConsumerWidget {
  const _DailyHotStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hot = ref.watch(dailyHotProvider);
    final blocked = ref.watch(tagsBlockerStateProvider);
    final posts = hot.maybeWhen(
      data: (items) => filterBlockedPosts(items, blocked),
      orElse: () => const <PostSummary>[],
    );
    if (posts.isEmpty) return const SizedBox.shrink();
    return _PostStrip(
      icon: Icons.local_fire_department_outlined,
      title: T.dailyHot,
      posts: posts,
    );
  }
}

/// 本地收藏速览：最多 6 张，纯离线，不触网。
class _FavoritePreviewStrip extends ConsumerWidget {
  const _FavoritePreviewStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(userFavoritesRepoProvider).getAll();
    final posts = favoritePreviewPosts(favorites);
    if (posts.isEmpty) return const SizedBox.shrink();
    return _PostStrip(
      icon: Icons.favorite_border,
      title: T.favoritesPreview,
      posts: posts,
    );
  }
}

class _PostStrip extends ConsumerWidget {
  const _PostStrip({
    required this.icon,
    required this.title,
    required this.posts,
  });

  final IconData icon;
  final String title;
  final List<PostSummary> posts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: 78,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 4),
              Text(
                title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: posts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final post = posts[index];
                final isVideo = isVideoPost(post);
                final tileWidth = isVideo ? 132.0 : 78.0;
                final itemDecodeWidth = isVideo
                    ? imageDecodeWidth(
                        logicalWidth: tileWidth,
                        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                      )
                    : decodeWidth;
                return GestureDetector(
                  onTap: () => context.push(
                    '/post/${post.id}',
                    extra: <String, dynamic>{
                      'posts': posts,
                      'initialIndex': index,
                    },
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: tileWidth,
                      height: 78,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedBooruImage(
                            url: post.thumbnailUrl,
                            headers: mediaRequestHeaders(
                              post,
                              ref.read(mediaRepositoryProvider(post.serverId)),
                              post.thumbnailUrl,
                            ),
                            width: tileWidth,
                            height: 78,
                            fit: BoxFit.cover,
                            cacheWidth: itemDecodeWidth,
                            errorBuilder: (_) => Container(
                              width: tileWidth,
                              height: 78,
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: const Icon(Icons.broken_image, size: 24),
                            ),
                          ),
                          if (isVideo)
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.75),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                    if (post.duration != null &&
                                        post.duration!.isNotEmpty) ...[
                                      const SizedBox(width: 2),
                                      Text(
                                        post.duration!,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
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
