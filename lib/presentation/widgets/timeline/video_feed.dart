// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:ui';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shimmer/shimmer.dart';

/// 根据屏幕宽度与用户视频布局偏好决定视频卡片流的列数。
///
/// 与图片站 2–6 列密集瀑布流解耦：横屏 16:9 封面在手机竖屏上最多放 1 列（默认大卡）
/// 或 2 列（双列卡片），避免把 16:9 画面压成细条。
int videoFeedColumns({
  required double screenWidth,
  String layout = 'card',
}) {
  if (screenWidth >= 960) return 3;
  if (screenWidth >= 600) return 2;
  return layout == 'grid' ? 2 : 1;
}

/// 视频站点专属的宽裕卡片流（16:9 封面 + 下方标题/标签/操作区）。
///
/// 相比图片瀑布流：
/// - 更大的卡片宽度与 12–16dp 间距，留白充足、不拥挤；
/// - 收藏与快捷操作移到封面下方卡片底栏，不再遮挡视频缩略图；
/// - 封面右下角仅保留紧凑的 `▶ 时长` 胶囊，保持画面干净。
class VideoFeed extends ConsumerWidget {
  const VideoFeed({
    super.key,
    required this.posts,
    required this.onPostTap,
    this.isLoading = false,
    this.selectionMode = false,
    this.selectedIds = const {},
    this.onSelectionToggle,
    this.onLongPress,
    this.onFavorite,
    this.layout,
    this.captionBuilder,
    this.blockedRulesByKey = const {},
    this.revealedBlockedKeys = const {},
    this.onRevealBlocked,
  });

  final List<PostSummary> posts;
  final void Function(int index) onPostTap;
  final bool isLoading;
  final bool selectionMode;
  final Set<String> selectedIds;
  final void Function(int index)? onSelectionToggle;
  final void Function(int index)? onLongPress;
  final void Function(int index)? onFavorite;

  /// `'card'`（手机单列大图）或 `'grid'`（手机双列卡片）；留空则读全局设置。
  final String? layout;

