// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:typed_data';
import 'dart:ui' as ui;

/// 仅解码图片头部元数据以读取原始像素宽高，避免为探测尺寸分配整幅位图内存。
Future<ui.Size> probeEncodedImageSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return ui.Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
