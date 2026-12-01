import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/custom_json/custom_json_repository.dart';
import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/hydrus/hydrus_push_service.dart';
import 'package:boorunova/boorus/hydrus/hydrus_repository.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    HttpOverrides.global = null;
  });

  group('Hydrus Client API engine', () {
    test('probes /api_version, paginates search+metadata with access key, and pushes URLs', () async {
      final accessKeys = <String>[];
      Map<String, dynamic>? pushedPayload;
      var searchHits = 0;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        accessKeys.add(req.headers.value('hydrus-client-api-access-key') ?? '');
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/api_version') {
          req.response.write(jsonEncode({'version': 72, 'hydrus_version': 590}));
        } else if (req.uri.path == '/get_files/search_files') {
          searchHits++;
          req.response.write(jsonEncode({'file_ids': [101, 102, 103]}));
        } else if (req.uri.path == '/get_files/file_metadata') {
          final ids = jsonDecode(req.uri.queryParameters['file_ids'] ?? '[]') as List;
          req.response.write(jsonEncode({
            'metadata': [
              for (final id in ids)
                {
                  'file_id': id,
                  'width': 1920,
                  'height': 1080,
                  'mime': id == 102 ? 'video/mp4' : 'image/png',
                  'duration': id == 102 ? 65000 : null,
                  'hash': '0123456789abcdef0123456789abcdef',
                  'known_urls': ['https://danbooru.donmai.us/posts/$id'],
                  'tags': {
                    'svc1': {
                      'display_tags': {
                        '0': ['creator:mika_pikazo', 'character:miku', 'blue_sky'],
                      },
                    },
                  },
                },
            ],
          }));
        } else if (req.uri.path == '/add_tags/search_tags') {
          req.response.write(jsonEncode({
            'tags': [
              {'value': 'blue_sky', 'count': 42},
              {'value': 'blue_eyes', 'count': 19},
            ],
          }));
        } else if (req.uri.path == '/add_urls/add_url' && req.method == 'POST') {
          final body = await utf8.decoder.bind(req).join();
          pushedPayload = jsonDecode(body) as Map<String, dynamic>;
          req.response.write(jsonEncode({'human_result_text': 'Added'}));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final registry = container.read(booruRegistryProvider);
      final baseUrl = 'http://127.0.0.1:${server.port}';

      expect(await registry.probe(baseUrl, singleType: BooruType.hydrus), BooruType.hydrus);

      final repo = registry.createRepository(
        BooruType.hydrus,
        baseUrl: baseUrl,
        serverId: 'my_hydrus',
        apiKey: 'secret_hydrus_key',
      ) as HydrusRepository;
      addTearDown(repo.dispose);
      expect(repo.mediaHeaders['Hydrus-Client-API-Access-Key'], 'secret_hydrus_key');

      final p1 = await repo.searchPosts(const BooruQuery(tags: 'blue_sky', page: 1, limit: 2));
      expect(p1.posts, hasLength(2));
      expect(p1.hasMore, isTrue);
      expect(p1.posts[0].id, '101');
      expect(p1.posts[0].tagArtist, ['mika_pikazo']);
      expect(p1.posts[0].tagCharacter, ['miku']);
      expect(p1.posts[0].thumbnailUrl, '$baseUrl/get_files/thumbnail?file_id=101');
      expect(p1.posts[1].isVideo, isTrue);
      expect(p1.posts[1].duration, '1:05');

      // Page 2 uses cached file_ids without re-hitting search_files
      final p2 = await repo.searchPosts(const BooruQuery(tags: 'blue_sky', page: 2, limit: 2));
      expect(p2.posts, hasLength(1));
      expect(p2.hasMore, isFalse);
      expect(searchHits, 1);

      expect(await repo.suggestTags('blue'), ['blue_sky', 'blue_eyes']);
      expect(accessKeys.where((k) => k == 'secret_hydrus_key'), isNotEmpty);

      final ok = await HydrusPushService.addUrl(
        server: BooruServer(
          id: 'my_hydrus',
          name: 'My Hydrus',
          baseUrl: baseUrl,
          type: BooruType.hydrus,
          apiKey: 'secret_hydrus_key',
          createdAt: DateTime(2026),
        ),
        url: 'https://danbooru.donmai.us/posts/999',
        tags: const ['1girl', 'sky'],
      );
      expect(ok, isTrue);
      expect(pushedPayload?['url'], 'https://danbooru.donmai.us/posts/999');
    });
  });

  group('Custom JSON declarative site adapter', () {
    test('extractJsonPath handles nested maps, array indices, and fallbacks', () {
      final doc = {
        'data': {
          'items': [
            {
              'id': 77,
              'media': {'small': '', 'large': '/img/77.jpg'},
            },
          ],
        },
      };
      expect(extractJsonPath(doc, 'data.items[0].id'), 77);
      expect(
        extractJsonPath(doc, 'data.items[0].media.small|data.items[0].media.large'),
        '/img/77.jpg',
      );
      expect(extractJsonPath(doc, 'missing.path'), isNull);
    });

    test('validateCustomSiteSpec blocks path traversal and CRLF header injection', () {
      const bad = CustomSiteSpec(
        searchPathTemplate: '/../secret',
        headers: {'X-Test': 'ok\r\nEvil: 1'},
      );
      final errs = validateCustomSiteSpec(bad);
      expect(errs, isNotEmpty);

      final sanitized = sanitizeCustomHeaders({'X-Test\r\n': 'val\r\n2'});
      expect(sanitized['X-Test'], 'val2');
    });

    test('supports cursor/offset/page modes, custom auth header, and Safe Mode capability override', () async {
      final capturedHeaders = <String, String>{};
      final capturedUris = <Uri>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        capturedUris.add(req.uri);
        capturedHeaders['x-custom-token'] = req.headers.value('x-custom-token') ?? '';
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'meta': {'next': 'cur_2', 'total': 10},
          'payload': {
            'posts': [
              {
                'uid': 'p1',
                'img': {'thumb': '/t/1.jpg', 'full': '/f/1.png'},
                'w': 2000,
                'h': 1000,
                'tag_list': ['sunset', 'ocean'],
                'safe_level': 'safe',
                'likes': 99,
              },
            ],
          },
        }));
        await req.response.close();
      });

      const spec = CustomSiteSpec(
        id: 'demo_board',
        name: 'Demo Board',
        searchPathTemplate: '/v2/feed?q={tags}&cursor={cursor}&limit={limit}',
        paginationMode: CustomPaginationMode.cursor,
        maxPageSize: 20,
        itemsPath: 'payload.posts',
        nextCursorPath: 'meta.next',
        postPermalinkTemplate: '/view/{id}',
        fields: CustomFieldMap(
          id: 'uid',
          thumbnailUrl: 'img.thumb',
          sampleUrl: 'img.full',
          originalUrl: 'img.full',
          width: 'w',
          height: 'h',
          tags: 'tag_list',
          rating: 'safe_level',
          score: 'likes',
        ),
        ratingQueryParam: 'safety',
        ratingMap: {'s': 'safe', 'q': 'sketchy', 'e': 'explicit'},
        authHeaderName: 'X-Custom-Token',
        authHeaderPrefix: 'Key ',
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final registry = container.read(booruRegistryProvider);
      final baseUrl = 'http://127.0.0.1:${server.port}';

      final srv = BooruServer.create(
        name: 'Demo',
        baseUrl: baseUrl,
        type: BooruType.customJson,
        apiKey: 'abc123',
        customSpec: spec,
      );
      expect(effectiveCapabilitiesFor(srv, registry).ratingFilter, isTrue);
      // Backup JSON preserves customSpec while never leaking apiKey
      final backup = srv.toBackupJson();
      expect(backup.containsKey('apiKey'), isFalse);
      expect(backup.containsKey('customSpec'), isTrue);
      final restored = BooruServer.fromJson(backup);
      expect(restored.customSpec, spec);

      final repo = registry.createRepository(
        BooruType.customJson,
        baseUrl: baseUrl,
        serverId: srv.id,
        apiKey: 'abc123',
        customSpec: spec,
      ) as CustomJsonRepository;
      addTearDown(repo.dispose);

      final page = await repo.searchPosts(
        const BooruQuery(tags: 'sunset', rating: 's', cursor: 'cur_1', limit: 20),
      );
      expect(capturedHeaders['x-custom-token'], 'Key abc123');
      expect(capturedUris.single.queryParameters['safety'], 'safe');
      expect(capturedUris.single.queryParameters['cursor'], 'cur_1');
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'cur_2');
      expect(page.posts.single.id, 'p1');
      expect(page.posts.single.originalUrl, '$baseUrl/f/1.png');
      expect(page.posts.single.postUrl, '$baseUrl/view/p1');
      expect(page.posts.single.rating, 's');
      expect(page.posts.single.tags, ['sunset', 'ocean']);
    });
  });
}
