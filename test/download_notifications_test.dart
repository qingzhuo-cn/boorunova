// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/download_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBackend implements DownloadNotificationBackend {
  _FakeBackend({this.ready = true});

  bool ready;
  final List<({String title, String body})> shown = [];

  @override
  Future<bool> ensureReady({bool requestPermission = false}) async => ready;

  @override
  Future<void> show({required String title, required String body}) async {
    if (ready) shown.add((title: title, body: body));
  }
}

/// 下载通知（OPT B3）：默认关闭、批量聚合、权限失败不外溢。
void main() {
  testWidgets('窗口内多个终态合并成一条通知', (tester) async {
    final backend = _FakeBackend();
    final coordinator =
        DownloadNotificationCoordinator(backend: backend);
    addTearDown(coordinator.dispose);

    coordinator.record(success: true);
    coordinator.record(success: true);
    coordinator.record(success: false);

    await tester.pump(const Duration(milliseconds: 700));
    expect(backend.shown, isEmpty, reason: '窗口内不刷通知');

    await tester.pump(const Duration(milliseconds: 200));
    expect(backend.shown, hasLength(1));
    expect(backend.shown.single.title, T.downloads);
    expect(backend.shown.single.body, T.notificationsMixed(2, 1));
  });

  testWidgets('只有成功/只有失败时使用对应文案', (tester) async {
    final backend = _FakeBackend();
    final coordinator = DownloadNotificationCoordinator(backend: backend);
    addTearDown(coordinator.dispose);

    coordinator.record(success: true);
    await tester.pump(const Duration(milliseconds: 900));
    expect(backend.shown.last.body, T.notificationsSaved(1));

    coordinator.record(success: false);
    await tester.pump(const Duration(milliseconds: 900));
    expect(backend.shown.last.body, T.notificationsFailed(1));
  });

  testWidgets('flushNow 立即发送并清空计数', (tester) async {
    final backend = _FakeBackend();
    final coordinator = DownloadNotificationCoordinator(backend: backend);
    addTearDown(coordinator.dispose);

    coordinator.record(success: true);
    await coordinator.flushNow();
    expect(backend.shown.single.body, T.notificationsSaved(1));

    await coordinator.flushNow();
    expect(backend.shown, hasLength(1), reason: '没有新计数就不再发');
  });

  testWidgets('权限未授予时后端不落通知，不影响下载流程', (tester) async {
    final backend = _FakeBackend(ready: false);
    final coordinator = DownloadNotificationCoordinator(backend: backend);
    addTearDown(coordinator.dispose);

    coordinator.record(success: true);
    await tester.pump(const Duration(milliseconds: 900));
    expect(backend.shown, isEmpty);
  });

  test('通知设置默认关闭、可读写、恢复默认时关闭', () {
    expect(const AppSettings().downloadNotifications, isFalse);
    final enabled =
        AppSettings.fromJson(const {'downloadNotifications': true});
    expect(enabled.downloadNotifications, isTrue);
    expect(
      AppSettings.fromJson(enabled.toJson()).downloadNotifications,
      isTrue,
    );
  });
}
