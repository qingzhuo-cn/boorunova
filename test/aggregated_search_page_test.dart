// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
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
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:boorunova/presentation/screens/search/aggregated_search_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 2.0 聚合搜索页面：默认全选、初值自动查询、结果状态与清空行为。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_agg_page');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'safeMode': false,
      'onboardingComplete': true,
    });
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    for (final id in ['a', 'b']) {
      await UserServerRepo().save(BooruServer(
        id: id,
        name: 'Server $id',
        baseUrl: 'https://$id.test',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      ));
    }
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  Future<ProviderContainer> pumpPage(
      WidgetTester tester, AggregatedSearchService service,
      {BooruCapabilities capabilities = const BooruCapabilities()}) async {
    final container = ProviderContainer(overrides: [
      aggregatedSearchServiceProvider.overrideWithValue(service),
      activeCapabilitiesProvider.overrideWith((ref) => capabilities),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: AggregatedSearchPage(initialQuery: 'old')),
    ));
    await tester.pump();
    return container;
  }

  testWidgets('新搜索先完成后，旧搜索结果不覆盖新查询', (tester) async {
    final service = _ControlledService();
    await pumpPage(tester, service);
    await tester.enterText(find.byType(TextField), 'new');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(service.requests.length, 2);
    service.complete(1, count: 2);
    await tester.pump();
    service.complete(0, count: 1);
    await tester.pump();
    expect(find.text('Server a 2'), findsOneWidget);
    expect(find.text('Server a 1'), findsNothing);
  });

  testWidgets('取消站点选择使在途搜索失效并重置加载状态', (tester) async {
    final service = _ControlledService();
    await pumpPage(tester, service);
    await tester.tap(find.byType(FilterChip).last);

    expect(service.requests.length, 1);
    service.complete(0, count: 1);
    await tester.pump();
    expect(find.text(T.aggregateSearchHint), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('新搜索使旧翻页失效且新查询仍能继续翻页', (tester) async {
    final service = _ControlledService();
    await pumpPage(tester, service);
    service.complete(0, count: 1, hasMore: true);
    await tester.pump();
    // 首屏结果不足视口，自动开始第二页。
    expect(service.requests[1].page, 2);
    await tester.enterText(find.byType(TextField), 'new');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    service.complete(2, count: 2, hasMore: true);
    await tester.pump();
    service.complete(1, count: 9);
    await tester.pump();
    expect(find.text('Server a 2'), findsOneWidget);
    expect(find.text('Server a 9'), findsNothing);
    expect(service.requests.length, 4);
    expect(service.requests.last.page, 2);
    service.complete(3, count: 3);
    await tester.pump();
  });

  testWidgets('安全模式聚合入口不受首页不支持评级的站点封锁', (tester) async {
    await tester
        .runAsync(() => HiveSetup.settingsBox.put('app_settings', const {
              'safeMode': true,
              'onboardingComplete': true,
            }));
    final service = _ControlledService();
    await pumpPage(tester, service,
        capabilities: const BooruCapabilities(ratingFilter: false));
    expect(find.byType(TextField), findsOneWidget);
    service.complete(0, count: 1);
    await tester.pump();
    expect(find.text('Server a 1'), findsOneWidget);
  });

  testWidgets('安全模式切换清除旧结果并使在途搜索失效', (tester) async {
    final service = _ControlledService();
    final container = await pumpPage(tester, service);
    service.complete(0, count: 1, includePost: false);
    await tester.pump();
    expect(find.text('Server a 1'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'new');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(service.requests, hasLength(2));
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).setSafeMode(true),
    );
    await tester.pump();
    expect(service.requests, hasLength(3));
    expect(find.text('Server a 1'), findsNothing);

    service.complete(1, count: 9, includePost: false);
    await tester.pump();
    expect(find.text('Server a 9'), findsNothing);
    service.complete(2, count: 2, includePost: false);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.text('Server a 2'), findsOneWidget);
    expect(find.text('Server a 1'), findsNothing);
  });
  testWidgets('安全模式下不支持的站点芯片禁用且不显示选中', (tester) async {
    await tester.runAsync(() => UserServerRepo().save(BooruServer(
          id: 'c',
          name: 'Server c',
          baseUrl: 'https://c.test',
          type: BooruType.kvs,
          createdAt: DateTime(2026),
        )));
    final service = _ControlledService(safeMode: true);
    await pumpPage(tester, service);
    final chip = tester.widget<FilterChip>(find.ancestor(
      of: find.text('Server c'),
      matching: find.byType(FilterChip),
    ));
    expect(chip.onSelected, isNull);
    expect(chip.selected, isFalse);
  });
  testWidgets('初值自动查询并显示逐站状态，改站点选择清空结果', (tester) async {
    final service = AggregatedSearchService(
      registry: BooruRegistry(),
      ratingFor: (_) => null,
      repositoryFactory: (server) => _OnePostRepo(server.id),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aggregatedSearchServiceProvider.overrideWithValue(service),
        ],
        child: const MaterialApp(
          home: AggregatedSearchPage(initialQuery: 'cat_ears'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(Timeline), findsOneWidget);
    expect(find.text('Server a 1'), findsOneWidget);
    expect(find.text('Server b 1'), findsOneWidget);

    await tester.tap(find.text('Server b'));
    await tester.pump();
    expect(find.text(T.aggregateSearchHint), findsOneWidget);
    expect(find.text(T.aggregateSearchSelectServers), findsOneWidget);
  });
}

class _ControlledService extends AggregatedSearchService {
  _ControlledService({super.safeMode = false})
      : super(
          registry: BooruRegistry(),
          ratingFor: (_) => null,
        );

  final requests = <({
    List<BooruServer> servers,
    int page,
    Completer<AggregatedSearchResult> completer
  })>[];

  @override
  Future<AggregatedSearchResult> search(
      {required List<BooruServer> servers,
      required String query,
      int page = 1,
      int perServerLimit = 20}) {
    final completer = Completer<AggregatedSearchResult>();
    requests.add((servers: servers, page: page, completer: completer));
    return completer.future;
  }

  void complete(int index,
      {required int count, bool hasMore = false, bool includePost = true}) {
    requests[index].completer.complete(AggregatedSearchResult(
          posts: [
            if (includePost)
              PostSummary(
                  id: '$count',
                  serverId: 'a',
                  thumbnailUrl: '',
                  sampleUrl: '',
                  originalUrl: '',
                  tags: const [],
                  aspectRatio: 1,
                  width: 100,
                  height: 100,
                  rating: 's',
                  score: count)
          ],
          statuses: [
            AggregatedServerStatus(
                serverId: 'a',
                serverName: 'Server a',
                ok: true,
                count: count,
                hasMore: hasMore)
          ],
        ));
  }
}

class _OnePostRepo implements BooruRepository {
  _OnePostRepo(this.serverId);

  @override
  final String serverId;

  @override
  void dispose() {}

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async =>
      BooruPageResult(
        posts: [
          PostSummary(
            id: '1',
            serverId: serverId,
            thumbnailUrl: 'https://x.test/1.jpg',
            sampleUrl: '',
            originalUrl: '',
            tags: const ['cat_ears'],
            aspectRatio: 1,
            width: 100,
            height: 100,
            rating: 's',
            score: 1,
          ),
        ],
        hasMore: false,
      );

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async => [];

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      const [];

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => const [];

  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;

  @override
  Map<String, String> get mediaHeaders => const {};
}
