// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/mirror_failover.dart';
import 'package:boorunova/foundation/util/download_orchestrator.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/watchlist_state.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';
import 'package:boorunova/presentation/screens/downloads/downloads_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  group('PendingDownload & DownloadTemplateContext parity', () {
    test('round-trips filenameTemplate, tagSidecar & templateContext', () {
      const ctx = DownloadTemplateContext(
        site: 'danbooru',
        postId: '9981',
        artist: 'mika_pikazo',
        character: 'hatsune_miku',
        rating: 's',
        score: 320,
        tags: ['1girl', 'hatsune_miku'],
      );
      final pending = PendingDownload(
        url: 'https://example.com/9981.png',
        postId: '9981',
        namespace: 'danbooru',
        addedAt: DateTime(2026, 6, 1),
        headers: const {'Referer': 'https://danbooru.donmai.us'},
        filenameTemplate: '{site}/{artist}/{id}',
        tagSidecar: 'json',
        templateContextJson: ctx.toJson(),
      );

      final decoded = PendingDownload.fromJson(pending.toJson())!;
      expect(decoded.filenameTemplate, '{site}/{artist}/{id}');
      expect(decoded.tagSidecar, 'json');
      expect(decoded.templateContext?.artist, 'mika_pikazo');
      expect(decoded.templateContext?.tags, ['1girl', 'hatsune_miku']);

      // Backward compatibility with legacy queue records lacking new fields.
      final legacy = PendingDownload.fromJson({
        'url': 'https://example.com/old.jpg',
        'postId': '100',
        'namespace': 'yandere',
        'addedAt': 1000,
      })!;
      expect(legacy.filenameTemplate, '');
      expect(legacy.tagSidecar, 'none');
      expect(legacy.templateContext, isNull);
    });
  });

  group('TransferCenter EMA speed & per-item cancel isolation', () {
    test('computes throttled EMA speed and isolates per-item cancellation', () {
      var now = DateTime(2026, 1, 1);
      final center = TransferCenter(clock: () => now);
      final tokenA = CancelToken();
      final tokenB = CancelToken();

      center.start(
        url: 'https://x.test/a.png',
        postId: '1',
        serverId: 's1',
        cancelToken: tokenA,
        filenameTemplate: '{site}/{id}',
        tagSidecar: 'txt',
      );
      center.start(
        url: 'https://x.test/b.png',
        postId: '2',
        serverId: 's1',
        cancelToken: tokenB,
      );

      // Advance 500ms, receive 500KB -> ~1MB/s
      now = now.add(const Duration(milliseconds: 500));
      center.progress(
        'https://x.test/a.png',
        0.5,
        postId: '1',
        receivedBytes: 500 * 1024,
        totalBytes: 1000 * 1024,
      );
      final itemA = center.running.firstWhere((e) => e.postId == '1');
      expect(itemA.receivedBytes, 500 * 1024);
      expect(itemA.totalBytes, 1000 * 1024);
      expect(itemA.bytesPerSecond, greaterThan(900 * 1024));
      expect(itemA.filenameTemplate, '{site}/{id}');
      expect(itemA.tagSidecar, 'txt');

      // Update within 50ms is throttled so Riverpod listeners aren't flooded.
      now = now.add(const Duration(milliseconds: 50));
      center.progress(
        'https://x.test/a.png',
        0.6,
        postId: '1',
        receivedBytes: 600 * 1024,
        totalBytes: 1000 * 1024,
      );
      expect(
        center.running.firstWhere((e) => e.postId == '1').receivedBytes,
        500 * 1024,
      );

      // Cancelling item A must NOT cancel item B.
      expect(center.cancelItem('1|https://x.test/a.png'), isTrue);
      expect(tokenA.isCancelled, isTrue);
      expect(tokenB.isCancelled, isFalse);
    });
  });

  group('DownloadOrchestrator local integrity & Watchlist digest', () {
    test('findMissingLocalEntries detects deleted files', () async {
      final dir = await Directory.systemTemp.createTemp('bn_verify_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final existingFile = File('${dir.path}${Platform.pathSeparator}ok.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final missingPath = '${dir.path}${Platform.pathSeparator}gone.jpg';

      final missing = await DownloadOrchestrator.findMissingLocalEntries([
        DownloadEntry(
          postId: '1',
          imageUrl: 'https://x.test/ok.jpg',
          localPath: existingFile.path,
          downloadedAt: DateTime(2026),
        ),
        DownloadEntry(
          postId: '2',
          imageUrl: 'https://x.test/gone.jpg',
          localPath: missingPath,
          downloadedAt: DateTime(2026),
        ),
      ]);
      expect(missing.map((e) => e.postId).toList(), ['2']);
    });

    test('filterUnreadDigestPosts enforces SafeMode, blacklist and limit', () {
      PostSummary mk(String id, String rating, List<String> tags) => PostSummary(
            id: id,
            serverId: 's1',
            thumbnailUrl: 'https://x.test/$id.jpg',
            sampleUrl: 'https://x.test/$id.jpg',
            originalUrl: 'https://x.test/$id.jpg',
            tags: tags,
            width: 1000,
            height: 1000,
            rating: rating,
            score: 10,
            aspectRatio: 1,
          );
      final bl = compileBlacklist({1: const BooruTag(name: 'blocked')});
      final posts = [
        mk('1', 's', ['scenery']),
        mk('2', 'e', ['nsfw']),
        mk('3', 's', ['blocked']),
        mk('4', 's', ['sky']),
        mk('5', 's', ['old_post']),
      ];

      final digest = filterUnreadDigestPosts(
        fetched: posts,
        newCount: 4,
        safeMode: true,
        blacklist: bl,
      );
      expect(digest.map((p) => p.id).toList(), ['1', '4']);
    });
  });

  group('MirrorFailoverCoordinator diagnostics & loopback probe', () {
    HttpOverrides? savedOverrides;

    setUp(() {
      savedOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = savedOverrides;
    });

    test('activeStickySnapshot, clearServer & probeMirrors over loopback HTTP',
        () async {
      final primary = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final mirror = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await primary.close(force: true);
        await mirror.close(force: true);
      });

      primary.listen((req) {
        req.response.statusCode = 200;
        req.response.close();
      });
      mirror.listen((req) {
        if (req.method == 'HEAD') {
          req.response.statusCode = 405;
        } else {
          req.response.statusCode = 200;
          req.response.write('ok');
        }
        req.response.close();
      });

      final pUrl = 'http://127.0.0.1:${primary.port}';
      final mUrl = 'http://127.0.0.1:${mirror.port}';

      final coord = MirrorFailoverCoordinator();
      coord.recordSuccess('srv1', mUrl);
      expect(coord.activeStickySnapshot(), {'srv1': mUrl});
      coord.clearServer('srv1');
      expect(coord.activeStickySnapshot(), isEmpty);

      final results = await probeMirrors(
        primaryBaseUrl: pUrl,
        mirrors: [mUrl],
        timeout: const Duration(seconds: 3),
      );
      expect(results, hasLength(2));
      expect(results[0].isPrimary, isTrue);
      expect(results[0].reachable, isTrue);
      expect(results[0].statusCode, 200);
      expect(results[1].isPrimary, isFalse);
      expect(results[1].reachable, isTrue);
      expect(results[1].statusCode, 200);
    });
  });

  group('DownloadsPage persisted queue & verify controls', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('bn_dl5d_');
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('shows persisted pending queue with Resume & Clear controls',
        (tester) async {
      await tester.runAsync(() async {
        await DownloadQueueStore().add([
          PendingDownload(
            url: 'https://x.test/queued_art.png',
            postId: '777',
            namespace: 'danbooru',
            addedAt: DateTime.now(),
          ),
        ]);
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: DownloadsPage()),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();

      expect(find.textContaining(T.pendingQueueSection), findsOneWidget);
      expect(find.text(T.resumeQueueAction), findsOneWidget);
      expect(find.text(T.clearQueueAction), findsOneWidget);
      expect(find.text('queued_art.png'), findsOneWidget);
    });
  });
}
