// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:typed_data';

import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_gif_encoder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _solidPng(int w, int h, int r, int g, int b) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('viewerZoomDecodeTier quantized deep-zoom promotion', () {
    test('promotes cleanly through 1x -> 2x -> 4x tiers', () {
      expect(viewerZoomDecodeTier(1.0), 1.0);
      expect(viewerZoomDecodeTier(1.49), 1.0);
      expect(viewerZoomDecodeTier(1.5), 2.0);
      expect(viewerZoomDecodeTier(2.59), 2.0);
      expect(viewerZoomDecodeTier(2.6), 4.0);
      expect(viewerZoomDecodeTier(5.0), 4.0);
      expect(viewerZoomDecodeTier(double.nan), 1.0);
    });
  });

  group('Ugoira animated GIF background encoder', () {
    test('encodes multi-frame GIF in isolate and downscales oversized frames',
        () async {
      final f1 = _solidPng(400, 200, 255, 0, 0);
      final f2 = _solidPng(400, 200, 0, 128, 255);
      final gifBytes = await encodeUgoiraGifBytes(
        frames: [f1, f2],
        delaysMs: const [80, 120],
        maxEdge: 200,
      );
      expect(gifBytes, isNotNull);
      // Standard GIF89a header signature
      expect(String.fromCharCodes(gifBytes!.take(6)), 'GIF89a');
      final decoded = img.decodeGif(gifBytes);
      expect(decoded, isNotNull);
      expect(decoded!.numFrames, 2);
      expect(decoded.width, 200);
      expect(decoded.height, 100);
    });

    test('returns null on empty or corrupt input', () async {
      expect(
        await encodeUgoiraGifBytes(frames: const [], delaysMs: const []),
        isNull,
      );
      expect(
        await encodeUgoiraGifBytes(
          frames: [Uint8List.fromList(const [1, 2, 3, 4])],
          delaysMs: const [60],
        ),
        isNull,
      );
    });
  });
}
