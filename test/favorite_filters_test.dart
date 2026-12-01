// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_filters.dart';
import 'package:flutter_test/flutter_test.dart';

/// 收藏筛选：多关键词 AND、评级过滤、来源/站点匹配。
void main() {
  BooruPost post(
    String id, {
    List<String> tags = const [],
    String rating = 's',
    String serverId = 'srv-a',
    String? source,
  }) =>
      BooruPost(
        id: id,
        serverId: serverId,
        thumbnailUrl: 'https://x.test/$id-t.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: tags,
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: rating,
        score: 0,
        source: source,
      );

  final favorites = [
    post('1', tags: ['cat_ears', 'blue_eyes'], source: 'pixiv'),
    post('2', tags: ['cat_ears', 'smile'], rating: 'q', serverId: 'srv-b'),
    post('3', tags: ['dog'], rating: 'e'),
  ];

  test('空查询/全部评级返回全部收藏', () {
    expect(filterFavorites(favorites), hasLength(3));
    expect(filterFavorites(favorites, rating: 'all'), hasLength(3));
  });

  test('多关键词按 AND 匹配标签，并支持来源/站点', () {
    expect(
      filterFavorites(favorites, query: 'cat blue').map((p) => p.id),
      ['1'],
    );
    expect(
      filterFavorites(favorites, query: 'pixiv').map((p) => p.id),
      ['1'],
    );
    expect(
      filterFavorites(favorites, query: 'srv-b').map((p) => p.id),
      ['2'],
    );
  });

  test('评级过滤与无匹配', () {
    expect(
      filterFavorites(favorites, rating: 'q').map((p) => p.id),
      ['2'],
    );
    expect(filterFavorites(favorites, query: '不存在'), isEmpty);
  });
}
