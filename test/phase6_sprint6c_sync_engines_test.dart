// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/anime_pictures/anime_pictures_repository.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/gelbooru_v2/gelbooru_v2_repository.dart';
import 'package:boorunova/boorus/hydrus/hydrus_push_service.dart';
import 'package:boorunova/boorus/moebooru/moebooru_repository.dart';
import 'package:boorunova/boorus/rule34/rule34_repository.dart';
import 'package:boorunova/boorus/safebooru/safebooru_repository.dart';
import 'package:boorunova/boorus/shimmie2/shimmie2_repository.dart';
import 'package:boorunova/boorus/zerochan/zerochan_repository.dart';
import 'package:boorunova/data/repository/favorites/favorite_sync_coordinator.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/server/custom_site_editor_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _FakeRemoteRepo implements BooruRepository, RemoteInteractionRepository {
  _FakeRemoteRepo({
    required this.serverId,
    this.remoteResult = true,
    this.throwError = false,
  });

  @override
  final String serverId;
  final bool remoteResult;
  final bool throwError;
  final List<(String, bool)> favoriteCalls = [];

  @override
  bool get supportsRemoteFavorite => true;

  @override
  bool get supportsRemoteVote => false;

  @override
  Future<bool> setRemoteFavorite(String postId, {required bool favorite}) async {
    favoriteCalls.add((postId, favorite));
    if (throwError) throw StateError('network boom');
    return remoteResult;
  }

  @override
  Future<RemotePostInteractionResult> votePost(
    String postId,
    RemoteVoteAction action,
  ) async =>
      const RemotePostInteractionResult(success: false);

  @override
  Map<String, String> get mediaHeaders => const {};

  @override
  Future<String?> resolveMediaUrl(String pageUrl) async => null;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async =>
      const BooruPageResult(posts: [], hasMore: false);

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async =>
      const [];

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => const [];

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      const [];

  @override
  void dispose() {}
}

PostSummary _samplePost({String id = '42', String serverId = 'srv-a'}) =>
    PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://img.example.test/$id-t.jpg',
      sampleUrl: 'https://img.example.test/$id-s.jpg',
      originalUrl: 'https://img.example.test/$id-o.jpg',
      tags: const ['tag_a', 'tag_b'],
      width: 1000,
      height: 800,
      aspectRatio: 1.25,
      rating: 's',
      score: 10,
      postUrl: 'https://site.example.test/posts/$id',
    );

