// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/util/download_orchestrator.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/dynamic_shortcuts_coordinator.dart';
import 'package:boorunova/presentation/screens/downloads/downloads_page.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/video_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const MethodChannel _galChannel = MethodChannel('gal');

List<int> _dnsAResponse(List<int> ip, {int ttl = 300}) {
  final name = <int>[4, ...'host'.codeUnits, 4, ...'test'.codeUnits, 0];
  return <int>[
    0x12, 0x34,
    0x81, 0x80,
    0x00, 0x01,
    0x00, 0x01,
    0x00, 0x00,
    0x00, 0x00,
    ...name,
    0x00, 0x01,
    0x00, 0x01,
    0xC0, 0x0C,
    0x00, 0x01,
    0x00, 0x01,
    (ttl >> 24) & 0xFF, (ttl >> 16) & 0xFF, (ttl >> 8) & 0xFF, ttl & 0xFF,
    0x00, 0x04,
    ...ip,
  ];
}

PostSummary _samplePost(String server, String id) => PostSummary(
      id: id,
      serverId: server,
      thumbnailUrl: 'http://127.0.0.1:1/$id.jpg',
      sampleUrl: 'http://127.0.0.1:1/$id.jpg',
      originalUrl: 'http://127.0.0.1:1/$id.jpg',
      tags: const ['tag_a'],
      width: 400,
      height: 600,
      aspectRatio: 400 / 600,
      rating: 's',
      score: 5,
    );

class _FakeDownloadsRepo extends UserDownloadsRepo {
  _FakeDownloadsRepo(List<DownloadEntry> initial)
      : _entries = List<DownloadEntry>.from(initial);

  final List<DownloadEntry> _entries;

  @override
  List<DownloadEntry> getAll() => List<DownloadEntry>.unmodifiable(_entries);

