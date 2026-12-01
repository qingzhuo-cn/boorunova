// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:boorunova/boorus/danbooru/danbooru_repository.dart';
import 'package:boorunova/boorus/danbooru/parser/danbooru_parser.dart';
import 'package:boorunova/boorus/e621/e621_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/gelbooru_v2/gelbooru_v2_repository.dart';
import 'package:boorunova/boorus/philomena/philomena_repository.dart';
import 'package:boorunova/boorus/szurubooru/szurubooru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/ugoira_decoder.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/video_frame_export.dart';
import 'package:boorunova/presentation/screens/post/post_detail_page.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _StubCommentsRepo implements BooruRepository, PostCommentsRepository {
  _StubCommentsRepo(this.comments);

  final List<PostComment> comments;
  int fetchCalls = 0;

  @override
  String get serverId => 's1';

  @override
  Future<List<PostComment>> fetchComments(
    String postId, {
    int page = 1,
    int limit = 20,
  }) async {
    fetchCalls++;
    return comments;
  }

  @override
  void dispose() {}

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async =>
      const [];

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => const [];

  @override
  Map<String, String> get mediaHeaders => const {};

  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async =>
      const BooruPageResult(posts: [], hasMore: false);

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async =>
      const [];
}

Uint8List _makeZipBytes(Map<String, List<int>> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ugoira decoder, AbLoopRange & URL classification', () {
    test('isUgoiraPost is separate from isVideoPost', () {
      const zipPost = PostSummary(
        id: '1',
        thumbnailUrl: 'https://cdn.test/t.jpg',
        sampleUrl: 'https://cdn.test/s.jpg',
        originalUrl: 'https://cdn.test/anim.zip?token=1',
        tags: ['animated'],
        aspectRatio: 1,
        width: 500,
        height: 500,
        rating: 's',
        score: 10,
        fileExt: 'zip',
      );
      expect(isUgoiraPost(zipPost), isTrue);
      expect(isVideoPost(zipPost), isFalse);

      const mp4Post = PostSummary(
        id: '2',
        thumbnailUrl: 'https://cdn.test/t.jpg',
        sampleUrl: '',
        originalUrl: 'https://cdn.test/clip.mp4',
        tags: ['video'],
        aspectRatio: 1,
        width: 500,
        height: 500,
        rating: 's',
        score: 10,
      );
      expect(isUgoiraPost(mp4Post), isFalse);
      expect(isVideoPost(mp4Post), isTrue);
    });

    test('decodeUgoiraArchive decodes frames, clamps 0ms delay, ignores path traversal, and enforces limits',
        () async {
      final zip = _makeZipBytes({
        '000000.jpg': [1, 2, 3, 4],
        '000001.jpg': [5, 6, 7, 8],
        '../evil.jpg': [9, 9, 9],
      });
      final decoded = await decodeUgoiraArchive(zip, const [
        UgoiraFrameSpec(fileName: '000000.jpg', delayMs: 0), // clamped to 40
        UgoiraFrameSpec(fileName: '000001.jpg', delayMs: 120),
      ]);
      expect(decoded.length, 2);
      expect(decoded[0].delayMs, 40);
      expect(decoded[0].bytes, [1, 2, 3, 4]);
      expect(decoded[1].delayMs, 120);
      expect(decoded[1].bytes, [5, 6, 7, 8]);

      // Size bomb guard
      expect(
        () => decodeUgoiraArchive(zip, const [], maxTotalBytes: 4),
        throwsA(isA<FormatException>()),
      );
      // Frame count guard
      expect(
        () => decodeUgoiraArchive(zip, const [], maxFrames: 1),
        throwsA(isA<FormatException>()),
      );
    });

    test('nextAbLoopSeekTarget & clampUgoiraFrameIndex', () {
      const range = AbLoopRange(
        a: Duration(seconds: 2),
        b: Duration(seconds: 5),
      );
      expect(nextAbLoopSeekTarget(const Duration(seconds: 3), range), isNull);
      expect(
        nextAbLoopSeekTarget(const Duration(seconds: 5), range),
        const Duration(seconds: 2),
      );
      expect(
        nextAbLoopSeekTarget(const Duration(seconds: 6), range),
        const Duration(seconds: 2),
      );
      expect(clampUgoiraFrameIndex(-1, 5), 4);
      expect(clampUgoiraFrameIndex(5, 5), 0);
      expect(clampUgoiraFrameIndex(2, 5), 2);
    });
  });

  group('Multi-engine comments, remote interactions & Ugoira metadata (loopback HTTP)',
      () {
    late HttpServer server;
    late String baseUrl;
    final recordedRequests = <String>[];

    HttpOverrides? previousHttpOverrides;

    setUp(() async {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      recordedRequests.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        recordedRequests.add('${req.method} ${req.uri}');
        req.response.headers.contentType = ContentType.json;
        final path = req.uri.path;
        if (path == '/comments.json') {
          req.response.write(jsonEncode([
            {
              'id': 11,
              'post_id': 99,
              'creator_name': 'alice',
              'body': '[b]Nice[/b]<br/>art &amp; colors!',
              'created_at': '2026-06-01T00:00:00Z',
              'score': 4,
              'is_deleted': false,
            },
            {
              'id': 12,
              'post_id': 99,
              'creator_name': 'deleted_user',
              'body': 'hidden',
              'is_deleted': true,
            },
          ]));
        } else if (path == '/posts/99.json') {
          req.response.write(jsonEncode({
            'id': 99,
            'file_ext': 'zip',
            'file_url': '$baseUrl/data/99.zip',
            'ugoira_frame_delays': [60, 0, 80],
          }));
        } else if (path == '/favorites.json' ||
            path == '/favorites/99.json' ||
            path == '/posts/99/votes.json' ||
            path == '/api/post/99/favorite' ||
            path == '/api/post/99/score') {
          req.response.write(jsonEncode({'ok': true, 'our_score': 1}));
        } else if (path == '/api/v1/json/search/comments') {
          req.response.write(jsonEncode({
            'comments': [
              {
                'id': 201,
                'image_id': 99,
                'author': 'pony_fan',
                'body': 'Lovely shading!',
                'created_at': '2026-06-02T00:00:00Z',
              },
            ],
          }));
        } else if (path == '/api/comments') {
          req.response.write(jsonEncode({
            'results': [
              {
                'id': 301,
                'postId': 99,
                'user': {'name': 'szuru_mod'},
                'text': 'Clean linework',
                'creationTime': '2026-06-03T00:00:00Z',
                'score': 3,
              },
            ],
          }));
        } else if (path == '/index.php') {
          req.response.headers.contentType = ContentType('application', 'xml');
          req.response.write(
            '<comments><comment id="401" post_id="99" creator="gel_user" body="Great &amp; sharp!" created_at="2026-06-04 12:00"/></comments>',
          );
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      HttpOverrides.global = previousHttpOverrides;
      await server.close(force: true);
    });

    test('Danbooru comments, ugoira metadata, and credential-gated remote fav/vote',
        () async {
      final unauthRepo = DanbooruRepository(
        dio: Dio(BaseOptions(baseUrl: baseUrl)),
        serverId: 'dan',
      );
      expect(unauthRepo.supportsRemoteFavorite, isFalse);
      expect(await unauthRepo.setRemoteFavorite('99', favorite: true), isFalse);
      expect(recordedRequests, isEmpty);

      final authDio = Dio(BaseOptions(
        baseUrl: baseUrl,
        extra: {'authLogin': 'u', 'authApiKey': 'secret'},
      ));
      final repo = DanbooruRepository(dio: authDio, serverId: 'dan');
      expect(repo.supportsRemoteFavorite, isTrue);
      expect(repo.supportsRemoteVote, isTrue);

      final comments = await repo.fetchComments('99');
      expect(comments.length, 1);
      expect(comments.first.creator, 'alice');
      expect(comments.first.plainText, 'Nice\nart & colors!');

      final meta = await repo.fetchUgoiraMetadata('99');
      expect(meta?.zipUrl, '$baseUrl/data/99.zip');
      expect(meta?.frames.map((f) => f.delayMs).toList(), [60, 40, 80]);

      expect(await repo.setRemoteFavorite('99', favorite: true), isTrue);
      final vote = await repo.votePost('99', RemoteVoteAction.up);
      expect(vote.success, isTrue);
      expect(vote.scoreDelta, 1);

      final parsedPosts = DanbooruParser.parsePosts('dan', baseUrl, [
        {
          'id': 99,
          'file_ext': 'zip',
          'file_url': '$baseUrl/data/99.zip',
          'preview_file_url': '$baseUrl/p.jpg',
          'image_width': 500,
          'image_height': 500,
          'rating': 'g',
          'score': 10,
        },
      ]);
      expect(parsedPosts.first.fileExt, 'zip');
    });

    test('e621, Philomena, Szurubooru, and Gelbooru v2 comments + remote actions',
        () async {
      final authDio = Dio(BaseOptions(
        baseUrl: baseUrl,
        extra: {'authLogin': 'u', 'authApiKey': 'k'},
      ));
      final e621 = E621Repository(dio: authDio, serverId: 'e6');
      expect((await e621.fetchComments('99')).first.creator, 'alice');
      expect(await e621.setRemoteFavorite('99', favorite: true), isTrue);
      expect((await e621.votePost('99', RemoteVoteAction.up)).success, isTrue);

      final philo = PhilomenaRepository(dio: authDio, serverId: 'ph');
      final phComments = await philo.fetchComments('99');
      expect(phComments.length, 1);
      expect(phComments.first.creator, 'pony_fan');

      final szuru = SzurubooruRepository(dio: authDio, serverId: 'sz');
      final szComments = await szuru.fetchComments('99');
      expect(szComments.length, 1);
      expect(szComments.first.creator, 'szuru_mod');
      expect(await szuru.setRemoteFavorite('99', favorite: true), isTrue);
      expect((await szuru.votePost('99', RemoteVoteAction.down)).scoreDelta, -1);

      final gel = GelbooruV2Repository(dio: authDio, serverId: 'gl');
      final gelComments = await gel.fetchComments('99');
      expect(gelComments.length, 1);
      expect(gelComments.first.creator, 'gel_user');
      expect(gelComments.first.plainText, 'Great & sharp!');
    });
  });

  group('AndroidVideoFramePlatform channel & PostDetailPage lazy comments widget',
      () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('bn_s4a_ui_');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
      await Hive.openBox(HiveSetup.serversBoxName);
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidVideoFramePlatform.channel, null);
      await Hive.deleteFromDisk();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('AndroidVideoFramePlatform forwards extractFramePng arguments',
        () async {
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidVideoFramePlatform.channel,
              (call) async {
        captured = call;
        return '/cache/video_frames/frame_1.png';
      });
      final platform = AndroidVideoFramePlatform(isAndroidOverride: true);
      final out = await platform.extractFramePng(
        url: 'https://cdn.test/clip.mp4',
        positionMs: 1250,
        headers: const {'Referer': 'https://site.test/'},
      );
      expect(out, '/cache/video_frames/frame_1.png');
      expect(captured?.method, 'extractFramePng');
      expect((captured?.arguments as Map)['positionMs'], 1250);
    });

    testWidgets('PostDetailPage fetches comments lazily only when expanded',
        (tester) async {
      final stubRepo = _StubCommentsRepo([
        PostComment(
          id: 'c1',
          postId: '50',
          creator: 'reviewer',
          body: 'Awesome brushwork!',
          createdAt: DateTime.utc(2026, 6, 1),
          score: 7,
        ),
      ]);
      const post = PostSummary(
        id: '50',
        serverId: 's1',
        thumbnailUrl: '',
        sampleUrl: '',
        originalUrl: '',
        tags: ['1girl'],
        aspectRatio: 1,
        width: 800,
        height: 800,
        rating: 's',
        score: 12,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaRepositoryProvider('s1').overrideWithValue(stubRepo),
          ],
          child: const MaterialApp(
            home: PostDetailPage(post: post),
          ),
        ),
      );
      await tester.pump();

      // 折叠态不自动发网络请求
      expect(stubRepo.fetchCalls, 0);
      expect(find.text(T.commentsTitle), findsOneWidget);

      await tester.ensureVisible(find.text(T.commentsTitle));
      await tester.tap(find.text(T.commentsTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(stubRepo.fetchCalls, 1);
      expect(find.text('reviewer'), findsOneWidget);
      expect(find.text('Awesome brushwork!'), findsOneWidget);
    });
  });
}
