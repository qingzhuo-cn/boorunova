// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/player_brightness.dart';
import 'package:boorunova/presentation/screens/post/wallpaper_crop_page.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

Future<Uint8List> _makeSolidPng({
  required int width,
  required int height,
  required Color color,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  pic.dispose();
  return bytes!.buffer.asUint8List();
}

class _FakeWallpaperPlatform implements WallpaperPlatform {
  String? lastPath;
  WallpaperTarget? lastTarget;
  bool returnValue = true;

  @override
  Future<bool> setWallpaper(String filePath, WallpaperTarget target) async {
    lastPath = filePath;
    lastTarget = target;
    return returnValue;
  }
}

class _FakePipPlatform implements VideoPipPlatform {
  final _ctrl = StreamController<bool>.broadcast();
  int enterCalls = 0;
  bool? lastAutoEnabled;
  bool supported = true;

  void emitPip(bool inPip) => _ctrl.add(inPip);

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> enterPip({int? width, int? height}) async {
    enterCalls++;
    return true;
  }

  @override
  Future<void> setAutoPip({
    required bool enabled,
    int? width,
    int? height,
  }) async {
    lastAutoEnabled = enabled;
  }

  @override
  Stream<bool> get pipModeChanges => _ctrl.stream;

  void dispose() => _ctrl.close();
}

class _NoopBrightnessPlatform implements PlayerBrightnessPlatform {
  @override
  Future<void> setBrightness(double? value) async {}
}

class _FakeVideoPlatform extends VideoPlayerPlatform {
  int pauseCalls = 0;
  int playCalls = 0;
  int _nextId = 1;

  @override
  Future<void> init() async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<int?> create(DataSource dataSource) async => _nextId++;

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> play(int textureId) async => playCalls++;

  @override
  Future<void> pause(int textureId) async => pauseCalls++;

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) async* {
    yield VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 30),
      size: const Size(1280, 720),
    );
  }

  @override
  Widget buildView(int textureId) => const ColoredBox(color: Colors.black);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wallpaper PNG renderer', () {
    test('renderCroppedWallpaperPng crops to target size and applies dim scrim',
        () async {
      final src = await _makeSolidPng(
        width: 200,
        height: 200,
        color: const Color(0xFFFFFFFF),
      );
      final out = await renderCroppedWallpaperPng(
        sourceBytes: src,
        outputWidth: 108,
        outputHeight: 192,
        dimOpacity: 0.4,
      );
      final codec = await ui.instantiateImageCodec(out);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 108);
      expect(frame.image.height, 192);
      final rawRgba =
          await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      // 白色叠加 40% 黑色蒙层后，RGB 应明显低于 255（约 153）
      final r = rawRgba!.getUint8(0);
      expect(r, lessThan(180));
      expect(r, greaterThan(120));
      frame.image.dispose();
      codec.dispose();
    });
  });

  group('IncomingIntentCoordinator & PendingIntentGate', () {
    final configured = <BooruServer>[
      BooruServer(
        id: 's1',
        name: 'Danbooru',
        baseUrl: 'https://danbooru.donmai.us',
        type: BooruType.danbooru,
        createdAt: DateTime.utc(2026),
      ),
    ];

    test('routes shared image to reverseSearchImage', () {
      const payload = IncomingIntentPayload(
        type: 'image',
        filePath: '/tmp/shared.jpg',
        mimeType: 'image/jpeg',
      );
      final action = resolveIncomingIntent(payload, configured);
      expect(action.kind, IncomingIntentActionKind.reverseSearchImage);
      expect(action.imagePath, '/tmp/shared.jpg');
    });

    test('routes Booru post URL (plain text or custom scheme) to openBooruPost',
        () {
      const textPayload = IncomingIntentPayload(
        type: 'text',
        text: 'Check this out https://danbooru.donmai.us/posts/987654 !',
      );
      final action1 = resolveIncomingIntent(textPayload, configured);
      expect(action1.kind, IncomingIntentActionKind.openBooruPost);
      expect(action1.postTarget?.postId, '987654');

      const schemePayload = IncomingIntentPayload(
        type: 'url',
        url: 'boorunova://open?url=https%3A%2F%2Fdanbooru.donmai.us%2Fposts%2F112233',
      );
      final action2 = resolveIncomingIntent(schemePayload, configured);
      expect(action2.kind, IncomingIntentActionKind.openBooruPost);
      expect(action2.postTarget?.postId, '112233');
    });

    test('routes unknown HTTP URL to scanServerUrl', () {
      const payload = IncomingIntentPayload(
        type: 'text',
        text: 'https://my-custom-booru.example.org/gallery',
      );
      final action = resolveIncomingIntent(payload, configured);
      expect(action.kind, IncomingIntentActionKind.scanServerUrl);
      expect(action.url, 'https://my-custom-booru.example.org/gallery');
    });

    test('PendingIntentGate defers intent while locked or splash is visible',
        () {
      final gate = PendingIntentGate();
      const payload = IncomingIntentPayload(
        type: 'image',
        filePath: '/tmp/a.png',
      );

      // 锁定期间不得分发，必须暂存
      expect(
        gate.submit(payload, locked: true, splashVisible: false),
        isNull,
      );
      expect(gate.pending, same(payload));
      expect(
        gate.flushIfReady(locked: true, splashVisible: false),
        isNull,
      );

      // 解锁但开屏未结束：仍暂存
      expect(
        gate.flushIfReady(locked: false, splashVisible: true),
        isNull,
      );

      // 均就绪后只取出一次
      expect(
        gate.flushIfReady(locked: false, splashVisible: false),
        same(payload),
      );
      expect(
        gate.flushIfReady(locked: false, splashVisible: false),
        isNull,
      );
    });
  });

  group('MethodChannel platform adapters', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidWallpaperPlatform.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidVideoPipPlatform.channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidIncomingIntentPlatform.channel, null);
    });

    test('AndroidWallpaperPlatform & AndroidVideoPipPlatform & AndroidIncomingIntentPlatform',
        () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidWallpaperPlatform.channel,
              (call) async {
        calls.add(call);
        return true;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidVideoPipPlatform.channel,
              (call) async {
        calls.add(call);
        if (call.method == 'isSupported') return true;
        if (call.method == 'enterPip') return true;
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidIncomingIntentPlatform.channel,
              (call) async {
        calls.add(call);
        if (call.method == 'getInitialIntent') {
          return {'type': 'text', 'text': 'https://safebooru.org'};
        }
        return null;
      });

      final wp = AndroidWallpaperPlatform(isAndroidOverride: true);
      expect(await wp.setWallpaper('/tmp/w.png', WallpaperTarget.lock), isTrue);

      final pip = AndroidVideoPipPlatform(isAndroidOverride: true);
      expect(await pip.isSupported(), isTrue);
      expect(await pip.enterPip(width: 1920, height: 1080), isTrue);
      await pip.setAutoPip(enabled: true, width: 1920, height: 1080);

      final intents = AndroidIncomingIntentPlatform(isAndroidOverride: true);
      final initial = await intents.getInitialIntent();
      expect(initial?.type, 'text');
      expect(initial?.text, 'https://safebooru.org');

      expect(calls.map((c) => c.method), [
        'setWallpaper',
        'isSupported',
        'enterPip',
        'setAutoPip',
        'getInitialIntent',
      ]);
    });
  });

  group('Widget integration: VideoViewer PiP & WallpaperCropPage', () {
    late Directory tempDir;
    late VideoPlayerPlatform origVideoPlatform;

    setUp(() async {
      origVideoPlatform = VideoPlayerPlatform.instance;
      tempDir = Directory.systemTemp.createTempSync('bn_s3c_ui_');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
      await Hive.openBox(HiveSetup.serversBoxName);
    });

    tearDown(() async {
      VideoPlayerPlatform.instance = origVideoPlatform;
      await Hive.deleteFromDisk();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('VideoViewer keeps playing in PiP and hides controls chrome',
        (tester) async {
      final fakeVideo = _FakeVideoPlatform();
      VideoPlayerPlatform.instance = fakeVideo;
      final fakePip = _FakePipPlatform();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            videoPipPlatformProvider.overrideWithValue(fakePip),
            playerBrightnessPlatformProvider
                .overrideWithValue(_NoopBrightnessPlatform()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 240,
                child: VideoViewer(
                  url: 'https://cdn.test/demo.mp4',
                  autoPlay: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // PiP 按钮可见
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);

      // 进入画中画后隐藏控制栏，并且 lifecycle -> inactive/paused 不触发 pause()
      fakePip.emitPip(true);
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);

      final pausesBefore = fakeVideo.pauseCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(fakeVideo.pauseCalls, pausesBefore);

      // 退出 PiP 后系统恢复 resumed 状态，控制层随之恢复
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      fakePip.emitPip(false);
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);

      fakePip.dispose();
    });

    testWidgets('WallpaperCropPage applies wallpaper through WallpaperPlatform',
        (tester) async {
      final fakeWp = _FakeWallpaperPlatform();
      var rendererCalled = false;
      final bytes = await tester.runAsync(
        () => _makeSolidPng(
          width: 120,
          height: 200,
          color: const Color(0xFF4488CC),
        ),
      );
      const post = PostSummary(
        id: '42',
        serverId: 's1',
        thumbnailUrl: '',
        sampleUrl: '',
        originalUrl: '',
        tags: ['scenery'],
        aspectRatio: 0.6,
        width: 120,
        height: 200,
        rating: 's',
        score: 100,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            wallpaperPlatformProvider.overrideWithValue(fakeWp),
          ],
          child: MaterialApp(
            home: WallpaperCropPage(
              post: post,
              initialBytes: bytes,
              initialImageSize: const Size(120, 200),
              renderer: ({
                required sourceBytes,
                required outputWidth,
                required outputHeight,
                normalizedCrop,
                dimOpacity = 0.0,
              }) async {
                rendererCalled = true;
                return sourceBytes;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text(T.wallpaperApplyAction), findsOneWidget);
      await tester.tap(find.text(T.wallpaperTargetLock));
      await tester.pump();

      await tester.tap(find.text(T.wallpaperApplyAction));
      await tester.pump();
      expect(rendererCalled, isTrue);
      // File.writeAsBytes 含 open/write/flush/close 多步异步链，需交替放行真实 IO 与 FakeAsync 微任务
      for (var i = 0; i < 10 && fakeWp.lastTarget == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }

      expect(fakeWp.lastTarget, WallpaperTarget.lock);
      expect(fakeWp.lastPath, isNotNull);
    });
  });
}
