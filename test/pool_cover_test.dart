// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/presentation/screens/pools/pool_cover_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 图集列表封面（新功能迭代）：封面只能来自第一帖的 post_id。
void main() {
  test('有 post_ids 时取第一帖作为封面来源', () {
    const pool = BooruPool(
      id: '10',
      name: 'cat_pool',
      postCount: 3,
      postIds: ['101', '102', '103'],
    );
    expect(pool.coverPostId, '101');
    expect(pool.displayName, 'cat pool');
  });

  test('没有 post_ids 的站点不伪造封面', () {
    const pool = BooruPool(id: '11', name: 'empty', postCount: 0);
    expect(pool.coverPostId, isNull);
  });

  test('详情首图预览优先 sample，退回 thumbnail', () {
    const withSample = PostSummary(
      id: '1',
      thumbnailUrl: 'https://x.test/t.jpg',
      sampleUrl: 'https://x.test/s.jpg',
      originalUrl: '',
      tags: [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );
    const withoutSample = PostSummary(
      id: '2',
      thumbnailUrl: 'https://x.test/t2.jpg',
      sampleUrl: '',
      originalUrl: '',
      tags: [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );
    expect(poolCoverPreviewUrl(withSample), 'https://x.test/s.jpg');
    expect(poolCoverPreviewUrl(withoutSample), 'https://x.test/t2.jpg');
  });
}
