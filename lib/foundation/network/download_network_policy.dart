// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

/// 「仅 Wi-Fi 下载」策略（OPT §3.4）。
///
/// 默认关闭；开启后只有 Wi-Fi / 以太网允许下载。VPN 不单独放行——它可能
/// 跑在蜂窝数据上，按「未知」处理更保守。
///
/// 插件异常时**放行**：网络状态查不出来时，宁可让用户按原行为下载，也不能
/// 因为一个平台通道错误把所有下载永久卡死。
class DownloadNetworkPolicy {
  DownloadNetworkPolicy._();

  static bool wifiOnlyFromSettings() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      return raw is Map && raw['wifiOnlyDownloads'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> allowsDownload({
    Future<List<ConnectivityResult>> Function()? checkConnectivity,
  }) async {
    if (!wifiOnlyFromSettings()) return true;
    try {
      final results =
          await (checkConnectivity ?? Connectivity().checkConnectivity)();
      return results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return true;
    }
  }
}
