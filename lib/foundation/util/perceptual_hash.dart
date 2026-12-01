// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:typed_data';
import 'dart:ui' as ui;

/// 从 9×8 灰度像素矩阵（长度 72，行优先）计算 64 位差值感知哈希（dHash）。
///
/// 每行比较相邻列 `gray[row * 9 + col] > gray[row * 9 + col + 1]`，生成 8×8 = 64 位指纹，
/// 对缩略图重压缩、轻微缩放与分辨率差异具有良好鲁棒性。
int computeDHash64FromGray9x8(List<int> gray9x8) {
  if (gray9x8.length < 72) {
    throw ArgumentError.value(gray9x8.length, 'gray9x8.length', 'Need 72 samples');
  }
  var hash = 0;
  var bit = 0;
  for (var y = 0; y < 8; y++) {
    final rowOffset = y * 9;
    for (var x = 0; x < 8; x++) {
      if (gray9x8[rowOffset + x] > gray9x8[rowOffset + x + 1]) {
        hash |= (1 << bit);
      }
      bit++;
    }
  }
  return hash;
}

/// 将任意已编码图片字节缩放解码为 9×8 灰度并计算 64 位 dHash；解码失败返回 `null`。
Future<int?> computeDHash64FromImageBytes(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 9,
      targetHeight: 8,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null || raw.lengthInBytes < 9 * 8 * 4) return null;
    final data = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
    final gray = List<int>.filled(72, 0);
    for (var i = 0; i < 72; i++) {
      final base = i * 4;
      final r = data[base];
      final g = data[base + 1];
      final b = data[base + 2];
      gray[i] = (299 * r + 587 * g + 114 * b) ~/ 1000;
    }
    return computeDHash64FromGray9x8(gray);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

int _popcount32(int v) {
  var x = v & 0xFFFFFFFF;
  x = x - ((x >> 1) & 0x55555555);
  x = (x & 0x33333333) + ((x >> 2) & 0x33333333);
  return (((x + (x >> 4)) & 0x0F0F0F0F) * 0x01010101) >> 24 & 0x3F;
}

/// 两个 64 位感知哈希之间的汉明距离（0..64）。
int hammingDistance64(int a, int b) {
  final diff = a ^ b;
  final lo = diff & 0xFFFFFFFF;
  final hi = (diff >>> 32) & 0xFFFFFFFF;
  return _popcount32(lo) + _popcount32(hi);
}

/// 判定两个 dHash 是否视觉近似（默认阈值 <= 8 位差异）。
bool areVisuallySimilar(int a, int b, {int maxDistance = 8}) {
  return hammingDistance64(a, b) <= maxDistance;
}
