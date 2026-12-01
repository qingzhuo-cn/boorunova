// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 将 Ugoira 原始帧序列与每帧延迟在后台 Isolate 中合成为标准动态 GIF 字节流。
///
/// - 自动按 [maxEdge] 约束长边像素，避免 4K 多帧动图耗尽移动设备内存；
/// - 保留每帧精确延迟（GIF 规范单位为 10ms / 百分之一秒，最小 20ms）；
/// - 帧数过多或解码失败时安全跳过坏帧，全坏返回 `null`。
Future<Uint8List?> encodeUgoiraGifBytes({
  required List<Uint8List> frames,
  required List<int> delaysMs,
  int maxEdge = 960,
}) async {
  if (frames.isEmpty) return null;
  final clampedMaxEdge = maxEdge.clamp(128, 1920);
  final copyFrames = List<Uint8List>.from(frames, growable: false);
  final copyDelays = List<int>.from(delaysMs, growable: false);
  return Isolate.run(
    () => _encodeInIsolate(copyFrames, copyDelays, clampedMaxEdge),
  );
}

Uint8List? _encodeInIsolate(
  List<Uint8List> frames,
  List<int> delaysMs,
  int maxEdge,
) {
  final encoder = img.GifEncoder(
    repeat: 0,
    samplingFactor: 10,
  );
  var added = 0;
  for (var i = 0; i < frames.length; i++) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(frames[i]);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) continue;
    img.Image frame = decoded;
    final longest = frame.width > frame.height ? frame.width : frame.height;
    if (longest > maxEdge) {
      final scale = maxEdge / longest;
      frame = img.copyResize(
        frame,
        width: (frame.width * scale).round().clamp(1, maxEdge),
        height: (frame.height * scale).round().clamp(1, maxEdge),
        interpolation: img.Interpolation.linear,
      );
    }
    final ms = i < delaysMs.length ? delaysMs[i] : 60;
    final centiseconds = (ms / 10).round().clamp(2, 600);
    encoder.addFrame(frame, duration: centiseconds);
    added++;
  }
  if (added == 0) return null;
  final out = encoder.finish();
  if (out == null || out.isEmpty) return null;
  return Uint8List.fromList(out);
}
