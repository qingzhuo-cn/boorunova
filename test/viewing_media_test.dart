import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/post/post_detail_page.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:boorunova/presentation/widgets/media/resolved_video.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Repository extends BooruRepository {
  _Repository(this.serverId);

  @override
  final String serverId;
  final requests = <String>[];
  Future<String?> Function()? resolve;

  @override
  Map<String, String> get mediaHeaders => {'X-Site': serverId};

  @override
  Future<String?> resolveMediaUrl(String postUrl) async {
    requests.add(postUrl);
    return resolve?.call();
  }

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) =>
      throw UnimplementedError();

  @override
  Future<List<String>> suggestTags(String query, {int limit = 10}) async => [];
}

class _Page extends BooruPageNotifier {
  _Page(this.current) {
    state = BooruPageState(serverId: current.serverId);
  }

  final BooruRepository current;

  @override
  BooruRepository get repository => current;
}

class _Servers extends UserServerRepo {
  @override
  BooruServer? getById(String id) => id == 'A'
      ? BooruServer(
          id: 'A',
          name: 'A',
          type: BooruType.shimmie2,
          baseUrl: 'https://A.test',
          login: 'login-A',
          apiKey: 'key-A',
          createdAt: DateTime(2026),
        )
      : null;
}

class _Registry extends BooruRegistry {
  _Registry(this.repo);
  final BooruRepository repo;
  final calls = <List<Object?>>[];

  @override
  BooruRepository createRepository(BooruType type,
      {String? baseUrl,
      String? serverId,
      String? login,
      String? apiKey,
      CustomSiteSpec? customSpec,
      List<String> mirrorUrls = const <String>[],
      ServerPreferences preferences = const ServerPreferences()}) {
    calls.add([type, baseUrl, serverId, login, apiKey]);
    return repo;
  }
}

class _History extends UserHistoryRepo {
  @override
  Future<void> add(PostSummary post) async {}
}

class _VideoPlatform extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => const Stream.empty();

  @override
  Future<void> dispose(int textureId) async {}
}

PostSummary _post({
  required String id,
  String serverId = 'A',
  String original = '',
  String sample = '',
  bool video = false,
}) =>
    PostSummary(
      id: id,
      serverId: serverId,
      thumbnailUrl: 'https://$serverId.test/thumb.jpg',
      originalUrl: original,
      sampleUrl: sample,
      postUrl: 'https://$serverId.test/post/$id',
      isVideo: video,
      tags: const [],
      aspectRatio: 1,
      width: 400,
      height: 400,
      rating: 's',
      score: 0,
    );

ExtendedNetworkImageProvider _networkImage(ExtendedImage image) {
  final provider = image.image;
  return (provider is ExtendedResizeImage ? provider.imageProvider : provider)
      as ExtendedNetworkImageProvider;
}

