// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:boorunova/presentation/provider/booru/daily_hot.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/trending_tags.dart';
import 'package:boorunova/presentation/screens/explore/explore_page.dart';
import 'package:boorunova/presentation/screens/pools/pool_detail_page.dart';
import 'package:boorunova/presentation/screens/search/aggregated_search_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(String id, {bool blocked = false}) => PostSummary(
      id: id,
      serverId: 'a',
      thumbnailUrl: '',
      sampleUrl: '',
      originalUrl: '',
      tags: blocked ? const ['blocked'] : const [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );

class _TinyRepo implements BooruRepository {
  _TinyRepo(
      {this.failPage,
      this.blockedFirst = false,
      this.emptyFirst = false,
      this.repeat = false,
      this.emptySort = false,
      this.firstCount = 1});

  int? failPage;
  final bool blockedFirst;
  final bool emptyFirst;
  final bool emptySort;
  final bool repeat;
  final int firstCount;
  final requests = <int>[];
  final tags = <String>[];

  @override
  String get serverId => 'a';

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    requests.add(query.page);
    tags.add(query.tags);
    if (emptySort && query.tags.isNotEmpty) {
      return const BooruPageResult(posts: [], hasMore: true);
    }
    if (query.page == failPage) throw StateError('offline');
    return BooruPageResult(
      posts: query.page == 1 && emptyFirst
          ? []
          : [
              for (var i = 0; i < (query.page == 1 ? firstCount : 1); i++)
                _post('${repeat ? 1 : query.page}_$i',
                    blocked: blockedFirst && query.page == 1),
            ],
      hasMore: repeat || query.page < 3,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Page extends BooruPageNotifier {
  _Page(this.repo) {
    state = const BooruPageState(serverId: 'a', hasMore: false);
  }

  final BooruRepository repo;

  @override
  BooruRepository get repository => repo;
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('viewport_fill');
    Hive.init(directory.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'safeMode': false,
      'reduceAnimations': true,
    });
    await HiveSetup.settingsBox.put(
        'blocked_tags',
        jsonEncode([
          {'name': 'blocked', 'serverId': ''},
        ]));
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    await UserServerRepo().save(BooruServer(
      id: 'a',
      name: 'Server a',
      baseUrl: 'https://a.test',
      type: BooruType.danbooru,
      createdAt: DateTime(2026),
    ));
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    directory.deleteSync(recursive: true);
  });

  Future<void> pumpPage(
      WidgetTester tester, String page, _TinyRepo repo) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        booruPageStateProvider.overrideWith((ref) => _Page(repo)),
        activeCapabilitiesProvider
            .overrideWith((ref) => const BooruCapabilities()),
        dailyHotProvider.overrideWith((ref) async => const []),
        trendingTagsProvider.overrideWith((ref) async => const []),
        aggregatedSearchServiceProvider
            .overrideWithValue(AggregatedSearchService(
          registry: BooruRegistry(),
          ratingFor: (_) => null,
          repositoryFactory: (_) => repo,
        )),
      ],
      child: MaterialApp(
          home: switch (page) {
        'explore' => const ExplorePage(),
        'pool' => const PoolDetailPage(poolId: '1'),
        _ => const AggregatedSearchPage(initialQuery: 'cat'),
      }),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  for (final page in ['explore', 'pool', 'aggregated']) {
    if (page == 'explore') {
      testWidgets('explore排序回退后所有分页继续使用默认查询', (tester) async {
        final repo = _TinyRepo(emptySort: true);
        await pumpPage(tester, page, repo);
        expect(repo.requests, [1, 1, 2, 3]);
        expect(repo.tags, ['order:score', '', '', '']);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('$page tiny pages fill without scrolling', (tester) async {
      final repo = _TinyRepo();
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1, 2, 3]);
      expect(tester.widget<Timeline>(find.byType(Timeline)).posts.length, 3);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page paging error stops automatic retries', (tester) async {
      final repo = _TinyRepo(failPage: 2);
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1, 2]);
      expect(tester.widget<Timeline>(find.byType(Timeline)).posts.length, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(repo.requests, [1, 2]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page全屏蔽空态在翻页失败后可重试恢复', (tester) async {
      final repo = _TinyRepo(blockedFirst: true, failPage: 2);
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1, 2]);
      expect(find.text(T.retryLoadMore), findsOneWidget);

      repo.failPage = null;
      await tester.tap(find.text(T.retryLoadMore));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(repo.requests.where((request) => request == 2), hasLength(2));
      expect(repo.requests.last, 3);
      final posts = tester.widget<Timeline>(find.byType(Timeline)).posts;
      expect(posts.map((post) => post.id), ['2_0', '3_0']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page blocked first page continues without controller',
        (tester) async {
      final repo = _TinyRepo(blockedFirst: true);
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1, 2, 3]);
      final posts = tester.widget<Timeline>(find.byType(Timeline)).posts;
      expect(posts.map((post) => post.id), ['2_0', '3_0']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page empty first page continues without controller',
        (tester) async {
      final repo = _TinyRepo(emptyFirst: true);
      await pumpPage(tester, page, repo);
      expect(repo.requests.where((p) => p > 1), [2, 3]);
      expect(tester.widget<Timeline>(find.byType(Timeline)).posts.length, 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page repeated page stops fill loop', (tester) async {
      final repo = _TinyRepo(repeat: true);
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1, 2]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$page viewport growth rechecks fill', (tester) async {
      tester.view.physicalSize = const Size(800, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _TinyRepo(firstCount: 24);
      await pumpPage(tester, page, repo);
      expect(repo.requests, [1]);
      tester.view.physicalSize = const Size(800, 2200);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(repo.requests.length, greaterThan(1));
      expect(repo.requests.take(2), [1, 2]);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
