// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/post/post_diff_compare_page.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:boorunova/presentation/screens/settings/gestures_page.dart';
import 'package:boorunova/presentation/widgets/media/manga_spread_reader.dart';
import 'package:boorunova/presentation/widgets/media/viewer_filmstrip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(
  String id, {
  int width = 800,
  int height = 1200,
  List<String>? tags,
  bool isVideo = false,
}) =>
    PostSummary(
      id: id,
      serverId: 's1',
      thumbnailUrl: 'https://cdn.test/t_$id.jpg',
      sampleUrl: isVideo ? '' : 'https://cdn.test/s_$id.jpg',
      originalUrl: isVideo ? 'https://cdn.test/$id.mp4' : 'https://cdn.test/o_$id.jpg',
      tags: tags ?? ['1girl', 'tag_$id'],
      aspectRatio: width / height,
      width: width,
      height: height,
      rating: 's',
      score: 10,
      isVideo: isVideo,
    );

class _NoopHistoryRepo extends UserHistoryRepo {
  @override
  Future<void> add(PostSummary post) async {}
}

class _MemoryPoolProgressRepo extends PoolProgressRepo {
  PoolProgress? lastSaved;

  @override
  Future<void> save(PoolProgress progress) async {
    lastSaved = progress;
  }
}

void main() {
  group('buildMangaSpreads & spreadIndexForPost', () {
    test('keeps cover solo, auto-solos wide landscape & video, and pairs portraits', () {
      final posts = [
        _post('0'), // cover solo
        _post('1'), // paired with 2
        _post('2'),
        _post('3', width: 2000, height: 1000), // wide landscape -> solo
        _post('4'), // paired with 5
        _post('5'),
        _post('6', isVideo: true), // video -> solo
        _post('7'), // trailing odd -> solo
      ];
      final spreads = buildMangaSpreads(posts, firstPageSolo: true);
      expect(spreads.length, 6);
      expect(spreads[0].isSolo, isTrue);
      expect(spreads[0].firstIndex, 0);
      expect(spreads[1].firstIndex, 1);
      expect(spreads[1].secondIndex, 2);
      expect(spreads[2].isSolo, isTrue);
      expect(spreads[2].firstIndex, 3);
      expect(spreads[3].firstIndex, 4);
      expect(spreads[3].secondIndex, 5);
      expect(spreads[4].isSolo, isTrue);
      expect(spreads[4].firstIndex, 6);
      expect(spreads[5].isSolo, isTrue);
      expect(spreads[5].firstIndex, 7);

      expect(spreadIndexForPost(spreads, 0), 0);
      expect(spreadIndexForPost(spreads, 1), 1);
      expect(spreadIndexForPost(spreads, 2), 1);
      expect(spreadIndexForPost(spreads, 3), 2);
      expect(spreadIndexForPost(spreads, 5), 3);
      expect(spreadIndexForPost(spreads, 7), 5);
    });
  });

  group('computePostDiff', () {
    test('computes pixel delta percentage and sorted added/removed tags', () {
      final left = _post('1', width: 1000, height: 1000, tags: ['1girl', 'old_tag', 'sky']);
      final right = _post('2', width: 2000, height: 1000, tags: ['1girl', 'sky', 'new_tag']);
      final diff = computePostDiff(left, right);
      expect(diff.leftPixels, 1000000);
      expect(diff.rightPixels, 2000000);
      expect(diff.pixelDeltaPercent, closeTo(100.0, 0.01));
      expect(diff.addedTags, ['new_tag']);
      expect(diff.removedTags, ['old_tag']);
      expect(diff.sharedCount, 2);
    });
  });

  group('Sprint 5A widget integrations', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bn_sprint5a_');
      HiveSetup.resetForTest();
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('GesturesPage renders tapAction=hideUi without DropdownButton assertion', (tester) async {
      await tester.runAsync(
        () => HiveSetup.settingsBox.put('app_settings', {'tapAction': 'hideUi'}),
      );
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: GesturesPage()),
        ),
      );
      await tester.pump();
      expect(find.text(T.actionHideUi), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PostViewer filmstrip tap jumps page & debounced PoolProgressRepo saves live', (tester) async {
      final posts = [_post('10'), _post('11'), _post('12')];
      final poolRepo = _MemoryPoolProgressRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userHistoryRepoProvider.overrideWithValue(_NoopHistoryRepo()),
            poolProgressRepoProvider.overrideWithValue(poolRepo),
          ],
          child: MaterialApp(
            home: PostViewer(
              posts: posts,
              initialIndex: 0,
              poolId: 'pool_99',
              poolName: 'Demo Pool',
              poolServerId: 's1',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.byType(ViewerFilmstrip), findsOneWidget);

      // Tap 3rd thumbnail in filmstrip
      final filmstripItems = find.descendant(
        of: find.byType(ViewerFilmstrip),
        matching: find.byType(GestureDetector),
      );
      await tester.tap(filmstripItems.at(2));
      await tester.pump();
      expect(find.text('3 / 3'), findsOneWidget);

      // Advance past 300ms debounce so PoolProgressRepo saves
      await tester.pump(const Duration(milliseconds: 350));
      final saved = poolRepo.lastSaved;
      expect(saved, isNotNull);
      expect(saved!.postId, '12');
      expect(saved.index, 2);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('PostDiffComparePage renders wipe and side-by-side modes cleanly', (tester) async {
      final posts = [
        _post('1', width: 1000, height: 1000, tags: ['1girl', 'a_only']),
        _post('2', width: 2000, height: 1000, tags: ['1girl', 'b_only']),
      ];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: PostDiffComparePage(posts: posts),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('A #1'), findsOneWidget);
      expect(find.text('B #2'), findsOneWidget);
      expect(find.text('+b_only'), findsOneWidget);
      expect(find.text('-a_only'), findsOneWidget);

      // Switch to Side-by-Side
      await tester.tap(find.text(T.compareModeSideBySide));
      await tester.pump();
      expect(find.byType(InteractiveViewer), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    test('AppSettings persists reading mode, webtoon gap, manga cover solo, and filmstrip', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);
      await notifier.setViewerReadingMode('mangaRtl');
      await notifier.setWebtoonStripGap(8.0);
      await notifier.setMangaFirstPageSolo(false);
      await notifier.setViewerFilmstripVisible(false);

      final s = container.read(settingsProvider);
      expect(s.viewerReadingMode, 'mangaRtl');
      expect(s.webtoonStripGap, 8.0);
      expect(s.mangaFirstPageSolo, isFalse);
      expect(s.viewerFilmstripVisible, isFalse);

      await notifier.resetPreferences();
      final reset = container.read(settingsProvider);
      expect(reset.viewerReadingMode, 'pager');
      expect(reset.webtoonStripGap, 0.0);
      expect(reset.mangaFirstPageSolo, isTrue);
      expect(reset.viewerFilmstripVisible, isTrue);
    });
  });
}
