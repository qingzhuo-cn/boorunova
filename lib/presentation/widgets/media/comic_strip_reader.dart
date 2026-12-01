// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/widgets/media/resolved_image.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 纵向连续条漫阅读器（Webtoon / Comic Strip）。
///
/// 针对长篇条漫与图集优化：
/// - `ListView.builder` 按需构建视口内页面，配合 `cacheWidth` 解码限幅避免长图集 OOM；
/// - 外层包裹单个 `InteractiveViewer`，仅在双指放大超过 `1.05x` 时锁定列表滚动，
///   未放大时原生丝滑纵滑无手势冲突；
/// - 随滚动近似回报当前可见页号，并同步驱动图集进度保存。
class ComicStripReader extends ConsumerStatefulWidget {
  const ComicStripReader({
    super.key,
    required this.posts,
    required this.currentIndex,
    required this.gap,
    required this.onPageIndexChanged,
    this.onTapPost,
    this.onLoadMore,
  });

  final List<PostSummary> posts;
  final int currentIndex;
  final double gap;
  final ValueChanged<int> onPageIndexChanged;
  final ValueChanged<PostSummary>? onTapPost;
  final VoidCallback? onLoadMore;

  @override
  ConsumerState<ComicStripReader> createState() => _ComicStripReaderState();
}

/// 纯函数：估算条漫单页高度（放宽至 0.08–4.0 比例区间，避免超长纵漫高度错估）。
double comicStripEstimatedHeight(PostSummary post, double width) {
  final ratio = (post.width > 0 && post.height > 0)
      ? (post.width / post.height)
      : post.aspectRatio;
  final safeRatio = ratio.clamp(0.08, 4.0);
  return width / safeRatio;
}

class _ComicStripReaderState extends ConsumerState<ComicStripReader> {
  final ScrollController _scrollController = ScrollController();
  final TransformationController _zoomController = TransformationController();
  bool _isZoomed = false;
  int _lastReportedIndex = 0;
  Offset? _lastDoubleTapLocal;

  @override
  void initState() {
    super.initState();
    _lastReportedIndex = widget.currentIndex;
    _zoomController.addListener(_onZoomChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpToPostIndex(widget.currentIndex);
    });
  }

  @override
  void didUpdateWidget(covariant ComicStripReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex &&
        widget.currentIndex != _lastReportedIndex) {
      _lastReportedIndex = widget.currentIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToPostIndex(widget.currentIndex);
      });
    }
  }

  @override
  void dispose() {
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onZoomChanged() {
    final zoomed = _zoomController.value.getMaxScaleOnAxis() > 1.05;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _zoomController.value = Matrix4.identity();
      return;
    }
    const targetScale = 2.0;
    final focal = _lastDoubleTapLocal ?? Offset.zero;
    final next = Matrix4.identity()
      ..translate(-focal.dx * (targetScale - 1), -focal.dy * (targetScale - 1))
      ..scale(targetScale, targetScale);
    _zoomController.value = next;
  }

  double _estimatedHeightFor(PostSummary post, double width) =>
      comicStripEstimatedHeight(post, width);

  void _jumpToPostIndex(int index) {
    if (!_scrollController.hasClients || !mounted || widget.posts.isEmpty) return;
    final width = MediaQuery.sizeOf(context).width;
    var offset = 0.0;
    final target = index.clamp(0, widget.posts.length - 1);
    for (var i = 0; i < target; i++) {
      offset += _estimatedHeightFor(widget.posts[i], width) + widget.gap;
    }
    final maxExtent = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(offset.clamp(0.0, maxExtent));
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical || widget.posts.isEmpty) {
      return false;
    }
    final width = MediaQuery.sizeOf(context).width;
    final targetOffset = notification.metrics.pixels +
        notification.metrics.viewportDimension * 0.35;
    var acc = 0.0;
    var resolved = widget.posts.length - 1;
    for (var i = 0; i < widget.posts.length; i++) {
      acc += _estimatedHeightFor(widget.posts[i], width) + widget.gap;
      if (acc >= targetOffset) {
        resolved = i;
        break;
      }
    }
    if (resolved != _lastReportedIndex) {
      _lastReportedIndex = resolved;
      widget.onPageIndexChanged(resolved);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final settings = ref.watch(settingsProvider);
    final decodeWidth = imageDecodeWidth(
      logicalWidth: viewportWidth,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );

    return GestureDetector(
      onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _zoomController,
        minScale: 1.0,
        maxScale: 3.5,
        panEnabled: _isZoomed,
        child: NotificationListener<ScrollNotification>(
        onNotification: _handleScroll,
        child: ListView.builder(
          controller: _scrollController,
          physics: _isZoomed
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight,
            bottom: MediaQuery.paddingOf(context).bottom + 96,
          ),
          itemCount: widget.posts.length + (widget.onLoadMore != null ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == widget.posts.length) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: OutlinedButton.icon(
                    onPressed: widget.onLoadMore,
                    icon: const Icon(Icons.expand_more),
                    label: Text(T.loadMore),
                  ),
                ),
              );
            }
            final post = widget.posts[index];
            final prefs = () {
              try {
                return ref
                    .watch(userServerRepoProvider)
                    .preferencesOf(post.serverId);
              } catch (_) {
                return null;
              }
            }();
            final preferOriginal = prefs != null
                ? previewQualityFor(settings, prefs) == 'original'
                : settings.previewQuality == 'original';
            final url = previewUrlOf(post, preferOriginal: preferOriginal);
            final effectiveUrl = url.isNotEmpty ? url : post.thumbnailUrl;
            final repo = ref.watch(mediaRepositoryProvider(post.serverId));
            final height = _estimatedHeightFor(post, viewportWidth);

            return Padding(
              padding: EdgeInsets.only(bottom: widget.gap),
              child: GestureDetector(
                onTap: widget.onTapPost == null
                    ? null
                    : () => widget.onTapPost!(post),
                child: SizedBox(
                  width: viewportWidth,
                  height: height,
                  child: url.isEmpty && (post.postUrl?.isNotEmpty ?? false)
                      ? ResolvedImage(
                          post: post,
                          fit: BoxFit.contain,
                          cacheWidth: decodeWidth,
                        )
                      : ExtendedImage.network(
                          effectiveUrl,
                          headers:
                              mediaRequestHeaders(post, repo, effectiveUrl),
                          fit: BoxFit.contain,
                          width: viewportWidth,
                          cache: true,
                          cacheWidth: decodeWidth,
                          gaplessPlayback: true,
                          loadStateChanged: (state) {
                            if (state.extendedImageLoadState ==
                                LoadState.loading) {
                              return const Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white54,
                                  ),
                                ),
                              );
                            }
                            if (state.extendedImageLoadState ==
                                LoadState.failed) {
                              return const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: Colors.white54,
                                ),
                              );
                            }
                            return state.completedWidget;
                          },
                        ),
                ),
              ),
            );
          },
        ),
      ),
    ),
    );
  }
}
