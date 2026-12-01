// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/util/image_cache_manager.dart';
import 'package:boorunova/foundation/util/perceptual_hash.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/aggregated_search.dart';
import 'package:boorunova/presentation/widgets/favorites/favorite_dedup_sheet.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_prefetch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Future<Uint8List> _renderGradientPng({
  required int width,
  required int height,
  required Color start,
  required Color end,
  Alignment begin = Alignment.centerLeft,
  Alignment stop = Alignment.centerRight,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(
          (begin.x + 1) / 2 * width,
          (begin.y + 1) / 2 * height,
        ),
        Offset(
          (stop.x + 1) / 2 * width,
          (stop.y + 1) / 2 * height,
        ),
        [start, end],
      ),
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  pic.dispose();
  return bd!.buffer.asUint8List();
}

List<int> _buildMockDnsResponse(List<int> query, List<int> ipv4) {
  final tx0 = query.isNotEmpty ? query[0] : 0x12;
  final tx1 = query.length > 1 ? query[1] : 0x34;
  // 提取原 question 段（从偏移 12 到结尾）
  final question = query.length > 12 ? query.sublist(12) : <int>[];
  return <int>[
    tx0, tx1,
    0x81, 0x80, // QR=1, RD=1, RA=1, RCODE=0
    0x00, 0x01, // QDCOUNT=1
    0x00, 0x01, // ANCOUNT=1
    0x00, 0x00,
    0x00, 0x00,
    ...question,
    // Answer: compression pointer to offset 12
    0xC0, 0x0C,
    0x00, 0x01, // TYPE A
    0x00, 0x01, // CLASS IN
    0x00, 0x00, 0x00, 0x78, // TTL 120s
    0x00, 0x04, // RDLENGTH 4
    ...ipv4,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Perceptual dHash & Visual Dedup', () {
    test('hammingDistance64 counts full 64-bit differences including MSB', () {
      expect(hammingDistance64(0, 0), 0);
      expect(hammingDistance64(0, 0xF), 4);
      expect(hammingDistance64(0, -1), 64);
      expect(hammingDistance64(1 << 63, 0), 1);
      expect(areVisuallySimilar(0x00FF, 0x00F0, maxDistance: 4), isTrue);
      expect(areVisuallySimilar(0x00FF, 0x0000, maxDistance: 4), isFalse);
    });

    test('computeDHash64FromImageBytes matches scaled gradient and separates reversed gradient',
        () async {
      final leftToRightBig = await _renderGradientPng(
        width: 128,
        height: 96,
        start: Colors.black,
        end: Colors.white,
      );
      final leftToRightSmall = await _renderGradientPng(
        width: 48,
        height: 36,
        start: const Color(0xFF080808),
        end: const Color(0xFFF6F6F6),
      );
      final rightToLeft = await _renderGradientPng(
        width: 64,
        height: 48,
        start: Colors.white,
        end: Colors.black,
      );

      final h1 = await computeDHash64FromImageBytes(leftToRightBig);
      final h2 = await computeDHash64FromImageBytes(leftToRightSmall);
      final h3 = await computeDHash64FromImageBytes(rightToLeft);

      expect(h1, isNotNull);
      expect(h2, isNotNull);
      expect(h3, isNotNull);
      expect(areVisuallySimilar(h1!, h2!), isTrue);
      expect(hammingDistance64(h1, h3!), greaterThan(32));
    });

    test('collapseAggregatedDuplicatesVisual & findFavoriteDuplicates keep highest resolution',
        () {
      const lowRes = PostSummary(
        id: '10',
        serverId: 's1',
        thumbnailUrl: 'https://a/t1.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: ['1girl'],
        aspectRatio: 1,
        width: 800,
        height: 600,
        rating: 's',
        score: 5,
      );
      const highRes = PostSummary(
        id: '20',
        serverId: 's2',
        thumbnailUrl: 'https://b/t2.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: ['1girl'],
        aspectRatio: 1,
        width: 2400,
        height: 1800,
        rating: 's',
        score: 20,
      );
      const distinct = PostSummary(
        id: '30',
        serverId: 's2',
        thumbnailUrl: 'https://b/t3.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: ['scenery'],
        aspectRatio: 1,
        width: 1000,
        height: 1000,
        rating: 's',
        score: 10,
      );

      final base = collapseAggregatedDuplicates(const [lowRes, highRes, distinct]);
      expect(base.length, 3);

      final hashes = <String, int>{
        's1/10': 0x0000FFFF0000FFFF,
        's2/20': 0x0000FFFF0000FFFE, // Hamming 1 -> visually similar
        's2/30': 0xFFFF0000FFFF0000, // Hamming 64 -> distinct
      };
      final visual = collapseAggregatedDuplicatesVisual(base, hashes);
      expect(visual.length, 2);
      expect(visual.first.primary.id, '20');
      expect(visual.first.mirrors.length, 2);
      expect(visual.first.matchReason, 'visual');

      final favs = <BooruPost>[
        lowRes.toPost(),
        highRes.toPost(),
        distinct.toPost(),
      ];
      final clusters = findFavoriteDuplicates(favs, dHashesByPostKey: hashes);
      expect(clusters.length, 1);
      expect(clusters.first.keep.id, '20');
      expect(clusters.first.duplicates.map((e) => e.id), ['10']);
    });
  });

  group('Velocity-Aware Scroll Prefetch', () {
    test('ScrollVelocityTracker detects fling and lookaheadThumbnailUrls pauses during fling',
        () {
      final tracker = ScrollVelocityTracker(flingThresholdPxPerSec: 2000);
      tracker.record(0, 1000);
      tracker.record(100, 1100); // 1000 px/s -> calm
      expect(tracker.isFlinging, isFalse);

      // Fast fling: 500 px in 100 ms = 5000 px/s
      tracker.record(600, 1200);
      expect(tracker.isFlinging, isTrue);

      final posts = List<PostSummary>.generate(
        20,
        (i) => PostSummary(
          id: '$i',
          serverId: 's1',
          thumbnailUrl: 'https://cdn.test/$i.jpg',
          sampleUrl: '',
          originalUrl: '',
          tags: const [],
          aspectRatio: 1,
          width: 400,
          height: 400,
          rating: 's',
          score: 0,
        ),
      );

      expect(
        lookaheadThumbnailUrls(
          posts,
          firstVisibleIndex: 4,
          columns: 3,
          lookaheadRows: 2,
          isFlinging: true,
        ),
        isEmpty,
      );

      tracker.reset();
      expect(tracker.isFlinging, isFalse);

      final urls = lookaheadThumbnailUrls(
        posts,
        firstVisibleIndex: 4,
        columns: 3,
        lookaheadRows: 2,
        isFlinging: false,
      );
      expect(urls.length, 6);
      expect(urls.first, 'https://cdn.test/4.jpg');
      expect(urls.last, 'https://cdn.test/9.jpg');
    });
  });

  group('Cloudflare status, suppression & verification bus', () {
    late Directory tempDir;

    setUp(() async {
      CloudflareChallengeBus.resetForTest();
      tempDir = Directory.systemTemp.createTempSync('bn_s3d_cf_');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
    });

    tearDown(() async {
      CloudflareChallengeBus.resetForTest();
      await CloudflareCookieStore.clear();
      await Hive.deleteFromDisk();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('CloudflareCookieStore.statusFor distinguishes none, valid, and expiringSoon',
        () async {
      final uri = Uri.parse('https://cf-test.example.org/posts');
      expect(
        CloudflareCookieStore.statusFor(uri).state,
        CloudflareClearanceState.none,
      );

      await CloudflareCookieStore.save(uri, {'cf_clearance': 'tok_123'});
      final validStatus = CloudflareCookieStore.statusFor(uri);
      expect(validStatus.state, CloudflareClearanceState.valid);

      DateTime futureClock() => DateTime.now().add(const Duration(minutes: 25));
      final expiringStatus =
          CloudflareCookieStore.statusFor(uri, clock: futureClock);
      expect(expiringStatus.state, CloudflareClearanceState.expiringSoon);
    });

    test('runSuppressed suppresses popup stream while still tracking activeChallengeHosts until notifyVerified',
        () async {
      final events = <CloudflareChallengeEvent>[];
      final verified = <Uri>[];
      final sub1 = CloudflareChallengeBus.stream.listen(events.add);
      final sub2 = CloudflareChallengeBus.verifiedStream.listen(verified.add);

      final uri = Uri.parse('https://poll.example.org/posts');
      await CloudflareChallengeBus.runSuppressed(() async {
        CloudflareChallengeBus.report(uri);
      });
      await Future<void>.delayed(Duration.zero);

      expect(events, isEmpty);
      expect(
        CloudflareChallengeBus.activeChallengeHosts.value,
        contains('poll.example.org'),
      );

      CloudflareChallengeBus.notifyVerified(uri);
      await Future<void>.delayed(Duration.zero);

      expect(
        CloudflareChallengeBus.activeChallengeHosts.value,
        isNot(contains('poll.example.org')),
      );
      expect(verified, [uri]);

      await sub1.cancel();
      await sub2.cancel();
    });
  });

  group('DoH warmUp & benchmarkPresets', () {
    test('warmUp populates cache and benchmarkPresets orders fastest first',
        () async {
      final fastServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final slowServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await fastServer.close(force: true);
        await slowServer.close(force: true);
      });

      fastServer.listen((req) async {
        final body = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        req.response.statusCode = HttpStatus.ok;
        req.response.add(_buildMockDnsResponse(body, [1, 2, 3, 4]));
        await req.response.close();
      });
      slowServer.listen((req) async {
        final body = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        await Future<void>.delayed(const Duration(milliseconds: 90));
        req.response.statusCode = HttpStatus.ok;
        req.response.add(_buildMockDnsResponse(body, [5, 6, 7, 8]));
        await req.response.close();
      });

      final fastUrl = 'http://127.0.0.1:${fastServer.port}/dns-query';
      final slowUrl = 'http://127.0.0.1:${slowServer.port}/dns-query';

      final resolver = DohResolver(enabled: true, endpoint: fastUrl);
      final warmed = await resolver.warmUp([
        'site-a.example.test',
        'site-b.example.test',
        '127.0.0.1', // IP literal skipped
      ]);
      expect(warmed, 2);
      expect(resolver.cacheSize, 2);

      final presets = <DohPreset>[
        DohPreset('slow', 'SlowNode', slowUrl),
        DohPreset('fast', 'FastNode', fastUrl),
      ];
      final bench = await DohResolver.benchmarkPresets(
        testHost: 'bench.example.test',
        presets: presets,
      );
      expect(bench.length, 2);
      expect(bench.first.ok, isTrue);
      expect(bench.first.preset.id, 'fast');
      expect(bench.last.preset.id, 'slow');
    });
  });

  group('Disk cache quota & favorite thumbnail pinning', () {
    test('planEviction skips pinnedFileNames and evicts unpinned LRU entries first',
        () {
      const pinnedUrl = 'https://cdn.test/fav_thumb.jpg';
      final pinnedNames = ImageCacheManager.pinnedFileNamesForUrls([pinnedUrl]);
      expect(pinnedNames.length, 1);
      final pinnedName = pinnedNames.first;

      final entries = <CacheEntry>[
        CacheEntry(
          path: '/cache/$pinnedName',
          bytes: 400,
          accessed: DateTime.utc(2026, 1, 1), // oldest, but pinned!
          modified: DateTime.utc(2026, 1, 1),
        ),
        CacheEntry(
          path: '/cache/unpinned_old',
          bytes: 400,
          accessed: DateTime.utc(2026, 1, 2),
          modified: DateTime.utc(2026, 1, 2),
        ),
        CacheEntry(
          path: '/cache/unpinned_new',
          bytes: 400,
          accessed: DateTime.utc(2026, 1, 3),
          modified: DateTime.utc(2026, 1, 3),
        ),
      ];

      final plan = planEviction(
        entries,
        maxBytes: 800,
        pinnedFileNames: pinnedNames,
      );
      expect(plan.toDelete.map((e) => e.path), ['/cache/unpinned_old']);
      expect(plan.freedBytes, 400);
    });

    test('AppSettings persists diskCacheMaxMb and pinFavoriteThumbnails', () {
      const s = AppSettings(diskCacheMaxMb: 1024, pinFavoriteThumbnails: false);
      final roundTrip = AppSettings.fromJson(s.toJson());
      expect(roundTrip.diskCacheMaxMb, 1024);
      expect(roundTrip.pinFavoriteThumbnails, isFalse);

      // Invalid quota normalizes back to default 512
      final invalid = AppSettings.fromJson({'diskCacheMaxMb': 9999});
      expect(invalid.diskCacheMaxMb, defaultDiskCacheMaxMb);
    });
  });
}
