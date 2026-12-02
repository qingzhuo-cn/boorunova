// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/download_network_policy.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/download_orchestrator.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:boorunova/presentation/provider/booru/batch_selection.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/home/search/search_bar.dart';
import 'package:boorunova/presentation/screens/settings/cloudflare_verification_dialog.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/collection_picker_sheet.dart';
import 'package:boorunova/presentation/widgets/common/desktop_smooth_scroll.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/glass.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/common/post_actions_helper.dart';
import 'package:boorunova/presentation/widgets/common/post_quick_actions.dart';
import 'package:boorunova/presentation/widgets/common/safe_mode_blocked.dart';
import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:boorunova/presentation/widgets/media/post_inspector_pane.dart';
import 'package:boorunova/presentation/widgets/timeline/grid_keyboard_navigator.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_prefetch.dart';
import 'package:boorunova/presentation/widgets/timeline/video_feed.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

/// 底层异常 → 面向用户的提示的映射已提升到 [T.friendlyError]：
/// 此前它是本文件的私有函数，探索/图集等页面只能把英文栈直接丢给用户。

class HomeContent extends ConsumerStatefulWidget {
  const HomeContent({super.key, this.favicon});

  final Widget? favicon;

  @override
  ConsumerState<HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends ConsumerState<HomeContent> {
  bool _batchDownloading = false;
  String? _batchProgress;
  final _searchCollapsed = ValueNotifier<bool>(false);
  final _inspectedPost = ValueNotifier<PostSummary?>(null);
  final _focusedIndex = ValueNotifier<int?>(null);
  final _scrollController = SmoothScrollController();
  final ScrollVelocityTracker _velocityTracker = ScrollVelocityTracker();
  StreamSubscription<Uri>? _cfVerifiedSub;

  /// 已发起首屏预取的缩略图 URL，避免同一张图在每次 build 重复预取。
  final Set<String> _prefetchedThumbnails = <String>{};
  /// 毛玻璃折叠模式下，当前会话内用户已点开查看的屏蔽帖键集合。
  final Set<String> _revealedBlockedKeys = <String>{};
  String? _lastPrefetchKey;
  bool _fillCheckScheduled = false;

  /// 批量下载的取消令牌。BatchOps 早就支持全链路取消，但调用点从来不传，
  /// 于是「离开页面」只是 UI 停了，后台还在继续拉几十个文件。
  CancelToken? _batchCancelToken;
  BatchControl? _batchControl;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _cfVerifiedSub = CloudflareChallengeBus.verifiedStream.listen((uri) {
      if (!mounted) return;
      final serverId = ref.read(booruPageStateProvider).serverId;
      if (serverId == null) return;
      final server = ref.read(userServerRepoProvider).getById(serverId);
      final serverHost =
          Uri.tryParse(server?.baseUrl ?? '')?.host.toLowerCase() ?? '';
      final verifiedHost = uri.host.toLowerCase();
      if (serverHost.isNotEmpty &&
          (serverHost == verifiedHost ||
              serverHost.endsWith('.$verifiedHost') ||
              verifiedHost.endsWith('.$serverHost'))) {
        unawaited(ref.read(booruPageStateProvider.notifier).refresh());
      }
    });
    // 首帧之后再问「要不要续跑上次没下完的」（OPT §3.3）：initState 里弹
    // 对话框会撞上「还没挂到树上」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeResumePendingDownloads();
    });
  }

  /// 上次没下完的条目（落盘在 [DownloadQueueStore]）。
  ///
  /// 只问一次（[consumeResumePromptSlot]）：首页会随导航重建，逐次都问
  /// 会变成骚扰。
  ///
  /// 修复前进度只在内存：被杀进程或中途退出后，用户回来既没有提示也没有
  /// 续跑入口。这里问一句；选「继续」就按存下来的 URL 重跑（配合断点续传，
  /// 已下好的部分会接着下），选「忽略」则清空，不再打扰。
  Future<void> _maybeResumePendingDownloads() async {
    List<PendingDownload> pending;
    try {
      pending = await DownloadQueueStore().pending();
    } catch (_) {
      return; // 读不出来就当没有，不影响使用
    }
    if (pending.isEmpty ||
        !mounted ||
        _batchDownloading ||
        ref.read(batchDownloadControlProvider).active) {
      return;
    }
    // 每次运行只问一次：首页会随导航重建，逐次都问会变成骚扰。
    // 失败的条目仍留在队列里（下次启动还能续跑），由 7 天保鲜期兜底。
    if (!consumeResumePromptSlot()) return;

    final resume = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.resumeDownloadsTitle),
        content: Text(T.resumeDownloadsBody(pending.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(T.ignoreAction),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(T.resumeAction),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (_batchDownloading || ref.read(batchDownloadControlProvider).active) {
      return;
    }
    if (resume != true) {
      await DownloadQueueStore().removeAll(pending);
      return;
    }
    await _runBatchItems(items: pending);
  }

  @override
  void dispose() {
    // 页面销毁即取消未完成的批量下载，避免后台继续跑。
    // 取消原因是**内部**字符串（不进 UI：取消路径统一显示 T.downloadFailed），
    // 用 ASCII 免得被「硬编码中文」扫描误报。
    _batchControl?.cancel();
    _batchCancelToken?.cancel('page disposed');
    unawaited(_cfVerifiedSub?.cancel());
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchCollapsed.dispose();
    _inspectedPost.dispose();
    _focusedIndex.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final collapsed = pos.pixels > 60;
    _searchCollapsed.value = collapsed;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      ref.read(booruPageStateProvider.notifier).loadMore();
    }
  }

  void _checkFillViewport() {
    if (_fillCheckScheduled) return;
    _fillCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fillCheckScheduled = false;
      if (!mounted || !_scrollController.hasClients) return;
      final pageState = ref.read(booruPageStateProvider);
      if (pageState.isLoading ||
          !pageState.hasMore ||
          pageState.pagingFailed ||
          pageState.error != null) {
        return;
      }
      // 以当前视口底部为准，补到屏外一小段；不额外预拉整个屏幕。
      if (_scrollController.position.extentAfter < 400) {
        ref.read(booruPageStateProvider.notifier).loadMore();
      }
    });
  }

  void _prefetchThumbnailBatch(
    List<String> urls,
    String serverId,
    int columns,
  ) {
    if (urls.isEmpty || !mounted) return;
    final media = MediaQuery.of(context);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: media.size.width / (columns <= 0 ? 1 : columns),
      devicePixelRatio: media.devicePixelRatio,
    );
    final repoHeaders = serverId.isEmpty
        ? null
        : safeRepositoryMediaHeaders(
            ref.read(mediaRepositoryProvider(serverId)),
          );
    for (final url in urls) {
      if (!_prefetchedThumbnails.add(url)) continue;
      final mergedHeaders = (repoHeaders == null || repoHeaders.isEmpty)
          ? cloudflareHeadersForUrl(url)
          : <String, String>{
              ...repoHeaders,
              ...?cloudflareHeadersForUrl(url),
            };
      unawaited(
        precacheImage(
          ExtendedResizeImage.resizeIfNeeded(
            provider: ExtendedNetworkImageProvider(
              url,
              cache: true,
              headers: mergedHeaders,
            ),
            cacheWidth: decodeWidth,
          ),
          context,
          onError: (_, __) {},
        ),
      );
    }
  }

  /// 首屏预取：品牌开屏还盖着的时候先把前几行缩略图拉进缓存。
  ///
  /// 只预取 `columns * 4` 张，且只拉 `thumbnailUrl`（与瓦片实际使用的
  /// 地址一致）；失败静默，不阻塞首帧。
  void _prefetchFirstScreen(List<PostSummary> posts, int columns) {
    if (posts.isEmpty) return;
    _prefetchThumbnailBatch(
      firstScreenThumbnailUrls(posts, columns: columns),
      posts.first.serverId,
      columns,
    );
  }

  /// 速度感知前瞻预取：仅在非高速甩动时预取前方数行缩略图（绝不调用 `setState`）。
  void _handleScrollPrefetch(
    ScrollNotification notification,
    List<PostSummary> posts,
    int columns,
  ) {
    if (posts.isEmpty || notification.metrics.axis != Axis.vertical) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (notification is ScrollUpdateNotification) {
      _velocityTracker.record(notification.metrics.pixels, nowMs);
    } else if (notification is ScrollEndNotification) {
      _velocityTracker.reset();
    } else {
      return;
    }
    if (_velocityTracker.isFlinging) return;
    final maxExtent = notification.metrics.maxScrollExtent;
    if (maxExtent <= 0) return;
    final fraction =
        (notification.metrics.pixels / maxExtent).clamp(0.0, 1.0);
    final approxIndex = (fraction * posts.length).floor();
    final urls = lookaheadThumbnailUrls(
      posts,
      firstVisibleIndex: approxIndex,
      columns: columns,
      isFlinging: false,
    );
    _prefetchThumbnailBatch(urls, posts.first.serverId, columns);
  }

  void _scheduleFirstScreenPrefetch(
    List<PostSummary> posts,
    int columns,
  ) {
    if (posts.isEmpty) return;
    final key = '$columns|${posts.length}|${posts.first.thumbnailUrl}';
    if (key == _lastPrefetchKey) return;
    _lastPrefetchKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _prefetchFirstScreen(posts, columns);
    });
  }

  @override
  Widget build(BuildContext context) {
    // 切换站点后滚动回顶，避免停留在旧内容中间
    ref.listen<String?>(
      booruPageStateProvider.select((s) => s.serverId),
      (prev, next) {
        if (prev == next) return;
        // 切站必须清空批量选择：选中键是 serverId/postId，不清空的话
        // B 站顶部还显示 A 站的「已选 N」，批量操作也对着已经不存在的帖子。
        ref.read(batchSelectionProvider.notifier).clear();
        _inspectedPost.value = null;
        _focusedIndex.value = null;
        // 不再强制回顶：滚动位置按 serverId + query + rating 存在
        // PageStorage 里，切回原站点/原查询时恢复原位置。
      },
    );
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final pageState = ref.watch(booruPageStateProvider);
    final currentQuery = ref.read(booruPageStateProvider.notifier).currentQuery;
    final gridCols = ref.watch(
      settingsProvider.select((settings) => settings.gridColumns),
    );
    final blacklistMode = ref.watch(
      settingsProvider.select((settings) => settings.blacklistMode),
    );
    final capabilities = ref.watch(activeCapabilitiesProvider);
    final isVideoSite = capabilities.videoFirst;
    final videoLayout = ref.watch(
      settingsProvider.select((settings) => settings.videoFeedLayout),
    );
    final masterDetailSplit = ref.watch(
      settingsProvider.select((settings) => settings.masterDetailSplit),
    );
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktopCanvas =
        DesktopFileActions.isDesktop && screenWidth >= 820;
    final showSplit = useMasterDetailLayout(
      width: screenWidth,
      enabled: masterDetailSplit,
    );
    // 桌面端右侧详情改为点击图片后按需滑出，画廊本身始终 100% 铺满内容区（只扣左侧边栏）。
    final masterWidth = isDesktopCanvas
        ? (screenWidth - 236).clamp(320.0, screenWidth)
        : screenWidth;
    final effectiveGridCols = responsiveGridColumns(
      userColumns: gridCols,
      contentWidth: masterWidth,
    );
    final prefetchCols = isVideoSite
        ? videoFeedColumns(screenWidth: masterWidth, layout: videoLayout)
        : effectiveGridCols;
    final selectedIds = ref.watch(batchSelectionProvider);
    final selectionNotifier = ref.read(batchSelectionProvider.notifier);
    final batchControl = ref.watch(batchDownloadControlProvider);
    final isSelectionMode = selectedIds.isNotEmpty;
    // 与探索/图集共用同一套黑名单分区口径（支持彻底隐藏或毛玻璃折叠）
    final compiledBlacklist = ref.watch(compiledBlacklistProvider);
    final partition = partitionPostsByBlacklist(
      pageState.posts,
      compiledBlacklist,
      mode: blacklistMode,
    );
    final filteredPosts = partition.visiblePosts;
    final blockedRulesByKey = partition.blockedRulesByKey;

    // 整页帖子都被黑名单屏蔽时不能停在空态：_checkFillViewport 此前要求
    // filteredPosts 非空，于是「全部屏蔽」永远等不到下一页，用户面对的是
    // 一句「没有找到帖子」的死局。
    final allBlocked = pageState.posts.isNotEmpty && filteredPosts.isEmpty;
    if (!pageState.isLoading &&
        pageState.hasMore &&
        (filteredPosts.isNotEmpty || allBlocked)) {
      _checkFillViewport();
    }

    _scheduleFirstScreenPrefetch(filteredPosts, prefetchCols);

    // 用户启用安全模式时，不展示无法按评级过滤的引擎。
    final safeMode = ref.watch(
      settingsProvider.select((settings) => settings.safeMode),
    );
    if (safeModeBlocksBrowsing(
      safeMode: safeMode,
      capabilities: capabilities,
    )) {
      return SafeModeBlockedView(
        onSwitchServer: () => context.push('/servers'),
        onOpenSettings: () => context.push('/settings/content-source'),
      );
    }

    void openViewerAt(int index) {
      final target = buildViewerGalleryForTap(
        visiblePosts: filteredPosts,
        tappedIndex: index,
        blockedRulesByKey: blockedRulesByKey,
        revealedBlockedKeys: _revealedBlockedKeys,
      );
      context.push(
        '/post/${filteredPosts[index].id}',
        extra: <String, dynamic>{
          'posts': target.gallery,
          'initialIndex': target.index,
          'followHomeFeed': blockedRulesByKey.isEmpty,
        },
      );
    }

    void handlePostTap(int index) {
      final tapped = filteredPosts[index];
      if (showSplit && !isSelectionMode) {
        final current = _inspectedPost.value;
        if (current != null && postKeyOf(current) == postKeyOf(tapped)) {
          openViewerAt(index);
        } else {
          // 仅更新 ValueNotifier，绝不触发整页 setState 重建瀑布流。
          _inspectedPost.value = tapped;
        }
        return;
      }
      openViewerAt(index);
    }

    // Stack 布局：瀑布流铺满全屏，玻璃搜索栏悬浮在内容上方；宽屏包裹在主从双栏容器中。
    final masterPane = Stack(
      children: [
        Positioned.fill(
          child: RefreshIndicator(
            onRefresh: () async {
              selectionNotifier.clear();
              await ref.read(booruPageStateProvider.notifier).refresh();
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollMetricsNotification) {
                  _checkFillViewport();
                } else {
                  _handleScrollPrefetch(n, filteredPosts, prefetchCols);
                }
                return false;
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                cacheExtent: kTimelineCacheExtent,
                // 位置按「站点 + 查询 + 评级」隔离：同一份列表回来时恢复，
                // 换站/换搜索词各自从自己的位置开始。
                key: PageStorageKey<String>(homeScrollStorageKey(
                  serverId: pageState.serverId,
                  query: currentQuery,
                  rating:
                      ref.read(booruPageStateProvider.notifier).currentRating,
                )),
                controller: _scrollController,
                slivers: [
                  if (pageState.serverId != null)
                    SliverToBoxAdapter(
                      child: ValueListenableBuilder<Set<String>>(
                        valueListenable:
                            CloudflareChallengeBus.activeChallengeHosts,
                        builder: (ctx, challengedHosts, _) {
                          final srv = ref
                              .read(userServerRepoProvider)
                              .getById(pageState.serverId!);
                          final uri = Uri.tryParse(srv?.baseUrl ?? '');
                          final host = uri?.host.toLowerCase() ?? '';
                          if (uri == null ||
                              host.isEmpty ||
                              !CloudflareChallengeBus.isHostChallenged(
                                host,
                                challengedHosts,
                              )) {
                            return const SizedBox.shrink();
                          }
                          return _CloudflareChallengeBanner(
                            onVerify: () async {
                              final ok = await showDialog<bool>(
                                context: ctx,
                                barrierDismissible: false,
                                builder: (_) =>
                                    CloudflareVerificationDialog(uri: uri),
                              );
                              if (ok ?? false) {
                                CloudflareChallengeBus.notifyVerified(uri);
                              }
                            },
                          );
                        },
                      ),
                    ),
                  if (pageState.fromCache)
                    SliverToBoxAdapter(
                      child: _OfflineCacheBanner(
                        onRetry: () =>
                            ref.read(booruPageStateProvider.notifier).refresh(),
                      ),
                    ),
                  if (isSelectionMode)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(Icons.checklist,
                                size: 18,
                                color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 8),
                            // 勾选数量用 liveRegion 播报（OPT §5.2）：
                            // 读屏用户逐张勾选时，只有文本变化被朗读才知道「现在选了几张」。
                            Semantics(
                              liveRegion: true,
                              label:
                                  T.selectionCountSemantics(selectedIds.length),
                              child: ExcludeSemantics(
                                child: Text(
                                  '${selectedIds.length} ${T.selected}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                selectionNotifier
                                    .selectAll(filteredPosts.map(postKeyOf));
                              },
                              child: Text(T.selectAll),
                            ),
                            TextButton(
                              onPressed: selectionNotifier.clear,
                              child: Text(T.clear),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (pageState.isLoading && filteredPosts.isEmpty)
                    isVideoSite
                        ? SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              videoLayout == 'grid' ? 12 : 14,
                              8,
                              videoLayout == 'grid' ? 12 : 14,
                              104 + bottomInset,
                            ),
                            sliver: VideoFeed(
                              posts: const [],
                              isLoading: true,
                              layout: videoLayout,
                              onPostTap: (_) {},
                            ),
                          )
                        : Timeline(
                            posts: const [],
                            crossAxisCount: effectiveGridCols,
                            isLoading: true,
                            onPostTap: (_) {},
                          )
                  else if (filteredPosts.isEmpty && pageState.error != null)
                    SliverFillRemaining(
                      child: EmptyState(
                        icon: Icons.cloud_off,
                        title: T.somethingWentWrong,
                        hint: T.friendlyError(pageState.error!),
                        action: OutlinedButton.icon(
                          onPressed: () => ref
                              .read(booruPageStateProvider.notifier)
                              .refresh(),
                          icon: const Icon(Icons.refresh),
                          label: Text(T.retry),
                        ),
                      ),
                    )
                  else if (filteredPosts.isEmpty)
                    SliverFillRemaining(
                      child: allBlocked
                          ? EmptyState(
                              icon: Icons.visibility_off_outlined,
                              title: T.allPostsBlocked,
                              hint: T.allPostsBlockedHint,
                              action: pageState.pagingFailed
                                  ? OutlinedButton.icon(
                                      onPressed: () => ref
                                          .read(booruPageStateProvider.notifier)
                                          .retryLoadMore(),
                                      icon: const Icon(Icons.refresh),
                                      label: Text(T.retryLoadMore),
                                    )
                                  : pageState.hasMore
                                      ? OutlinedButton.icon(
                                          onPressed: () => ref
                                              .read(booruPageStateProvider
                                                  .notifier)
                                              .loadMore(),
                                          icon: const Icon(Icons.expand_more),
                                          label: Text(T.loadMore),
                                        )
                                      : null,
                            )
                          : EmptyState(
                              icon: Icons.image_search,
                              title: T.noSearchResults,
                              hint: T.tryDifferentSearch,
                            ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: isVideoSite
                            ? const EdgeInsets.fromLTRB(14, 4, 10, 6)
                            : const EdgeInsets.fromLTRB(12, 4, 12, 4),
                        child: isVideoSite
                            ? Row(
                                children: [
                                  Icon(
                                    Icons.ondemand_video_outlined,
                                    size: 16,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${filteredPosts.length} ${T.results}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                  const Spacer(),
                                  if (screenWidth < 600)
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      icon: Icon(
                                        videoLayout == 'grid'
                                            ? Icons.view_agenda_outlined
                                            : Icons.grid_view_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        videoLayout == 'grid'
                                            ? T.videoLayoutSingle
                                            : T.videoLayoutTwoCol,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      onPressed: () => ref
                                          .read(settingsProvider.notifier)
                                          .setVideoFeedLayout(
                                            videoLayout == 'grid'
                                                ? 'card'
                                                : 'grid',
                                          ),
                                    ),
                                ],
                              )
                            : Text(
                                '${filteredPosts.length} ${T.results}',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                      ),
                    ),
                    SliverPadding(
                      // 移动端底部留白避开悬浮玻璃搜索栏；桌面端顶部已有指令栏，底部只留轻量呼吸边距
                      padding: isVideoSite
                          ? EdgeInsets.fromLTRB(
                              videoLayout == 'grid' ? 12 : 14,
                              2,
                              videoLayout == 'grid' ? 12 : 14,
                              (isDesktopCanvas ? 28 : 104) + bottomInset,
                            )
                          : EdgeInsets.fromLTRB(
                              isDesktopCanvas ? 16 : 10,
                              isDesktopCanvas ? 4 : 0,
                              isDesktopCanvas ? 16 : 10,
                              (isDesktopCanvas ? 28 : 96) + bottomInset,
                            ),
                      sliver: isVideoSite
                          ? VideoFeed(
                              key: ValueKey('video_$videoLayout'),
                              posts: filteredPosts,
                              layout: videoLayout,
                              blockedRulesByKey: blockedRulesByKey,
                              revealedBlockedKeys: _revealedBlockedKeys,
                              onRevealBlocked: (key) =>
                                  setState(() => _revealedBlockedKeys.add(key)),
                              onFavorite: (index) => togglePostFavorite(
                                context,
                                ref,
                                filteredPosts[index],
                              ),
                              isLoading: pageState.isLoading &&
                                  pageState.posts.isEmpty,
                              selectionMode: isSelectionMode,
                              selectedIds: selectedIds,
                              onPostTap: handlePostTap,
                              onLongPress: (index) {
                                final post = filteredPosts[index];
                                showPostQuickActions(
                                  context,
                                  ref,
                                  post: post,
                                  onSelect: () =>
                                      selectionNotifier.toggle(postKeyOf(post)),
                                );
                              },
                              onSelectionToggle: (index) {
                                selectionNotifier
                                    .toggle(postKeyOf(filteredPosts[index]));
                              },
                            )
                          : Timeline(
                              key: ValueKey('grid_$effectiveGridCols'),
                              crossAxisCount: effectiveGridCols,
                              posts: filteredPosts,
                              enablePeekPreview: !isSelectionMode,
                              blockedRulesByKey: blockedRulesByKey,
                              revealedBlockedKeys: _revealedBlockedKeys,
                              onRevealBlocked: (key) =>
                                  setState(() => _revealedBlockedKeys.add(key)),
                              onFavorite: (index) => togglePostFavorite(
                                context,
                                ref,
                                filteredPosts[index],
                              ),
                              isLoading: pageState.isLoading &&
                                  pageState.posts.isEmpty,
                              selectionMode: isSelectionMode,
                              selectedIds: selectedIds,
                              onPostTap: handlePostTap,
                              focusedIndexListenable: _focusedIndex,
                              onSecondaryTap: (index, _) {
                                final post = filteredPosts[index];
                                showPostQuickActions(
                                  context,
                                  ref,
                                  post: post,
                                  onSelect: () =>
                                      selectionNotifier.toggle(postKeyOf(post)),
                                );
                              },
                              onLongPress: (index) {
                                final post = filteredPosts[index];
                                showPostQuickActions(
                                  context,
                                  ref,
                                  post: post,
                                  onSelect: () =>
                                      selectionNotifier.toggle(postKeyOf(post)),
                                );
                              },
                              onSelectionToggle: (index) {
                                selectionNotifier
                                    .toggle(postKeyOf(filteredPosts[index]));
                              },
                            ),
                    ),
                    if (pageState.isLoading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      ),
                    // 翻页失败：内容保留，末尾给出显式重试入口。
                    // 之前这里静默吞掉错误，滚动会无限重试坏掉的请求。
                    if (pageState.pagingFailed)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                          child: Column(
                            children: [
                              Text(
                                T.loadMoreFailed,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: () => ref
                                    .read(booruPageStateProvider.notifier)
                                    .retryLoadMore(),
                                icon: const Icon(Icons.refresh, size: 18),
                                label: Text(T.retryLoadMore),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // 移动端底部悬浮玻璃搜索栏；桌面端工作区顶部已有指令搜索栏，避免上下双搜索栏重复堆叠
        if (!isDesktopCanvas)
        Positioned(
          left: 14,
          right: 14,
          bottom: 12 + bottomInset,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: GlassContainer(
                borderRadius: BorderRadius.circular(22),
                child: ValueListenableBuilder<bool>(
                  valueListenable: _searchCollapsed,
                  builder: (context, collapsed, _) => HomeSearchBar(
                    leading: widget.favicon,
                    collapsed: collapsed,
                    isVideoSite: isVideoSite,
                    currentQuery: currentQuery,
                    onClear: currentQuery.isEmpty
                        ? null
                        : () {
                            selectionNotifier.clear();
                            ref.read(booruPageStateProvider.notifier).search(
                                  '',
                                  rating: effectiveRatingForServer(
                                    settings: ref.read(settingsProvider),
                                    preferences: ref
                                        .read(userServerRepoProvider)
                                        .preferencesOf(
                                          ref
                                              .read(booruPageStateProvider)
                                              .serverId,
                                        ),
                                  ),
                                );
                          },
                    onScrollToTop: () {
                      if (_scrollController.hasClients) {
                        _scrollController.animateTo(0,
                            duration: const Duration(milliseconds: 500),
                            curve: Curves.easeInOut);
                      }
                    },
                    hintText: T.searchHint,
                    onSubmitted: (submission) {
                      selectionNotifier.clear();
                      // 评级走结构化字段，由引擎映射成该站认识的写法；此前搜索页把
                      // `rating:s` 拼进查询串，在 gelbooru/rule34/safebooru 上恒为 0 结果。
                      final notifier = ref.read(booruPageStateProvider.notifier);
                      notifier.search(
                        submission.query,
                        rating: effectiveRatingForServer(
                          settings: ref.read(settingsProvider),
                          preferences: ref
                              .read(userServerRepoProvider)
                              .preferencesOf(
                                  ref.read(booruPageStateProvider).serverId),
                          chosen: submission.rating,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isSelectionMode)
          Positioned(
            left: 12,
            right: 12,
            bottom: (isDesktopCanvas ? 18 : 84) + bottomInset,
            child: GlassContainer(
              borderRadius: BorderRadius.circular(20),
              child: _BatchActionBar(
                selectedIds: selectedIds,
                posts: filteredPosts,
                isDownloading: _batchDownloading,
                progress: _batchProgress,
                onDownload: () => _batchDownload(filteredPosts, selectedIds),
                onFavorite: () =>
                    _batchFavorite(context, filteredPosts, selectedIds),
                onAddToCollection: () =>
                    _batchAddToCollection(context, filteredPosts, selectedIds),
                onPushHydrus: configuredHydrusServers(ref).isEmpty
                    ? null
                    : () => _batchPushHydrus(
                          context,
                          filteredPosts,
                          selectedIds,
                        ),
                onShare: () => _batchShare(filteredPosts, selectedIds),
                onClear: selectionNotifier.clear,
                paused: batchControl.paused,
                onPauseResume: _toggleBatchPause,
                onCancel: _cancelBatch,
              ),
            ),
          ),
      ],
    );

    return GridKeyboardNavigator(
      itemCount: filteredPosts.length,
      crossAxisCount: effectiveGridCols,
      focusedIndexListenable: _focusedIndex,
      onFocusChanged: (idx) {
        _focusedIndex.value = idx;
        if (showSplit && idx != null && idx < filteredPosts.length) {
          _inspectedPost.value = filteredPosts[idx];
        }
      },
      onActivate: openViewerAt,
      onFavorite: (idx) async {
        if (idx < 0 || idx >= filteredPosts.length) return;
        await togglePostFavorite(context, ref, filteredPosts[idx]);
      },
      onToggleSelect: (idx) {
        if (idx < 0 || idx >= filteredPosts.length) return;
        selectionNotifier.toggle(postKeyOf(filteredPosts[idx]));
      },
      onSelectAll: () => selectionNotifier.selectAll(filteredPosts.map(postKeyOf)),
      onFocusSearch: () => context.push('/search'),
      onRefresh: () =>
          ref.read(booruPageStateProvider.notifier).refresh(),
      onEscape: () {
        if (isSelectionMode) selectionNotifier.clear();
        _inspectedPost.value = null;
      },
      child: MasterDetailScaffold(
        showDetailPane: showSplit,
        selectionListenable: _inspectedPost,
        onDismissDetail: () => _inspectedPost.value = null,
        master: masterPane,
        detailBuilder: (_) => ValueListenableBuilder<PostSummary?>(
        valueListenable: _inspectedPost,
        builder: (ctx, inspected, _) {
          final visibleInspected = inspected != null &&
                  (!blockedRulesByKey.containsKey(postKeyOf(inspected)) ||
                      _revealedBlockedKeys.contains(postKeyOf(inspected)))
              ? inspected
              : null;
          final idx = visibleInspected == null
              ? -1
              : filteredPosts.indexWhere(
                  (p) => postKeyOf(p) == postKeyOf(visibleInspected),
                );
          return PostInspectorPane(
            post: visibleInspected,
            onOpenViewer: visibleInspected == null
                ? null
                : () {
                    if (idx >= 0) {
                      openViewerAt(idx);
                    } else {
                      context.push(
                        '/post/${visibleInspected.id}',
                        extra: <String, dynamic>{
                          'posts': <PostSummary>[visibleInspected],
                          'initialIndex': 0,
                        },
                      );
                    }
                  },
            onClose: visibleInspected == null
                ? null
                : () => _inspectedPost.value = null,
            onTagTap: (tag) {
              selectionNotifier.clear();
              ref.read(booruPageStateProvider.notifier).search(
                    tag,
                    rating: effectiveRatingForServer(
                      settings: ref.read(settingsProvider),
                      preferences: ref
                          .read(userServerRepoProvider)
                          .preferencesOf(
                            ref.read(booruPageStateProvider).serverId,
                          ),
                    ),
                  );
            },
          );
        },
      ),
      ),
    );
  }

  void _toggleBatchPause() {
    ref.read(batchDownloadControlProvider.notifier).togglePause();
  }

  void _cancelBatch() {
    ref.read(batchDownloadControlProvider.notifier).cancel();
  }

  Future<void> _batchDownload(
      List<PostSummary> posts, Set<String> selectedIds) async {
    final selected =
        posts.where((p) => selectedIds.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    final hasVideoOrGif = selected.any(
      (p) =>
          isVideoPost(p) ||
          const <String>{'gif', 'zip', 'mp4', 'webm'}
              .contains(p.fileExt?.toLowerCase()),
    );
    if (!await EntitlementGate.checkBatchDownload(
      context,
      itemCount: selected.length,
      hasVideoOrGif: hasVideoOrGif,
    )) {
      return;
    }
    if (!mounted) return;
    // 同一时间只允许一批：重复点击会并发两批下载同一批文件
    if (_batchDownloading || ref.read(batchDownloadControlProvider).active) {
      return;
    }
    if (!await DownloadNetworkPolicy.allowsDownload()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.downloadWifiOnly)),
        );
      }
      return;
    }

    // 与单个下载（post_viewer._download）共用同一套质量选择逻辑：
    // 解析阶段即占位，防止连点重复触发多批并发下载。
    setState(() => _batchDownloading = true);
    final settings = ref.read(settingsProvider);
    // 需要按需解析的帖子先取所属仓库，避免跨站内容下载到缩略图。
    final repo = ref.read(userServerRepoProvider);
    final urls = <String>[];
    final requestHeaders = <Map<String, String>>[];
    final repositories = <String, BooruRepository?>{};
    try {
      for (final p in selected) {
        final repository = repositories.putIfAbsent(
          p.serverId,
          () => ref.read(mediaRepositoryProvider(p.serverId)),
        );
        // 每条按**自己站点的**画质偏好解析：一批里可能跨站点
        urls.add(await resolveDownloadUrl(
          p,
          repository,
          preferSample:
              downloadQualityFor(settings, repo.preferencesOf(p.serverId)) ==
                  'sample',
        ));
        requestHeaders.add(mediaRequestHeaders(p, repository, urls.last));
      }
      if (!mounted) return;
      final ids = selected.map((p) => p.id).toList();
      final namespaces = selected.map((p) => p.serverId).toList();
      final at = DateTime.now();
      final pendingItems = [
        for (var i = 0; i < urls.length; i++)
          PendingDownload(
            url: urls[i],
            postId: ids[i],
            namespace: i < namespaces.length ? namespaces[i] : '',
            addedAt: at,
            headers: requestHeaders[i],
            filenameTemplate: settings.downloadFilenameTemplate,
            tagSidecar: settings.downloadTagSidecar,
            templateContextJson: downloadTemplateContextFor(
              selected[i],
              siteName: repo.getById(selected[i].serverId)?.name ?? '',
            ).toJson(),
          ),
      ];

      // 先把这一批落盘成「未完成」（OPT §3.3）：中途被杀进程/退出后，下次
      // 启动还能问一句「要继续吗」。落盘失败不影响本次下载。
      try {
        await DownloadQueueStore().add(pendingItems);
      } catch (_) {}

      if (!mounted) return;
      await _runBatchItems(
        items: pendingItems,
        alreadyClaimed: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _batchDownloading = false;
          _batchProgress = null;
        });
      }
    }
  }

  /// 真正跑一批下载并汇报（进度、取消、结果、出队）。
  ///
  /// 抽出来是为了让「恢复上次未完成的下载」复用同一条路径：那条路径的 URL
  /// 是现成的，不需要再解析一遍，但进度/取消/汇报的口径必须一致。
  Future<void> _runBatchItems({
    required List<PendingDownload> items,
    bool alreadyClaimed = false,
  }) async {
    if ((!alreadyClaimed && _batchDownloading) ||
        ref.read(batchDownloadControlProvider).active) {
      if (alreadyClaimed && mounted) {
        setState(() {
          _batchDownloading = false;
          _batchProgress = null;
        });
      }
      return;
    }
    if (!await DownloadNetworkPolicy.allowsDownload()) {
      if (mounted) {
        if (alreadyClaimed) setState(() => _batchDownloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.downloadWifiOnly)),
        );
      }
      return;
    }
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    final repo = ref.read(userServerRepoProvider);
    final cancelToken = CancelToken();
    final control = BatchControl();
    _batchCancelToken = cancelToken;
    _batchControl = control;
    final batchNotifier = ref.read(batchDownloadControlProvider.notifier);
    batchNotifier.begin(
      control: control,
      cancelToken: cancelToken,
    );
    if (!alreadyClaimed) setState(() => _batchDownloading = true);

    final result = await DownloadOrchestrator.runPendingItems(
      items: items,
      downloadPath: settings.downloadPath,
      concurrency: EntitlementGate.effectiveBatchThreads(
        settings.downloadConcurrency,
      ),
      serverRepo: repo,
      defaultFilenameTemplate: settings.downloadFilenameTemplate,
      defaultTagSidecar: settings.downloadTagSidecar,
      cancelToken: cancelToken,
      control: control,
      onItemProgress: (done, total) {
        if (mounted && _batchDownloading) {
          setState(() => _batchProgress = '$done/$total');
        }
      },
      // 限流提示：让用户知道进度为什么不动、以及会自动继续。
      // 批量下载里多个条目可能同时被限流，提示条自带 duration，
      // 后到的会排队而不是叠在一起。
      onRetryWait: (retryIn) {
        if (mounted) showRateLimitNotice(context, retryIn);
      },
    );
    if (identical(_batchCancelToken, cancelToken)) _batchCancelToken = null;
    if (identical(_batchControl, control)) _batchControl = null;
    batchNotifier.clearIf(cancelToken);

    if (mounted) {
      setState(() {
        _batchDownloading = false;
        _batchProgress = null;
      });
    }

    if (mounted) {
      final cancelled = control.isCancelled;
      // 整批都因为相册权限失败时，报数没有意义——直接给可读的授权指引
      final permissionDenied = result.successCount == 0 &&
          result.items.any((i) => i.error == kGalleryPermissionDenied);
      // 挂起超时同理：「成功 0/12」看不出原因，用户不知道重试有用
      final stalled = result.successCount == 0 &&
          result.items.any((i) => i.error == kDownloadStalled);
      // 跳过数与记录失败数要单独说：只报「成功 N/M」会让用户以为失败了
      final extras = <String>[
        if (result.skippedCount > 0)
          '${T.alreadySaved} ${result.skippedCount}${T.countUnit}',
        if (result.warningCount > 0)
          '${T.savedWithoutRecord} ${result.warningCount}${T.countUnit}',
      ];
      final summary = permissionDenied
          ? T.galleryPermissionDenied
          : stalled
              ? T.downloadStalled
              : '${T.downloadedCount} ${result.successCount}/${result.items.length} ${T.ofImages}'
                  '${extras.isEmpty ? '' : '（${extras.join('，')}）'}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(cancelled ? '${T.downloadCancelled}：$summary' : summary),
          duration: Duration(
              seconds:
                  permissionDenied || stalled || extras.isNotEmpty ? 4 : 2),
        ),
      );
    }
  }

  Future<void> _batchFavorite(BuildContext context, List<PostSummary> posts,
      Set<String> selectedIds) async {
    final selected =
        posts.where((p) => selectedIds.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;

    final repo = ref.read(userFavoritesRepoProvider);
    for (final post in selected) {
      if (!repo.isFavorite(post.id, serverId: post.serverId)) {
        await repo.toggle(post.toPost());
      }
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userFavoritesRepoProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${T.addedToFavorites} ${selected.length}')),
    );
  }

  Future<void> _batchAddToCollection(
    BuildContext context,
    List<PostSummary> posts,
    Set<String> selectedIds,
  ) async {
    final selected =
        posts.where((p) => selectedIds.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    final favRepo = ref.read(userFavoritesRepoProvider);
    for (final post in selected) {
      if (!favRepo.isFavorite(post.id, serverId: post.serverId)) {
        await favRepo.toggle(post.toPost());
      }
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userFavoritesRepoProvider);
    await showCollectionPickerSheet(
      context,
      ref,
      posts: selected.map((p) => p.toPost()).toList(growable: false),
    );
  }

  void _batchShare(List<PostSummary> posts, Set<String> selectedIds) {
    final selected =
        posts.where((p) => selectedIds.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;

    final urls = selected.map(permalinkOf).where((u) => u.isNotEmpty).toList();
    if (urls.isEmpty) return;

    Share.share(urls.join('\n'));
  }

  Future<void> _batchPushHydrus(
    BuildContext context,
    List<PostSummary> posts,
    Set<String> selectedIds,
  ) async {
    final selected =
        posts.where((p) => selectedIds.contains(postKeyOf(p))).toList();
    if (selected.isEmpty) return;
    await pushPostsToHydrusBatch(context, ref, selected);
  }
}

class _BatchActionBar extends StatelessWidget {
  const _BatchActionBar({
    required this.selectedIds,
    required this.posts,
    required this.isDownloading,
    required this.onDownload,
    required this.onFavorite,
    required this.onAddToCollection,
    required this.onShare,
    required this.onClear,
    this.onPushHydrus,
    this.progress,
    this.paused = false,
    this.onPauseResume,
    this.onCancel,
  });

  final Set<String> selectedIds;
  final List<PostSummary> posts;
  final bool isDownloading;
  final String? progress;
  final VoidCallback onDownload;
  final VoidCallback onFavorite;
  final VoidCallback onAddToCollection;
  final VoidCallback? onPushHydrus;
  final VoidCallback onShare;
  final VoidCallback onClear;
  final bool paused;
  final VoidCallback? onPauseResume;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    // 外层由 GlassContainer 提供玻璃质感，这里只负责布局
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          IconButton(
            icon: isDownloading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
            tooltip: T.downloadSelected,
            onPressed: isDownloading ? null : onDownload,
          ),
          if (isDownloading && progress != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(progress!, style: const TextStyle(fontSize: 13)),
            ),
          if (isDownloading) ...[
            IconButton(
              icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              tooltip: paused ? T.resumeAction : T.pause,
              onPressed: onPauseResume,
            ),
            IconButton(
              icon: const Icon(Icons.cancel_outlined),
              tooltip: T.cancel,
              onPressed: onCancel,
            ),
          ] else ...[
            IconButton(
              icon: const Icon(Icons.favorite_outline),
              tooltip: T.favoriteSelected,
              onPressed: onFavorite,
            ),
            IconButton(
              icon: const Icon(Icons.collections_bookmark_outlined),
              tooltip: T.collectionAssign,
              onPressed: onAddToCollection,
            ),
            if (onPushHydrus != null)
              IconButton(
                icon: const Icon(Icons.send_rounded),
                tooltip: T.pushBatchToHydrus,
                onPressed: onPushHydrus,
              ),
            IconButton(
              icon: const Icon(Icons.share_outlined),
              tooltip: T.shareSelected,
              onPressed: onShare,
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: T.clearSelection,
              onPressed: onClear,
            ),
          ],
        ],
      ),
    );
  }
}

/// 网络失败后显示离线快照时的提示条。
///
/// 必须显式告诉用户「这是旧列表」：否则会把缓存当成实时内容，以为站点
/// 还在正常更新。重试按钮直接走 refresh，成功后自动消失。
class _OfflineCacheBanner extends StatelessWidget {
  const _OfflineCacheBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Icon(Icons.cloud_off,
                  size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  T.offlineCacheBanner,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                child: Text(T.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cloudflare 挑战活跃时的内联提示条，提供一键打开验证页入口。
class _CloudflareChallengeBanner extends StatelessWidget {
  const _CloudflareChallengeBanner({required this.onVerify});

  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Icon(Icons.shield_outlined,
                  size: 18, color: scheme.onTertiaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  T.cloudflareChallengeBanner,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                ),
              ),
              TextButton(
                onPressed: onVerify,
                child: Text(T.cloudflareVerifyAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
