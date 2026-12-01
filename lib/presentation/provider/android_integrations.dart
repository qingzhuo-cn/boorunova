// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 系统壁纸应用目标。
enum WallpaperTarget {
  home('home'),
  lock('lock'),
  both('both');

  const WallpaperTarget(this.wireValue);
  final String wireValue;
}

/// 系统壁纸设置平台通道抽象（便于测试注入假实现）。
abstract class WallpaperPlatform {
  Future<bool> setWallpaper(String filePath, WallpaperTarget target);
}

class AndroidWallpaperPlatform implements WallpaperPlatform {
  AndroidWallpaperPlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/wallpaper');
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<bool> setWallpaper(String filePath, WallpaperTarget target) async {
    if (!_isAndroid) return false;
    try {
      final ok = await channel.invokeMethod<bool>(
        'setWallpaper',
        <String, dynamic>{
          'filePath': filePath,
          'target': target.wireValue,
        },
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

final wallpaperPlatformProvider = Provider<WallpaperPlatform>((ref) {
  return AndroidWallpaperPlatform();
});

/// Android 视频画中画（PiP）平台通道抽象。
abstract class VideoPipPlatform {
  Future<bool> isSupported();
  Future<bool> enterPip({int? width, int? height});
  Future<void> setAutoPip({required bool enabled, int? width, int? height});
  Stream<bool> get pipModeChanges;
}

class AndroidVideoPipPlatform implements VideoPipPlatform {
  AndroidVideoPipPlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/pip');
  static const EventChannel eventsChannel = EventChannel('boorunova/pip_events');
  final bool? _isAndroidOverride;
  Stream<bool>? _cachedStream;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<bool> isSupported() async {
    if (!_isAndroid) return false;
    try {
      return (await channel.invokeMethod<bool>('isSupported')) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> enterPip({int? width, int? height}) async {
    if (!_isAndroid) return false;
    try {
      final ok = await channel.invokeMethod<bool>(
        'enterPip',
        <String, dynamic>{
          if (width != null && width > 0) 'width': width,
          if (height != null && height > 0) 'height': height,
        },
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setAutoPip({
    required bool enabled,
    int? width,
    int? height,
  }) async {
    if (!_isAndroid) return;
    try {
      await channel.invokeMethod<void>(
        'setAutoPip',
        <String, dynamic>{
          'enabled': enabled,
          if (width != null && width > 0) 'width': width,
          if (height != null && height > 0) 'height': height,
        },
      );
    } catch (_) {}
  }

  @override
  Stream<bool> get pipModeChanges {
    if (!_isAndroid) return const Stream<bool>.empty();
    return _cachedStream ??= eventsChannel
        .receiveBroadcastStream()
        .map((e) => e == true)
        .handleError((_) {});
  }
}

final videoPipPlatformProvider = Provider<VideoPipPlatform>((ref) {
  return AndroidVideoPipPlatform();
});

/// 系统分享 / 外部深链传入载荷。
class IncomingIntentPayload {
  const IncomingIntentPayload({
    required this.type,
    this.filePath,
    this.text,
    this.url,
    this.mimeType,
  });

  /// `'image'` | `'text'` | `'url'`
  final String type;
  final String? filePath;
  final String? text;
  final String? url;
  final String? mimeType;

  static IncomingIntentPayload? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;
    final type = map['type']?.toString().trim();
    if (type == null || type.isEmpty) return null;
    return IncomingIntentPayload(
      type: type,
      filePath: map['filePath']?.toString(),
      text: map['text']?.toString(),
      url: map['url']?.toString(),
      mimeType: map['mimeType']?.toString(),
    );
  }
}

/// 外部 Intent 平台通道抽象。
abstract class IncomingIntentPlatform {
  Future<IncomingIntentPayload?> getInitialIntent();
  Stream<IncomingIntentPayload> get onIntent;
  Future<void> clearIncomingCache();
}

class AndroidIncomingIntentPlatform implements IncomingIntentPlatform {
  AndroidIncomingIntentPlatform({bool? isAndroidOverride})
      : _isAndroidOverride = isAndroidOverride;

  static const MethodChannel channel = MethodChannel('boorunova/intents');
  static const EventChannel eventsChannel =
      EventChannel('boorunova/intent_events');
  final bool? _isAndroidOverride;
  Stream<IncomingIntentPayload>? _cachedStream;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  @override
  Future<IncomingIntentPayload?> getInitialIntent() async {
    if (!_isAndroid) return null;
    try {
      final raw = await channel.invokeMethod<Object?>('getInitialIntent');
      if (raw is Map) {
        return IncomingIntentPayload.fromMap(raw);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<IncomingIntentPayload> get onIntent {
    if (!_isAndroid) return const Stream<IncomingIntentPayload>.empty();
    return _cachedStream ??= eventsChannel
        .receiveBroadcastStream()
        .map((e) => e is Map ? IncomingIntentPayload.fromMap(e) : null)
        .where((e) => e != null)
        .cast<IncomingIntentPayload>()
        .handleError((_) {});
  }

  @override
  Future<void> clearIncomingCache() async {
    if (!_isAndroid) return;
    try {
      await channel.invokeMethod<void>('clearIncomingCache');
    } catch (_) {}
  }
}

final incomingIntentPlatformProvider = Provider<IncomingIntentPlatform>((ref) {
  return AndroidIncomingIntentPlatform();
});
