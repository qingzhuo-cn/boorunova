// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 播放器窗口亮度控制的平台通道抽象（便于测试注入假实现）。
///
/// 传 `0.0..1.0` 设置当前窗口亮度；传 `null` 恢复系统自动亮度。
abstract class PlayerBrightnessPlatform {
  Future<void> setBrightness(double? value);
}

class AndroidPlayerBrightnessPlatform implements PlayerBrightnessPlatform {
  static const MethodChannel channel =
      MethodChannel('boorunova/player_brightness');

  @override
  Future<void> setBrightness(double? value) async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod<void>('setBrightness', <String, dynamic>{
        'value': value?.clamp(0.02, 1.0),
      });
    } catch (_) {
      // 桌面/测试或系统限制下静默忽略。
    }
  }
}

final playerBrightnessPlatformProvider =
    Provider<PlayerBrightnessPlatform>((ref) {
  return AndroidPlayerBrightnessPlatform();
});
