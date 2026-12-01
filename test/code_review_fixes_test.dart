// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/util/diagnostic_log.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/download_foreground.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _DelayedForegroundPlatform implements DownloadForegroundPlatform {
  final List<String> calls = <String>[];
  Completer<void>? startGate;

  @override
  Future<void> start({required String title, required String text}) async {
    calls.add('start');
    if (startGate != null) await startGate!.future;
  }

  @override
  Future<void> update({required String title, required String text}) async {
    calls.add('update');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }
}

void main() {
  group('DiagnosticLog 脱敏', () {
    tearDown(DiagnosticLog.clear);

    test('导出日志脱敏 URL 凭据与认证请求头', () {
      DiagnosticLog.clear();
      DiagnosticLog.record(
        'DioException: https://gelbooru.com/index.php?page=dapi&api_key=SECRET123&user_id=999\n'
        'Authorization: Basic dXNlcjpwYXNz\n'
        'Cookie: cf_clearance=CLEARANCE_VAL; session_id=SESS_VAL',
      );
      final exported = DiagnosticLog.export();
      expect(exported, isNot(contains('SECRET123')));
      expect(exported, isNot(contains('999')));
      expect(exported, isNot(contains('dXNlcjpwYXNz')));
      expect(exported, isNot(contains('CLEARANCE_VAL')));
      expect(exported, isNot(contains('SESS_VAL')));
      expect(exported, contains('[REDACTED]'));
    });
  });

  group('CloudflareCookieStore 安全性', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('boorunova_cf_sec');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
    });

    tearDown(() async {
      await CloudflareCookieStore.clear();
      await Hive.deleteFromDisk();
      tempDir.deleteSync(recursive: true);
    });

    test('HTTPS 保存的 Cookie 不会发往明文 HTTP', () async {
      await CloudflareCookieStore.save(
        Uri.parse('https://example.com/'),
        {'cf_clearance': 'secret_token'},
      );
      expect(
        CloudflareCookieStore.headerFor(Uri.parse('https://img.example.com/a')),
        contains('cf_clearance=secret_token'),
      );
      expect(
        CloudflareCookieStore.headerFor(Uri.parse('http://img.example.com/a')),
        isNull,
      );
    });

    test('只识别 Cloudflare 验证相关 Cookie 名称', () {
      expect(CloudflareCookieStore.isCloudflareCookieName('cf_clearance'),
          isTrue);
      expect(CloudflareCookieStore.isCloudflareCookieName('__cf_bm'), isTrue);
      expect(CloudflareCookieStore.isCloudflareCookieName('session_id'),
          isFalse);
      expect(CloudflareCookieStore.isCloudflareCookieName('auth_token'),
          isFalse);
    });
  });

  group('AppSettings 容错与边界', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('boorunova_settings_fix');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      tempDir.deleteSync(recursive: true);
    });

    test('setDefaultServerId(null) 能清空默认站点', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setDefaultServerId('srv-1');
      expect(container.read(settingsProvider).defaultServerId, 'srv-1');

      await notifier.setDefaultServerId(null);
      expect(container.read(settingsProvider).defaultServerId, isNull);
    });

    test('resetPreferences 同时重置 uiScale', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setUiScale(1.35);
      expect(container.read(settingsProvider).uiScale, 1.35);

      await notifier.resetPreferences();
      expect(container.read(settingsProvider).uiScale, 1.0);
    });

    test('fromJson 遇到畸形字段类型不会抛 TypeError', () {
      final settings = AppSettings.fromJson(const {
        'themeMode': 123,
        'defaultServerId': 456,
        'dohEndpoint': 789,
        'viewerSwipeMode': 'true',
        'slideshowInterval': 'invalid',
        'accentColor': 'not_int',
        'downloadPath': 12345,
        'gridColumns': 'wide',
        'uiScale': 'big',
        'safeMode': 'yes',
      });
      expect(settings.viewerSwipeMode, isTrue);
      expect(settings.slideshowInterval, 3);
      expect(settings.downloadPath, '');
      expect(settings.gridColumns, defaultGridColumns);
      expect(settings.uiScale, 1.0);
      expect(settings.safeMode, isFalse);
    });
  });

  group('DoH 超时不产生僵尸请求', () {
    test('POST 超时后不再在后台发起 GET 或 AAAA 请求', () async {
      var hits = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        hits++;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        try {
          request.response.statusCode = 200;
          await request.response.close();
        } catch (_) {}
      });

      final resolver = DohResolver(
        enabled: true,
        endpoint: 'http://127.0.0.1:${server.port}/dns-query',
        timeout: const Duration(milliseconds: 50),
      );
      final address = await resolver.lookup('timeout.invalid');
      expect(address, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(hits, 1, reason: '超时后不应在后台继续发起 GET/AAAA 僵尸请求');
    });

    test('超长 DNS 标签抛异常而非静默删段拼出错误域名', () {
      final badHost = '${'a' * 64}.example.com';
      expect(() => buildDnsQuery(badHost), throwsFormatException);
    });
  });

  group('DownloadForegroundController 并发状态机', () {
    test('start 尚未完成时收到 stop，会按序停止而不是卡在运行态', () async {
      final platform = _DelayedForegroundPlatform()
        ..startGate = Completer<void>();
      final controller = DownloadForegroundController(platform: platform);

      final startFuture = controller.sync(enabled: true, runningCount: 2);
      final stopFuture = controller.sync(enabled: true, runningCount: 0);

      platform.startGate!.complete();
      await Future.wait([startFuture, stopFuture]);

      expect(platform.calls, ['start', 'stop']);
      expect(controller.isRunning, isFalse);
    });
  });

  group('JsonListStore 损坏隔离后清空恢复', () {
    late Directory tempDir;

    setUp(() async {
      JsonListStore.resetForTest();
      tempDir = Directory.systemTemp.createTempSync('boorunova_store_clear');
      Hive.init(tempDir.path);
      await Hive.openBox(HiveSetup.settingsBoxName);
    });

    tearDown(() async {
      JsonListStore.resetForTest();
      await Hive.deleteFromDisk();
      tempDir.deleteSync(recursive: true);
    });

    test('clear() 后可解除损坏锁定并重新写入', () async {
      await HiveSetup.settingsBox.put('corrupt_test', '{broken json');
      final store = JsonListStore(HiveSetup.settingsBox, 'corrupt_test');
      expect(store.read(), isEmpty);
      expect(store.corrupted, isTrue);

      await store.clear();
      expect(store.corrupted, isFalse);

      await store.write([
        {'id': '1'}
      ]);
      expect(store.read(), [
        {'id': '1'}
      ]);
    });
  });
}
