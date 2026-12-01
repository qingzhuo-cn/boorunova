// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c)2026 BooruNova contributors

import 'dart:math' as math;

///按物理像素计算图片解码宽度（OPT B3性能项）。
///
///Flutter默认按图片原始尺寸解码；一张6000×5000的图在瓦片里显示为120dp时，ARGB解码占用可达上百MB。
///所有固定尺寸的图片入口统一走这里，避免每页各写一遍 `width * dpr`。
int imageDecodeWidth({
  required double logicalWidth,
  required double devicePixelRatio,
  double scale = 1,
}) {
  final value = logicalWidth * devicePixelRatio * scale;
  if (!value.isFinite || value <= 0) return 1;
  return value.round().clamp(1, 16384);
}

///在指定像素预算内计算解码宽度。
///
///缩放需要更多细节，但不应直接把整张原图无上限解码。按帖子的宽高比估算解码后像素数，
///默认最多约1600万像素（ARGB约64MB），兼顾清晰度和内存峰值。
int imageDecodeWidthWithinPixels({
  required double logicalWidth,
  required double devicePixelRatio,
  double scale = 1,
  required double aspectRatio,
  int maxPixels = 16000000,
}) {
  final requested = imageDecodeWidth(
    logicalWidth: logicalWidth,
    devicePixelRatio: devicePixelRatio,
    scale: scale,
  );
  if (!aspectRatio.isFinite || aspectRatio <= 0 || maxPixels <= 0) {
    return requested;
  }
  final maxWidth = math.sqrt(maxPixels * aspectRatio).floor().clamp(1, 16384);
  return requested <= maxWidth ? requested : maxWidth;
}

/// 查看器缩放倍率离散分档（1x -> 2x -> 4x）：
/// 只在跨档时触发一次高清重解码，兼顾 4x 放大看线稿的锐度与捏合手势 60fps 零卡顿。
double viewerZoomDecodeTier(double scale) {
  if (!scale.isFinite || scale < 1.5) return 1.0;
  if (scale < 2.6) return 2.0;
  return 4.0;
}
