// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 通知后端接口：把平台插件隔离在可替身的一层，聚合逻辑才能单测。
abstract class DownloadNotificationBackend {
  /// 初始化插件；[requestPermission] 为 true 时才向系统申请通知权限。
  Future<bool> ensureReady({bool requestPermission = false});

  Future<void> show({required String title, required String body});
}

/// 真实的本地通知后端（Android 13+ 需要运行时 POST_NOTIFICATIONS 权限）。
class FlutterDownloadNotificationBackend
    implements DownloadNotificationBackend {
  FlutterDownloadNotificationBackend({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String channelId = 'downloads';
  static const int _notificationId = 41001;

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  @override
  Future<bool> ensureReady({bool requestPermission = false}) async {
    if (!Platform.isAndroid) return false;
    if (_ready) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (requestPermission && android != null) {
      final granted = await android.requestNotificationsPermission();
      if (granted == false) return false;
    }
    final initialized = await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = initialized ?? true;
    return _ready;
  }

  @override
  Future<void> show({required String title, required String body}) async {
    if (!await ensureReady()) return;
    await _plugin.show(
      _notificationId,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          'Download notifications',
          channelDescription: 'Download completion and failure alerts',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          onlyAlertOnce: true,
        ),
      ),
    );
  }
}

/// 下载通知聚合器。
///
/// 批量下载 20 张时逐张弹通知会变成通知刷屏；这里把短窗口内的终态合并成
/// 一条「N 张已保存 / M 张失败」。窗口只影响通知，不影响下载本身。
class DownloadNotificationCoordinator {
  DownloadNotificationCoordinator({
    required this.backend,
    this.window = const Duration(milliseconds: 800),
  });

  final DownloadNotificationBackend backend;
  final Duration window;

  Timer? _timer;
  int _saved = 0;
  int _failed = 0;
  bool _disposed = false;

  void record({required bool success}) {
    if (_disposed) return;
    if (success) {
      _saved++;
    } else {
      _failed++;
    }
    _timer ??= Timer(window, () => unawaited(_flush()));
  }

  Future<void> _flush() async {
    _timer?.cancel();
    _timer = null;
    final saved = _saved;
    final failed = _failed;
    _saved = 0;
    _failed = 0;
    if (saved == 0 && failed == 0) return;

    final title = T.downloads;
    final body = saved > 0 && failed > 0
        ? T.notificationsMixed(saved, failed)
        : saved > 0
            ? T.notificationsSaved(saved)
            : T.notificationsFailed(failed);
    await backend.show(title: title, body: body);
  }

  /// 立即发送（测试/退出前用）。
  Future<void> flushNow() => _flush();

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}

final downloadNotificationBackendProvider =
    Provider<DownloadNotificationBackend>((ref) {
  return FlutterDownloadNotificationBackend();
});
