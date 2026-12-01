// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/presentation/widgets/common/post_export.dart';
import 'package:flutter_test/flutter_test.dart';

/// 图集批量分享/导出（新功能迭代）：通用帖子导出。
void main() {
  PostSummary post(
    String id, {
    String postUrl = '',
    String originalUrl = 'https://x.test/o.jpg',
  }) =>
      PostSummary(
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
        postUrl: postUrl.isEmpty ? null : postUrl,
      );

  test('分享链接优先帖子页、退回原图并去重', () {
    final text = postsShareText([
      post('1', postUrl: 'https://x.test/p/1'),
      post('2'),
      post('3', postUrl: 'https://x.test/p/1'),
    ]);
    expect(text.split('\n'), [
      'https://x.test/p/1',
      'https://x.test/o.jpg',
    ]);
  });

  test('通用导出 JSON 保留帖子和版本', () {
    final decoded = jsonDecode(postsExportJson(
      [post('1')],
      exportedAt: DateTime.utc(2026, 1, 1),
    )) as Map<String, dynamic>;
    expect(decoded['app'], 'BooruNova');
    expect(decoded['version'], 1);
    expect((decoded['posts'] as List).single['id'], '1');
  });
}
