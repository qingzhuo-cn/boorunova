// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/format_bytes.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 本轮的三个小改动（OPT B2-6 / B3 存储可见性）：
///  1. `formatBytes` 的换算口径；
///  2. 下载记录的体积字段能存能读（老记录缺字段 → null）；
///  3. 「恢复默认偏好」只重置观感/浏览偏好，环境配置一律保留。
void main() {
  group('formatBytes', () {
    test('各量级边界', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(999), '999 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(10 * 1024), '10 KB');
      expect(formatBytes(1024 * 1024), '1.0 MB');
      expect(formatBytes(10 * 1024 * 1024), '10 MB');
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GB');
    });

    test('负数兜底为 0', () {
      expect(formatBytes(-5), '0 B');
    });
  });

  group('下载记录体积', () {
    test('新记录体积能往返，老记录缺字段为 null', () {
      final entry = DownloadEntry(
        postId: 'p1',
        imageUrl: 'https://x.test/a.jpg',
        localPath: '/tmp/a.jpg',
        downloadedAt: DateTime(2026, 1, 1),
        sizeBytes: 123456,
      );
      final restored = DownloadEntry.fromJson(entry.toJson());
      expect(restored.sizeBytes, 123456);

      final legacy = DownloadEntry.fromJson(const {
        'postId': 'p2',
        'imageUrl': 'https://x.test/b.jpg',
        'localPath': '/tmp/b.jpg',
        'downloadedAt': '2026-01-01T00:00:00.000',
      });
      expect(legacy.sizeBytes, isNull, reason: '老记录没有体积，UI 不显示');
    });
  });

  group('界面字号', () {
    test('读写与夹紧（0.8–1.4）', () {
      final s = AppSettings.fromJson(const {'uiScale': 1.15});
      expect(s.uiScale, 1.15);
      expect(AppSettings.fromJson(s.toJson()).uiScale, 1.15);
      expect(AppSettings.fromJson(const {'uiScale': 0.5}).uiScale, 0.8);
      expect(AppSettings.fromJson(const {'uiScale': 3.0}).uiScale, 1.4);
      expect(const AppSettings().uiScale, 1.0);
    });
  });

  group('设置序列化', () {
    test('忽略旧 Hosts 开关且不影响其余设置', () {
      final settings = AppSettings.fromJson(const {
        'hostsEnabled': true,
        'dohEnabled': true,
        'proxyEnabled': true,
        'proxyUrl': 'http://127.0.0.1:7890',
      });

      expect(settings.dohEnabled, isTrue);
      expect(settings.toJson().containsKey('proxyEnabled'), isFalse);
      expect(settings.toJson().containsKey('proxyUrl'), isFalse);
      expect(settings.toJson().containsKey('hostsEnabled'), isFalse);
    });
  });

  group('恢复默认偏好', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('boorunova_reset_prefs');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      tempDir.deleteSync(recursive: true);
    });

    test('只重置观感/浏览偏好，环境配置保留', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setGridColumns(5);
      await notifier.setViewerFit('cover');
      await notifier.setDismissDirection('up');
      await notifier.setViewerPreloadCount(3);
      await notifier.setEdgeSwipeSwitchServer(true);
      await notifier.setDownloadNotifications(true);
      await notifier.setDownloadForegroundService(true);
      await notifier.setWifiOnlyDownloads(true);
      await notifier.setGridLongPressAction('none');
      await notifier.setAmoledBlack(true);
      await notifier.setGlassBlur(false);
      // 环境配置（不该被重置）
      await notifier.setDohEnabled(true);
      await notifier.setDownloadPath('/tmp/dl');

      await notifier.resetPreferences();

      final s = container.read(settingsProvider);
      // 偏好回到默认
      expect(s.gridColumns, defaultGridColumns);
      expect(s.viewerFit, 'contain');
      expect(s.dismissDirection, 'down');
      expect(s.viewerPreloadCount, defaultViewerPreloadCount);
      expect(s.edgeSwipeSwitchServer, isFalse);
      expect(s.downloadNotifications, isFalse);
      expect(s.downloadForegroundService, isFalse);
      expect(s.wifiOnlyDownloads, isFalse);
      expect(s.gridLongPressAction, 'menu');
      expect(s.amoledBlack, isFalse);
      expect(s.glassBlur, isTrue);
      expect(s.themeMode, AppThemeMode.system);
      // 环境配置保留
      expect(s.dohEnabled, isTrue);

      expect(s.downloadPath, '/tmp/dl');
    });

    test('恢复默认手势只动手势，不改主题/列数/网络', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setThemeMode(AppThemeMode.dark);
      await notifier.setGridColumns(5);
      await notifier.setDohEnabled(true);
      await notifier.setViewerSwipeMode(false);
      await notifier.setEdgeSwipeSwitchServer(true);
      await notifier.setTapAction('none');

      await notifier.resetGesturePreferences();

      final s = container.read(settingsProvider);
      expect(s.viewerSwipeMode, isTrue);
      expect(s.edgeSwipeSwitchServer, isFalse);
      expect(s.tapAction, 'detail');
      expect(s.doubleTapAction, 'zoom');
      expect(s.longPressAction, 'fav');
      // 非手势配置保持不动
      expect(s.themeMode, AppThemeMode.dark);
      expect(s.gridColumns, 5);
      expect(s.dohEnabled, isTrue);
    });
  });
}
