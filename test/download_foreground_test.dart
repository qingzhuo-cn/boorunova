// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/download_foreground.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlatform implements DownloadForegroundPlatform {
  int starts = 0;
  int updates = 0;
  int stops = 0;
  String? lastTitle;
  String? lastText;

  @override
  Future<void> start({required String title, required String text}) async {
    starts++;
    lastTitle = title;
    lastText = text;
  }

  @override
  Future<void> update({required String title, required String text}) async {
    updates++;
    lastTitle = title;
    lastText = text;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

/// 下载前台服务（OPT B3）：只在有进行中任务时启动，条数变化才更新。
void main() {
  test('有下载时启动，条数变化才更新，结束/关闭立即停止', () async {
    final platform = _FakePlatform();
    final controller = DownloadForegroundController(platform: platform);

    await controller.sync(enabled: false, runningCount: 2);
    expect(platform.starts, 0, reason: '开关关闭时绝不启动');

    await controller.sync(enabled: true, runningCount: 2);
    expect(platform.starts, 1);
    expect(controller.isRunning, isTrue);
    expect(platform.lastText, contains('2'));

    // 同一批进度更新不重复跨平台通信
    await controller.sync(enabled: true, runningCount: 2);
    expect(platform.updates, 0);

    await controller.sync(enabled: true, runningCount: 3);
    expect(platform.updates, 1);
    expect(platform.lastText, contains('3'));

    await controller.sync(enabled: true, runningCount: 0);
    expect(platform.stops, 1);
    expect(controller.isRunning, isFalse);

    // 已停止后重复 sync 不再 stop
    await controller.sync(enabled: true, runningCount: 0);
    expect(platform.stops, 1);
  });

  test('运行中关闭开关会立刻停止服务', () async {
    final platform = _FakePlatform();
    final controller = DownloadForegroundController(platform: platform);

    await controller.sync(enabled: true, runningCount: 1);
    expect(controller.isRunning, isTrue);
    await controller.sync(enabled: false, runningCount: 1);
    expect(platform.stops, 1);
    expect(controller.isRunning, isFalse);
  });

  test('前台服务设置默认关闭、可读写', () {
    expect(const AppSettings().downloadForegroundService, isFalse);
    final enabled = AppSettings.fromJson(
      const {'downloadForegroundService': true},
    );
    expect(enabled.downloadForegroundService, isTrue);
    expect(
      AppSettings.fromJson(enabled.toJson()).downloadForegroundService,
      isTrue,
    );
  });
}
