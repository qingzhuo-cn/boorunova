// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:ui';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shimmer/shimmer.dart';

class Timeline extends ConsumerWidget {
  const Timeline({
    super.key,
    required this.posts,
    required this.onPostTap,
    this.isLoading = false,
    this.selectionMode = false,
    this.selectedIds = const {},
    this.onSelectionToggle,
    this.onLongPress,
    this.crossAxisCount,
    this.onFavorite,
    this.enablePeekPreview = false,
    this.captionBuilder,
    this.blockedRulesByKey = const {},
    this.revealedBlockedKeys = const {},
    this.onRevealBlocked,
    this.focusedIndexListenable,
    this.onSecondaryTap,
  });

  final List<PostSummary> posts;
  final void Function(int index) onPostTap;
  final bool isLoading;
  final bool selectionMode;
  final Set<String> selectedIds;
  final void Function(int index)? onSelectionToggle;
  final void Function(int index)? onLongPress;
  final int? crossAxisCount;
  final void Function(int index)? onFavorite;

  /// 长按浮起放大镜预览（非多选模式下生效）。
  final bool enablePeekPreview;

  /// 每块瓦片左下角的附加小字（历史页用它显示浏览时间/评级）。
  final Widget Function(int index, PostSummary post)? captionBuilder;

  /// 毛玻璃折叠模式：每个被黑名单命中的帖子对应的命中规则列表。
  final Map<String, List<String>> blockedRulesByKey;

  /// 用户已在当前会话点开查看的屏蔽帖键集合。
  final Set<String> revealedBlockedKeys;

  /// 点击毛玻璃遮罩时触发的「单次查看」回调。
  final void Function(String postKey)? onRevealBlocked;

  /// 键盘导航焦点下标（仅对应瓦片局部重绘高对比度边框，不重建整个网格）。
  final ValueListenable<int?>? focusedIndexListenable;

  /// 桌面端鼠标右键快捷菜单回调。
  final void Function(int index, Offset globalPosition)? onSecondaryTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screenWidth = MediaQuery.of(context).size.width;
    // 窄屏严格遵循用户列数设置，平板 / 折叠屏宽屏自动平滑增列。
    final axisCount = crossAxisCount ??
        responsiveGridColumns(
          userColumns: ref.watch(settingsProvider.select((s) => s.gridColumns)),
          contentWidth: screenWidth,
        );
    final gridLongPressAction = ref.watch(
      settingsProvider.select((s) => s.gridLongPressAction),
    );
    // 按实际显示宽度解码缩略图：物理像素 = 逻辑宽度 × DPR，防 OOM 且不糊
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final decodeWidth = imageDecodeWidth(
      logicalWidth: screenWidth / axisCount,
      devicePixelRatio: dpr,
    );

