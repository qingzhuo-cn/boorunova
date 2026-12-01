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

/// 漫画双页对开条目：单页封面/宽幅跨页自动独显，其余两两配对。
class MangaSpread {
  const MangaSpread({
    required this.firstIndex,
    required this.first,
    this.secondIndex,
    this.second,
  });

  final int firstIndex;
  final PostSummary first;
  final int? secondIndex;
  final PostSummary? second;

  bool get isSolo => second == null;

  bool containsPostIndex(int index) =>
      firstIndex == index || secondIndex == index;
}

/// 纯函数：将帖子序列分组为漫画对开页。
///
/// 规则：
/// - 若 [firstPageSolo] 为 true，第 0 页作为封面独立成页；
/// - 宽高比 >= [wideRatioThreshold]（默认 1.25）的横图/跨页自动独立成页，避免被压扁；
/// - 视频与动图帖自动独立成页；
/// - 其余相邻页面两两成对，末尾落单页自动独显。
List<MangaSpread> buildMangaSpreads(
  List<PostSummary> posts, {
  bool firstPageSolo = true,
  double wideRatioThreshold = 1.25,
}) {
  if (posts.isEmpty) return const [];
  final spreads = <MangaSpread>[];
  var i = 0;

  bool isWideOrMedia(PostSummary p) {
    if (isVideoPost(p) || isUgoiraPost(p)) return true;
    final ratio =
        (p.width > 0 && p.height > 0) ? (p.width / p.height) : p.aspectRatio;
    return ratio >= wideRatioThreshold;
  }

  if (firstPageSolo) {
    spreads.add(MangaSpread(firstIndex: 0, first: posts[0]));
    i = 1;
  }

  while (i < posts.length) {
    final current = posts[i];
    if (isWideOrMedia(current) || i + 1 >= posts.length) {
      spreads.add(MangaSpread(firstIndex: i, first: current));
      i += 1;
      continue;
    }
    final next = posts[i + 1];
    if (isWideOrMedia(next)) {
      spreads.add(MangaSpread(firstIndex: i, first: current));
      i += 1;
      continue;
    }
    spreads.add(MangaSpread(
      firstIndex: i,
      first: current,
      secondIndex: i + 1,
      second: next,
    ));
    i += 2;
  }

  return spreads;
}

/// 反向定位：给定帖子下标，返回对应的对开页下标（始终落于合法区间）。
int spreadIndexForPost(List<MangaSpread> spreads, int postIndex) {
  if (spreads.isEmpty) return 0;
  for (var i = 0; i < spreads.length; i++) {
    if (spreads[i].containsPostIndex(postIndex)) return i;
  }
  return postIndex.clamp(0, spreads.length - 1);
}

/// 漫画双页对开阅读器（支持 LTR 欧美漫与 RTL 日漫右翻左）。
class MangaSpreadReader extends ConsumerStatefulWidget {
  const MangaSpreadReader({
    super.key,
    required this.posts,
    required this.currentIndex,
    required this.rtl,
    required this.firstPageSolo,
    required this.onPageIndexChanged,
    this.onTapPost,
    this.onLoadMore,
  });

  final List<PostSummary> posts;
  final int currentIndex;
  final bool rtl;
  final bool firstPageSolo;
  final ValueChanged<int> onPageIndexChanged;
  final ValueChanged<PostSummary>? onTapPost;
  final VoidCallback? onLoadMore;

  @override
  ConsumerState<MangaSpreadReader> createState() => _MangaSpreadReaderState();
}

class _MangaSpreadReaderState extends ConsumerState<MangaSpreadReader> {
  late List<MangaSpread> _spreads;
  late PageController _controller;
  final Map<int, TransformationController> _zoomControllers =
      <int, TransformationController>{};
  Offset? _lastDoubleTapLocal;

  TransformationController _zoomFor(int index) =>
      _zoomControllers.putIfAbsent(index, TransformationController.new);

  void _toggleSpreadDoubleTapZoom(int spreadIndex) {
    final ctrl = _zoomFor(spreadIndex);
    if (ctrl.value.getMaxScaleOnAxis() > 1.05) {
      ctrl.value = Matrix4.identity();
      return;
    }
    const targetScale = 2.0;
    final focal = _lastDoubleTapLocal ?? Offset.zero;
    ctrl.value = Matrix4.identity()
      ..translate(-focal.dx * (targetScale - 1), -focal.dy * (targetScale - 1))
      ..scale(targetScale, targetScale);
  }

