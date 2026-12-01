// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/util/startup_trace.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_prefetch.dart';
import 'package:flutter_test/flutter_test.dart';

/// B3-05：启动耗时埋点与首屏预取范围。
void main() {
  group('启动耗时埋点', () {
    test('按阶段记录并输出可读摘要', () {
      StartupTrace.resetForTest();
      StartupTrace.mark('main.enter');
      StartupTrace.mark('hiveReady');
      StartupTrace.mark('firstFrame');

      expect(StartupTrace.marks.keys, containsAll([
        'main.enter',
        'hiveReady',
        'firstFrame',
      ]));
      final summary = StartupTrace.summary();
      expect(summary, startsWith('startup:'));
      expect(summary, contains('hiveReady='));
      expect(summary, contains('ms'));
    });

    test('没有埋点时有明确兜底文案', () {
      StartupTrace.resetForTest();
      expect(StartupTrace.summary(), 'startup: no marks');
    });
  });

  group('首屏预取范围', () {
    PostSummary post(String id, {String thumb = ''}) => PostSummary(
          id: id,
          thumbnailUrl: thumb.isEmpty ? 'https://x.test/$id-t.jpg' : thumb,
          sampleUrl: '',
          originalUrl: '',
          tags: const [],
          aspectRatio: 1,
          width: 100,
          height: 100,
          rating: 's',
          score: 0,
        );

    test('只取前 columns × rows 行，且过滤空 URL', () {
      final posts = [
        for (var i = 0; i < 20; i++) post('$i'),
        post('empty', thumb: ' '),
      ];
      final urls = firstScreenThumbnailUrls(posts, columns: 3, rows: 2);
      expect(urls, hasLength(6));
      expect(urls.first, 'https://x.test/0-t.jpg');
      expect(urls.last, 'https://x.test/5-t.jpg');
    });

    test('非法列数/行数不会变成负数或零长度', () {
      final posts = [post('a'), post('b')];
      expect(firstScreenThumbnailUrls(posts, columns: 0, rows: 0), hasLength(1));
      expect(firstScreenThumbnailUrls(const [], columns: 3), isEmpty);
    });
  });
}
