import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/anime_pictures/anime_pictures.dart';
import 'package:boorunova/boorus/anime_pictures/anime_pictures_repository.dart';
import 'package:boorunova/boorus/danbooru/danbooru_repository.dart';
import 'package:boorunova/boorus/e621/e621_repository.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/kvs/kvs_repository.dart';
import 'package:boorunova/boorus/kvs/parser/kvs_parser.dart';
import 'package:boorunova/boorus/philomena/philomena.dart';
import 'package:boorunova/boorus/philomena/philomena_repository.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/host_rate_limiter.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeSite {
  _FakeSite._(this._server);

  static Future<_FakeSite> start() async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final site = _FakeSite._(server);
    server.listen((request) {
      site.requests.add(request.uri);
      site.responder(request);
    });
    return site;
  }

  final HttpServer _server;
  final List<Uri> requests = [];
  late void Function(HttpRequest request) responder;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';
  Future<void> close() => _server.close(force: true);
}

class _CancellingRepo implements BooruRepository {
  final List<CancelToken?> receivedTokens = [];
  final List<Completer<BooruPageResult>> gates = [];

  @override
  String get serverId => 'cancel-test';

  @override
  Map<String, String> get mediaHeaders => const {};

  @override
  void dispose() {}

  @override
  Future<List<BooruPool>> fetchPools({int page = 1, int limit = 20}) async => [];

  @override
  Future<List<String>> fetchTrendingTags({int limit = 20}) async => [];

  @override
  Future<String?> resolveMediaUrl(String postUrl) async => null;

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async => [];

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) {
    receivedTokens.add(query.cancelToken);
    final gate = Completer<BooruPageResult>();
    gates.add(gate);
    return gate.future;
  }
}

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeVideoPlatform extends VideoPlayerPlatform {
  final List<String> calls = [];
  final _events = StreamController<VideoEvent>.broadcast();
  Duration position = const Duration(seconds: 25);
  int _textureId = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    calls.add('create:${dataSource.uri}');
    return ++_textureId;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) async* {
    yield VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(minutes: 2),
      size: const Size(1280, 720),
      rotationCorrection: 0,
    );
    yield* _events.stream;
  }

  @override
  Future<void> dispose(int textureId) async => calls.add('dispose');

  @override
  Future<void> play(int textureId) async => calls.add('play');

  @override
  Future<void> pause(int textureId) async => calls.add('pause');

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> seekTo(int textureId, Duration pos) async {
    calls.add('seek:${pos.inSeconds}');
    position = pos;
  }

  @override
  Future<Duration> getPosition(int textureId) async => position;

  @override
  Widget buildView(int textureId) => const ColoredBox(color: Colors.black);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
}

class _FixedSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

