// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/pools/pool_cover_preview.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/batch_download_action.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/post_export.dart';
import 'package:boorunova/presentation/widgets/common/post_selection.dart';
import 'package:boorunova/presentation/widgets/common/safe_mode_blocked.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 图集详情页：以 `pool:<id>` 查询展示该图集下的帖子。
///
/// 分页是必须的：danbooru 的 `pool:` 查询单页上限 100 条，此前只拉一页就
/// 结束，超过 100 张的图集被静默截断（用户以为图集就这么大）。
class PoolDetailPage extends ConsumerStatefulWidget {
  const PoolDetailPage({
    super.key,
    required this.poolId,
    this.poolName = '',
    this.postCount,
  });

  final String poolId;
  final String poolName;

  /// 图集总张数（列表页已知时传入）。用于「已加载 x / 共 y」与跳转校验。
  final int? postCount;

  @override
  ConsumerState<PoolDetailPage> createState() => _PoolDetailPageState();
}

class _PoolDetailPageState extends ConsumerState<PoolDetailPage>
    with SelectionModeMixin<PoolDetailPage> {
  /// 单页条数：取站点普遍认的上限（danbooru `pool:` 单页 100）。
  static const int _pageSize = 100;

  final _scrollController = ScrollController();
  final Set<String> _revealedBlockedKeys = <String>{};
  List<PostSummary> _posts = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _pagingFailed = false;
  bool _viewportFillQueued = false;
  bool _hasMore = true;
  int _page = 1;
  int _requestGeneration = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) _loadMore();
  }

  /// 图集查询只有一处：`pool:<id>` + 安全模式评级。跳页也复用它。
  BooruQuery _queryFor(int page) => BooruQuery(
        tags: 'pool:${widget.poolId}',
        page: page,
        limit: _pageSize,
        rating: effectiveRatingForServer(
          settings: ref.read(settingsProvider),
          preferences: ref.read(userServerRepoProvider).preferencesOf(
                ref.read(booruPageStateProvider).serverId,
              ),
        ),
      );

  void _queueViewportFill({bool force = false}) {
    if (_viewportFillQueued ||
        _loading ||
        _loadingMore ||
        _pagingFailed ||
        !_hasMore ||
        _error != null) {
      return;
    }
    _viewportFillQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportFillQueued = false;
      if (!mounted ||
          _loading ||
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

  Future<void> _load() async {
    final generation = ++_requestGeneration;
    _pagingFailed = false;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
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
      // 安全模式同样约束图集（不走 page_state，评级要自己带）
      final result = await repo.searchPosts(_queryFor(1));
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _posts = result.posts;
        _loading = false;
        _hasMore = result.hasMore;
      });
    } catch (e) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _error = T.friendlyError(e);
      });
    }
  }

  Future<void> _loadMore() async {
    final generation = _requestGeneration;
    if (_loading || _loadingMore || _pagingFailed || !_hasMore) return;
    final repo = ref.read(booruPageStateProvider.notifier).repository;
    if (repo == null) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final result = await repo.searchPosts(_queryFor(next));
      if (!mounted || generation != _requestGeneration) return;
      final seen = _posts.map(postKeyOf).toSet();
      final appended =
          result.posts.where((p) => seen.add(postKeyOf(p))).toList();
      setState(() {
        _posts = [..._posts, ...appended];
        _page = next;
        _pagingFailed = false;
        _loadingMore = false;
        // 有内容但去重后没有新的 → 熔断，避免无限爬页
        _hasMore = result.hasMore && appended.isNotEmpty;
      });
    } catch (_) {
      if (!mounted || generation != _requestGeneration) return;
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

  String _keyOf(PostSummary post) => postKeyOf(post);

  List<PostSummary> _selected(List<PostSummary> posts) =>
      selectedPostsByKeys(posts, selectedKeys);

  Future<void> _batchFavorite(List<PostSummary> posts) async {
    final selected = _selected(posts);
    if (selected.isEmpty) return;
    final repo = ref.read(userFavoritesRepoProvider);
    var added = 0;
    for (final post in selected) {
      if (!repo.isFavorite(post.id, serverId: post.serverId)) {
        await repo.toggle(post.toPost());
        added++;
      }
    }
    if (!mounted) return;
    ref.invalidate(userFavoritesRepoProvider);
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added > 0 ? T.addedToFavorites : T.addedToFavoritesShort,
        ),
      ),
    );
  }

  Future<void> _batchDownload(List<PostSummary> posts) async {
    final selected = _selected(posts);
    if (selected.isEmpty) return;
    exitSelection();
    await downloadPostsBatch(
      context: context,
      ref: ref,
      posts: selected,
    );
  }

  Future<void> _showBatchShare(List<PostSummary> posts) async {
    final selected = _selected(posts);
    if (selected.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(T.shareLinks),
              onTap: () {
                Navigator.of(ctx).pop();
                Share.share(postsShareText(selected));
              },
            ),
            ListTile(
              leading: const Icon(Icons.data_object),
              title: Text(T.exportJson),
              onTap: () async {
                Navigator.of(ctx).pop();
                try {
                  final dir = await getTemporaryDirectory();
                  final file = File(
                    '${dir.path}/boorunova_pool_'
                    '${DateTime.now().millisecondsSinceEpoch}.json',
                  );
                  await file.writeAsString(postsExportJson(selected));
                  await Share.shareXFiles([XFile(file.path)]);
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(T.friendlyError(e))),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 站点切换后重拉：图集属于站点，跨站点的 pool id 没有意义
    ref.listen<String?>(
      booruPageStateProvider.select((s) => s.serverId),
      (prev, next) {
        if (prev != next) _load();
      },
    );
    final progress = _savedProgress();
    final filtered = filterBlockedPosts(
      _posts,
      ref.watch(tagsBlockerStateProvider),
    );
    final total = widget.postCount ?? _posts.length;
    final page = Scaffold(
      appBar: AppBar(
        title: selectionMode
            ? SelectionCountTitle(count: selectedKeys.length)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.poolName.isNotEmpty ? widget.poolName : T.pools),
                  if (_posts.isNotEmpty)
                    Text(
                      T.poolLoadedOf(_posts.length, total),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                ],
              ),
        actions: selectionMode
            ? [
                SelectionActionBar(
                  onSelectAll: () => selectAllKeys(filtered.map(_keyOf)),
                  onClose: exitSelection,
                  actions: [
                    SelectionActionButton(
                      icon: Icons.ios_share,
                      tooltip: T.batchShare,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _showBatchShare(filtered),
                    ),
                    SelectionActionButton(
                      icon: Icons.favorite_border,
                      tooltip: T.favoriteSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _batchFavorite(filtered),
                    ),
                    SelectionActionButton(
                      icon: Icons.download_outlined,
                      tooltip: T.downloadSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _batchDownload(filtered),
                    ),
                  ],
                ),
              ]
            : [
                if (filtered.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.menu_book_outlined),
                    tooltip: T.poolReadNow,
                    onPressed: () {
                      if (progress != null) {
                        _continueFrom(progress, filtered);
                      } else {
                        _openViewer(filtered, 0);
                      }
                    },
                  ),
                if (progress != null && filtered.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.history),
                    tooltip: T.poolContinueAt(progress.index + 1),
                    onPressed: () => _continueFrom(progress, filtered),
                  ),
                IconButton(
                  icon: const Icon(Icons.tag),
                  tooltip: T.poolJumpTo,
                  onPressed: () => _showJumpDialog(filtered),
                ),
                if (filtered.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.checklist),
                    tooltip: T.actionSelect,
                    onPressed: () => setState(() => selectionMode = true),
                  ),
              ],
      ),
      body: _buildBody(theme),
    );
    return PopScope(
      canPop: !selectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selectionMode) exitSelection();
      },
      child: page,
    );
  }

  String get _serverId => ref.read(booruPageStateProvider).serverId ?? '';

  PoolProgress? _savedProgress() {
    try {
      return ref
          .read(poolProgressRepoProvider)
          .find(poolId: widget.poolId, serverId: _serverId);
    } catch (_) {
      return null;
    }
  }

  /// 打开查看器并记住位置（不 await：进度写盘失败不该挡住看图）。
  void _openViewer(List<PostSummary> posts, int index) {
    if (index < 0 || index >= posts.length) return;
    final post = posts[index];
    ref.read(poolProgressRepoProvider).save(PoolProgress(
          poolId: widget.poolId,
          serverId: _serverId,
          postId: post.id,
          index: index,
          updatedAt: DateTime.now(),
        ));
    context.push('/post/${post.id}', extra: <String, dynamic>{
      'posts': posts,
      'initialIndex': index,
      'poolId': widget.poolId,
      'poolName': widget.poolName,
      'poolServerId': _serverId,
    });
  }

  /// 继续上次：能在已加载列表里找到那张图就精确回到原位，否则按序号跳页。
  void _continueFrom(PoolProgress progress, List<PostSummary> filtered) {
    final index = filtered.indexWhere((p) => p.id == progress.postId);
    if (index >= 0) {
      _openViewer(filtered, index);
      return;
    }
    _jumpTo(progress.index + 1);
  }

  Future<void> _showJumpDialog(List<PostSummary> filtered) async {
    final total = widget.postCount ?? _posts.length;
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _PoolJumpDialog(total: total),
    );
    if (target != null) await _jumpTo(target);
  }

  /// 跳到第 [oneBased] 张：已加载就直接开；没加载就按 `_pageSize` 换算出页号
  /// 单独取那一页，再定位到页内偏移。
  Future<void> _jumpTo(int oneBased) async {
    if (oneBased <= 0) return;
    final filtered = filterBlockedPosts(
      _posts,
      ref.read(tagsBlockerStateProvider),
    );
    final index = oneBased - 1;
    if (index < filtered.length) {
      _openViewer(filtered, index);
      return;
    }
    final repo = ref.read(booruPageStateProvider.notifier).repository;
    if (repo == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final page = index ~/ _pageSize + 1;
      final result = await repo.searchPosts(_queryFor(page));
      if (!mounted) return;
      final list = filterBlockedPosts(
        result.posts,
        ref.read(tagsBlockerStateProvider),
      );
      if (list.isEmpty) {
        messenger?.showSnackBar(SnackBar(content: Text(T.poolJumpInvalid)));
        return;
      }
      final offset = index % _pageSize;
      _openViewer(list, offset.clamp(0, list.length - 1));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(T.poolJumpInvalid)));
    }
  }

  Widget _buildBody(ThemeData theme) {
    // 与首页/探索同口径的安全模式闸门
    if (safeModeBlocksBrowsing(
      safeMode: ref.watch(settingsProvider).safeMode,
      capabilities: ref.watch(activeCapabilitiesProvider),
    )) {
      return SafeModeBlockedView(
        onSwitchServer: () => context.push('/servers'),
        onOpenSettings: () => context.push('/settings/content-source'),
      );
    }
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
      return Center(
        child: EmptyState(
          icon: Icons.collections_bookmark_outlined,
          title: _posts.isEmpty ? T.poolEmpty : T.allPostsBlocked,
          hint: _pagingFailed ? T.loadMoreFailed : null,
          action: _pagingFailed
              ? OutlinedButton.icon(
                  onPressed: _retryLoadMore,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(T.retryLoadMore),
                )
              : null,
        ),
      );
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _queueViewportFill();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          cacheExtent: kTimelineCacheExtent,
          controller: _scrollController,
          slivers: [
            // 首图预览：图集列表/详情此前只有文字与进度，先给用户一张
            // 可直接点开的封面，确认自己进对了图集。
            SliverToBoxAdapter(
              child: _PoolCoverBanner(
                post: posts.first,
                onTap: () => _openViewer(posts, 0),
              ),
            ),
            Timeline(
              posts: posts,
              isLoading: _loadingMore && _posts.isEmpty,
              selectionMode: selectionMode,
              selectedIds: selectedKeys,
              blockedRulesByKey: blockedRulesByKey,
              revealedBlockedKeys: _revealedBlockedKeys,
              onRevealBlocked: (key) =>
                  setState(() => _revealedBlockedKeys.add(key)),
              onSelectionToggle: (index) =>
                  toggleSelection(_keyOf(posts[index])),
              onLongPress: (index) => enterSelection(_keyOf(posts[index])),
              enablePeekPreview: !selectionMode,
              onPostTap: (index) {
                final target = buildViewerGalleryForTap(
                  visiblePosts: posts,
                  tappedIndex: index,
                  blockedRulesByKey: blockedRulesByKey,
                  revealedBlockedKeys: _revealedBlockedKeys,
                );
                _openViewer(target.gallery, target.index);
              },
            ),
            if (_hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Center(
                    child: OutlinedButton.icon(
                      onPressed: _pagingFailed ? _retryLoadMore : _loadMore,
                      icon: const Icon(Icons.expand_more, size: 18),
                      label: Text(_pagingFailed ? T.retryLoadMore : T.loadMore),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 图集详情页顶部首图预览：点按直接从第一张进入查看器。
class _PoolCoverBanner extends ConsumerWidget {
  const _PoolCoverBanner({required this.post, required this.onTap});

  final PostSummary post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final url = poolCoverPreviewUrl(post);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: MediaQuery.sizeOf(context).width,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 160,
            width: double.infinity,
            child: CachedBooruImage(
              url: url,
              headers: mediaRequestHeaders(
                post,
                ref.read(mediaRepositoryProvider(post.serverId)),
                url,
              ),
              fit: BoxFit.cover,
              cacheWidth: decodeWidth,
              errorBuilder: (_) => Container(
                color: scheme.surfaceContainerHighest,
                child: Icon(Icons.broken_image_outlined,
                    color: scheme.onSurfaceVariant, size: 36),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「跳到第 N 张」：输入 1 起的序号，越界给提示。
class _PoolJumpDialog extends StatefulWidget {
  const _PoolJumpDialog({required this.total});

  final int total;

  @override
  State<_PoolJumpDialog> createState() => _PoolJumpDialogState();
}

class _PoolJumpDialogState extends State<_PoolJumpDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_controller.text.trim());
    if (value == null || value <= 0 || value > widget.total) {
      setState(() => _error = T.poolJumpInvalid);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(T.poolJumpTo),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          hintText: T.poolJumpHint,
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(T.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(T.confirmAction)),
      ],
    );
  }
}
