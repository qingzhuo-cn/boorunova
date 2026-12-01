// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/image_http_overrides.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 图片使用动态 DoH/系统网络配置。
void main() {
  late Directory tempDir;
  late HttpOverrides? previous;

  setUp(() async {
    previous = HttpOverrides.current;
    tempDir = Directory.systemTemp.createTempSync('boorunova_image_overrides');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
  });

  tearDown(() async {
    HttpOverrides.global = previous;
    await Hive.deleteFromDisk();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('图片 DoH 能连续解析不同域名', () async {
    final dns = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => dns.close(force: true));
    var queries = 0;
    dns.listen((request) async {
      queries++;
      final bytes = await request.fold<List<int>>(
        <int>[],
        (all, chunk) => all..addAll(chunk),
      );
      bytes[2] = 0x81;
      bytes[3] = 0x80;
      bytes[7] = 1;
      bytes.addAll([
        0xc0,
        0x0c,
        0,
        1,
        0,
        1,
        0,
        0,
        0,
        60,
        0,
        4,
        127,
        0,
        0,
        1,
      ]);
      request.response.add(bytes);
      await request.response.close();
    });
    final images = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => images.close(force: true));
    images.listen((request) async {
      request.response.write('image-ok');
      await request.response.close();
    });
    await HiveSetup.settingsBox.put('app_settings', {
      'dohEnabled': true,
      'dohEndpoint': 'http://127.0.0.1:${dns.port}/dns-query',
    });
    installAppHttpOverrides();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    for (final host in ['first.invalid', 'second.invalid']) {
      final request = await client.getUrl(
        Uri.parse('http://$host:${images.port}/image'),
      );
      final response = await request.close();
      expect(await response.transform(utf8.decoder).join(), 'image-ok');
    }
    expect(queries, 2);
  });

  test('全局 HttpClient 默认走系统网络，旧 hosts 设置不影响请求', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.write('system-ok');
      await request.response.close();
    });
    await HiveSetup.settingsBox.put('app_settings', const {
      'hostsEnabled': true,
      'dohEnabled': false,
    });
    installAppHttpOverrides();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(
      Uri.parse('http://localhost:${server.port}/hello'),
    ))
        .close();
    expect(await response.transform(utf8.decoder).join(), 'system-ok');
  });
}
