// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Android 前台服务的平台通道抽象：把 MethodChannel 隔离在可替身的一层。
abstract class DownloadForegroundPlatform {
  Future<void> start({required String title, required String text});
  Future<void> update({required String title, required String text});
  Future<void> stop();
}

/// 真实实现：调用 `MainActivity` 注册的 `boorunova/foreground_downloads`。
///
/// 所有异常都吞掉：前台服务是「尽量保活」的增强，不该反过来让下载失败。
/// 测试/桌面没有平台通道时同样静默。
class AndroidDownloadForegroundPlatform implements DownloadForegroundPlatform {
  static const MethodChannel channel =
      MethodChannel('boorunova/foreground_downloads');

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod<void>(method, args);
    } catch (_) {
      // 权限/后台限制/通道不可用：忽略，下载继续
    }
  }

  @override
  Future<void> start({required String title, required String text}) =>
      _invoke('start', {'title': title, 'text': text});

  @override
  Future<void> update({required String title, required String text}) =>
      _invoke('update', {'title': title, 'text': text});

  @override
  Future<void> stop() => _invoke('stop');
}

/// 下载期间前台服务的状态机。
///
/// 只在「有进行中的下载」时启动；同一批下载里只有条数变化才更新通知，
/// 进度回调不会每次都跨平台通信。关闭开关或全部结束立即 stop。
class DownloadForegroundController {
  DownloadForegroundController({required this.platform});

  final DownloadForegroundPlatform platform;
  bool _running = false;
  int _lastCount = 0;
  Future<void> _queue = Future<void>.value();

  bool get isRunning => _running;

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> sync({
    required bool enabled,
    required int runningCount,
  }) =>
      _enqueue(() async {
        if (!enabled || runningCount <= 0) {
          await _stopNow();
          return;
        }
        final text = T.foregroundDownloadText(runningCount);
        if (!_running) {
          await platform.start(title: T.downloads, text: text);
          _running = true;
          _lastCount = runningCount;
          return;
        }
        if (_lastCount != runningCount) {
          await platform.update(title: T.downloads, text: text);
          _lastCount = runningCount;
        }
      });

  Future<void> stop() => _enqueue(_stopNow);

  Future<void> _stopNow() async {
    if (!_running) return;
    _running = false;
    _lastCount = 0;
    await platform.stop();
  }
}

final downloadForegroundPlatformProvider =
    Provider<DownloadForegroundPlatform>((ref) {
  return AndroidDownloadForegroundPlatform();
});