  @override
  Future<void> remove(
    String postId, {
    String? serverId,
    bool deleteLocalFile = false,
  }) async {
    _entries.removeWhere(
      (e) =>
          e.postId == postId &&
          (serverId == null || e.serverId == serverId),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Per-item DownloadOrchestrator queue determinism', () {
    late Directory tmp;
    late Directory dlDir;
    late HttpServer server;
    HttpOverrides? prevOverrides;

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      tmp = await Directory.systemTemp.createTemp('bn_p6_6d_dl_');
      dlDir = Directory('${tmp.path}${Platform.pathSeparator}out')
        ..createSync(recursive: true);
      await HiveSetup.init(dirPath: tmp.path);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_galChannel, (call) async {
        if (call.method == 'hasAccess' || call.method == 'requestAccess') {
          return true;
        }
        return null;
      });
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType('image', 'jpeg');
        // Minimal JPEG header bytes
        req.response.add(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0xFF, 0xD9]);
        await req.response.close();
      });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_galChannel, null);
      await server.close(force: true);
      HttpOverrides.global = prevOverrides;
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    test('honors distinct per-item filenameTemplate and tagSidecar in one batch',
        () async {
      final base = 'http://127.0.0.1:${server.port}';
      final items = [
        PendingDownload(
          url: '$base/p1.jpg',
          postId: '101',
          namespace: 'srv',
          addedAt: DateTime(2026),
          filenameTemplate: 'alpha_{id}',
          tagSidecar: 'txt',
          templateContextJson: const DownloadTemplateContext(
            site: 'srv',
            postId: '101',
            tags: ['sky', 'cloud'],
          ).toJson(),
        ),
        PendingDownload(
          url: '$base/p2.jpg',
          postId: '202',
          namespace: 'srv',
          addedAt: DateTime(2026),
          filenameTemplate: 'beta_{id}',
          tagSidecar: 'none',
          templateContextJson: const DownloadTemplateContext(
            site: 'srv',
            postId: '202',
            tags: ['forest'],
          ).toJson(),
        ),
      ];

      final res = await DownloadOrchestrator.runPendingItems(
        items: items,
        downloadPath: dlDir.path,
        concurrency: 2,
        serverRepo: UserServerRepo(),
        defaultFilenameTemplate: '',
        defaultTagSidecar: 'none',
      );

      expect(res.successCount, 2);
      expect(res.failCount, 0);

      final names = dlDir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      expect(names.any((n) => n.startsWith('alpha_101') && n.endsWith('.jpg')),
          isTrue);
      expect(names.any((n) => n.startsWith('alpha_101') && n.endsWith('.txt')),
          isTrue);
      expect(names.any((n) => n.startsWith('beta_202') && n.endsWith('.jpg')),
          isTrue);
      expect(names.any((n) => n.startsWith('beta_202') && n.endsWith('.txt')),
          isFalse);
    });
  });

  group('DownloadsPage confirmable verify dialog', () {
    late Directory tmp;
    late _FakeDownloadsRepo repo;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bn_p6_6d_dlpage_');
      await HiveSetup.init(dirPath: tmp.path);
      final intactFile = File('${tmp.path}${Platform.pathSeparator}ok.mp4')
        ..writeAsBytesSync(const [1, 2, 3, 4]);
      repo = _FakeDownloadsRepo([
        DownloadEntry(
          postId: '1',
          imageUrl: 'http://127.0.0.1:1/ok.mp4',
          localPath: intactFile.path,
          downloadedAt: DateTime(2026),
          serverId: 's1',
        ),
        DownloadEntry(
          postId: '2',
          imageUrl: 'http://127.0.0.1:1/gone.mp4',
          localPath: '${tmp.path}${Platform.pathSeparator}does_not_exist.mp4',
          downloadedAt: DateTime(2026),
          serverId: 's1',
        ),
      ]);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    testWidgets('canceling prune deletes 0 records; confirming prunes missing',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [userDownloadsRepoProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: DownloadsPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Switch to Done tab (index 1)
      await tester.tap(find.textContaining(T.transfersDone));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      Future<void> flushRealIo() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
      }

      // Trigger verify local files -> wait for async File.exists() scan, then pump dialog
      await tester.tap(find.byTooltip(T.verifyLocalFiles));
      await tester.pump();
      await flushRealIo();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(T.verifyLocalFilesConfirmTitle), findsOneWidget);

      // Cancel -> 0 deletions
      await tester.tap(find.text(T.cancel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(repo.getAll(), hasLength(2));

      // Trigger again -> Confirm Prune -> missing entry removed, intact kept
      await tester.tap(find.byTooltip(T.verifyLocalFiles));
      await tester.pump();
      await flushRealIo();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(T.verifyLocalFilesPruneAction), findsOneWidget);
      await tester.tap(find.text(T.verifyLocalFilesPruneAction));
      await tester.pump();
      await flushRealIo();
      await tester.pump(const Duration(milliseconds: 300));

      final remaining = repo.getAll();
      expect(remaining, hasLength(1));
      expect(remaining.first.postId, '1');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('DynamicShortcutsCoordinator & PendingIntentGate', () {
    final now = DateTime(2026);
    final servers = [
      BooruServer(
        id: 's1',
        name: 'Alpha Site',
        baseUrl: 'https://alpha.example.test',
        type: BooruType.danbooru,
        createdAt: now,
      ),
      BooruServer(
        id: 's2',
        name: 'Pinned Beta',
        baseUrl: 'https://beta.example.test',
        type: BooruType.gelbooru,
        createdAt: now,
      ),
    ];
    final searches = [
      SavedSearch(
        id: 'q1',
        name: 'Regular Search',
        query: 'landscape',
        createdAt: now,
        subscribed: false,
      ),
      SavedSearch(
        id: 'q2',
        name: 'Subscribed Artist',
        query: 'artist:alice',
        createdAt: now,
        subscribed: true,
      ),
    ];

    test('returns empty list when locked or incognito', () {
      expect(
        buildDynamicShortcuts(
          servers: servers,
          pinnedIds: const {'s2'},
          savedSearches: searches,
          locked: true,
          incognito: false,
        ),
        isEmpty,
      );
      expect(
        buildDynamicShortcuts(
          servers: servers,
          pinnedIds: const {'s2'},
          savedSearches: searches,
          locked: false,
          incognito: true,
        ),
        isEmpty,
      );
    });

    test('prioritizes pinned servers and subscribed searches when unlocked', () {
      final items = buildDynamicShortcuts(
        servers: servers,
        pinnedIds: const {'s2'},
        savedSearches: searches,
        locked: false,
        incognito: false,
      );
      expect(items, hasLength(4));
      expect(items.first.id, 'srv_s2');
      expect(items.first.uri, 'boorunova://server?id=s2');
      expect(items[2].id, 'srch_q2');
      expect(items[2].uri, contains('boorunova://search'));
    });

    test('resolves boorunova://server and gates behind PendingIntentGate', () {
      const payload = IncomingIntentPayload(
        type: 'url',
        url: 'boorunova://server?id=s2',
      );
      final action = resolveIncomingIntent(payload, servers);
      expect(action.kind, IncomingIntentActionKind.switchServer);
      expect(action.serverId, 's2');

      final gate = PendingIntentGate();
      expect(
        gate.submit(payload, locked: true, splashVisible: false),
        isNull,
      );
      expect(
        gate.flushIfReady(locked: true, splashVisible: false),
        isNull,
      );
      final released = gate.flushIfReady(locked: false, splashVisible: false);
      expect(released?.url, 'boorunova://server?id=s2');
    });
  });

  group('DohResolver persistent HttpClient reuse', () {
    late HttpServer dohServer;
    HttpOverrides? prevOverrides;

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      dohServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      dohServer.listen((req) async {
        await req.drain<void>();
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType =
              ContentType('application', 'dns-message', charset: 'binary')
          ..add(_dnsAResponse(const [198, 51, 100, 9]));
        await req.response.close();
      });
    });

    tearDown(() async {
      await dohServer.close(force: true);
      HttpOverrides.global = prevOverrides;
    });

    test('reuses single HttpClient across queries and recreates after close()',
        () async {
      final resolver = DohResolver(
        enabled: true,
        endpoint: 'http://127.0.0.1:${dohServer.port}/dns-query',
      );
      addTearDown(() => resolver.close(force: true));

      final ip1 = await resolver.lookup('one.example.test');
      final ip2 = await resolver.lookup('two.example.test');
      final ip3 = await resolver.lookup('three.example.test');
      expect(ip1?.address, '198.51.100.9');
      expect(ip2?.address, '198.51.100.9');
      expect(ip3?.address, '198.51.100.9');
      expect(resolver.createdClientCount, 1);

      resolver.close(force: true);
      final ip4 = await resolver.lookup('four.example.test');
      expect(ip4?.address, '198.51.100.9');
      expect(resolver.createdClientCount, 2);
    });
  });

  group('Timeline & VideoFeed pagination key stability', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bn_p6_6d_grid_');
      await HiveSetup.init(dirPath: tmp.path);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    testWidgets('Timeline keeps stable grid key across isLoading toggle',
        (tester) async {
      final loading = ValueNotifier<bool>(false);
      addTearDown(loading.dispose);
      final posts = [_samplePost('s1', '1'), _samplePost('s1', '2')];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CustomScrollView(
              slivers: [
                ValueListenableBuilder<bool>(
                  valueListenable: loading,
                  builder: (_, isLoading, __) => Timeline(
                    posts: posts,
                    crossAxisCount: 2,
                    isLoading: isLoading,
                    onPostTap: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final k1 = tester
          .widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid))
          .key;
      loading.value = true;
      await tester.pump();
      final k2 = tester
          .widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid))
          .key;
      loading.value = false;
      await tester.pump();
      final k3 = tester
          .widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid))
          .key;

      expect(k2, equals(k1));
      expect(k3, equals(k1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('VideoFeed keeps stable grid key across isLoading toggle',
        (tester) async {
      final loading = ValueNotifier<bool>(false);
      addTearDown(loading.dispose);
      final posts = [_samplePost('s1', '10'), _samplePost('s1', '11')];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CustomScrollView(
              slivers: [
                ValueListenableBuilder<bool>(
                  valueListenable: loading,
                  builder: (_, isLoading, __) => VideoFeed(
                    posts: posts,
                    isLoading: isLoading,
                    onPostTap: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final k1 = tester
          .widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid))
          .key;
      loading.value = true;
      await tester.pump();
      final k2 = tester
          .widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid))
          .key;
      expect(k2, equals(k1));
      await tester.pumpWidget(const SizedBox());
    });
  });
}
