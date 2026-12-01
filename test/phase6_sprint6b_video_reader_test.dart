// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:boorunova/presentation/widgets/media/comic_strip_reader.dart';
import 'package:boorunova/presentation/widgets/media/manga_spread_reader.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:boorunova/presentation/widgets/media/video_session_state.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _NoopHistoryRepo extends UserHistoryRepo {
  @override
  Future<void> add(PostSummary post) async {}
}

class _NoopPoolProgressRepo extends PoolProgressRepo {
  @override
  Future<void> save(PoolProgress progress) async {}
}

PostSummary _post(
  String id, {
  int width = 800,
  int height = 1200,
}) =>
    PostSummary(
      id: id,
      serverId: 'srv1',
      thumbnailUrl: 'https://example.com/$id-t.jpg',
      sampleUrl: 'https://example.com/$id-s.jpg',
      originalUrl: 'https://example.com/$id-o.jpg',
      tags: const ['comic'],
      width: width,
      height: height,
      rating: 's',
      score: 12,
      aspectRatio: width / height,
    );

void main() {
  group('FullscreenVideoPage live session sync', () {
    testWidgets(
        'handles quality-switch null controller & error transitions without throwing',
        (tester) async {
      final session = ValueNotifier<VideoSessionSnapshot>(
        const VideoSessionSnapshot(activeUrl: 'https://x.test/720.mp4'),
      );
      addTearDown(session.dispose);
      var retried = false;

      await tester.pumpWidget(
        MaterialApp(
          home: FullscreenVideoPage(
            sessionListenable: session,
            onClose: () {},
            onRetry: () async {
              retried = true;
            },
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Simulate quality switch failure broadcasting through ValueNotifier.
      session.value = const VideoSessionSnapshot(
        activeUrl: 'https://x.test/1080.mp4',
        error: 'network error',
        abLoop: AbLoopRange(
          a: Duration(seconds: 2),
          b: Duration(seconds: 8),
        ),
      );
      await tester.pump();

      expect(find.text(T.videoPlayFailed), findsOneWidget);
      await tester.tap(find.text(T.retry));
      expect(retried, isTrue);
    });
  });

  group('ComicStripReader & MangaSpreadReader ergonomics', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = Directory.systemTemp.createTempSync('bn_s6b_manga_');
      await HiveSetup.init(dirPath: tmpDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    test('comicStripEstimatedHeight accurately sizes tall 8:1 webtoon strips',
        () {
      final tall = _post('tall', width: 600, height: 4800);
      expect(comicStripEstimatedHeight(tall, 400), closeTo(3200.0, 0.1));
    });

    testWidgets('MangaSpreadReader renders Load More card when onLoadMore set',
        (tester) async {
      var loadedMore = false;
      final posts = [_post('1'), _post('2')];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MangaSpreadReader(
                posts: posts,
                currentIndex: 1,
                rtl: false,
                firstPageSolo: true,
                onPageIndexChanged: (_) {},
                onLoadMore: () => loadedMore = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Jump straight to Load More page via PageView's controller.
      final pv = tester.widget<PageView>(find.byType(PageView));
      pv.controller!.jumpToPage(2);
      await tester.pump();
      expect(find.text(T.loadMore), findsOneWidget);
      await tester.tap(find.text(T.loadMore));
      expect(loadedMore, isTrue);
    });
  });

  group('PostViewer non-pager keyboard navigation', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = Directory.systemTemp.createTempSync('bn_s6b_pv_');
      await HiveSetup.init(dirPath: tmpDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    testWidgets('arrowRight steps cleanly in mangaRtl & webtoonStrip modes',
        (tester) async {
      final posts = [_post('1'), _post('2'), _post('3'), _post('4')];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userHistoryRepoProvider.overrideWithValue(_NoopHistoryRepo()),
            poolProgressRepoProvider.overrideWithValue(_NoopPoolProgressRepo()),
          ],
          child: MaterialApp(
            home: PostViewer(
              posts: posts,
              initialIndex: 0,
              initialReadingMode: 'mangaRtl',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(MangaSpreadReader), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('2 / 4'), findsOneWidget);

      // Now verify webtoonStrip mode steps cleanly too (fresh key so initState runs).
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userHistoryRepoProvider.overrideWithValue(_NoopHistoryRepo()),
            poolProgressRepoProvider.overrideWithValue(_NoopPoolProgressRepo()),
          ],
          child: MaterialApp(
            home: PostViewer(
              key: const ValueKey('webtoon'),
              posts: posts,
              initialIndex: 0,
              initialReadingMode: 'webtoonStrip',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ComicStripReader), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('2 / 4'), findsOneWidget);
    });
  });
}
