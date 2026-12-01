import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/boorus/engine/booru_link_matcher.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/engine/single_post_lookup.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_key_store.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_models.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_parsers.dart';
import 'package:boorunova/data/repository/search_reverse/reverse_search_service.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/reverse_search_upload.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/search/reverse_search_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _StubReverseService extends ReverseSearchService {
  _StubReverseService(this.matches)
      : super(keyStore: InMemoryReverseSearchKeyStore());

  final List<ReverseSearchMatch> matches;

  @override
  Future<List<ReverseSearchMatch>> search({
    required ReverseSearchEngine engine,
    required ReverseSearchSource source,
    CancelToken? cancelToken,
  }) async =>
      matches;
}

void main() {
  group('Reverse search parsers', () {
    test('parseSauceNaoJson sorts by similarity descending and extracts URLs/author', () {
      final decoded = {
        'results': [
          {
            'header': {
              'similarity': '62.5',
              'thumbnail': 'https://img.saucenao.test/low.jpg',
              'index_name': 'Index #9: Danbooru',
            },
            'data': {
              'ext_urls': ['https://danbooru.donmai.us/posts/100'],
              'creator': 'artist_low',
            },
          },
          {
            'header': {
              'similarity': '94.2',
              'thumbnail': 'https://img.saucenao.test/high.jpg',
              'index_name': 'Index #5: Pixiv Images',
            },
            'data': {
              'title': 'Starlight Sky',
              'member_name': 'mika',
              'ext_urls': ['https://www.pixiv.net/artworks/998877'],
            },
          },
        ],
      };

      final matches = parseSauceNaoJson(decoded);
      expect(matches, hasLength(2));
      expect(matches.first.similarity, closeTo(94.2, 0.01));
      expect(matches.first.title, 'Starlight Sky');
      expect(matches.first.author, 'mika');
      expect(matches.last.externalUrls.single, 'https://danbooru.donmai.us/posts/100');
    });

    test('parseTraceMoeJson formats anime title, episode, and timecode', () {
      final decoded = {
        'result': [
          {
            'anilist': {
              'id': 154587,
              'title': {
                'native': '葬送のフリーレン',
                'romaji': 'Sousou no Frieren',
              },
            },
            'episode': 4,
            'from': 192.4,
            'similarity': 0.915,
            'image': 'https://media.trace.moe/thumb.jpg',
          },
        ],
      };

      final matches = parseTraceMoeJson(decoded);
      expect(matches, hasLength(1));
      expect(matches.single.title, '葬送のフリーレン');
      expect(matches.single.similarity, closeTo(91.5, 0.1));
      expect(matches.single.sourceInfo, 'EP 4 · 3:12');
      expect(matches.single.externalUrls, contains('https://anilist.co/anime/154587'));
    });

    test('parseIqdbHtml extracts similarity, normalized thumbnail, dimensions, and URLs', () {
      const html = '''
<table><tr><td>Best match</td></tr>
<tr><td><a href="//danbooru.donmai.us/posts/54321"><img src="/danbooru/54321.jpg"></a></td></tr>
<tr><td>1920×1080 [Safe]</td></tr>
<tr><td>91% similarity</td></tr></table>
''';
      final matches = parseIqdbHtml(html);
      expect(matches, hasLength(1));
      expect(matches.single.similarity, 91.0);
      expect(matches.single.thumbnailUrl, 'https://iqdb.org/danbooru/54321.jpg');
      expect(matches.single.externalUrls, ['https://danbooru.donmai.us/posts/54321']);
      expect(matches.single.width, 1920);
      expect(matches.single.height, 1080);

      expect(parseIqdbHtml('<div>No relevant matches</div>'), isEmpty);
    });
  });

  group('BooruLinkMatcher', () {
    final configured = [
      BooruServer(
        id: 'my_dan',
        name: 'My Danbooru',
        baseUrl: 'https://danbooru.donmai.us',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      ),
      BooruServer(
        id: 'my_szuru',
        name: 'Private Szuru',
        baseUrl: 'https://booru.internal.local:8080',
        type: BooruType.szurubooru,
        createdAt: DateTime(2026),
      ),
    ];

    test('matches configured servers and preset domains while rejecting spoofed hosts', () {
      final dan = matchBooruPostUrl(
        Uri.parse('https://danbooru.donmai.us/posts/98765'),
        configured,
      );
      expect(dan?.inferredType, BooruType.danbooru);
      expect(dan?.matchedServerId, 'my_dan');
      expect(dan?.postId, '98765');

      final safe = matchBooruPostUrl(
        Uri.parse('https://safebooru.org/index.php?page=post&s=view&id=445566'),
        configured,
      );
      expect(safe?.inferredType, BooruType.safebooru);
      expect(safe?.postId, '445566');

      final kona = matchBooruPostUrl(
        Uri.parse('https://konachan.net/post/show/112233'),
        configured,
      );
      expect(kona?.inferredType, BooruType.moebooru);
      expect(kona?.postId, '112233');

      final szuru = matchBooruPostUrl(
        Uri.parse('https://booru.internal.local:8080/post/77'),
        configured,
      );
      expect(szuru?.inferredType, BooruType.szurubooru);
      expect(szuru?.matchedServerId, 'my_szuru');
      expect(szuru?.postId, '77');

      final derpi = matchBooruPostUrl(
        Uri.parse('https://derpibooru.org/images/8899'),
        configured,
      );
      expect(derpi?.inferredType, BooruType.philomena);
      expect(derpi?.postId, '8899');

      // Spoofed suffix domain rejected
      expect(
        matchBooruPostUrl(
          Uri.parse('https://danbooru.donmai.us.evil.com/posts/123'),
          configured,
        ),
        isNull,
      );
    });
  });

  group('Loopback HTTP ReverseSearchService & SinglePostLookupService', () {
    setUp(() {
      HttpOverrides.global = null;
    });

    test('ReverseSearchService sends SauceNAO api_key and parses results', () async {
      Uri? seenUri;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        seenUri = req.uri;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'results': [
            {
              'header': {'similarity': '88.8', 'index_name': 'Danbooru'},
              'data': {
                'ext_urls': ['https://danbooru.donmai.us/posts/55'],
                'creator': 'tester',
              },
            },
          ],
        }));
        await req.response.close();
      });

      final keyStore = InMemoryReverseSearchKeyStore();
      await keyStore.writeSauceNaoKey('my_secret_sn_key');
      final svc = ReverseSearchService(
        keyStore: keyStore,
        sauceNaoEndpoint: 'http://127.0.0.1:${server.port}/search.php',
      );
      final matches = await svc.search(
        engine: ReverseSearchEngine.saucenao,
        source: const ReverseSearchSource.url(url: 'https://cdn.test/img.jpg'),
      );
      expect(seenUri?.queryParameters['api_key'], 'my_secret_sn_key');
      expect(matches.single.similarity, closeTo(88.8, 0.01));
    });

    test('SinglePostLookupService fetches Danbooru single post and enforces Safe Mode', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/posts/777.json') {
          req.response.write(jsonEncode({
            'id': 777,
            'file_url': 'https://cdn.test/777.png',
            'large_file_url': 'https://cdn.test/777_s.jpg',
            'preview_file_url': 'https://cdn.test/777_t.jpg',
            'image_width': 1200,
            'image_height': 800,
            'tag_string': '1girl sky',
            'rating': 'e',
            'score': 42,
          }));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final registry = container.read(booruRegistryProvider);
      final baseUrl = 'http://127.0.0.1:${server.port}';
      final configured = [
        BooruServer(
          id: 'local_dan',
          name: 'Local Dan',
          baseUrl: baseUrl,
          type: BooruType.danbooru,
          createdAt: DateTime(2026),
        ),
      ];
      final target = BooruDeepLinkTarget(
        inferredType: BooruType.danbooru,
        matchedServerId: 'local_dan',
        baseUrl: baseUrl,
        postId: '777',
        originalUrl: '$baseUrl/posts/777',
      );
      final lookup = SinglePostLookupService(registry: registry);

      // Safe mode blocks explicit post
      final blocked = await lookup.lookup(
        target: target,
        configuredServers: configured,
        safeMode: true,
      );
      expect(blocked.blockedBySafeMode, isTrue);

      // Non-safe mode returns the parsed PostSummary
      final ok = await lookup.lookup(
        target: target,
        configuredServers: configured,
        safeMode: false,
      );
      expect(ok.blockedBySafeMode, isFalse);
      expect(ok.post?.id, '777');
      expect(ok.post?.rating, 'e');
    });
  });

  group('ReverseSearchPage widget', () {
    late Directory tempDir;

    setUp(() async {
      UserServerRepo.useCredentialStore(InMemoryCredentialStore());
      tempDir = Directory.systemTemp.createTempSync('bn_rev_ui_');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
      await Hive.openBox(HiveSetup.serversBoxName);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('displays similarity cards and Open in BooruNova button for matched Booru URL',
        (tester) async {
      final stub = _StubReverseService(const [
        ReverseSearchMatch(
          engine: ReverseSearchEngine.saucenao,
          similarity: 95.4,
          title: 'Matched Danbooru Art',
          author: 'artist_alpha',
          externalUrls: ['https://danbooru.donmai.us/posts/12345'],
          sourceInfo: 'Danbooru',
        ),
      ]);

      const post = PostSummary(
        id: '1',
        serverId: 's1',
        thumbnailUrl: '',
        sampleUrl: 'https://cdn.test/sample.jpg',
        originalUrl: 'https://cdn.test/orig.jpg',
        tags: ['1girl'],
        aspectRatio: 1,
        width: 800,
        height: 800,
        rating: 's',
        score: 10,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reverseSearchServiceProvider.overrideWithValue(stub),
            reverseSearchKeyStoreProvider
                .overrideWithValue(InMemoryReverseSearchKeyStore()),
          ],
          child: MaterialApp(
            home: ReverseSearchPage(
              initialPost: post,
              cachedFileLookup: (_) async => null,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('95.4%'), findsOneWidget);
      expect(find.text('Matched Danbooru Art'), findsOneWidget);
      expect(find.text(T.reverseOpenInApp), findsOneWidget);
      expect(Uint8List(0), isEmpty);
    });
  });
}