  /// 可选附加元信息（例如历史页的浏览时间）。
  final Widget Function(int index, PostSummary post)? captionBuilder;
  final Map<String, List<String>> blockedRulesByKey;
  final Set<String> revealedBlockedKeys;
  final void Function(String postKey)? onRevealBlocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final String resolvedLayout = layout ??
        ref.watch(settingsProvider.select((s) => s.videoFeedLayout));
    final columns = videoFeedColumns(
      screenWidth: screenWidth,
      layout: resolvedLayout,
    );
    final compact = columns > 1;
    final mainSpacing = compact ? 12.0 : 16.0;
    final crossSpacing = columns >= 3 ? 14.0 : 10.0;
    final horizontalMargin = compact ? 24.0 : 28.0;
    final cardWidth = ((screenWidth - horizontalMargin) / columns)
        .clamp(120.0, screenWidth);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: cardWidth,
      devicePixelRatio: dpr,
    );

    final placeholderCount = columns * 4;
    final headersByServer = <String, Map<String, String>?>{};
    for (final post in posts) {
      final sid = post.serverId;
      if (sid.isEmpty || headersByServer.containsKey(sid)) continue;
      headersByServer[sid] = safeRepositoryMediaHeaders(
        ref.read(mediaRepositoryProvider(sid)),
      );
    }
    return AppSliverMasonryGrid(
      key: ValueKey(
        'video_${posts.isEmpty ? 'empty' : postKeyOf(posts.first)}|$columns',
      ),
      crossAxisCount: columns,
      mainAxisSpacing: mainSpacing,
      crossAxisSpacing: crossSpacing,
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
            key: ValueKey('v_$key'),
            child: _VideoCard(
              post: post,
              compact: compact,
              decodeWidth: decodeWidth,
              extraHeaders: repoHeaders,
              onTap: () => onPostTap(index),
              onLongPress:
                  onLongPress != null ? () => onLongPress!(index) : null,
              selectionMode: selectionMode,
              isSelected: selectedIds.contains(key),
              onSelectionToggle: onSelectionToggle != null
                  ? () => onSelectionToggle!(index)
                  : null,
              onFavorite: onFavorite != null ? () => onFavorite!(index) : null,
              caption: captionBuilder?.call(index, post),
              blockedRules: blockedRules,
              isRevealed: isRevealed,
              onRevealBlocked: onRevealBlocked != null
                  ? () => onRevealBlocked!(key)
                  : null,
            ),
          );
        }
        return _VideoShimmerCard(compact: compact);
      },
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.post,
    required this.compact,
    required this.decodeWidth,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.isSelected = false,
    this.onSelectionToggle,
    this.onFavorite,
    this.caption,
    this.blockedRules = const [],
    this.isRevealed = false,
    this.onRevealBlocked,
    this.extraHeaders,
  });

  final PostSummary post;
  final bool compact;
  final int decodeWidth;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback? onSelectionToggle;
  final VoidCallback? onFavorite;
  final Widget? caption;
  final List<String> blockedRules;
  final bool isRevealed;
  final VoidCallback? onRevealBlocked;
  final Map<String, String>? extraHeaders;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isBlurredBlocked = blockedRules.isNotEmpty && !isRevealed;
    final effectiveTap = selectionMode
        ? onSelectionToggle
        : (isBlurredBlocked ? (onRevealBlocked ?? onTap) : onTap);
    final title = videoDisplayTitle(post);
    final radius = compact ? AppDimens.radiusM : 14.0;
    final borderColor = isSelected
        ? scheme.primary
        : scheme.outlineVariant.withOpacity(0.45);
    final displayTags = post.tags
        .where((t) => t.trim().isNotEmpty)
        .take(compact ? 2 : 3)
        .map((t) => t.replaceAll('_', ' '))
        .toList(growable: false);
    final coverHeaders = (extraHeaders == null || extraHeaders!.isEmpty)
        ? cloudflareHeadersForUrl(post.thumbnailUrl)
        : <String, String>{
            ...extraHeaders!,
            ...?cloudflareHeadersForUrl(post.thumbnailUrl),
          };
    final coverImage = ExtendedImage.network(
      post.thumbnailUrl,
      headers: coverHeaders,
      fit: BoxFit.cover,
      cache: true,
      cacheWidth: decodeWidth,
      gaplessPlayback: true,
      timeLimit: const Duration(seconds: 8),
      retries: 1,
      loadStateChanged: (state) {
        if (state.extendedImageLoadState == LoadState.loading) {
          return Container(
            color: scheme.surfaceContainerHighest,
          );
        }
        if (state.extendedImageLoadState == LoadState.failed) {
          return Container(
            color: scheme.surfaceContainerHighest,
            child: Center(
              child: Icon(
                Icons.videocam_off_outlined,
                size: compact ? 26 : 34,
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return state.completedWidget;
      },
    );

    return Semantics(
      label: isBlurredBlocked
          ? '${blockedRules.first} · ${T.blacklistTapToReveal}'
          : T.viewPostSemantics(post.id, isVideo: true),
      button: true,
      selected: selectionMode ? isSelected : null,
      onTap: effectiveTap,
      child: Material(
        color: isSelected
            ? scheme.primaryContainer.withOpacity(0.28)
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(
            color: borderColor,
            width: isSelected ? 1.8 : 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: effectiveTap,
          onLongPress: selectionMode || isBlurredBlocked ? null : onLongPress,
          excludeFromSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 16:9 干净封面区：右下角仅展示紧凑播放/时长胶囊，不遮挡主体画面
              Hero(
                tag: selectionMode
                    ? 'post_${post.serverId}_${post.id}_batch'
                    : 'post_${post.serverId}_${post.id}',
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isBlurredBlocked)
                        ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: coverImage,
                        )
                      else
                        coverImage,
                      if (isBlurredBlocked)
                        Container(
                          color: Colors.black.withOpacity(0.58),
                          padding: const EdgeInsets.all(10),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.visibility_off_outlined,
                                color: Colors.white70,
                                size: 22,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                blockedRules.first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                T.blacklistTapToReveal,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Positioned(
                        right: compact ? 6 : 10,
                        bottom: compact ? 6 : 8,
                        child: IgnorePointer(
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 6 : 8,
                              vertical: compact ? 2 : 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.76),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.play_arrow_rounded,
                                  size: compact ? 13 : 15,
                                  color: Colors.white,
                                ),
                                if (post.duration != null &&
                                    post.duration!.isNotEmpty) ...[
                                  const SizedBox(width: 2),
                                  Text(
                                    post.duration!,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: compact ? 10.5 : 11.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (selectionMode)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? scheme.primary
                                  : Colors.black.withOpacity(0.48),
                              border: Border.all(
                                color:
                                    isSelected ? scheme.primary : Colors.white70,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              isSelected
                                  ? Icons.check
                                  : Icons.circle_outlined,
                              size: 15,
                              color: isSelected
                                  ? scheme.onPrimary
                                  : Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // 卡片底栏：标题 + 标签摘要 + 独立操作按钮（告别按钮压在图上的局促感）
              Padding(
                padding: compact
                    ? const EdgeInsets.fromLTRB(9, 8, 6, 8)
                    : const EdgeInsets.fromLTRB(12, 10, 6, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 12.5 : 14.5,
                                fontWeight: FontWeight.w600,
                                height: 1.32,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                        if (!selectionMode && !compact && onLongPress != null)
                          IconButton(
                            icon: Icon(
                              Icons.more_vert,
                              size: 19,
                              color: scheme.onSurfaceVariant,
                            ),
                            tooltip: T.moreActions,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 34,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: onLongPress,
                          ),
                      ],
                    ),
                    SizedBox(height: compact ? 6 : 8),
                    Row(
                      children: [
                        Expanded(
                          child: compact
                              ? _CompactMetaLine(
                                  tags: displayTags,
                                  score: post.score,
                                  caption: caption,
                                )
                              : Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final tag in displayTags)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: scheme.surfaceContainerHighest
                                              .withOpacity(0.75),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          tag,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    if (post.score != 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.thumb_up_outlined,
                                            size: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            T.compactScore(post.score),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (caption != null)
                                      DefaultTextStyle(
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                        child: caption!,
                                      ),
                                  ],
                                ),
                        ),
                        if (!selectionMode && onFavorite != null)
                          _VideoFavoriteButton(
                            post: post,
                            compact: compact,
                            onFavorite: onFavorite!,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactMetaLine extends StatelessWidget {
  const _CompactMetaLine({
    required this.tags,
    required this.score,
    this.caption,
  });

  final List<String> tags;
  final int score;
  final Widget? caption;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final parts = <String>[
      ...tags,
      if (score != 0) '♥ ${T.compactScore(score)}',
    ];
    if (caption != null) {
      return DefaultTextStyle(
        style: TextStyle(fontSize: 11, color: color),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: caption!,
      );
    }
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text(
      parts.join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, color: color),
    );
  }
}

class _VideoFavoriteButton extends ConsumerWidget {
  const _VideoFavoriteButton({
    required this.post,
    required this.compact,
    required this.onFavorite,
  });

  final PostSummary post;
  final bool compact;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFav = ref.watch(
      userFavoritesRepoProvider.select(
        (repo) => repo.isFavorite(post.id, serverId: post.serverId),
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: T.favoriteToggleSemantics(isFav),
      button: true,
      onTap: onFavorite,
      child: IconButton(
        icon: Icon(
          isFav ? Icons.favorite : Icons.favorite_border,
          size: compact ? 18 : 20,
          color: isFav ? Colors.red : scheme.onSurfaceVariant,
        ),
        visualDensity: VisualDensity.compact,
        constraints: BoxConstraints(
          minWidth: compact ? 32 : 36,
          minHeight: compact ? 32 : 36,
        ),
        padding: EdgeInsets.zero,
        onPressed: onFavorite,
      ),
    );
  }
}

class _VideoShimmerCard extends ConsumerWidget {
  const _VideoShimmerCard({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceAnimations = ref.watch(
      settingsProvider.select((settings) => settings.reduceAnimations),
    );
    final scheme = Theme.of(context).colorScheme;
    final radius = compact ? AppDimens.radiusM : 14.0;
    return Shimmer.fromColors(
      enabled: !reduceAnimations,
      baseColor: scheme.surfaceContainerHighest,
      highlightColor: scheme.surfaceContainerLow,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          color: scheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(color: scheme.surfaceContainerHighest),
              ),
              Padding(
                padding: compact
                    ? const EdgeInsets.all(8)
                    : const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: compact ? 12 : 14,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: compact ? 10 : 12,
                      width: compact ? 90 : 160,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
