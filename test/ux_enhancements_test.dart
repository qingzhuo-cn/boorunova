import 'dart:async';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeVideoPlatform extends VideoPlayerPlatform {
  final List<String> calls = [];
  final List<DataSource> createdSources = [];
  final _events = StreamController<VideoEvent>.broadcast();
  Duration position = const Duration(seconds: 30);
  int _textureId = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    createdSources.add(dataSource);
    calls.add('create:${dataSource.sourceType.name}:${dataSource.uri}');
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
  Future<void> setVolume(int textureId, double volume) async =>
      calls.add('volume:$volume');

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async =>
      calls.add('speed:$speed');

  @override
  Future<void> setLooping(int textureId, bool looping) async =>
      calls.add('loop:$looping');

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
  _FixedSettings(this._initial);
  final AppSettings _initial;

  @override
  AppSettings build() => _initial;
}

void main() {
  group('PostViewer 双击焦点缩放矩阵', () {
    test('以中心点放大 2.5x 时平移恰好居中', () {
      const viewport = Size(400, 800);
      final matrix = computeDoubleTapZoomMatrix(
        focalPoint: const Offset(200, 400),
        viewport: viewport,
        scale: 2.5,
      );
      expect(matrix.getMaxScaleOnAxis(), closeTo(2.5, 1e-6));
      final translation = matrix.getTranslation();
      expect(translation.x, closeTo(-300, 1e-6));
      expect(translation.y, closeTo(-600, 1e-6));
    });

    test('点击左上角与右下角时平移不会越出视口边界', () {
      const viewport = Size(400, 800);
      final topLeft = computeDoubleTapZoomMatrix(
        focalPoint: Offset.zero,
        viewport: viewport,
        scale: 2.5,
      ).getTranslation();
      expect(topLeft.x, 0.0);
      expect(topLeft.y, 0.0);

      final bottomRight = computeDoubleTapZoomMatrix(
        focalPoint: const Offset(500, 900),
        viewport: viewport,
        scale: 2.5,
      ).getTranslation();
      expect(bottomRight.x, closeTo(400 * (1 - 2.5), 1e-6));
      expect(bottomRight.y, closeTo(800 * (1 - 2.5), 1e-6));
    });
  });

  group('以图搜图链接构造', () {
    test('包含 SauceNAO / ASCII2D / IQDB 并正确编码 URL 参数', () {
      const imageUrl = 'https://img.example.com/a b.png?k=1&v=2';
      final urls = reverseSearchUrls(imageUrl);
      expect(urls.keys, containsAll(['SauceNAO', 'ASCII2D', 'IQDB']));
      expect(urls['SauceNAO']!.host, 'saucenao.com');
      expect(urls['SauceNAO']!.queryParameters['url'], imageUrl);
      expect(urls['ASCII2D']!.host, 'ascii2d.net');
      expect(urls['ASCII2D']!.toString(), contains(Uri.encodeComponent(imageUrl)));
      expect(urls['IQDB']!.host, 'iqdb.org');
      expect(urls['IQDB']!.queryParameters['url'], imageUrl);
    });
  });

  group('视频相对跳转钳制 clampSeekPosition', () {
    test('快退不小于 0，快进不超过总时长', () {
      const total = Duration(seconds: 120);
      expect(
        clampSeekPosition(
          const Duration(seconds: 5),
          total,
          const Duration(seconds: -10),
        ),
        Duration.zero,
      );
      expect(
        clampSeekPosition(
          const Duration(seconds: 115),
          total,
          const Duration(seconds: 10),
        ),
        total,
      );
      expect(
        clampSeekPosition(
          const Duration(seconds: 40),
          total,
          const Duration(seconds: 10),
        ),
        const Duration(seconds: 50),
      );
    });
  });

  group('AppSettings 新开关持久化与重置语义', () {
    test('videoLooping 与 privacyScreen 默认关闭并可往返序列化', () {
      const defaults = AppSettings();
      expect(defaults.videoLooping, isFalse);
      expect(defaults.privacyScreen, isFalse);

      final custom = defaults.copyWith(
        videoLooping: true,
        privacyScreen: true,
      );
      final restored = AppSettings.fromJson(custom.toJson());
      expect(restored.videoLooping, isTrue);
      expect(restored.privacyScreen, isTrue);
    });

    test('resetPreferences 重置 videoLooping 但保留 privacyScreen', () async {
      final dir = await Directory.systemTemp.createTemp('bn_ux_settings_');
      addTearDown(() async {
        await Hive.close();
        HiveSetup.resetForTest();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await HiveSetup.init(dirPath: dir.path);
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setVideoLooping(true);
      await notifier.setPrivacyScreen(true);
      await notifier.setGlassBlur(false);

      await notifier.resetPreferences();
      final after = container.read(settingsProvider);
      expect(after.videoLooping, isFalse);
      expect(after.glassBlur, isTrue);
      expect(after.privacyScreen, isTrue);
    });
  });

  group('VideoViewer 新增能力', () {
    late _FakeVideoPlatform fake;

    setUp(() {
      fake = _FakeVideoPlatform();
      VideoPlayerPlatform.instance = fake;
    });

    Future<void> pumpViewer(
      WidgetTester tester,
      Widget viewer, {
      AppSettings settings = const AppSettings(),
    }) async {
      tester.view.physicalSize = const Size(1080, 2160);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(() => _FixedSettings(settings)),
          ],
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: SizedBox(width: 400, height: 300, child: viewer),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('VideoViewer.file 使用本地文件数据源初始化', (tester) async {
      await pumpViewer(
        tester,
        const VideoViewer.file(
          filePath: '/tmp/offline_clip.mp4',
          autoPlay: false,
        ),
      );
      expect(fake.createdSources, hasLength(1));
      expect(fake.createdSources.first.sourceType, DataSourceType.file);
      expect(fake.createdSources.first.uri, contains('offline_clip.mp4'));
    });

    testWidgets('videoLooping=true 初始化时启用循环，控制条按钮可切换循环', (tester) async {
      await pumpViewer(
        tester,
        const VideoViewer(
          url: 'https://site/clip.mp4',
          autoPlay: false,
        ),
        settings: const AppSettings(videoLooping: true),
      );
      expect(fake.calls, contains('loop:true'));
      expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.repeat_one_rounded));
      await tester.pump();
      expect(fake.calls, contains('loop:false'));
      expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
    });

    testWidgets('-10s 与 +10s 按钮触发相对 seek', (tester) async {
      await pumpViewer(
        tester,
        const VideoViewer(
          url: 'https://site/clip.mp4',
          autoPlay: false,
        ),
      );

      await tester.tap(find.byIcon(Icons.forward_10_rounded));
      await tester.pump();
      expect(fake.calls, contains('seek:10'));

      await tester.tap(find.byIcon(Icons.replay_10_rounded));
      await tester.pump();
      expect(fake.calls, contains('seek:0'));
    });

    testWidgets('播放中长按画面触发临时 2x 倍速，松手后恢复原速', (tester) async {
      await pumpViewer(
        tester,
        const VideoViewer(
          url: 'https://site/clip.mp4',
          autoPlay: true,
        ),
      );
      // 先让控制层隐藏，避免手势落到按钮上
      await tester.pump(const Duration(seconds: 4));

      final center = tester.getCenter(find.byType(VideoViewer));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      expect(fake.calls, contains('speed:2.0'));

      await gesture.up();
      await tester.pump();
      expect(fake.calls.last, 'speed:1.0');

      await tester.pumpWidget(const SizedBox());
    });
  });
}
