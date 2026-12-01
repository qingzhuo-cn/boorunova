// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 单帧 Ugoira 时序描述（文件名 + 帧时长毫秒）。
class UgoiraFrameSpec {
  const UgoiraFrameSpec({
    required this.fileName,
    required this.delayMs,
  });

  final String fileName;
  final int delayMs;
}

/// Ugoira 动图包元信息（ZIP 下载地址 + 帧延迟表）。
class UgoiraMetadata {
  const UgoiraMetadata({
    required this.zipUrl,
    required this.frames,
  });

  final String zipUrl;
  final List<UgoiraFrameSpec> frames;

  int get totalDurationMs =>
      frames.fold<int>(0, (sum, f) => sum + (f.delayMs > 0 ? f.delayMs : 40));
}

/// 解压后的单帧 Ugoira 图像字节与显示时长。
class DecodedUgoiraFrame {
  const DecodedUgoiraFrame({
    required this.bytes,
    required this.delayMs,
  });

  final Uint8List bytes;
  final int delayMs;
}

/// 在后台 Isolate 解压 Ugoira ZIP 帧包并按帧序对齐。
///
/// 防护：
/// - 拒绝包含 `..` 的路径穿越条目；
/// - 限制总解压字节数（默认 64MB）与最大帧数（默认 600）防止 ZIP 炸弹 OOM；
/// - 0ms / 负延迟帧自动钳制到 40ms（25fps），避免死循环零间隔定时器。
Future<List<DecodedUgoiraFrame>> decodeUgoiraArchive(
  Uint8List zipBytes,
  List<UgoiraFrameSpec> frames, {
  int maxTotalBytes = 64 * 1024 * 1024,
  int maxFrames = 600,
}) {
  if (zipBytes.isEmpty) {
    return Future<List<DecodedUgoiraFrame>>.value(const []);
  }
  final specNames = [for (final f in frames) f.fileName];
  final specDelays = [for (final f in frames) f.delayMs];
  return Isolate.run(() {
    final archive = ZipDecoder().decodeBytes(zipBytes, verify: false);
    final filesByName = <String, Uint8List>{};
    final orderedNames = <String>[];
    var totalBytes = 0;

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final normalized = entry.name.replaceAll('\\', '/').trim();
      if (normalized.isEmpty ||
          normalized.startsWith('/') ||
          normalized.contains('../') ||
          normalized == '..') {
        continue;
      }
      final baseName = normalized.split('/').last;
      if (baseName.isEmpty) continue;
      final content = entry.content;
      if (content is! List<int> || content.isEmpty) continue;
      totalBytes += content.length;
      if (totalBytes > maxTotalBytes) {
        throw const FormatException('Ugoira archive exceeds size limit');
      }
      final bytes = content is Uint8List ? content : Uint8List.fromList(content);
      filesByName[normalized] = bytes;
      filesByName.putIfAbsent(baseName, () => bytes);
      orderedNames.add(normalized);
      if (orderedNames.length > maxFrames) {
        throw const FormatException('Ugoira archive exceeds frame limit');
      }
    }

    if (orderedNames.isEmpty) return const <DecodedUgoiraFrame>[];

    final decoded = <DecodedUgoiraFrame>[];
    if (specNames.isNotEmpty) {
      final count = specNames.length < maxFrames ? specNames.length : maxFrames;
      for (var i = 0; i < count; i++) {
        final name = specNames[i];
        final data = filesByName[name] ??
            (i < orderedNames.length ? filesByName[orderedNames[i]] : null);
        if (data == null) continue;
        final delay = specDelays[i] > 0 ? specDelays[i] : 40;
        decoded.add(DecodedUgoiraFrame(bytes: data, delayMs: delay));
      }
    }
    if (decoded.isEmpty) {
      orderedNames.sort();
      for (final name in orderedNames) {
        final data = filesByName[name];
        if (data == null) continue;
        decoded.add(DecodedUgoiraFrame(bytes: data, delayMs: 40));
      }
    }
    return decoded;
  });
}