    final placeholderCount =
        axisCount * ((MediaQuery.sizeOf(context).height / 120).ceil() + 2);
    final headersByServer = <String, Map<String, String>?>{};
    for (final post in posts) {
      final sid = post.serverId;
      if (sid.isEmpty || headersByServer.containsKey(sid)) continue;
      headersByServer[sid] = safeRepositoryMediaHeaders(
        ref.read(mediaRepositoryProvider(sid)),
      );
    }
    final desktopSpacing = DesktopFileActions.isDesktop ? 10.0 : 5.0;
    return AppSliverMasonryGrid(
      key: ValueKey(
        '${posts.isEmpty ? 'empty' : postKeyOf(posts.first)}|$axisCount',
      ),
      crossAxisCount: axisCount,
      mainAxisSpacing: desktopSpacing,
      crossAxisSpacing: desktopSpacing,
      childCount: posts.length + (isLoading ? placeholderCount : 0),
      itemBuilder: (context, index) {
        if (index < posts.length) {
          final post = posts[index];
          final key = postKeyOf(post);
          final blockedRules = blockedRulesByKey[key] ?? const <String>[];
          final isRevealed = revealedBlockedKeys.contains(key);
          final repoHeaders =
              post.serverId.isEmpty ? null : headersByServer[post.serverId];
          return KeyedSubtree(
            // 身份跟内容走：Sliver 按 index 复用元素，黑名单增删导致
            // filteredPosts 位移而列表长度不变时，同一 index 会换绑到另一个
            // 帖子；配合 gaplessPlayback，用户会一直看到上一个帖子已解码的帧
            // （点进去是 B，看到的是 A）。挂 key 后 index 换帖即重建元素。
            key: ValueKey(key),
            child: _DesktopHoverCard(
              borderRadius: DesktopFileActions.isDesktop ? 10 : 8,
              child: _PostTile(
                post: post,
                decodeWidth: decodeWidth,
                extraHeaders: repoHeaders,
                onTap: () => onPostTap(index),
                enablePeekPreview: enablePeekPreview,
                onLongPress:
                    onLongPress != null ? () => onLongPress!(index) : null,
                selectionMode: selectionMode,
                isSelected: selectedIds.contains(key),
                onSelectionToggle: onSelectionToggle != null
                    ? () => onSelectionToggle!(index)
                    : null,
                onFavorite:
                    onFavorite != null ? () => onFavorite!(index) : null,
                caption: captionBuilder?.call(index, post),
                gridLongPressAction: gridLongPressAction,
                blockedRules: blockedRules,
                isRevealed: isRevealed,
                onRevealBlocked: onRevealBlocked != null
                    ? () => onRevealBlocked!(key)
                    : null,
                tileIndex: index,
                focusedIndexListenable: focusedIndexListenable,
                onSecondaryTap: onSecondaryTap != null
                    ? (pos) => onSecondaryTap!(index, pos)
                    : null,
              ),
            ),
          );
        }
        return _ShimmerTile(index: index);
      },
    );
  }
}

class _PostTile extends StatelessWidget {
  const _PostTile({
    required this.post,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.isSelected = false,
    this.onSelectionToggle,
    this.onFavorite,
    this.enablePeekPreview = false,
    this.decodeWidth = 360,
    this.caption,
    this.gridLongPressAction = 'menu',
    this.blockedRules = const [],
    this.isRevealed = false,
    this.onRevealBlocked,
    this.extraHeaders,
    this.tileIndex = -1,
    this.focusedIndexListenable,
    this.onSecondaryTap,
  });

  final PostSummary post;
  final int decodeWidth;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback? onSelectionToggle;
  final VoidCallback? onFavorite;
  final bool enablePeekPreview;
  final Widget? caption;

  /// 网格长按动作：`menu` 快捷菜单 / `peek` 速览 / `none` 无。
  final String gridLongPressAction;
  final List<String> blockedRules;
  final bool isRevealed;
  final VoidCallback? onRevealBlocked;
  final Map<String, String>? extraHeaders;
  final int tileIndex;
  final ValueListenable<int?>? focusedIndexListenable;
  final ValueChanged<Offset>? onSecondaryTap;

