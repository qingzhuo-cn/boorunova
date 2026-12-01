import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/watchlist_state.dart';
import 'package:boorunova/presentation/screens/watchlist/watchlist_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _summary(String id, {String serverId = 's1'}) => PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://cdn.example.com/$id.jpg',
      sampleUrl: 'https://cdn.example.com/$id.jpg',
      originalUrl: 'https://cdn.example.com/$id.jpg',
      tags: const ['tag_a'],
      aspectRatio: 1,
      width: 800,
      height: 800,
      rating: 's',
      score: 10,
    );

void main() {
  group('SavedSearch watch fields & computeWatchDiff', () {
    test('toJson omits default watch fields for legacy backup compatibility',
        () {
      final plain = SavedSearch(
        id: '1',
        name: 'Sky',
        query: 'sky',
        createdAt: DateTime(2026),
      );
      final map = plain.toJson();
      expect(map.containsKey('subscribed'), isFalse);
      expect(map.containsKey('unreadCount'), isFalse);
      expect(map.containsKey('lastSeenTopPostId'), isFalse);

      final restored = SavedSearch.fromJson(map)!;
      expect(restored.subscribed, isFalse);
      expect(restored.unreadCount, 0);
      expect(restored.anchorPostIds, isEmpty);
    });

    test('computeWatchDiff handles baseline seed, exact hit, deleted top, and overflow',
        () {
      final base = SavedSearch(
        id: '1',
        name: 'Artist',
        query: 'artist_a',
        createdAt: DateTime(2026),
        subscribed: true,
      );

      // 1) 首次检查建立基线，不误报 20 条未读
      final seed = computeWatchDiff(
        entry: base,
        fetched: [_summary('105'), _summary('104'), _summary('103')],
      );
      expect(seed.newCount, 0);
      expect(seed.latestTopPostId, '105');
      expect(seed.latestAnchorIds, ['105', '104', '103']);

      // 2) 精确命中上次顶部 ID（索引 2 → 2 条新作品）
      final seeded = base.copyWith(
        lastSeenTopPostId: '105',
        anchorPostIds: const ['105', '104', '103'],
      );
      final diff2 = computeWatchDiff(
        entry: seeded,
        fetched: [
          _summary('107'),
          _summary('106'),
          _summary('105'),
          _summary('104'),
        ],
      );
      expect(diff2.newCount, 2);
      expect(diff2.hasMoreUnread, isFalse);

      // 3) 顶帖 105 被删，依靠锚点 104 精准识别只有 1 条新作品（108）
      final diffDeletedTop = computeWatchDiff(
        entry: seeded,
        fetched: [_summary('108'), _summary('104'), _summary('103')],
      );
      expect(diffDeletedTop.newCount, 1);
      expect(diffDeletedTop.hasMoreUnread, isFalse);

      // 4) 全页皆高于旧 ID（数值比较 + hasMoreUnread）
      final diffOverflow = computeWatchDiff(
        entry: seeded,
        fetched: [_summary('202'), _summary('201'), _summary('200')],
      );
      expect(diffOverflow.newCount, 3);
      expect(diffOverflow.hasMoreUnread, isTrue);
    });
  });

  group('SavedSearchRepo & WatchlistNotifier integration', () {
    late Directory tempDir;
    late HttpServer server;

    setUp(() async {
      HttpOverrides.global = null;
      UserServerRepo.useCredentialStore(InMemoryCredentialStore());
      tempDir = await Directory.systemTemp.createTemp('bn_watchlist_');
      await HiveSetup.init(dirPath: tempDir.path);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode([
          {
            'id': 503,
            'file_url': 'https://cdn/503.jpg',
            'large_file_url': 'https://cdn/503.jpg',
            'preview_file_url': 'https://cdn/503_t.jpg',
            'image_width': 800,
            'image_height': 800,
            'tag_string': 'artist_x',
            'rating': 'g',
            'score': 20,
          },
          {
            'id': 502,
            'file_url': 'https://cdn/502.jpg',
            'large_file_url': 'https://cdn/502.jpg',
            'preview_file_url': 'https://cdn/502_t.jpg',
            'image_width': 800,
            'image_height': 800,
            'tag_string': 'artist_x',
            'rating': 'g',
            'score': 15,
          },
          {
            'id': 501,
            'file_url': 'https://cdn/501.jpg',
            'large_file_url': 'https://cdn/501.jpg',
            'preview_file_url': 'https://cdn/501_t.jpg',
            'image_width': 800,
            'image_height': 800,
            'tag_string': 'artist_x',
            'rating': 'g',
            'score': 10,
          },
        ]));
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await Hive.close();
      HiveSetup.resetForTest();
      JsonListStore.resetForTest();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('WatchlistNotifier checks subscribed search and updates unread count',
        () async {
      final serverRepo = UserServerRepo();
      await serverRepo.save(
        BooruServer(
          id: 'dan1',
          name: 'LocalDan',
          baseUrl: 'http://127.0.0.1:${server.port}',
          type: BooruType.danbooru,
          createdAt: DateTime(2026),
        ),
      );
      final savedRepo = SavedSearchRepo();
      final entry = SavedSearch.create(
        name: 'Artist X',
        query: 'artist_x',
        serverId: 'dan1',
        subscribed: true,
        lastSeenTopPostId: '501',
        anchorPostIds: const ['501'],
      );
      await savedRepo.save(entry);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(watchlistCheckProvider.notifier).checkAll();
      expect(container.read(totalUnreadSubscriptionsProvider), 2);
      final updated = savedRepo.getSubscribed().single;
      expect(updated.unreadCount, 2);

      await savedRepo.markAsRead(updated.id, latestTopPostId: '503');
      container.invalidate(savedSearchRepoProvider);
      expect(container.read(totalUnreadSubscriptionsProvider), 0);
    });

    test('WatchlistNotifier blocks ratingFilter:false sites under Safe Mode',
        () async {
      final serverRepo = UserServerRepo();
      await serverRepo.save(
        BooruServer(
          id: 'kvs1',
          name: 'VideoSite',
          baseUrl: 'http://127.0.0.1:${server.port}',
          type: BooruType.kvs,
          createdAt: DateTime(2026),
        ),
      );
      final savedRepo = SavedSearchRepo();
      final entry = SavedSearch.create(
        name: 'Clip',
        query: 'clip',
        serverId: 'kvs1',
        subscribed: true,
      );
      await savedRepo.save(entry);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(settingsProvider.notifier).setSafeMode(true);

      await container.read(watchlistCheckProvider.notifier).checkAll();
      final st = container.read(watchlistCheckProvider)[entry.id];
      expect(st?.status, WatchCheckStatus.blockedSafeMode);
    });
  });

  group('WatchlistPage widget', () {
    late Directory tempDir;

    setUp(() async {
      UserServerRepo.useCredentialStore(InMemoryCredentialStore());
      tempDir = Directory.systemTemp.createTempSync('bn_watchlist_ui_');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
      await Hive.openBox(HiveSetup.serversBoxName);
      await SavedSearchRepo().save(
        SavedSearch.create(
          name: 'Miku Watch',
          query: 'hatsune_miku',
          subscribed: true,
        ).copyWith(unreadCount: 4),
      );
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      JsonListStore.resetForTest();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('WatchlistPage renders unread badge and marks all read',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: WatchlistPage()),
        ),
      );
      await tester.pump();
      expect(find.text('Miku Watch'), findsOneWidget);
      expect(find.text('+4'), findsOneWidget);

      await tester.runAsync(() async {
        await SavedSearchRepo().markAllAsRead();
      });
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: WatchlistPage()),
        ),
      );
      await tester.pump();
      expect(find.text('+4'), findsNothing);
    });
  });
}
