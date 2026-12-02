import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/eshuushuu/eshuushuu_repository.dart';
import 'package:boorunova/boorus/szurubooru/szurubooru_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    HttpOverrides.global = null;
  });

  group('Szurubooru engine', () {
    test('supports Token auth, offset paging, safety filter, pools, tags, and probe', () async {
      final requests = <HttpRequest>[];
      final headersCaptured = <Map<String, String>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        requests.add(req);
        headersCaptured.add({
          'authorization': req.headers.value('authorization') ?? '',
          'accept': req.headers.value('accept') ?? '',
        });
        req.response.headers.contentType = ContentType.json;
        final path = req.uri.path;
        if (path == '/api/posts') {
          req.response.write(jsonEncode({
            'total': 5,
            'results': [
              {
                'id': 42,
                'safety': 'safe',
                'type': 'image',
                'score': 18,
                'canvasWidth': 1920,
                'canvasHeight': 1080,
                'contentUrl': 'data/posts/42.png',
                'thumbnailUrl': 'data/generated-thumbnails/42.jpg',
                'checksumMD5': '0123456789abcdef0123456789abcdef',
                'source': 'https://www.pixiv.net/artworks/99887766',
                'user': {'name': 'alice'},
                'tags': [
                  {
                    'names': ['mika_pikazo'],
                    'category': 'artist',
                  },
                  {
                    'names': ['blue_sky'],
                    'category': 'general',
                  },
                ],
              },
            ],
          }));
        } else if (path == '/api/tags') {
          req.response.write(jsonEncode({
            'results': [
              {'names': ['blue_sky', 'sky']},
              {'names': ['blue_eyes']},
            ],
          }));
        } else if (path == '/api/pools') {
          req.response.write(jsonEncode({
            'results': [
              {
                'id': 7,
                'names': ['summer_album'],
                'description': 'Summer art',
                'postCount': 12,
                'posts': [
                  {'id': 42},
                ],
              },
            ],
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

      // Auto-probe should recognize Szurubooru with Accept: application/json
      final probed = await registry.probe(baseUrl, singleType: BooruType.szurubooru);
      expect(probed, BooruType.szurubooru);
      expect(headersCaptured.last['accept'], contains('application/json'));

      final repo = registry.createRepository(
        BooruType.szurubooru,
        baseUrl: baseUrl,
        serverId: 'my_szuru',
        login: 'admin',
        apiKey: 'tok123',
      ) as SzurubooruRepository;
      addTearDown(repo.dispose);

      final page = await repo.searchPosts(
        const BooruQuery(tags: 'blue_sky order:score', page: 2, limit: 2, rating: 's'),
      );
      expect(headersCaptured.last['authorization'],
          'Token ${base64Encode(utf8.encode('admin:tok123'))}');
      expect(requests.last.uri.queryParameters['offset'], '2');
      expect(requests.last.uri.queryParameters['limit'], '2');
      expect(requests.last.uri.queryParameters['query'], contains('safety:safe'));
      expect(requests.last.uri.queryParameters['query'], contains('sort:score'));
      expect(page.hasMore, isTrue);
      expect(page.posts, hasLength(1));
      final p = page.posts.single;
      expect(p.id, '42');
      expect(p.originalUrl, '$baseUrl/data/posts/42.png');
      expect(p.thumbnailUrl, '$baseUrl/data/generated-thumbnails/42.jpg');
      expect(p.rating, 's');
      expect(p.md5, '0123456789abcdef0123456789abcdef');
      expect(p.tagArtist, ['mika_pikazo']);
      expect(p.tagGeneral, ['blue_sky']);

      final suggestions = await repo.suggestTags('blue');
      expect(suggestions, ['blue_sky', 'blue_eyes']);

      final pools = await repo.fetchPools();
      expect(pools, hasLength(1));
      expect(pools.single.id, '7');
      expect(pools.single.name, 'summer_album');
      expect(pools.single.postCount, 12);
    });
  });

  group('E-Shuushuu engine', () {
    const sampleHtml = '''
<!doctype html>
<html><body>
<div class="image_thread" id="i105432">
  <a class="thumb_image" href="/images/2026-01-15-105432.png">
    <img src="/images/thumbs/2026-01-15-105432.jpeg" />
  </a>
  <dl>
    <dt>Dimensions:</dt><dd>2400x1600 (3.2 MB)</dd>
    <dt>Tags:</dt><dd id="quicktag1_105432"><span class="tag"><a href="/tags/1">blue eyes</a></span></dd>
    <dt>Source:</dt><dd id="quicktag2_105432"><span class="tag"><a href="/tags/2">original</a></span></dd>
    <dt>Artist:</dt><dd id="quicktag3_105432"><span class="tag"><a href="/tags/3">kantoku</a></span></dd>
    <dt>Characters:</dt><dd id="quicktag4_105432"><span class="tag"><a href="/tags/4">kurumi</a></span></dd>
  </dl>
</div>
<div class="pagination"><a class="next" href="/?page=2">Next</a></div>
</body></html>
''';

    test('parses HTML threads, caches search redirect, and probes cleanly', () async {
      var postProcessHits = 0;
      final visited = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        visited.add('${req.method} ${req.uri}');
        if (req.method == 'POST' && req.uri.path == '/search/process/') {
          postProcessHits++;
          req.response.statusCode = 302;
          req.response.headers.set('location', '/search/results/?tags=77');
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType.html;
        req.response.write(sampleHtml);
        await req.response.close();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final registry = container.read(booruRegistryProvider);
      final baseUrl = 'http://127.0.0.1:${server.port}';

      expect(registry.scanner('https://e-shuushuu.net/image/1'), BooruType.eshuushuu);
      expect(await registry.probe(baseUrl, singleType: BooruType.eshuushuu),
          BooruType.eshuushuu);

      final repo = registry.createRepository(
        BooruType.eshuushuu,
        baseUrl: baseUrl,
        serverId: 'esh',
      ) as EshuushuuRepository;
      addTearDown(repo.dispose);

      // Home feed
      final home = await repo.searchPosts(const BooruQuery(tags: '', page: 1));
      expect(home.posts, hasLength(1));
      expect(home.hasMore, isTrue);
      final post = home.posts.single;
      expect(post.id, '105432');
      expect(post.width, 2400);
      expect(post.height, 1600);
      expect(post.originalUrl, '$baseUrl/images/2026-01-15-105432.png');
      expect(post.thumbnailUrl, '$baseUrl/images/thumbs/2026-01-15-105432.jpeg');
      expect(post.tagArtist, ['kantoku']);
      expect(post.tagCharacter, ['kurumi']);
      expect(post.tagCopyright, ['original']);
      expect(post.tagGeneral, ['blue_eyes']);

      // Search page 1 -> POST /search/process/ -> 302 /search/results/?tags=77
      final s1 = await repo.searchPosts(const BooruQuery(tags: 'blue_eyes', page: 1));
      expect(s1.posts, hasLength(1));
      expect(postProcessHits, 1);

      // Search page 2 reuses cached redirect path without re-POSTing
      final s2 = await repo.searchPosts(const BooruQuery(tags: 'blue_eyes', page: 2));
      expect(s2.posts, hasLength(1));
      expect(postProcessHits, 1);
      expect(visited, contains('GET /search/results/?tags=77&page=2'));
    });

    test('supports modern E-Shuushuu /api/v1/images JSON API and tag lookup', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/api/v1/tags') {
          req.response.write(jsonEncode({
            'total': 1,
            'tags': [
              {'tag_id': 143, 'title': 'smile', 'type': 1, 'usage_count': 355521},
            ],
          }));
        } else if (req.uri.path == '/api/v1/images') {
          final tagged = req.uri.queryParameters['tags'];
          req.response.write(jsonEncode({
            'total': tagged == '143' ? 50 : 1092797,
            'page': 1,
            'per_page': 20,
            'images': [
              {
                'image_id': 1124210,
                'width': 1801,
                'height': 2560,
                'md5_hash': 'b1a9d9536fce2d2b6b8f823bd8790cc4',
                'favorites': 3,
                'source_url': 'https://example.org/art',
                'user': {'username': 'Housekino'},
                'url': 'https://cdn.e-shuushuu.net/fullsize/2026-12-02-1124210.jpg',
                'thumbnail_url': 'https://cdn.e-shuushuu.net/thumbs/2026-12-02-1124210.webp',
                'large_url': 'https://cdn.e-shuushuu.net/large/2026-12-02-1124210.jpg',
                'tags': [
                  {'tag_id': 1, 'title': 'Odayaka', 'type': 3, 'type_name': 'Artist'},
                  {'tag_id': 2, 'title': 'Original', 'type': 2, 'type_name': 'Source'},
                  {'tag_id': 3, 'title': 'Hana', 'type': 4, 'type_name': 'Character'},
                  {'tag_id': 143, 'title': 'smile', 'type': 1, 'type_name': 'Theme'},
                ],
              },
            ],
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

      final repo = registry.createRepository(
        BooruType.eshuushuu,
        baseUrl: baseUrl,
        serverId: 'esh_v1',
      ) as EshuushuuRepository;
      addTearDown(repo.dispose);

      final home = await repo.searchPosts(const BooruQuery(tags: '', page: 1, limit: 20));
      expect(home.posts, hasLength(1));
      expect(home.hasMore, isTrue);
      final p = home.posts.single;
      expect(p.id, '1124210');
      expect(p.thumbnailUrl, 'https://cdn.e-shuushuu.net/thumbs/2026-12-02-1124210.webp');
      expect(p.sampleUrl, 'https://cdn.e-shuushuu.net/large/2026-12-02-1124210.jpg');
      expect(p.originalUrl, 'https://cdn.e-shuushuu.net/fullsize/2026-12-02-1124210.jpg');
      expect(p.tagArtist, ['Odayaka']);
      expect(p.tagCopyright, ['Original']);
      expect(p.tagCharacter, ['Hana']);
      expect(p.tagGeneral, ['smile']);

      final searched = await repo.searchPosts(const BooruQuery(tags: 'smile', page: 1, limit: 20));
      expect(searched.posts, hasLength(1));
      expect(await repo.suggestTags('smi'), ['smile']);
    });
  });
}
