// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_export.dart';
import 'package:flutter_test/flutter_test.dart';

/// 收藏批量分享/导出（新功能迭代）。
void main() {
  BooruPost post(
    String id, {
    String? postUrl,
    String originalUrl = 'https://x.test/o.jpg',
  }) =>
      BooruPost(
        id: id,
        serverId: 'srv',
        thumbnailUrl: 'https://x.test/t.jpg',
        sampleUrl: '',
        originalUrl: originalUrl,
        tags: const ['cat'],
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: 's',
        score: 1,
        postUrl: postUrl,
      );

  test('分享链接优先帖子页，退回原图并去重', () {
    final text = favoriteShareText([
      post('1', postUrl: 'https://x.test/p/1'),
      post('2', originalUrl: 'https://x.test/o2.jpg'),
      post('3', postUrl: 'https://x.test/p/1'),
    ]);
    expect(text.split('\n'), [
      'https://x.test/p/1',
      'https://x.test/o2.jpg',
    ]);
  });

  test('导入解析兼容导出信封与裸数组，并拒绝无效文件', () {
    final exported = favoritesExportJson(
      [post('1', postUrl: 'https://x.test/p/1')],
      exportedAt: DateTime.utc(2026, 1, 1),
    );
    expect(parseFavoritesExport(exported).single.id, '1');
    expect(
      parseFavoritesExport(
        jsonEncode([post('2').toJson()]),
      ).single.id,
      '2',
    );
    expect(
      () => parseFavoritesExport('{"posts": []}'),
      throwsFormatException,
    );
  });

  test('导入合并按站点+帖子 id 去重，保留已有顺序', () {
    final merged = mergeFavoriteImports(
      [post('1'), post('2')],
      [post('2'), post('3')],
    );
    expect(merged.map((p) => p.id), ['1', '2', '3']);
  });

  test('导出 JSON 保留版本与帖子字段', () {
    final json = favoritesExportJson(
      [post('1')],
      exportedAt: DateTime.utc(2026, 1, 1),
    );
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded['app'], 'BooruNova');
    expect(decoded['version'], 1);
    expect(decoded['exportedAt'], '2026-01-01T00:00:00.000Z');
    expect((decoded['posts'] as List).single['id'], '1');
  });
}
