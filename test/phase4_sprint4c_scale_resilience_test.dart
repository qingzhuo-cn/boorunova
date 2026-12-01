// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/database/sharded_record_store.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/mirror_failover.dart';
import 'package:boorunova/foundation/network/release_update_service.dart';
import 'package:boorunova/foundation/util/post_search_index.dart';
import 'package:boorunova/presentation/screens/favorites/favorite_filters.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

BooruPost _makePost(
  int i, {
  String serverId = 'danbooru',
  String rating = 's',
  List<String>? tags,
  String? source,
}) {
  return BooruPost(
    id: '$i',
    serverId: serverId,
    thumbnailUrl: 'https://cdn.example/t/$i.jpg',
    sampleUrl: 'https://cdn.example/s/$i.jpg',
    originalUrl: 'https://cdn.example/o/$i.jpg',
    tags: tags ?? <String>['1girl', 'solo', 'tag_${i % 100}', 'artist_${i % 250}'],
    aspectRatio: 1.0,
    width: 1200,
    height: 1200,
    rating: rating,
    score: i % 50,
    source: source,
    postUrl: 'https://booru.example/posts/$i',
  );
}

void main() {
  group('PostSearchIndex 10k parity & speed', () {
    final posts = List<BooruPost>.generate(10000, (i) {
      final rating = const ['s', 'q', 'e'][i % 3];
      final extra = i % 37 == 0
          ? ['blue_archive', 'starry_sky', 'x']
          : (i % 53 == 0 ? ['azur_lane', 'ab'] : <String>[]);
      return _makePost(
        i,
        serverId: i.isEven ? 'danbooru' : 'yandere',
        rating: rating,
        tags: ['1girl', 'tag_${i % 120}', ...extra],
        source: i % 101 == 0 ? 'https://pixiv.net/artworks/$i' : null,
      );
    });

    final index = PostSearchIndex<BooruPost>()
      ..rebuild(
        posts,
        (p) => PostSearchDocument(
          key: '${p.serverId}|${p.id}',
          tags: p.tags,
          rating: p.rating,
          serverId: p.serverId,
          source: p.source,
          postUrl: p.postUrl,
        ),
      );

    test('matches filterFavorites bit-for-bit across 1/2/3+ char & multi-token queries', () {
      const queries = <String>[
        '',
        'x',
        'ab',
        'blue_archive starry',
        'pixiv.net yandere',
        'tag_42 1girl',
        'nonexistent_xyz_tag',
      ];
      for (final q in queries) {
        for (final rating in <String?>[null, 's', 'q', 'e']) {
          final expected = filterFavorites(posts, query: q, rating: rating)
              .map((p) => p.id)
              .toList();
          final actual = index
              .search(query: q, rating: rating)
              .map((p) => p.id)
              .toList();
          expect(actual, expected, reason: 'mismatch for query="$q" rating=$rating');
        }
      }

      final allowKeys = {
        for (var i = 0; i < 500; i += 37) '${posts[i].serverId}|${posts[i].id}',
      };
      final expectedCol = filterFavorites(
        posts,
        query: 'blue_archive',
        collectionPostKeys: allowKeys,
      ).map((p) => p.id).toList();
      final actualCol = index
          .search(query: 'blue_archive', allowedKeys: allowKeys)
          .map((p) => p.id)
          .toList();
      expect(actualCol, expectedCol);

      // Smoke-check latency on 10k corpus
      final sw = Stopwatch()..start();
      for (var n = 0; n < 20; n++) {
        index.search(query: 'blue_archive starry', rating: 's');
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
    });
  });

  group('ShardedRecordStore & sharded Favorites/History repos', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bn_sprint4c_');
      HiveSetup.resetForTest();
      JsonListStore.resetForTest();
      ShardedRecordStore.resetForTest();
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('migrates legacy JsonListStore favorites to favorites_v2 without data loss', () async {
      final legacy = JsonListStore(HiveSetup.settingsBox, 'favorites');
      final p1 = _makePost(1, tags: ['hatsune_miku', 'sky']);
      final p2 = _makePost(2, tags: ['frieren', 'night']);
      await legacy.write([p1.toJson(), p2.toJson()]);

      final repo = UserFavoritesRepo();
      // Synchronous cold read before migration sees legacy entries immediately.
      expect(repo.getAll().map((p) => p.id).toList(), ['1', '2']);
      expect(repo.isFavorite('1', serverId: 'danbooru'), isTrue);

      // Adding a third item triggers transactional migration to favorites_v2 and removes legacy key.
      final p3 = _makePost(3, tags: ['frieren', 'sunset']);
      await repo.toggle(p3);
      expect(repo.getAll().map((p) => p.id).toList(), ['3', '1', '2']);
      expect(HiveSetup.favoritesBoxOrNull!.get(ShardedRecordStore.migratedKey), isTrue);
      expect(HiveSetup.settingsBox.containsKey('favorites'), isFalse);

      // Indexed search works on migrated sharded repo.
      expect(repo.searchIndexed(query: 'frieren').map((p) => p.id).toList(), ['3', '2']);

      // Toggle existing removes it cleanly.
      await repo.toggle(p1);
      expect(repo.getAll().map((p) => p.id).toList(), ['3', '2']);
    });

    test('sharded history supports configurable cap, trimming, and indexed search', () async {
      final repo = UserHistoryRepo();
      for (var i = 1; i <= 5; i++) {
        await repo.addWithLimit(
          PostSummary.fromBooruPost(
            _makePost(
              i,
              rating: i.isEven ? 'q' : 's',
              tags: ['tag_$i', if (i >= 3) 'cyberpunk'],
            ),
          ),
          limit: 10,
        );
      }
      expect(repo.count, 5);
      expect(
        repo.searchIndexed(query: 'cyberpunk', rating: 's').map((e) => e.postId).toList(),
        ['5', '3'],
      );

      await repo.trimTo(3);
      expect(repo.getAll().map((e) => e.postId).toList(), ['5', '4', '3']);

      await repo.clear();
      expect(repo.count, 0);
    });

    test('TagTranslationRepo indexed search returns exact/prefix/contains matches across locales', () async {
      final repo = TagTranslationRepo();
      final miku = repo.search('初音');
      expect(miku.any((e) => e.tag == 'hatsune_miku'), isTrue);
      final en = repo.search('blue_arc');
      expect(en.any((e) => e.tag == 'blue_archive'), isTrue);
      final singleChar = repo.search('猫');
      expect(singleChar.any((e) => e.tag == 'cat_girl' || e.tag == 'cat_ears'), isTrue);
    });
  });

  group('Multi-mirror failover & server backup invariants', () {
    late HttpServer primaryServer;
    late HttpServer mirrorServer;
    int primaryHits = 0;
    int mirrorHits = 0;
    int primaryStatus = 502;

    setUp(() async {
      primaryHits = 0;
      mirrorHits = 0;
      primaryStatus = 502;
      MirrorFailoverCoordinator.shared.clear();

      primaryServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      primaryServer.listen((req) async {
        primaryHits++;
        req.response.statusCode = primaryStatus;
        req.response.write(jsonEncode({'error': 'primary_$primaryStatus'}));
        await req.response.close();
      });

      mirrorServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      mirrorServer.listen((req) async {
        mirrorHits++;
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': true, 'from': 'mirror'}));
        await req.response.close();
      });
    });

    tearDown(() async {
      await primaryServer.close(force: true);
      await mirrorServer.close(force: true);
    });

    test('GET 502 fails over to mirror and sticks; POST 502 and GET 403 NEVER fail over', () async {
      final primaryBase = 'http://127.0.0.1:${primaryServer.port}';
      final mirrorBase = 'http://127.0.0.1:${mirrorServer.port}';

      final dio = DioFactory.create(baseUrl: primaryBase);
      dio.options.extra = <String, dynamic>{
        'mirrorUrls': <String>[mirrorBase],
        'mirrorPrimaryBaseUrl': primaryBase,
        'mirrorServerId': 'srv_failover',
      };

      // 1. GET 502 -> fails over to mirror immediately
      final res = await dio.get<Map<String, dynamic>>('/posts.json');
      expect(res.data?['from'], 'mirror');
      expect(primaryHits, 1);
      expect(mirrorHits, 1);

      // 2. Subsequent GET uses sticky healthy mirror without hitting broken primary
      final res2 = await dio.get<Map<String, dynamic>>('/posts.json');
      expect(res2.data?['from'], 'mirror');
      expect(primaryHits, 1);
      expect(mirrorHits, 2);

      // Reset sticky for strict negative tests
      MirrorFailoverCoordinator.shared.clear();

      // 3. POST 502 MUST NEVER fail over to mirror
      await expectLater(
        () => dio.post<dynamic>('/favorites.json'),
        throwsA(isA<DioException>()),
      );
      expect(mirrorHits, 2);

      // 4. GET 403 (Cloudflare / auth) MUST NEVER fail over to mirror
      primaryStatus = 403;
      await expectLater(
        () => dio.get<dynamic>('/posts.json'),
        throwsA(isA<DioException>()),
      );
      expect(mirrorHits, 2);
      dio.close(force: true);
    });

    test('BooruServer preserves normalized mirrorUrls in backup while excluding credentials', () {
      final server = BooruServer.create(
        name: 'My Danbooru',
        baseUrl: 'https://danbooru.donmai.us/',
        type: BooruType.danbooru,
        login: 'secret_user',
        apiKey: 'secret_key',
        mirrorUrls: const [
          'https://danbooru.donmai.us',
          'safebooru.donmai.us/',
          'https://safebooru.donmai.us',
          'ftp://invalid.example.com',
        ],
      );
      expect(server.mirrorUrls, ['https://safebooru.donmai.us']);

      final backup = server.toBackupJson();
      expect(backup['mirrorUrls'], ['https://safebooru.donmai.us']);
      expect(backup.containsKey('apiKey'), isFalse);
      expect(backup.containsKey('login'), isFalse);

      final restored = BooruServer.fromJson(backup);
      expect(restored.mirrorUrls, ['https://safebooru.donmai.us']);
    });
  });

  group('Manual release update checker', () {
    test('compareSemanticVersions handles v-prefix, build numbers, and prereleases', () {
      expect(compareSemanticVersions('1.8.8', '1.8.7+29'), greaterThan(0));
      expect(compareSemanticVersions('v1.9.0', '1.8.99'), greaterThan(0));
      expect(compareSemanticVersions('1.8.7', '1.8.7+29'), 0);
      expect(compareSemanticVersions('1.8.7-beta.1', '1.8.7'), lessThan(0));
      expect(compareSemanticVersions('1.8.6', '1.8.7'), lessThan(0));
    });

    test('parseGitHubReleaseJson & checkLatest parse release endpoint cleanly', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'tag_name': 'v2.0.0',
          'name': 'BooruNova 2.0.0',
          'body': 'Major performance upgrade',
          'html_url': 'https://github.com/qingzhuo-cn/boorunova/releases/tag/v2.0.0',
          'published_at': '2026-11-29T10:00:00Z',
        }));
        await req.response.close();
      });
      try {
        final info = await const ReleaseUpdateService().checkLatest(
          endpoint: 'http://127.0.0.1:${server.port}/releases/latest',
        );
        expect(info, isNotNull);
        expect(info!.tagName, 'v2.0.0');
        expect(info.version, '2.0.0');
        expect(info.htmlUrl, contains('/releases/tag/v2.0.0'));
      } finally {
        await server.close(force: true);
      }
    });
  });
}
