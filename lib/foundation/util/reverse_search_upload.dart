// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:typed_data';
import 'dart:ui' as ui;

/// 以图搜图输入来源：本地图片字节（或路径读取后字节）或在线图片 URL。
class ReverseSearchSource {
  const ReverseSearchSource.bytes({
    required this.bytes,
    this.filename = 'query.png',
    this.imageUrl,
  });

  const ReverseSearchSource.url({
    required String url,
  })  : imageUrl = url,
        bytes = null,
        filename = 'query.png';

  final Uint8List? bytes;
  final String filename;
  final String? imageUrl;

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;
}

/// 将超大原图压缩到最大边 [maxDim] 像素以内的 PNG 字节，防止搜图上传触发 413 或 OOM。
/// 若解码失败（或原图本身较小），安全回退返回原字节。
Future<Uint8List> prepareReverseSearchUploadBytes(
  Uint8List raw, {
  int maxDim = 1024,
}) async {
  if (raw.length <= 450 * 1024) return raw;
  ui.Codec? probeCodec;
  ui.Codec? resizedCodec;
  ui.Image? image;
  try {
    probeCodec = await ui.instantiateImageCodec(raw);
    final probeFrame = await probeCodec.getNextFrame();
    final w = probeFrame.image.width;
    final h = probeFrame.image.height;
    probeFrame.image.dispose();
    if (w <= maxDim && h <= maxDim) return raw;

    final landscape = w >= h;
    resizedCodec = await ui.instantiateImageCodec(
      raw,
      targetWidth: landscape ? maxDim : null,
      targetHeight: landscape ? null : maxDim,
    );
    final frame = await resizedCodec.getNextFrame();
    image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return raw;
    return byteData.buffer.asUint8List();
  } catch (_) {
    return raw;
  } finally {
    image?.dispose();
    probeCodec?.dispose();
    resizedCodec?.dispose();
  }
}