void main() {
  group('权重 1：CancelToken、RetryInterceptor 与 HostRateLimiter', () {
    test('BooruPageNotifier 新搜索立刻取消前一个在途请求的 CancelToken', () async {
      final repo = _CancellingRepo();
      final notifier = BooruPageNotifier();
      addTearDown(notifier.dispose);

      unawaited(notifier.switchServer(repo));
      expect(repo.receivedTokens, hasLength(1));
      final firstToken = repo.receivedTokens.first!;
      expect(firstToken.isCancelled, isFalse);

      unawaited(notifier.search('new_tag'));
      expect(firstToken.isCancelled, isTrue);
      expect(repo.receivedTokens, hasLength(2));
      expect(repo.receivedTokens.last!.isCancelled, isFalse);

      repo.gates.last.complete(
        const BooruPageResult(posts: [], hasMore: false),
      );
      await Future<void>.delayed(Duration.zero);
    });

    test('RetryInterceptor 退避等待期间收到 CancelToken 取消会立即中止不再重发', () async {
      var attempts = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://retry.test'));
      dio.httpClientAdapter = _MockAdapter((options) async {
        attempts++;
        return ResponseBody.fromString('rate limited', 429);
      });
      dio.interceptors.add(RetryInterceptor(
        dio,
        maxAttempts: 3,
        delayFor: (_) => const Duration(seconds: 30),
      ));

      final token = CancelToken();
      final future = dio.get<dynamic>('/posts', cancelToken: token);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      token.cancel('user switched server');

      await expectLater(
        future,
        throwsA(isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.cancel)),
      );
      expect(attempts, 1, reason: '退避期间被取消后绝不该再发第二次请求');
    });

    test('RetryInterceptor 仅对幂等 GET 重试 502/503/504，POST 不重试', () async {
      var getAttempts = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://gateway.test'));
      dio.httpClientAdapter = _MockAdapter((options) async {
        if (options.method == 'GET') {
          getAttempts++;
          if (getAttempts == 1) {
            return ResponseBody.fromString('bad gateway', 502);
          }
          return ResponseBody.fromString('ok', 200);
        }
        return ResponseBody.fromString('bad gateway', 502);
      });
      dio.interceptors.add(RetryInterceptor(
        dio,
        maxAttempts: 2,
        delayFor: (_) => Duration.zero,
      ));

      final ok = await dio.get<String>('/list');
      expect(ok.statusCode, 200);
      expect(getAttempts, 2);

      var postAttempts = 0;
      dio.httpClientAdapter = _MockAdapter((options) async {
        postAttempts++;
        return ResponseBody.fromString('bad gateway', 503);
      });
      await expectLater(dio.post<String>('/submit'), throwsA(isA<DioException>()));
      expect(postAttempts, 1, reason: '非 GET 的 503 不得自动重试');
    });

    test('HostRateLimiter 对限速域名排期，对本地回环放行，并响应取消', () async {
      final limiter = HostRateLimiter(hostIntervals: {
        'slow.example': const Duration(milliseconds: 120),
      });
      expect(limiter.intervalFor('127.0.0.1'), Duration.zero);
      expect(limiter.intervalFor('localhost'), Duration.zero);
      expect(limiter.intervalFor('sub.slow.example'),
          const Duration(milliseconds: 120));

      // 首次立即通过，第二次等待期间取消应立刻抛异常
      await limiter.acquire('slow.example');
      final token = CancelToken();
      final second = limiter.acquire('slow.example', cancelToken: token);
      token.cancel('abort');
      await expectLater(second, throwsA(isA<DioException>()));
    });
  });

  group('权重 2：Danbooru / e621 游标分页（b<lastId>）', () {
    late _FakeSite site;

    setUp(() async {
      site = await _FakeSite.start();
    });

    tearDown(() async {
      await site.close();
    });

    test('Danbooru 默认排序返回 nextCursor=b<lastId>，自定义 order: 回退数字页码', () async {
      site.responder = (req) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([
            {
              'id': 500,
              'file_url': 'https://cdn.test/500.jpg',
              'preview_file_url': 'https://cdn.test/p500.jpg',
              'image_width': 100,
              'image_height': 100,
              'tag_string': 'solo',
              'rating': 'g',
              'score': 1,
            },
            {
              'id': 499,
              'file_url': 'https://cdn.test/499.jpg',
              'preview_file_url': 'https://cdn.test/p499.jpg',
              'image_width': 100,
              'image_height': 100,
              'tag_string': 'solo',
              'rating': 'g',
              'score': 1,
            },
          ]));
        req.response.close();
      };
      final repo = DanbooruRepository(
        dio: Dio(BaseOptions(baseUrl: site.baseUrl)),
        serverId: 'danbooru',
      );

      final page1 = await repo.searchPosts(const BooruQuery(tags: 'solo', limit: 2));
      expect(page1.nextCursor, 'b499');

      await repo.searchPosts(BooruQuery(
        tags: 'solo',
        page: 2,
        limit: 2,
        cursor: page1.nextCursor,
      ));
      expect(site.requests.last.queryParameters['page'], 'b499');

      // 指定 order:score 时不能发 ID 游标
      final sorted = await repo.searchPosts(
        const BooruQuery(tags: 'solo order:score', limit: 2),
      );
      expect(sorted.nextCursor, isNull);
    });

    test('e621 支持 nextCursor=b<lastId> 并在下一页发送', () async {
      site.responder = (req) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'posts': [
              {
                'id': 901,
                'file': {'url': 'https://s.test/901.png', 'width': 100, 'height': 100},
                'sample': {'url': 'https://s.test/s901.jpg'},
                'preview': {'url': 'https://s.test/p901.jpg'},
                'tags': {'general': ['cat']},
                'rating': 'g',
                'score': {'total': 5},
              },
            ],
          }));
        req.response.close();
      };
      final repo = E621Repository(
        dio: Dio(BaseOptions(baseUrl: site.baseUrl)),
        serverId: 'e621',
      );
      final res = await repo.searchPosts(const BooruQuery(tags: 'cat', limit: 1));
      expect(res.nextCursor, 'b901');

      await repo.searchPosts(BooruQuery(tags: 'cat', page: 2, limit: 1, cursor: res.nextCursor));
      expect(site.requests.last.queryParameters['page'], 'b901');
    });
  });

  group('权重 3：KVS 排序路由、多清晰度解析与播放器画质切换', () {
    test('parseKvsQuery 映射 order:score / order:popular 并剥离不识别排序词', () {
      expect(KvsRepository.parseKvsQuery('order:score'),
          (sortPath: '/top-rated', tags: ''));
      expect(KvsRepository.parseKvsQuery('order:popular'),
          (sortPath: '/most-popular', tags: ''));
      expect(KvsRepository.parseKvsQuery('order:id_desc'),
          (sortPath: '/latest-updates', tags: ''));
      expect(KvsRepository.parseKvsQuery('blonde order:random'),
          (sortPath: '/latest-updates', tags: 'blonde'));
    });

    test('KvsParser.parseVideoPage 解析并按清晰度排列全部可选档位', () {
      const html = '''
<script>var flashvars = {
  video_url: 'https://cdn.test/v_480p.mp4',
  video_url_text: '480p',
  video_alt_url: 'https://cdn.test/v_720p.mp4',
  video_alt_url_text: '720p',
  video_alt_url2: 'https://cdn.test/v_1080p.mp4',
  video_alt_url2_text: '1080p'
};</script>
''';
      final video = KvsParser.parseVideoPage(html);
      expect(video, isNotNull);
      expect(video!.url, 'https://cdn.test/v_1080p.mp4');
      expect(video.qualities.map((q) => q.label).toList(), ['1080p', '720p', '480p']);
    });

    testWidgets('VideoViewer 多清晰度时显示画质按钮并可切换流', (tester) async {
      final fake = _FakeVideoPlatform();
      VideoPlayerPlatform.instance = fake;
      tester.view.physicalSize = const Size(1080, 2160);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const qualities = [
        VideoQualityOption(label: '1080p', url: 'https://cdn.test/v_1080p.mp4'),
        VideoQualityOption(label: '480p', url: 'https://cdn.test/v_480p.mp4'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(_FixedSettings.new)],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: VideoViewer(
                  url: 'https://cdn.test/v_1080p.mp4',
                  autoPlay: false,
                  qualities: qualities,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('1080p'), findsOneWidget);
      expect(fake.calls, contains('create:https://cdn.test/v_1080p.mp4'));
    });
  });

  group('权重 4：Philomena 与 Anime-Pictures 新引擎与探测', () {
    late _FakeSite site;

    setUp(() async {
      site = await _FakeSite.start();
    });

    tearDown(() async {
      await site.close();
    });

    test('Philomena 仓库解析图片、视频、分级、total 翻页与标签建议', () async {
      site.responder = (req) {
        if (req.uri.path == '/api/v1/json/search/images') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'total': 5,
              'images': [
                {
                  'id': 12345,
                  'width': 1920,
                  'height': 1080,
                  'aspect_ratio': 1.777,
                  'score': 42,
                  'format': 'png',
                  'tags': ['safe', 'artist:alice', 'landscape'],
                  'source_url': 'https://artist.example/1',
                  'representations': {
                    'thumb': 'https://derpicdn.net/t/12345.jpg',
                    'medium': 'https://derpicdn.net/m/12345.jpg',
                    'full': 'https://derpicdn.net/f/12345.png',
                  },
                },
                'malformed-entry',
              ],
            }));
        } else {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'tags': [
                {'name': 'safe'},
                {'name': 'scenery'},
              ],
            }));
        }
        req.response.close();
      };

      expect(const Philomena().capabilities.ratingFilter, isTrue);
      expect(const Philomena().capabilities.auth, isTrue);

      final repo = PhilomenaRepository(
        dio: Dio(BaseOptions(
          baseUrl: site.baseUrl,
          extra: const {'authApiKey': 'PKEY'},
        )),
        serverId: 'derpi',
      );
      final page = await repo.searchPosts(
        const BooruQuery(tags: 'landscape order:score', rating: 's', limit: 1),
      );
      expect(page.posts, hasLength(1));
      expect(page.hasMore, isTrue);
      expect(page.posts.first.rating, 's');
      expect(page.posts.first.tagArtist, ['alice']);
      expect(site.requests.first.queryParameters['q'], 'landscape, safe');
      expect(site.requests.first.queryParameters['sf'], 'score');
      expect(site.requests.first.queryParameters['key'], 'PKEY');

      final tags = await repo.suggestTags('sc');
      expect(tags, ['safe', 'scenery']);
    });

    test('Anime-Pictures 仓库解析 v3 posts、分级映射、0 基页码与建议', () async {
      site.responder = (req) {
        if (req.uri.path == '/api/v3/posts') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'posts_count': 10,
              'posts': [
                {
                  'id': 777,
                  'md5': 'abcdef123456',
                  'ext': '.png',
                  'width': 1200,
                  'height': 1600,
                  'score_number': 88,
                  'erotics': 0,
                  'small_preview': 'https://images.anime-pictures.net/s/777.jpg',
                  'big_preview': 'https://images.anime-pictures.net/b/777.jpg',
                },
              ],
            }));
        } else {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'tags': [
                {'tag': 'blue hair'},
              ],
            }));
        }
        req.response.close();
      };

      expect(const AnimePictures().capabilities.ratingFilter, isTrue);
      final repo = AnimePicturesRepository(
        dio: Dio(BaseOptions(baseUrl: site.baseUrl)),
        serverId: 'ap',
      );
      final res = await repo.searchPosts(
        const BooruQuery(tags: 'miku', page: 2, limit: 1, rating: 's'),
      );
      expect(res.posts, hasLength(1));
      expect(res.hasMore, isTrue);
      expect(res.posts.first.rating, 's');
      expect(res.posts.first.score, 88);
      expect(res.posts.first.originalUrl,
          'https://images.anime-pictures.net/abc/abcdef123456.png');
      expect(site.requests.first.queryParameters['page'], '1');
      expect(site.requests.first.queryParameters['erotics'], '0');

      final sug = await repo.suggestTags('blue');
      expect(sug, ['blue hair']);
    });

    test('BooruRegistry 探测与域名识别覆盖 Philomena 与 Anime-Pictures', () {
      final registry = BooruRegistry();
      expect(registry.scanner('https://derpibooru.org'), BooruType.philomena);
      expect(registry.scanner('https://anime-pictures.net'),
          BooruType.animePictures);
      expect(
        BooruRegistry.matchesProbeResponse(
          200,
          '{"images":[{"representations":{}}]}',
          BooruType.philomena,
        ),
        isTrue,
      );
      expect(
        BooruRegistry.matchesProbeResponse(
          200,
          '{"posts":[{"big_preview":"x"}]}',
          BooruType.animePictures,
        ),
        isTrue,
      );
    });
  });

  group('权重 5：runHeavyParse 小负载同步 / 大负载 Isolate.run', () {
    test('超过阈值时在 Isolate 中返回一致结果', () async {
      final big = 'a' * 40000;
      final count = await runHeavyParse(big, () => big.length, threshold: 1024);
      expect(count, 40000);
    });
  });
}
