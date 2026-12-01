// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/media/mpv_engine_bridge.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MpvEngineBridge & AppSettings.videoEngine', () {
    tearDown(() => MpvEngineBridge.setReadyForTest(false));

    test('AppSettings defaults videoEngine to mpv and round-trips system', () {
      const defaults = AppSettings();
      expect(defaults.videoEngine, 'mpv');

      final restoredSys = AppSettings.fromJson(const {'videoEngine': 'system'});
      expect(restoredSys.videoEngine, 'system');
      expect(restoredSys.toJson()['videoEngine'], 'system');

      final restoredUnknown =
          AppSettings.fromJson(const {'videoEngine': 'unknown'});
      expect(restoredUnknown.videoEngine, 'mpv');
    });

    test('shouldUseMpvVideoEngine requires both setting=mpv and engine ready',
        () {
      MpvEngineBridge.setReadyForTest(false);
      expect(shouldUseMpvVideoEngine('mpv'), isFalse);

      MpvEngineBridge.setReadyForTest(true);
      expect(shouldUseMpvVideoEngine('mpv'), isTrue);
      expect(shouldUseMpvVideoEngine('system'), isFalse);
    });

    test('buildMpvMedia maps local file path and HTTP headers accurately', () {
      final remote = buildMpvMedia(
        url: 'https://cdn.example.test/clip.webm',
        headers: const {'Referer': 'https://site.example.test/'},
      );
      expect(remote.uri, 'https://cdn.example.test/clip.webm');
      expect(remote.httpHeaders?['Referer'], 'https://site.example.test/');

      final local = buildMpvMedia(
        url: 'https://ignored.example.test/clip.webm',
        filePath: '/storage/emulated/0/BooruNova/clip.webm',
      );
      expect(local.uri, '/storage/emulated/0/BooruNova/clip.webm');
    });

    test('uiVolumeToMpv and shouldLoopAbBack boundaries', () {
      expect(uiVolumeToMpv(-0.5), 0.0);
      expect(uiVolumeToMpv(0.5), 50.0);
      expect(uiVolumeToMpv(1.5), 100.0);

      const range = AbLoopRange(
        a: Duration(seconds: 2),
        b: Duration(seconds: 5),
      );
      expect(shouldLoopAbBack(const Duration(seconds: 4), range), isFalse);
      expect(shouldLoopAbBack(const Duration(seconds: 5), range), isTrue);
      expect(shouldLoopAbBack(const Duration(seconds: 6), range), isTrue);
      expect(
        shouldLoopAbBack(const Duration(seconds: 6), const AbLoopRange()),
        isFalse,
      );
    });
  });
}