  @override
  void initState() {
    super.initState();
    _spreads = buildMangaSpreads(
      widget.posts,
      firstPageSolo: widget.firstPageSolo,
    );
    _controller = PageController(
      initialPage: spreadIndexForPost(_spreads, widget.currentIndex),
    );
  }

  @override
  void didUpdateWidget(covariant MangaSpreadReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.posts, widget.posts) ||
        oldWidget.posts.length != widget.posts.length ||
        oldWidget.firstPageSolo != widget.firstPageSolo) {
      _spreads = buildMangaSpreads(
        widget.posts,
        firstPageSolo: widget.firstPageSolo,
      );
    }
    if (oldWidget.currentIndex != widget.currentIndex && _controller.hasClients) {
      final target = spreadIndexForPost(_spreads, widget.currentIndex);
      final currentSpread = (_controller.page ?? 0).round();
      if (currentSpread != target) {
        _controller.jumpToPage(target);
      }
    }
  }

  @override
  void dispose() {
    for (final ctrl in _zoomControllers.values) {
      ctrl.dispose();
    }
    _zoomControllers.clear();
    _controller.dispose();
    super.dispose();
  }

  Widget _buildPageImage(
    BuildContext context,
    PostSummary post, {
    required double slotWidth,
    required Alignment alignment,
  }) {
    final settings = ref.watch(settingsProvider);
    final prefs = () {
      try {
        return ref.watch(userServerRepoProvider).preferencesOf(post.serverId);
      } catch (_) {
        return null;
      }
    }();
    final preferOriginal = prefs != null
        ? previewQualityFor(settings, prefs) == 'original'
        : settings.previewQuality == 'original';
    final url = previewUrlOf(post, preferOriginal: preferOriginal);
    final effectiveUrl = url.isNotEmpty ? url : post.thumbnailUrl;
    final decodeWidth = imageDecodeWidth(
      logicalWidth: slotWidth,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    final repo = ref.watch(mediaRepositoryProvider(post.serverId));

    final child = url.isEmpty && (post.postUrl?.isNotEmpty ?? false)
        ? ResolvedImage(
            post: post,
            fit: BoxFit.contain,
            cacheWidth: decodeWidth,
          )
        : ExtendedImage.network(
            effectiveUrl,
            headers: mediaRequestHeaders(post, repo, effectiveUrl),
            fit: BoxFit.contain,
            alignment: alignment,
            cache: true,
            cacheWidth: decodeWidth,
            gaplessPlayback: true,
            loadStateChanged: (state) {
              if (state.extendedImageLoadState == LoadState.loading) {
                return const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white70,
                    ),
                  ),
                );
              }
              if (state.extendedImageLoadState == LoadState.failed) {
                return const Center(
                  child: Icon(Icons.broken_image_outlined, color: Colors.white54),
                );
              }
              return state.completedWidget;
            },
          );

    return GestureDetector(
      onTap: widget.onTapPost == null ? null : () => widget.onTapPost!(post),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    return PageView.builder(
      controller: _controller,
      reverse: widget.rtl,
      itemCount: _spreads.length + (widget.onLoadMore != null ? 1 : 0),
      onPageChanged: (spreadIdx) {
        if (spreadIdx >= 0 && spreadIdx < _spreads.length) {
          widget.onPageIndexChanged(_spreads[spreadIdx].firstIndex);
        }
      },
      itemBuilder: (context, index) {
        if (index == _spreads.length) {
          return Center(
            child: OutlinedButton.icon(
              onPressed: widget.onLoadMore,
              icon: const Icon(Icons.expand_more),
              label: Text(T.loadMore),
            ),
          );
        }
        final spread = _spreads[index];
        final zoomCtrl = _zoomFor(index);
        final content = spread.isSolo
            ? Center(
                child: _buildPageImage(
                  context,
                  spread.first,
                  slotWidth: viewportWidth,
                  alignment: Alignment.center,
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildPageImage(
                      context,
                      widget.rtl ? spread.second! : spread.first,
                      slotWidth: viewportWidth * 0.5,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: _buildPageImage(
                      context,
                      widget.rtl ? spread.first : spread.second!,
                      slotWidth: viewportWidth * 0.5,
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                ],
              );
        return GestureDetector(
          onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
          onDoubleTap: () => _toggleSpreadDoubleTapZoom(index),
          child: InteractiveViewer(
            transformationController: zoomCtrl,
            minScale: 1.0,
            maxScale: 4.0,
            child: content,
          ),
        );
      },
    );
  }
}
