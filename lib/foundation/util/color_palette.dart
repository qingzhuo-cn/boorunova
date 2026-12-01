// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 从 RGBA8888 字节缓冲中提取最具代表性的主色调（纯 Dart，零三方依赖）。
///
/// 采用 16 级通道量化 + 饱和度轻微加权 + RGB 最小欧氏距离去重，
/// 确保返回的色板色块彼此区分清晰，适合插画配色参考。
List<ui.Color> extractDominantColorsFromRgba(
  Uint8List rgba, {
  int maxColors = 5,
}) {
  if (rgba.length < 4 || maxColors <= 0) return const [];
  final counts = <int, double>{};
  final sumR = <int, double>{};
  final sumG = <int, double>{};
  final sumB = <int, double>{};

  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final a = rgba[i + 3];
    if (a < 128) continue;
    final r = rgba[i];
    final g = rgba[i + 1];
    final b = rgba[i + 2];

    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final sat = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
    final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;

    // 压低纯黑/纯白底色权重，避免大面积留白盖住角色/背景主色
    var weight = 1.0 + sat * 1.4;
    if (lum < 0.08 || lum > 0.94) {
      weight *= 0.35;
    }

    final bucket = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
    counts[bucket] = (counts[bucket] ?? 0) + weight;
    sumR[bucket] = (sumR[bucket] ?? 0) + r * weight;
    sumG[bucket] = (sumG[bucket] ?? 0) + g * weight;
    sumB[bucket] = (sumB[bucket] ?? 0) + b * weight;
  }

  if (counts.isEmpty) return const [];
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final selected = <ui.Color>[];
  for (final entry in sorted) {
    final k = entry.key;
    final w = entry.value;
    final r = (sumR[k]! / w).round().clamp(0, 255);
    final g = (sumG[k]! / w).round().clamp(0, 255);
    final b = (sumB[k]! / w).round().clamp(0, 255);
    final candidate = ui.Color.fromARGB(255, r, g, b);

    final tooClose = selected.any((existing) {
      final dr = existing.red - r;
      final dg = existing.green - g;
      final db = existing.blue - b;
      return (dr * dr + dg * dg + db * db) < (46 * 46);
    });
    if (!tooClose) {
      selected.add(candidate);
      if (selected.length >= maxColors) break;
    }
  }
  return selected;
}

/// 将压缩图像字节缩放到 48px 缩略尺寸解码后提取主色调，耗时极低。
Future<List<ui.Color>> extractDominantColorsFromImageBytes(
  Uint8List encodedBytes, {
  int maxColors = 5,
}) async {
  if (encodedBytes.isEmpty) return const [];
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(encodedBytes, targetWidth: 48);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return const [];
    return extractDominantColorsFromRgba(
      data.buffer.asUint8List(),
      maxColors: maxColors,
    );
  } catch (_) {
    return const [];
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// 格式化为标准大写 `#RRGGBB` 色值。
String colorToHex(ui.Color color) {
  final rgb = color.value & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
