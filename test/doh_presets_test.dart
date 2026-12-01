// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// DoH 预设是用户能直接点选的网络配置，出错会表现为「打不开站点」。
///
/// 这里只守数据口径：
/// - 预设列表稳定，服务商由一个选择器展示；
/// - 端点必须 https（DoH 不允许明文）；
/// - 只有 Cloudflare / Google / Quad9 使用 IP 直连——它们的证书覆盖 IP，
///   用来在系统 DNS 被污染时仍能完成首次解析；其余走域名端点。
void main() {
  test('恰好8个预设，id 与端点均唯一', () {
    expect(kDohPresets, hasLength(8));
    expect(
      kDohPresets.map((p) => p.id).toSet(),
      hasLength(kDohPresets.length),
    );
    expect(
      kDohPresets.map((p) => p.endpoint).toSet(),
      hasLength(kDohPresets.length),
    );
  });

  test('预设合并且不再包含移除的服务商', () {
    expect(kDohPresets.map((preset) => preset.id), [
      'cloudflare',
      'google',
      'quad9',
      'adguard',
      'opendns',
      'alidns',
      'dnspod',
      'oaifree',
    ]);
  });

  test('所有端点都是 https 且带主机名', () {
    for (final preset in kDohPresets) {
      final uri = Uri.parse(preset.endpoint);
      expect(uri.scheme, 'https', reason: '${preset.id} 必须使用 https');
      expect(uri.host, isNotEmpty, reason: '${preset.id} 缺少主机名');
      expect(preset.label, isNotEmpty, reason: '${preset.id} 缺少展示名');
    }
  });

  test('只有三个 IP 直连端点：Cloudflare / Google / Quad9', () {
    final ipDirect = kDohPresets
        .where(
            (p) => InternetAddress.tryParse(Uri.parse(p.endpoint).host) != null)
        .toList();

    expect(ipDirect, hasLength(3));
    expect(
      ipDirect.map((p) => p.id),
      containsAll(<String>['cloudflare', 'google', 'quad9']),
    );
    for (final preset in ipDirect) {
      expect(
        Uri.parse(preset.endpoint).host,
        isNot(contains('.dns.')),
        reason: '${preset.id} 应为纯 IP，而不是域名端点',
      );
    }
  });

  test('默认端点属于预设之一', () {
    expect(
      kDohPresets.any((p) => p.endpoint == kDefaultDohEndpoint),
      isTrue,
    );
  });
}
