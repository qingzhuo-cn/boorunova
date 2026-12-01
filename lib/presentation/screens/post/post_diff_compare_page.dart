// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 两张差分或跨站镜像作品的元数据与标签差异。
class PostMetadataDiff {
  const PostMetadataDiff({
    required this.leftPixels,
    required this.rightPixels,
    required this.pixelDeltaPercent,
    required this.addedTags,
    required this.removedTags,
    required this.sharedCount,
  });

  final int leftPixels;
  final int rightPixels;

  /// 右图相对左图的像素量变化百分比（正值代表右图分辨率更高）。
  final double pixelDeltaPercent;
  final List<String> addedTags;
  final List<String> removedTags;
  final int sharedCount;
}

/// 纯函数计算两张作品的像素分辨率与标签差异。
PostMetadataDiff computePostDiff(PostSummary left, PostSummary right) {
  final leftPx = left.width * left.height;
  final rightPx = right.width * right.height;
  final deltaPct = leftPx > 0 ? ((rightPx - leftPx) / leftPx) * 100.0 : 0.0;

  final leftSet = left.tags.map((t) => t.trim().toLowerCase()).where((t) => t.isNotEmpty).toSet();
  final rightSet = right.tags.map((t) => t.trim().toLowerCase()).where((t) => t.isNotEmpty).toSet();

  final added = rightSet.difference(leftSet).toList()..sort();
  final removed = leftSet.difference(rightSet).toList()..sort();
  final shared = leftSet.intersection(rightSet).length;

  return PostMetadataDiff(
    leftPixels: leftPx,
    rightPixels: rightPx,
    pixelDeltaPercent: deltaPct,
    addedTags: added,
    removedTags: removed,
    sharedCount: shared,
  );
}

enum _CompareMode { wipe, sideBySide }

/// 作品差分 / 跨站镜像对比工作台：支持拉幕滑动对比、并排同步缩放以及像素/标签差异摘要。
class PostDiffComparePage extends ConsumerStatefulWidget {
  const PostDiffComparePage({
    super.key,
    required this.posts,
    this.initialLeftIndex = 0,
    this.initialRightIndex = 1,
  });

  final List<PostSummary> posts;
  final int initialLeftIndex;
  final int initialRightIndex;

  @override
  ConsumerState<PostDiffComparePage> createState() =>
      _PostDiffComparePageState();
}

class _PostDiffComparePageState extends ConsumerState<PostDiffComparePage> {
  late int _leftIndex;
  late int _rightIndex;
  _CompareMode _mode = _CompareMode.wipe;
  double _wipePosition = 0.5;
  final TransformationController _syncZoomController =
      TransformationController();

  @override
  void initState() {
    super.initState();
    final maxIdx = widget.posts.isEmpty ? 0 : widget.posts.length - 1;
    _leftIndex = widget.initialLeftIndex.clamp(0, maxIdx);
    _rightIndex = widget.initialRightIndex.clamp(0, maxIdx);
  }

  @override
  void dispose() {
    _syncZoomController.dispose();
    super.dispose();
  }

  Widget _buildImage(PostSummary post, {required double paneLogicalWidth}) {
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
    final repo = ref.watch(mediaRepositoryProvider(post.serverId));
    final decodeWidth = imageDecodeWidth(
      logicalWidth: paneLogicalWidth,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      scale: 2,
    );
    return ExtendedImage.network(
      effectiveUrl,
      headers: mediaRequestHeaders(post, repo, effectiveUrl),
      fit: BoxFit.contain,
      cache: true,
      cacheWidth: decodeWidth,
      gaplessPlayback: true,
      loadStateChanged: (state) {
        if (state.extendedImageLoadState == LoadState.failed) {
          return const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.white54),
          );
        }
        return state.completedWidget;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.posts.length < 2) {
      return Scaffold(
        appBar: AppBar(title: Text(T.compareVariantsTitle)),
        body: Center(child: Text(T.compareNeedTwoPosts)),
      );
    }

