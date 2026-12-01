// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 查看器大图两段式解码（OPT §2.3）：超过阈值才切原图。
void main() {
  test('未放大或刚好到阈值时仍用视口解码', () {
    expect(shouldLoadViewerOriginal(1.0), isFalse);
    expect(shouldLoadViewerOriginal(2.0), isFalse);
    expect(shouldLoadViewerOriginal(1.99), isFalse);
  });

  test('超过阈值后切原图，异常缩放值不误触发', () {
    expect(shouldLoadViewerOriginal(2.01), isTrue);
    expect(shouldLoadViewerOriginal(2.5), isTrue);
    expect(shouldLoadViewerOriginal(double.nan), isFalse);
    expect(shouldLoadViewerOriginal(double.infinity), isFalse);
  });

  test('缩放解码随级别增加但受像素预算限制', () {
    int width({double scale = 1, double aspectRatio = 1}) =>
        imageDecodeWidthWithinPixels(
          logicalWidth: 800,
          devicePixelRatio: 1,
          scale: scale,
          aspectRatio: aspectRatio,
        );
    expect(width(), 800);
    expect(width(scale: 4), 3200);
    expect(width(scale: 10), 4000);
    expect(width(scale: 10, aspectRatio: 0.5), 2828);
  });

  test('Hero 飞行期间用缩略图，落位后才切预览图', () {
    const post = PostSummary(
      id: '1',
      thumbnailUrl: 'https://x.test/t.jpg',
      sampleUrl: 'https://x.test/s.jpg',
      originalUrl: 'https://x.test/o.jpg',
      tags: [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );
    expect(
      viewerHeroImageUrl(
        post: post,
        previewUrl: 'https://x.test/s.jpg',
        settled: false,
      ),
      post.thumbnailUrl,
    );
    expect(
      viewerHeroImageUrl(
        post: post,
        previewUrl: 'https://x.test/s.jpg',
        settled: true,
      ),
      'https://x.test/s.jpg',
    );
  });
}
