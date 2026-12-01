import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/foundation/util/color_palette.dart';
import 'package:boorunova/foundation/util/image_metadata.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/player_brightness.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _MemSettingsNotifier extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _FakeBrightnessPlatform implements PlayerBrightnessPlatform {
  final List<double?> calls = [];

  @override
  Future<void> setBrightness(double? value) async {
    calls.add(value);
  }
}

class _FakeVideoPlatform extends VideoPlayerPlatform {
  final _events = StreamController<VideoEvent>.broadcast();
  final List<String> calls = [];
  int _nextId = 1;
  Duration position = const Duration(seconds: 5);

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async => _nextId++;

  @override
  Future<void> dispose(int textureId) async {
    calls.add('dispose');
  }

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) async* {
    yield VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 60),
      size: const Size(1280, 720),
      rotationCorrection: 0,
    );
    yield* _events.stream;
  }

  @override
  Future<void> play(int textureId) async => calls.add('play');

  @override
  Future<void> pause(int textureId) async => calls.add('pause');

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async =>
      calls.add('volume:${volume.toStringAsFixed(2)}');

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async =>
      calls.add('speed:$speed');

  @override
  Future<void> seekTo(int textureId, Duration pos) async {
    position = pos;
    calls.add('seekMs:${pos.inMilliseconds}');
  }

  @override
  Future<Duration> getPosition(int textureId) async => position;

  @override
  Widget buildView(int textureId) => const ColoredBox(color: Colors.black);
}

Uint8List _buildPngWithChunk(String type, List<int> data) {
  final out = BytesBuilder();
  out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void addChunk(String t, List<int> payload) {
    final len = payload.length;
    out.add([(len >> 24) & 0xFF, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF]);
    out.add(ascii.encode(t));
    out.add(payload);
    out.add(const [0, 0, 0, 0]); // dummy CRC (parser validates bounds safely)
  }

  addChunk(type, data);
  addChunk('IEND', const []);
  return out.toBytes();
}

void main() {
  group('Dominant color palette extraction', () {
    test('extracts distinct colors and ignores transparent pixels', () {
      final bytes = BytesBuilder();
      // 100 red pixels, 80 blue pixels, 60 green pixels, 200 transparent pixels
      for (var i = 0; i < 100; i++) {
        bytes.add(const [220, 40, 40, 255]);
      }
      for (var i = 0; i < 80; i++) {
        bytes.add(const [30, 90, 220, 255]);
      }
      for (var i = 0; i < 60; i++) {
        bytes.add(const [40, 190, 80, 255]);
      }
      for (var i = 0; i < 200; i++) {
        bytes.add(const [255, 255, 0, 0]);
      }
      final palette = extractDominantColorsFromRgba(bytes.toBytes(), maxColors: 5);
      expect(palette.length, 3);
      expect(colorToHex(palette[0]), '#DC2828');
      expect(colorToHex(palette[1]), '#1E5ADC');
      expect(colorToHex(palette[2]), '#28BE50');
    });
  });

  group('AI image prompt metadata parser', () {
    test('parses Automatic1111 PNG tEXt parameters chunk', () {
      const params = '1girl, starry sky, masterpiece\n'
          'Negative prompt: lowres, bad hands\n'
          'Steps: 28, Sampler: Euler a, CFG scale: 7, Seed: 123456';
      final png = _buildPngWithChunk(
        'tEXt',
        [...latin1.encode('parameters'), 0, ...utf8.encode(params)],
      );
      final meta = parseImageMetadataBytes(png);
      expect(meta, isNotNull);
      expect(meta!.positivePrompt, '1girl, starry sky, masterpiece');
      expect(meta.negativePrompt, 'lowres, bad hands');
      expect(meta.parameters['Steps'], '28');
      expect(meta.parameters['Sampler'], 'Euler a');
      expect(meta.parameters['Seed'], '123456');
    });

    test('parses NovelAI Comment JSON and zTXt compressed chunk', () {
      final commentJson = jsonEncode({
        'prompt': 'white_hair, serafuku',
        'uc': 'blurry',
        'steps': 28,
        'sampler': 'k_euler_ancestral',
        'scale': 6,
      });
      final compressed = zlib.encode(utf8.encode(commentJson));
      final png = _buildPngWithChunk(
        'zTXt',
        [...latin1.encode('Comment'), 0, 0, ...compressed],
      );
      final meta = parseImageMetadataBytes(png);
      expect(meta, isNotNull);
      expect(meta!.generator, 'NovelAI');
      expect(meta.positivePrompt, 'white_hair, serafuku');
      expect(meta.negativePrompt, 'blurry');
      expect(meta.parameters['steps'], '28');
    });

    test('parses ComfyUI prompt JSON and safely ignores malformed bytes', () {
      final comfyJson = jsonEncode({
        '1': {
          'class_type': 'CLIPTextEncode',
          'inputs': {'text': 'cyberpunk neon city'},
        },
        '2': {
          'class_type': 'KSampler',
          'inputs': {'steps': 20, 'cfg': 6.5, 'seed': 42},
        },
      });
      final png = _buildPngWithChunk(
        'tEXt',
        [...latin1.encode('prompt'), 0, ...utf8.encode(comfyJson)],
      );
      final meta = parseImageMetadataBytes(png);
      expect(meta?.generator, 'ComfyUI');
      expect(meta?.positivePrompt, 'cyberpunk neon city');
      expect(meta?.parameters['steps'], '20');

      expect(parseImageMetadataBytes(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });

  group('VideoViewer Sprint 2B controls & gestures', () {
    late _FakeVideoPlatform fake;
    late _FakeBrightnessPlatform brightness;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      fake = _FakeVideoPlatform();
      brightness = _FakeBrightnessPlatform();
      VideoPlayerPlatform.instance = fake;
    });

    test('stepVideoFrame pauses playing video and steps +/-33ms clamped', () async {
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse('https://example.com/clip.mp4'),
      );
      await ctrl.initialize();
      await ctrl.play();
      ctrl.value = ctrl.value.copyWith(
        isPlaying: true,
        position: const Duration(milliseconds: 1000),
        duration: const Duration(seconds: 10),
      );

      final fwd = await stepVideoFrame(ctrl, forward: true);
      expect(fwd, const Duration(milliseconds: 1033));
      expect(fake.calls, contains('pause'));
      expect(fake.calls, contains('seekMs:1033'));

      ctrl.value = ctrl.value.copyWith(position: const Duration(milliseconds: 10));
      final back = await stepVideoFrame(ctrl, forward: false);
      expect(back, Duration.zero);
      await ctrl.dispose();
    });

    testWidgets('left drag adjusts brightness, resets on dispose, HLS shows handoff',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_MemSettingsNotifier.new),
            playerBrightnessPlatformProvider.overrideWithValue(brightness),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: VideoViewer(
                  url: 'https://example.com/live/master.m3u8',
                  autoPlay: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // HLS 流清单应显示外部播放器交接按钮与逐帧按钮
      expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);

      // 左侧竖向拖动调亮度（避开底部控制条区域）
      await tester.dragFrom(const Offset(40, 120), const Offset(0, -60));
      await tester.pump();
      expect(brightness.calls, isNotEmpty);
      expect(brightness.calls.last, isNotNull);

      // 销毁后恢复系统默认亮度 (null)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(brightness.calls.last, isNull);
    });
  });
}
