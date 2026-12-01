import 'dart:io';

import 'package:boorunova/boorus/danbooru/danbooru.dart';
import 'package:boorunova/boorus/engine/base_booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/boorus/kvs/kvs.dart';
import 'package:boorunova/boorus/kvs/parser/kvs_parser.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/home/home_content.dart';
import 'package:boorunova/presentation/screens/post/post_detail_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/video_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _videoPost(
  String id, {
  String? title = 'Sample Video Title',
  String? duration = '05:12',
  String? postUrl,
  List<String> tags = const ['3d', 'animation', 'hd'],
}) =>
    PostSummary(
      id: id,
      serverId: 'kvs',
      thumbnailUrl: 'https://kvs.test/thumb/$id.jpg',
      sampleUrl: '',
      originalUrl: '',
      tags: tags,
      aspectRatio: 16 / 9,
      width: 0,
      height: 0,
      rating: 'e',
      score: 0,
      title: title,
      duration: duration,
      postUrl: postUrl ?? 'https://kvs.test/video/$id/sample-video-slug/',
      isVideo: true,
    );

class _StaticVideoPage extends BooruPageNotifier {
  _StaticVideoPage(List<PostSummary> posts) {
    state = BooruPageState(serverId: 'kvs', hasMore: false, posts: posts);
  }
}

class _MemorySettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> setVideoFeedLayout(String layout) async {
    state = state.copyWith(videoFeedLayout: layout == 'grid' ? 'grid' : 'card');
  }
}

void main() {
  group('视频站点能力与标题解析', () {
    test('KvsTube 声明 videoFirst=true，图站默认为 false', () {
      expect(const KvsTube().capabilities.videoFirst, isTrue);
      expect(const Danbooru().capabilities.videoFirst, isFalse);
    });

    test('KvsParser 保留解码后的可读标题', () {
      const html = '''
<div class="thumb">
  <a href="https://media.example.org/video/987/cool-clip/" title="Cool &amp; Crisp &#39;Clip&#39;">
    <img data-original="https://media.example.org/t/987.jpg" src="data:image/gif;base64,R0lGOD">
  </a>
  <div class="duration">04:20</div>
</div>
''';
      final posts = KvsParser.parseList('kvs', 'https://media.example.org', html);
      expect(posts, hasLength(1));
      expect(posts.first.title, "Cool & Crisp 'Clip'");
      expect(posts.first.duration, '04:20');
      expect(posts.first.toSummary('kvs').title, "Cool & Crisp 'Clip'");
    });

    test('videoDisplayTitle 按 显式标题 > URL slug > 标签 > #id 回退', () {
      expect(
        videoDisplayTitle(_videoPost('1', title: 'Explicit Title')),
        'Explicit Title',
      );
      expect(
        videoDisplayTitle(
          _videoPost(
            '2',
            title: null,
            postUrl: 'https://kvs.test/video/2/my-awesome-clip/',
          ),
        ),
        'My awesome clip',
      );
      expect(
        videoDisplayTitle(
          _videoPost(
            '3',
            title: null,
            postUrl: 'https://kvs.test/video/3/',
            tags: const ['tag_a', 'tag_b'],
          ),
        ),
        'tag a · tag b',
      );
      expect(
        videoDisplayTitle(
          _videoPost(
            '4',
            title: null,
            postUrl: '',
            tags: const [],
          ),
        ),
        '#4',
      );
    });

    test('videoFeedColumns 按屏宽与布局偏好计算不拥挤列数', () {
      expect(videoFeedColumns(screenWidth: 360, layout: 'card'), 1);
      expect(videoFeedColumns(screenWidth: 360, layout: 'grid'), 2);
      expect(videoFeedColumns(screenWidth: 700, layout: 'card'), 2);
      expect(videoFeedColumns(screenWidth: 1024, layout: 'card'), 3);
    });

    test('AppSettings.videoFeedLayout 序列化与非法值兜底', () {
      expect(const AppSettings().videoFeedLayout, 'card');
      final grid = const AppSettings().copyWith(videoFeedLayout: 'grid');
      expect(AppSettings.fromJson(grid.toJson()).videoFeedLayout, 'grid');
      expect(
        AppSettings.fromJson({'videoFeedLayout': 'weird'}).videoFeedLayout,
        'card',
      );
    });
  });

  group('视频站点页面适配 UI', () {
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('bn_video_ui_');
      await HiveSetup.init(dirPath: dir.path);
    });

    tearDown(() async {
      await Hive.close();
      HiveSetup.resetForTest();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    testWidgets('视频站首页使用 VideoFeed 展示标题与时长，且支持单列/双列切换无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previous);

      final posts = [
        _videoPost('101', title: 'First Comfortable Video', duration: '08:15'),
        _videoPost('102', title: 'Second Clean Video', duration: '03:40'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_MemorySettings.new),
            activeCapabilitiesProvider
                .overrideWith((ref) => const KvsTube().capabilities),
            booruPageStateProvider
                .overrideWith((ref) => _StaticVideoPage(posts)),
          ],
          child: const MaterialApp(home: Scaffold(body: HomeContent())),
        ),
      );
      await tester.pump();

      expect(find.byType(VideoFeed), findsOneWidget);
      expect(find.byType(Timeline), findsNothing);
      expect(find.text('First Comfortable Video'), findsOneWidget);
      expect(find.text('08:15'), findsOneWidget);
      expect(find.text(T.videoLayoutTwoCol), findsOneWidget);

      // 切换为双列卡片布局
      await tester.tap(find.text(T.videoLayoutTwoCol));
      await tester.pump();
      expect(find.text(T.videoLayoutSingle), findsOneWidget);
      expect(find.text('Second Clean Video'), findsOneWidget);

      expect(
        errors.where(
          (e) => e.exception.toString().contains('RenderFlex overflowed'),
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('视频详情页显示标题与时长，隐藏无意义的 0 x 0 尺寸', (tester) async {
      final post = _videoPost(
        '201',
        title: 'Clean Detail Video Title',
        duration: '12:34',
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: PostDetailPage(post: post)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));

      expect(find.text('Clean Detail Video Title'), findsOneWidget);
      expect(find.text('12:34'), findsOneWidget);
      expect(find.text('0 x 0'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