    final left = widget.posts[_leftIndex];
    final right = widget.posts[_rightIndex];
    final diff = computePostDiff(left, right);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(T.compareVariantsTitle),
        actions: [
          IconButton(
            tooltip: T.compareSwapSides,
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () => setState(() {
              final tmp = _leftIndex;
              _leftIndex = _rightIndex;
              _rightIndex = tmp;
            }),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<_CompareMode>(
                    segments: [
                      ButtonSegment(
                        value: _CompareMode.wipe,
                        icon: const Icon(Icons.compare_rounded, size: 16),
                        label: Text(T.compareModeWipe),
                      ),
                      ButtonSegment(
                        value: _CompareMode.sideBySide,
                        icon: const Icon(Icons.view_column_rounded, size: 16),
                        label: Text(T.compareModeSideBySide),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (sel) =>
                        setState(() => _mode = sel.first),
                  ),
                ),
              ],
            ),
          ),
          if (widget.posts.length > 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _leftIndex,
                      dropdownColor: Colors.grey.shade900,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (var i = 0; i < widget.posts.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              'A #${widget.posts[i].id} (${widget.posts[i].width}×${widget.posts[i].height})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _leftIndex = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _rightIndex,
                      dropdownColor: Colors.grey.shade900,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (var i = 0; i < widget.posts.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              'B #${widget.posts[i].id} (${widget.posts[i].width}×${widget.posts[i].height})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _rightIndex = v);
                      },
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _mode == _CompareMode.wipe
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) {
                          if (width <= 0) return;
                          setState(() {
                            _wipePosition =
                                (_wipePosition + details.delta.dx / width)
                                    .clamp(0.0, 1.0);
                          });
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fill(
                              child: _buildImage(right, paneLogicalWidth: width),
                            ),
                            Positioned.fill(
                              child: ClipRect(
                                clipper: _HorizontalFractionClipper(
                                  _wipePosition,
                                ),
                                child: _buildImage(
                                  left,
                                  paneLogicalWidth: width,
                                ),
                              ),
                            ),
                            Positioned(
                              left: (width * _wipePosition - 1).clamp(0, width - 2),
                              top: 0,
                              bottom: 0,
                              child: Container(
                                width: 2,
                                color: Colors.white.withOpacity(0.9),
                              ),
                            ),
                            Positioned(
                              left: (width * _wipePosition - 16)
                                  .clamp(0, width - 32),
                              top: constraints.maxHeight * 0.5 - 16,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.5,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.code_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 12,
                              top: 12,
                              child: _SideBadge(label: 'A #${left.id}'),
                            ),
                            Positioned(
                              right: 12,
                              top: 12,
                              child: _SideBadge(label: 'B #${right.id}'),
                            ),
                          ],
                        ),
                      );
                    },
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final halfWidth =
                          (constraints.maxWidth / 2).clamp(160.0, 2000.0);
                      return Row(
                        children: [
                          Expanded(
                            child: InteractiveViewer(
                              transformationController: _syncZoomController,
                              minScale: 1.0,
                              maxScale: 5.0,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildImage(left, paneLogicalWidth: halfWidth),
                                  Positioned(
                                    left: 8,
                                    top: 8,
                                    child: _SideBadge(label: 'A #${left.id}'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: Colors.white24,
                          ),
                          Expanded(
                            child: InteractiveViewer(
                              transformationController: _syncZoomController,
                              minScale: 1.0,
                              maxScale: 5.0,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildImage(
                                    right,
                                    paneLogicalWidth: halfWidth,
                                  ),
                                  Positioned(
                                    left: 8,
                                    top: 8,
                                    child: _SideBadge(label: 'B #${right.id}'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          Container(
            width: double.infinity,
            color: cs.surface,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'A: ${left.width}×${left.height} (${left.rating.toUpperCase()}, ★${left.score})',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        'B: ${right.width}×${right.height} (${right.rating.toUpperCase()}, ★${right.score})',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (diff.leftPixels > 0 && diff.rightPixels > 0)
                        Text(
                          '${diff.pixelDeltaPercent >= 0 ? '+' : ''}${diff.pixelDeltaPercent.toStringAsFixed(1)}% px',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: diff.pixelDeltaPercent >= 0
                                ? Colors.green.shade600
                                : Colors.orange.shade700,
                          ),
                        ),
                    ],
                  ),
                  if (diff.addedTags.isNotEmpty || diff.removedTags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 30,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final t in diff.addedTags.take(15))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Chip(
                                label: Text(
                                  '+$t',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                backgroundColor:
                                    Colors.green.withOpacity(0.16),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                          for (final t in diff.removedTags.take(15))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Chip(
                                label: Text(
                                  '-$t',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                backgroundColor: Colors.red.withOpacity(0.14),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideBadge extends StatelessWidget {
  const _SideBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.65),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _HorizontalFractionClipper extends CustomClipper<Rect> {
  const _HorizontalFractionClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _HorizontalFractionClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