  void _showPeekPreview(BuildContext context) {
    final url = previewUrlOf(post, preferOriginal: false);
    if (url.isEmpty) return;
    final headers = <String, String>{
      ...?extraHeaders,
      if (permalinkOf(post).isNotEmpty) 'Referer': permalinkOf(post),
      ...?cloudflareHeadersForUrl(url),
    };
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withOpacity(0.7),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogCtx, _, __) {
        return _PeekPreviewOverlay(
          heroTag: 'post_${post.serverId}_${post.id}',
          url: url,
          headers: headers.isEmpty ? null : headers,
          onDismiss: () => Navigator.of(dialogCtx).pop(),
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: curved, child: child),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = isVideoPost(post);
    final isBlurredBlocked = blockedRules.isNotEmpty && !isRevealed;
    final showMeta =
        !isBlurredBlocked && (isVideo || post.score != 0 || caption != null);
    final effectiveTap = selectionMode
        ? onSelectionToggle
        : (isBlurredBlocked ? (onRevealBlocked ?? onTap) : onTap);
    final resolvedLongPress = isBlurredBlocked
        ? null
        : resolveGridLongPressAction(
            action: gridLongPressAction,
            selectionMode: selectionMode,
            menu: onLongPress,
            peek: enablePeekPreview ? () => _showPeekPreview(context) : null,
          );
    // 坏数据兜底（覆盖所有引擎）：aspectRatio <= 0 / NaN / 无穷会让
    // AspectRatio 直接抛断言，挂掉整页；各 parser 只挡住 height 不挡 width。
    final rawAspect = post.aspectRatio;
    final aspectRatio = rawAspect > 0 && rawAspect.isFinite ? rawAspect : 1.0;
    // 无障碍（OPT §5.2）：瓦片此前对读屏用户只是一张图——既没有「可以点开」
    // 的按钮角色，也没有任何文本。这里补上标签与角色；批量选择模式下还要把
    // 「选中/未选中」播报出来，否则勾选状态对读屏用户完全不可见。
    final thumbHeaders = (extraHeaders == null || extraHeaders!.isEmpty)
        ? cloudflareHeadersForUrl(post.thumbnailUrl)
        : <String, String>{
            ...extraHeaders!,
            ...?cloudflareHeadersForUrl(post.thumbnailUrl),
          };
    final imageWidget = ExtendedImage.network(
      post.thumbnailUrl,
      headers: thumbHeaders,
      fit: BoxFit.cover,
      cache: true,
      cacheWidth: decodeWidth,
      gaplessPlayback: true,
      // 挂起连接（TCP 建好但服务端不回数据）不会自己判失败：
      // 没有 timeLimit 时 shimmer 会一直转下去。8 秒对齐侧栏
      // 头图的口径，再给一次有限重试。
      timeLimit: const Duration(seconds: 8),
      retries: 1,
      loadStateChanged: (state) {
        if (state.extendedImageLoadState == LoadState.loading) {
          return const _ShimmerTile();
        }
        if (state.extendedImageLoadState == LoadState.failed) {
          return Container(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const Center(
                child: Icon(Icons.broken_image_outlined, size: 24)),
          );
        }
        return _SmoothImageReveal(
          animate: !state.wasSynchronouslyLoaded,
          child: state.completedWidget,
        );
      },
    );
    return Semantics(
      label: isBlurredBlocked
          ? '${blockedRules.first} · ${T.blacklistTapToReveal}'
          : T.viewPostSemantics(post.id, isVideo: isVideo),
      button: true,
      selected: selectionMode ? isSelected : null,
      // 读屏的「双击激活」必须落到同一个动作上：只给标签不给 onTap 的话，
      // TalkBack 用户听得见「按钮」却点不动（手势在 GestureDetector 里，
      // 而读屏走的是语义动作，不经过手势竞技场）。
      onTap: effectiveTap,
      child: GestureDetector(
        onTap: effectiveTap,
        onSecondaryTapUp: onSecondaryTap == null
            ? null
            : (details) => onSecondaryTap!(details.globalPosition),
        // 手势节点自己也会生成一个语义节点（无标签的「按钮」）→ 与上面的
        // Semantics 重复播报同一个「打开帖子」动作。排除它的语义，只留一个。
        excludeFromSemantics: true,
        // 显式长按回调优先：它是调用方给的「快捷菜单 / 多选」入口；速览只在
        // 没有回调时兜底。此前速览无条件抢占，导致调用方传入的长按永远不触发
        // ——首页的多选/批量操作因此整块不可达。
        onLongPress: resolvedLongPress,
        child: Hero(
          tag: selectionMode
              ? 'post_${post.serverId}_${post.id}_batch'
              : 'post_${post.serverId}_${post.id}',
          child: ClipRRect(
            borderRadius:
                BorderRadius.circular(DesktopFileActions.isDesktop ? 10 : 8),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isBlurredBlocked)
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: imageWidget,
                    )
                  else
                    imageWidget,
                  if (focusedIndexListenable != null)
                    ValueListenableBuilder<int?>(
                      valueListenable: focusedIndexListenable!,
                      builder: (ctx, focusedIdx, _) {
                        if (focusedIdx != tileIndex) {
                          return const SizedBox.shrink();
                        }
                        return IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Theme.of(ctx).colorScheme.primary,
                                width: 2.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  if (isBlurredBlocked)
                    _BlockedBlurOverlay(ruleLabel: blockedRules.first),
                  if (showMeta)
                    // 底部渐变 + 元信息徽章：评分 / 视频标识（不拦截点击）
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(6, 14, 6, 3),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black54],
                            ),
                          ),
                          child: Row(
                            children: [
                              if (isVideo)
                                const Icon(Icons.play_circle_fill,
                                    size: 14, color: Colors.white70),
                              // 视频站给得出时长（`05:12`）：显示出来，用户不必点开
                              // 才知道多长。此前这个值被塞在 uploader 里、无人消费。
                              if (isVideo &&
                                  (post.duration?.isNotEmpty ?? false))
                                Padding(
                                  padding: const EdgeInsets.only(left: 3),
                                  child: Text(
                                    post.duration!,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      height: 1.2,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              if (caption != null)
                                Flexible(
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: DefaultTextStyle(
                                      style: const TextStyle(
                                        fontSize: AppDimens.fontXS,
                                        height: 1.2,
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      child: caption!,
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              if (post.score != 0)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.thumb_up,
                                        size: 10, color: Colors.white70),
                                    const SizedBox(width: 3),
                                    Text(
                                      T.compactScore(post.score),
                                      style: const TextStyle(
                                        fontSize: AppDimens.fontXS,
                                        height: 1.2,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (!selectionMode && !isBlurredBlocked && onFavorite != null)
                    Positioned(
                      top: 0,
                      right: 0,
                      // 收藏按钮此前是个**没有标签**的可点节点：读屏只会念「按钮」，
                      // 用户不知道它是干什么的（OPT §5.2）。它必须独立成节点，
                      // 不能并进「打开帖子」那一个——两个动作不能被合成一句话。
                      child: Consumer(
                        builder: (context, ref, _) {
                          // select 精确订阅：只在该帖收藏状态翻转时重建此图标，
                          // 其余 tile 的收藏变化不再触发整屏重建
                          final isFav = ref.watch(
                            userFavoritesRepoProvider.select(
                              (repo) => repo.isFavorite(post.id,
                                  serverId: post.serverId),
                            ),
                          );
                          return Semantics(
                            label: T.favoriteToggleSemantics(isFav),
                            button: true,
                            onTap: onFavorite,
                            child: GestureDetector(
                              onTap: onFavorite,
                              excludeFromSemantics: true,
                              // 外层透明内边距保持约 40dp 触控区，视觉气泡收敛为轻巧 24dp 避免遮挡小图
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.32),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isFav
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    size: 14,
                                    color: isFav ? Colors.red : Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (selectionMode)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSelected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.black.withOpacity(0.4),
                            border: Border.all(
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white60,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            isSelected ? Icons.check : Icons.circle_outlined,
                            size: 16,
                            color: isSelected
                                ? Theme.of(context).colorScheme.onPrimary
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  if (isSelected)
                    Container(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withOpacity(0.15),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BlockedBlurOverlay extends StatelessWidget {
  const _BlockedBlurOverlay({required this.ruleLabel});

  final String ruleLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withOpacity(0.58),
      padding: const EdgeInsets.all(8),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.visibility_off_outlined,
            color: Colors.white70,
            size: 20,
          ),
          const SizedBox(height: 4),
          Text(
            ruleLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            T.blacklistTapToReveal,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 9.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 长按速览浮层：圆角大图 + 松手即关。
class _PeekPreviewOverlay extends StatelessWidget {
  const _PeekPreviewOverlay({
    required this.heroTag,
    required this.url,
    required this.onDismiss,
    this.headers,
  });

  final String heroTag;
  final String url;
  final Map<String, String>? headers;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final decodeWidth = imageDecodeWidth(
      logicalWidth: size.width * 0.85,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    return GestureDetector(
      onTap: onDismiss,
      onLongPressEnd: (_) => onDismiss(),
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: Hero(
            tag: heroTag,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: size.width * 0.85,
                  maxHeight: size.height * 0.7,
                ),
                child: ExtendedImage.network(
                  url,
                  headers: headers ?? cloudflareHeadersForUrl(url),
                  fit: BoxFit.contain,
                  cache: true,
                  cacheWidth: decodeWidth,
                  loadStateChanged: (state) {
                    if (state.extendedImageLoadState == LoadState.loading) {
                      return Container(
                        width: 200,
                        height: 260,
                        color: Colors.black54,
                        child: const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                      );
                    }
                    if (state.extendedImageLoadState == LoadState.failed) {
                      return Container(
                        width: 200,
                        height: 260,
                        color: Colors.black54,
                        child: const Center(
                          child: Icon(Icons.broken_image_outlined,
                              color: Colors.white54, size: 40),
                        ),
                      );
                    }
                    return _SmoothImageReveal(
          animate: !state.wasSynchronouslyLoaded,
          child: state.completedWidget,
        );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 网格长按动作解析（OPT B3）：菜单 / 速览 / 无。
///
/// 启动时早于设置加载、或未来出现未知值时，`menu` 是安全默认——
/// 不能因为一个坏设置值把快捷菜单整块变成不可用。
VoidCallback? resolveGridLongPressAction({
  required String action,
  required bool selectionMode,
  VoidCallback? menu,
  VoidCallback? peek,
}) {
  if (selectionMode) return null;
  switch (action) {
    case 'none':
      return null;
    case 'peek':
      return peek;
    default:
      return menu ?? peek;
  }
}

class _ShimmerTile extends ConsumerWidget {
  const _ShimmerTile({this.index = 0});

  final int index;

  // 固定轮换高度（按 index），避免每次重建随机变化导致瀑布流抖动
  static const _heights = [120.0, 160.0, 140.0, 180.0, 100.0, 200.0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final height = _heights[index % _heights.length];
    final reduceAnimations = ref.watch(
      settingsProvider.select((settings) => settings.reduceAnimations),
    );

    return Shimmer.fromColors(
      enabled: !reduceAnimations,
      baseColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      highlightColor: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(
            DesktopFileActions.isDesktop ? 10 : AppDimens.radiusS,
          ),
        ),
      ),
    );
  }
}

/// 图片异步解码完成时的丝滑淡入包装：同步命中内存缓存时直接 1.0 无闪烁。
class _SmoothImageReveal extends StatelessWidget {
  const _SmoothImageReveal({
    required this.animate,
    required this.child,
  });

  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 210),
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
      builder: (_, opacity, c) => Opacity(opacity: opacity, child: c),
      child: child,
    );
  }
}

/// 桌面端瀑布流卡片悬停微动效：
/// - 移动端零开销直接透传 [child]；
/// - 桌面端在鼠标悬停时呈现手型光标、1.016× 轻盈浮起、柔光阴影与强调色微边框。
class _DesktopHoverCard extends StatefulWidget {
  const _DesktopHoverCard({
    required this.borderRadius,
    required this.child,
  });

  final double borderRadius;
  final Widget child;

  @override
  State<_DesktopHoverCard> createState() => _DesktopHoverCardState();
}

class _DesktopHoverCardState extends State<_DesktopHoverCard> {
  static const Curve _silkyCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (!DesktopFileActions.isDesktop) return widget.child;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(widget.borderRadius);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: AnimatedScale(
        scale: _hovered ? 1.016 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: _silkyCurve,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: _silkyCurve,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(dark ? 0.38 : 0.16),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : const [],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: _hovered
                  ? scheme.primary.withOpacity(0.65)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
