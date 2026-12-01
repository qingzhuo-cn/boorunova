// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';

/// 首屏预取需要提前拉取的缩略图 URL。
///
/// 只取前 [rows] 行，避免把 40 条新内容一次性全拉下来：
/// 启动动画期间并行加载首屏可见图已经足够，后面的图仍按需加载。
List<String> firstScreenThumbnailUrls(
  List<PostSummary> posts, {
  required int columns,
  int rows = 4,
}) {
  final limit = (columns <= 0 ? 1 : columns) * (rows <= 0 ? 1 : rows);
  return posts
      .take(limit)
      .map((post) => post.thumbnailUrl)
      .where((url) => url.isNotEmpty)
      .toList(growable: false);
}

/// 滚动速度追踪器：纯状态对象（不触发 `setState`），用于检测快速惯性甩动以暂停预取。
class ScrollVelocityTracker {
  ScrollVelocityTracker({this.flingThresholdPxPerSec = 2400.0});

  final double flingThresholdPxPerSec;

  double? _lastPixels;
  int? _lastTimestampMs;
  double _pixelsPerSecond = 0.0;
  bool _scrollingDown = true;

  double get pixelsPerSecond => _pixelsPerSecond;
  bool get scrollingDown => _scrollingDown;
  bool get isFlinging => _pixelsPerSecond.abs() >= flingThresholdPxPerSec;

  /// 记录一次滚动位移样本并返回当前速度（像素/秒）。
  double record(double pixels, int timestampMs) {
    final prevPixels = _lastPixels;
    final prevTs = _lastTimestampMs;
    _lastPixels = pixels;
    _lastTimestampMs = timestampMs;
    if (prevPixels == null || prevTs == null) return _pixelsPerSecond;
    final dtMs = timestampMs - prevTs;
    if (dtMs <= 0) return _pixelsPerSecond;
    final delta = pixels - prevPixels;
    _scrollingDown = delta >= 0;
    final instant = (delta / dtMs) * 1000.0;
    // 一阶低通平滑，避免单帧抖动误判甩动
    _pixelsPerSecond = _pixelsPerSecond * 0.4 + instant * 0.6;
    return _pixelsPerSecond;
  }

  void reset() {
    _pixelsPerSecond = 0.0;
    _lastPixels = null;
    _lastTimestampMs = null;
  }
}

/// 速度感知前瞻预取：
/// - 快速甩动（[isFlinging] == true）时直接返回空列表，避免解码和网络浪费；
/// - 慢速/平稳滚动时返回当前位置后方 `columns * lookaheadRows` 条非空缩略图 URL。
List<String> lookaheadThumbnailUrls(
  List<PostSummary> posts, {
  required int firstVisibleIndex,
  required int columns,
  int lookaheadRows = 3,
  bool isFlinging = false,
}) {
  if (isFlinging || posts.isEmpty) return const [];
  final safeCols = columns <= 0 ? 1 : columns;
  final safeRows = lookaheadRows <= 0 ? 1 : lookaheadRows;
  final start = firstVisibleIndex.clamp(0, posts.length);
  final count = safeCols * safeRows;
  return posts
      .skip(start)
      .take(count)
      .map((p) => p.thumbnailUrl)
      .where((u) => u.isNotEmpty)
      .toList(growable: false);
}
