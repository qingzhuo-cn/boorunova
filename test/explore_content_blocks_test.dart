// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/presentation/provider/booru/daily_hot.dart';
import 'package:boorunova/presentation/screens/explore/explore_blocks.dart';
import 'package:flutter_test/flutter_test.dart';

/// 探索内容块（OPT §5.2）：每日热门查询 + 本地收藏速览。
void main() {
  BooruPost favorite(String id) => BooruPost(
        id: id,
        serverId: 'srv',
        thumbnailUrl: 'https://x.test/$id-t.jpg',
        sampleUrl: 'https://x.test/$id-s.jpg',
        originalUrl: 'https://x.test/$id-o.jpg',
        tags: const ['tag'],
        aspectRatio: 1.5,
        width: 300,
        height: 200,
        rating: 's',
        score: 7,
      );

  test('每日热门查询只取一天内的高分内容', () {
    expect(kDailyHotQuery, contains('order:score'));
    expect(kDailyHotQuery, contains('date:1d'));
  });

  test('收藏速览最多 6 张并完成字段映射', () {
    final posts = favoritePreviewPosts([
      for (var i = 0; i < 10; i++) favorite('$i'),
    ]);
    expect(posts, hasLength(6));
    expect(posts.first.id, '0');
    expect(posts.first.serverId, 'srv');
    expect(posts.first.sampleUrl, 'https://x.test/0-s.jpg');
    expect(posts.first.score, 7);
  });

  test('空收藏与非法上限返回空列表', () {
    expect(favoritePreviewPosts(const []), isEmpty);
    expect(favoritePreviewPosts([favorite('1')], limit: 0), isEmpty);
  });
}
