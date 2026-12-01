// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 隐私防窥屏（Android FLAG_SECURE）的平台通道抽象，便于单测替身。
abstract class PrivacyScreenPlatform {
  Future<void> setEnabled(bool enabled);
}

class AndroidPrivacyScreenPlatform implements PrivacyScreenPlatform {
  static const MethodChannel channel =
      MethodChannel('boorunova/privacy_screen');

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod<void>('setSecure', {'enabled': enabled});
    } catch (_) {
      // 桌面/测试或系统限制下静默忽略，不影响正常使用。
    }
  }
}

final privacyScreenPlatformProvider = Provider<PrivacyScreenPlatform>((ref) {
  return AndroidPrivacyScreenPlatform();
});