void main() {
  late Directory temp;
  late _Repository repoA;
  late _Repository repoB;
  late VideoPlayerPlatform previousVideoPlatform;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('viewing_media');
    Hive.init(temp.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    repoA = _Repository('A');
    repoB = _Repository('B');
    previousVideoPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _VideoPlatform();
  });

  tearDown(() async {
    VideoPlayerPlatform.instance = previousVideoPlatform;
    await Hive.deleteFromDisk();
    temp.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userHistoryRepoProvider.overrideWithValue(_History()),
        booruPageStateProvider.overrideWith((ref) => _Page(repoB)),
        mediaRepositoryProvider('A').overrideWith((ref) => repoA),
        mediaRepositoryProvider('B').overrideWith((ref) => repoB),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  test('media provider selects saved A configuration while current page is B',
      () {
    final registry = _Registry(repoA);
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => _Page(repoB)),
      userServerRepoProvider.overrideWithValue(_Servers()),
      booruRegistryProvider.overrideWithValue(registry),
    ]);
    addTearDown(container.dispose);
    expect(container.read(mediaRepositoryProvider('A')), same(repoA));
    expect(registry.calls, [
      [BooruType.shimmie2, 'https://A.test', 'A', 'login-A', 'key-A'],
    ]);
    expect(container.read(mediaRepositoryProvider('B')), same(repoB));
    expect(registry.calls, hasLength(1));
  });

  testWidgets('original.mp4 with sample poster plays directly with A headers',
      (tester) async {
    final post = _post(
      id: 'inline',
      original: 'https://A.test/original.mp4',
      sample: 'https://A.test/sample.jpg',
    );
    await pump(tester, ResolvedVideo(post: post));

    final video = tester.widget<VideoViewer>(find.byType(VideoViewer));
    expect(video.url, post.originalUrl);
    expect(video.headers, containsPair('X-Site', 'A'));
    expect(video.headers, containsPair('Referer', post.postUrl));
    expect(repoA.requests, isEmpty);
    expect(repoB.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('first dynamic video from A resolves through A while B is active',
      (tester) async {
    final post = _post(id: 'dynamic-video', video: true);
    repoA.resolve = () async => 'https://A.test/resolved.mp4';
    await pump(tester, ResolvedVideo(post: post));

    final video = tester.widget<VideoViewer>(find.byType(VideoViewer));
    expect(video.url, 'https://A.test/resolved.mp4');
    expect(video.headers, containsPair('X-Site', 'A'));
    expect(repoA.requests, [post.postUrl]);
    expect(repoB.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reused video state resets headers when the post changes',
      (tester) async {
    await pump(
        tester,
        ResolvedVideo(
            post: _post(
          id: 'first-inline',
          original: 'https://A.test/first.mp4',
        )));
    await pump(
        tester,
        ResolvedVideo(
            post: _post(
          id: 'second-inline',
          serverId: 'B',
          original: 'https://B.test/second.mp4',
        )));

    final video = tester.widget<VideoViewer>(find.byType(VideoViewer));
    expect(video.url, 'https://B.test/second.mp4');
    expect(video.headers, containsPair('X-Site', 'B'));
    expect(video.headers,
        containsPair('Referer', 'https://B.test/post/second-inline'));
    expect(repoA.requests, isEmpty);
    expect(repoB.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final detail in [false, true]) {
    final surface = detail ? 'detail' : 'viewer';
    testWidgets('$surface resolves missing large image with A and CF headers',
        (tester) async {
      final post = _post(id: 'dynamic-image-$surface');
      final gate = Completer<String?>();
      repoA.resolve = () => gate.future;
      await tester.runAsync(() => CloudflareCookieStore.save(
            Uri.parse('https://A.test'),
            {'cf_clearance': 'verified'},
          ));
      await pump(
          tester,
          detail
              ? PostDetailPage(post: post)
              : PostViewer(posts: [post], initialIndex: 0));
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(repoA.requests, [post.postUrl]);
      expect(repoB.requests, isEmpty);

      gate.complete('https://A.test/original-$surface.jpg');
      await tester.pump();
      final image = tester.widget<ExtendedImage>(find.byType(ExtendedImage));
      final provider = _networkImage(image);
      expect(provider.url, 'https://A.test/original-$surface.jpg');
      expect(provider.headers, containsPair('X-Site', 'A'));
      expect(provider.headers, containsPair('Referer', post.postUrl));
      expect(provider.headers, containsPair('Cookie', 'cf_clearance=verified'));
      expect(image.image, isA<ExtendedResizeImage>());
      if (!detail) {
        expect(find.byType(Hero), findsOneWidget);
        expect(find.byType(InteractiveViewer), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$surface keeps ordinary images on the direct path',
        (tester) async {
      final post = _post(
        id: 'ordinary-$surface',
        original: 'https://A.test/original.jpg',
        sample: 'https://A.test/sample.jpg',
      );
      await pump(
          tester,
          detail
              ? PostDetailPage(post: post)
              : PostViewer(posts: [post], initialIndex: 0));
      expect(find.byType(ExtendedImage), findsOneWidget);
      expect(repoA.requests, isEmpty);
      expect(repoB.requests, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$surface preserves thumbnail when image resolver is absent',
        (tester) async {
      final post = _post(id: 'unresolved-image-$surface');
      await pump(
          tester,
          detail
              ? PostDetailPage(post: post)
              : PostViewer(posts: [post], initialIndex: 0));
      final image = tester.widget<ExtendedImage>(find.byType(ExtendedImage));
      expect(_networkImage(image).url, post.thumbnailUrl);
      expect(repoA.requests, [post.postUrl]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$surface retries a failed dynamic image resolution',
        (tester) async {
      final post = _post(id: 'retry-image-$surface');
      repoA.resolve = () async => throw StateError('resolve failed');
      await pump(
          tester,
          detail
              ? PostDetailPage(post: post)
              : PostViewer(posts: [post], initialIndex: 0));
      expect(find.text(T.retry), findsOneWidget);
      repoA.resolve = () async => 'https://A.test/retried-$surface.jpg';
      await tester.tap(find.text(T.retry));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(repoA.requests, [post.postUrl, post.postUrl]);
      final image = tester.widget<ExtendedImage>(find.byType(ExtendedImage));
      expect(_networkImage(image).url, 'https://A.test/retried-$surface.jpg');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
