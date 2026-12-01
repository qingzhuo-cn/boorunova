// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/download_network_policy.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 仅 Wi-Fi 下载（OPT §3.4）：默认放行，开启后只认 Wi-Fi/以太网。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_wifi_policy');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> setWifiOnly(bool enabled) => HiveSetup.settingsBox.put(
        'app_settings',
        {'wifiOnlyDownloads': enabled},
      );

  test('默认关闭时不查询网络状态，直接允许', () async {
    var checked = false;
    await setWifiOnly(false);
    final allowed = await DownloadNetworkPolicy.allowsDownload(
      checkConnectivity: () async {
        checked = true;
        return [ConnectivityResult.mobile];
      },
    );
    expect(allowed, isTrue);
    expect(checked, isFalse);
  });

  test('开启后 Wi-Fi/以太网放行，移动数据阻断', () async {
    await setWifiOnly(true);
    expect(
      await DownloadNetworkPolicy.allowsDownload(
        checkConnectivity: () async => [ConnectivityResult.wifi],
      ),
      isTrue,
    );
    expect(
      await DownloadNetworkPolicy.allowsDownload(
        checkConnectivity: () async => [ConnectivityResult.ethernet],
      ),
      isTrue,
    );
    expect(
      await DownloadNetworkPolicy.allowsDownload(
        checkConnectivity: () async => [ConnectivityResult.mobile],
      ),
      isFalse,
    );
    expect(
      await DownloadNetworkPolicy.allowsDownload(
        checkConnectivity: () async => [ConnectivityResult.none],
      ),
      isFalse,
    );
  });

  test('平台查询异常时放行，避免把所有下载永久卡死', () async {
    await setWifiOnly(true);
    expect(
      await DownloadNetworkPolicy.allowsDownload(
        checkConnectivity: () async => throw StateError('plugin missing'),
      ),
      isTrue,
    );
  });

  test('wifiOnly 失败有用户可读文案，设置可往返', () {
    expect(
      downloadResultMessage(const DownloadResult(
        success: false,
        failure: DownloadFailure.wifiOnly,
      )),
      T.downloadWifiOnly,
    );
    expect(const AppSettings().wifiOnlyDownloads, isFalse);
    expect(
      AppSettings.fromJson(const {'wifiOnlyDownloads': true}).wifiOnlyDownloads,
      isTrue,
    );
  });
}
