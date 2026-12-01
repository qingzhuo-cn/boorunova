// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 视频当前帧 PNG 导出平台通道（Android 使用 `MediaMetadataRetriever` 绕开 Texture 黑屏问题）。
abstract class VideoFramePlatform {
  Future<String?> extractFramePng({
    required String url,
    required int positionMs,
    Map<String, String> headers = const {},
  });
}

class AndroidVideoFramePlatform implements VideoFramePlatform {
  AndroidVideoFramePlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/video_frame');
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<String?> extractFramePng({
    required String url,
    required int positionMs,
    Map<String, String> headers = const {},
  }) async {
    if (!_isAndroid || url.trim().isEmpty) return null;
    try {
      return await channel.invokeMethod<String>(
        'extractFramePng',
        <String, dynamic>{
          'url': url,
          'positionMs': positionMs < 0 ? 0 : positionMs,
          'headers': headers,
        },
      );
    } catch (_) {
      return null;
    }
  }
}

final videoFramePlatformProvider = Provider<VideoFramePlatform>((ref) {
  return AndroidVideoFramePlatform();
});