void main() {
  group('Favorite sync coordinator', () {
    late Directory tmp;
    late UserFavoritesRepo favRepo;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bn_p6_6c_fav_');
      await HiveSetup.init(dirPath: tmp.path);
      favRepo = UserFavoritesRepo();
    });

    tearDown(() async {
      await Hive.close();
      if (tmp.existsSync()) {
        await tmp.delete(recursive: true);
      }
    });

    test('does not call remote when syncRemoteFavorites is false', () async {
      final remote = _FakeRemoteRepo(serverId: 'srv-a');
      final res = await toggleFavoriteWithOptionalRemoteSync(
        favRepo: favRepo,
        settings: const AppSettings(syncRemoteFavorites: false),
        post: _samplePost(),
        repo: remote,
      );
      expect(res.isFavorited, isTrue);
      expect(res.remoteAttempted, isFalse);
      expect(res.remoteFailed, isFalse);
      expect(remote.favoriteCalls, isEmpty);
      expect(favRepo.isFavorite('42', serverId: 'srv-a'), isTrue);
    });

    test('skips remote call when serverId does not match repo', () async {
      final remote = _FakeRemoteRepo(serverId: 'srv-other');
      final res = await toggleFavoriteWithOptionalRemoteSync(
        favRepo: favRepo,
        settings: const AppSettings(syncRemoteFavorites: true),
        post: _samplePost(serverId: 'srv-a'),
        repo: remote,
      );
      expect(res.isFavorited, isTrue);
      expect(res.remoteAttempted, isFalse);
      expect(remote.favoriteCalls, isEmpty);
    });

    test('pushes remote favorite when enabled and matching serverId', () async {
      final remote = _FakeRemoteRepo(serverId: 'srv-a', remoteResult: true);
      final res = await toggleFavoriteWithOptionalRemoteSync(
        favRepo: favRepo,
        settings: const AppSettings(syncRemoteFavorites: true),
        post: _samplePost(id: '99', serverId: 'srv-a'),
        repo: remote,
      );
      expect(res.isFavorited, isTrue);
      expect(res.remoteAttempted, isTrue);
      expect(res.remoteSucceeded, isTrue);
      expect(res.remoteFailed, isFalse);
      expect(remote.favoriteCalls, [('99', true)]);
    });

    test('preserves local favorite when remote sync throws', () async {
      final remote = _FakeRemoteRepo(serverId: 'srv-a', throwError: true);
      final res = await toggleFavoriteWithOptionalRemoteSync(
        favRepo: favRepo,
        settings: const AppSettings(syncRemoteFavorites: true),
        post: _samplePost(id: '101', serverId: 'srv-a'),
        repo: remote,
      );
      expect(res.isFavorited, isTrue);
      expect(res.remoteAttempted, isTrue);
      expect(res.remoteSucceeded, isFalse);
      expect(res.remoteFailed, isTrue);
      expect(favRepo.isFavorite('101', serverId: 'srv-a'), isTrue);
    });
  });

  group('Engine SinglePost, Comments & Hydrus batch over loopback HTTP', () {
    late HttpServer server;
    late String baseUrl;
    HttpOverrides? prevOverrides;

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        final path = req.uri.path;
        final q = req.uri.queryParameters;

        if (path == '/index.php' && q['s'] == 'post') {
          if (q['json'] == '1') {
            req.response.headers.contentType = ContentType.json;
            req.response.write(jsonEncode([
              {
                'id': int.tryParse(q['id'] ?? '7') ?? 7,
                'tags': 'blue_sky clouds',
                'score': 15,
                'rating': 'safe',
                'width': 1200,
                'height': 800,
                'preview_url': '$baseUrl/thumb.jpg',
                'sample_url': '$baseUrl/sample.jpg',
                'file_url': '$baseUrl/orig.jpg',
                'image': 'orig.jpg',
                'directory': '12',
              }
            ]));
          } else {
            final pid = q['id'] ?? '7';
            req.response.headers.contentType =
                ContentType('application', 'xml');
            req.response.write(
              '<posts count="1"><post id="$pid" tags="blue_sky clouds" '
              'score="15" rating="s" width="1200" height="800" '
              'preview_url="$baseUrl/thumb.jpg" sample_url="$baseUrl/sample.jpg" '
              'file_url="$baseUrl/orig.jpg"/></posts>',
            );
          }
        } else if (path == '/index.php' && q['s'] == 'comment') {
          req.response.headers.contentType = ContentType('application', 'xml');
          req.response.write(
            '<comments><comment id="55" post_id="${q['post_id']}" '
            'creator="alice" created_at="2026-01-01" body="nice art!"/></comments>',
          );
        } else if (path == '/post.json') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode([
            {
              'id': 888,
              'tags': 'landscape sunset',
              'score': 22,
              'rating': 's',
              'width': 1920,
              'height': 1080,
              'preview_url': '$baseUrl/m_t.jpg',
              'sample_url': '$baseUrl/m_s.jpg',
              'file_url': '$baseUrl/m_o.jpg',
            }
          ]));
        } else if (path == '/api/v3/posts/777') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'post': {
              'id': 777,
              'md5': 'abc123',
              'width': 1000,
              'height': 1500,
              'score_number': 9,
              'erotics': 0,
              'ext': '.png',
              'small_preview': '$baseUrl/ap_t.jpg',
              'medium_preview': '$baseUrl/ap_s.jpg',
              'big_preview': '$baseUrl/ap_o.png',
            }
          }));
        } else if (path == '/5555' && q['json'] == '1') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'id': 5555,
            'width': 800,
            'height': 1200,
            'small': '$baseUrl/z_t.jpg',
            'large': '$baseUrl/z_s.jpg',
            'full': '$baseUrl/z_o.jpg',
            'tags': ['character_x', 'solo'],
          }));
        } else if (path == '/post/view/333') {
          req.response.headers.contentType = ContentType.html;
          req.response.write(
            '<html><head><meta property="og:image" '
            'content="$baseUrl/shimmie_333.png" /></head><body></body></html>',
          );
        } else if (path == '/add_urls/add_url') {
          final bodyStr = await utf8.decoder.bind(req).join();
          final body = jsonDecode(bodyStr) as Map<String, dynamic>;
          final url = body['url']?.toString() ?? '';
          if (url.contains('fail')) {
            req.response.statusCode = 500;
            req.response.write('{"error":"boom"}');
          } else {
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.write('{"human_result_text":"ok"}');
          }
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = prevOverrides;
    });

    Dio makeDio() => Dio(BaseOptions(baseUrl: baseUrl));

    test('GelbooruV2 / Rule34 / Safebooru fetchPostById and comments',
        () async {
      final gel = GelbooruV2Repository(dio: makeDio(), serverId: 'g2');
      final gPost = await gel.fetchPostById('7');
      expect(gPost?.id, '7');

      final r34 = Rule34Repository(dio: makeDio(), serverId: 'r34');
      final rPost = await r34.fetchPostById('12');
      expect(rPost?.id, '12');
      final rComments = await r34.fetchComments('12');
      expect(rComments, hasLength(1));
      expect(rComments.first.body, 'nice art!');

      final safe = SafebooruRepository(dio: makeDio(), serverId: 'sb');
      final sPost = await safe.fetchPostById('19');
      expect(sPost?.id, '19');
      final sComments = await safe.fetchComments('19');
      expect(sComments, hasLength(1));

      gel.dispose();
      r34.dispose();
      safe.dispose();
    });

    test('Moebooru / AnimePictures / Zerochan / Shimmie2 fetchPostById',
        () async {
      final moe = MoebooruRepository(dio: makeDio(), serverId: 'moe');
      expect((await moe.fetchPostById('888'))?.id, '888');

      final ap = AnimePicturesRepository(dio: makeDio(), serverId: 'ap');
      expect((await ap.fetchPostById('777'))?.id, '777');

      final zc = ZerochanRepository(dio: makeDio(), serverId: 'zc');
      final zPost = await zc.fetchPostById('5555');
      expect(zPost?.id, '5555');
      expect(zPost?.tags, contains('solo'));

      final sh = Shimmie2Repository(dio: makeDio(), serverId: 'sh');
      final shPost = await sh.fetchPostById('333');
      expect(shPost?.id, '333');
      expect(shPost?.originalUrl, '$baseUrl/shimmie_333.png');

      moe.dispose();
      ap.dispose();
      zc.dispose();
      sh.dispose();
    });

    test('HydrusPushService.addUrls accounts for partial failures cleanly',
        () async {
      final srv = BooruServer(
        id: 'hyd-1',
        name: 'Local Hydrus',
        baseUrl: baseUrl,
        type: BooruType.hydrus,
        apiKey: 'secret-key',
        createdAt: DateTime(2026),
      );
      final res = await HydrusPushService.addUrls(
        server: srv,
        posts: [
          _samplePost(id: 'ok1'),
          const PostSummary(
            id: 'bad',
            serverId: 'srv-a',
            thumbnailUrl: 'https://img.example.test/fail-t.jpg',
            sampleUrl: 'https://img.example.test/fail-s.jpg',
            originalUrl: 'https://img.example.test/fail-o.jpg',
            tags: ['t'],
            width: 100,
            height: 100,
            aspectRatio: 1,
            rating: 's',
            score: 0,
            postUrl: 'https://site.example.test/fail',
          ),
          _samplePost(id: 'ok2'),
        ],
        concurrency: 2,
      );
      expect(res.succeeded, 2);
      expect(res.failed, 1);
    });
  });

  group('BooruLinkMatcher Shimmie2 & KVS coverage', () {
    test('matches Shimmie2 and KVS post URLs on configured non-preset hosts',
        () {
      final now = DateTime(2026);
      final servers = [
        BooruServer(
          id: 'sh-srv',
          name: 'My Shimmie',
          baseUrl: 'https://shimmie.example.test',
          type: BooruType.shimmie2,
          createdAt: now,
        ),
        BooruServer(
          id: 'kvs-srv',
          name: 'My Tube',
          baseUrl: 'https://tube.example.test',
          type: BooruType.kvs,
          createdAt: now,
        ),
      ];

      final shMatch = matchBooruPostUrl(
        Uri.parse('https://shimmie.example.test/post/view/12345'),
        servers,
      );
      expect(shMatch, isNotNull);
      expect(shMatch!.postId, '12345');
      expect(shMatch.inferredType, BooruType.shimmie2);

      final kvsMatch1 = matchBooruPostUrl(
        Uri.parse('https://tube.example.test/videos/9876/cool-clip/'),
        servers,
      );
      expect(kvsMatch1, isNotNull);
      expect(kvsMatch1!.postId, '9876');
      expect(kvsMatch1.inferredType, BooruType.kvs);

      final kvsMatch2 = matchBooruPostUrl(
        Uri.parse('https://tube.example.test/video/4321/'),
        servers,
      );
      expect(kvsMatch2, isNotNull);
      expect(kvsMatch2!.postId, '4321');
    });
  });

  group('CustomSiteEditorSheet advanced fields & headers', () {
    testWidgets('preserves edited sampleUrl and custom headers across raw tab',
        (tester) async {
      CustomSiteSpec? saved;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () async {
                    saved = await showCustomSiteEditorSheet(
                      context,
                      ref,
                      initialSpec: CustomSiteSpec.defaultTemplate,
                      baseUrl: 'https://custom.example.test',
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Scroll to and expand the Advanced fields & headers section.
      final listScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final advTile = find.text(T.customJsonAdvancedFields);
      await tester.scrollUntilVisible(
        advTile,
        150,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(advTile);
      await tester.pumpAndSettle();
      await tester.tap(advTile);
      await tester.pumpAndSettle();

      // Edit sampleUrl field.
      final sampleField = find.widgetWithText(TextField, 'sampleUrl');
      await tester.scrollUntilVisible(
        sampleField,
        150,
        scrollable: listScrollable,
      );
      await tester.enterText(sampleField, 'media.preview_lg');

      // Scroll to custom headers and enter a header.
      final headersField =
          find.widgetWithText(TextField, T.customJsonCustomHeaders);
      await tester.scrollUntilVisible(
        headersField,
        200,
        scrollable: listScrollable,
      );
      await tester.enterText(headersField, 'X-Api-Version: 2\nX-Client: BN');

      // Switch to Raw JSON tab and back to Visual to confirm bidirectional sync.
      await tester.tap(find.text(T.customJsonRawTab));
      await tester.pumpAndSettle();
      expect(find.textContaining('media.preview_lg'), findsOneWidget);
      expect(find.textContaining('X-Api-Version'), findsOneWidget);

      await tester.tap(find.text(T.save));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.fields.sampleUrl, 'media.preview_lg');
      expect(saved!.headers['X-Api-Version'], '2');
      expect(saved!.headers['X-Client'], 'BN');
    });
  });
}
