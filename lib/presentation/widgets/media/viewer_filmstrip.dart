// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 查看器底部缩略图胶片条（Filmstrip Scrubber）：一键快跳任意页，当前页自动居中高亮。
class ViewerFilmstrip extends ConsumerStatefulWidget {
  const ViewerFilmstrip({
    super.key,
    required this.posts,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<PostSummary> posts;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  ConsumerState<ViewerFilmstrip> createState() => _ViewerFilmstripState();
}

class _ViewerFilmstripState extends ConsumerState<ViewerFilmstrip> {
  static const double _itemWidth = 44.0;
  static const double _itemSpacing = 6.0;
  static const double _itemExtent = _itemWidth + _itemSpacing;

  final ScrollController _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerOn(widget.currentIndex, animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant ViewerFilmstrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _centerOn(widget.currentIndex, animate: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _centerOn(int index, {required bool animate}) {
    if (!_controller.hasClients || !mounted) return;
    final viewport = _controller.position.viewportDimension;
    final raw = index * _itemExtent - (viewport - _itemWidth) * 0.5;
    final target = raw.clamp(0.0, _controller.position.maxScrollExtent);
    if (animate) {
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _controller.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.posts.length <= 1) return const SizedBox.shrink();
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(vertical: 5),
      color: Colors.black.withOpacity(0.58),
      child: ListView.builder(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: widget.posts.length,
        itemExtent: _itemExtent,
        itemBuilder: (context, index) {
          final post = widget.posts[index];
          final active = index == widget.currentIndex;
          final thumbUrl = post.thumbnailUrl.isNotEmpty
              ? post.thumbnailUrl
              : previewUrlOf(post, preferOriginal: false);
          final repo = ref.watch(mediaRepositoryProvider(post.serverId));
          final isVideo = isVideoPost(post);
          final isUgoira = isUgoiraPost(post);

          return Padding(
            padding: const EdgeInsets.only(right: _itemSpacing),
            child: GestureDetector(
              onTap: () => widget.onSelect(index),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: active ? primary : Colors.white24,
                    width: active ? 2.2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumbUrl.isNotEmpty)
                      ExtendedImage.network(
                        thumbUrl,
                        headers: mediaRequestHeaders(post, repo, thumbUrl),
                        fit: BoxFit.cover,
                        cache: true,
                        cacheWidth: 120,
                        loadStateChanged: (state) {
                          if (state.extendedImageLoadState == LoadState.failed) {
                            return const ColoredBox(
                              color: Colors.white12,
                              child: Icon(
                                Icons.image_outlined,
                                size: 16,
                                color: Colors.white38,
                              ),
                            );
                          }
                          return state.completedWidget;
                        },
                      )
                    else
                      const ColoredBox(color: Colors.white12),
                    if (isVideo || isUgoira)
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.all(1.5),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Icon(
                            isVideo
                                ? Icons.play_arrow_rounded
                                : Icons.gif_rounded,
                            size: 11,
                            color: Colors.white,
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
    );
  }
}
