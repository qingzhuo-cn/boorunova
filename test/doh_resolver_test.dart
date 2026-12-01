// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/network/image_http_overrides.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 构造 A 记录的 DoH 应答（单个 answer）。
List<int> _aResponse(
  List<int> ip, {
  int ttl = 300,
  int id = 0x1234,
}) {
  final name = <int>[7, ...'example'.codeUnits, 4, ...'test'.codeUnits, 0];
  return <int>[
    (id >> 8) & 0xFF, id & 0xFF,
    0x81, 0x80, // QR=1, RD=1, RA=1, RCODE=0
    0x00, 0x01, // QDCOUNT
    0x00, 0x01, // ANCOUNT
    0x00, 0x00,
    0x00, 0x00,
    ...name,
    0x00, 0x01, // QTYPE A
    0x00, 0x01, // QCLASS IN
    0xC0, 0x0C, // name pointer -> question
    0x00, 0x01, // TYPE A
    0x00, 0x01, // CLASS IN
    (ttl >> 24) & 0xFF, (ttl >> 16) & 0xFF, (ttl >> 8) & 0xFF, ttl & 0xFF,
    0x00, 0x04, // RDLENGTH
    ...ip,
  ];
}

/// 起一个只回答一次（或多次）的本地 DoH 服务。
Future<HttpServer> _startDoh(
  List<int> Function() body, {
  int status = 200,
  Duration delay = Duration.zero,
  void Function()? onRequest,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    await request.drain<void>();
    onRequest?.call();
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    request.response
      ..statusCode = status
      ..headers.contentType =
          ContentType('application', 'dns-message', charset: 'binary')
      ..add(body());
    await request.response.close();
  });
  return server;
}

String _endpoint(HttpServer server) =>
    'http://127.0.0.1:${server.port}/dns-query';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_doh_test');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('设置里 DoH 字段能存能读，空 URL 回落默认端点', () {
    final enabled = AppSettings.fromJson(const {
      'dohEnabled': true,
      'dohEndpoint': 'https://9.9.9.9/dns-query',
    });
    expect(enabled.dohEnabled, isTrue);
    expect(enabled.dohEndpoint, 'https://9.9.9.9/dns-query');

    final restored = AppSettings.fromJson(enabled.toJson());
    expect(restored.dohEnabled, isTrue);
    expect(restored.dohEndpoint, 'https://9.9.9.9/dns-query');

    expect(AppSettings.fromJson(const {'dohEndpoint': '  '}).dohEndpoint,
        kDefaultDohEndpoint);
    expect(AppSettings.fromJson(const {}).dohEnabled, isFalse);
  });

  group('DNS 报文', () {
    test('查询报文包含 header、标签与 QTYPE', () {
      final bytes = buildDnsQuery('danbooru.donmai.us');
      expect(bytes.length, greaterThan(12));
      // QDCOUNT = 1
      expect(bytes[4], 0);
      expect(bytes[5], 1);
      // QNAME：8 字节 'danbooru' + 6 'donmai' + 2 'us' + 结尾 0
      expect(bytes[12], 8);
      expect(String.fromCharCodes(bytes.sublist(13, 21)), 'danbooru');
      // 末尾两个字节是 QTYPE=A
      expect(bytes[bytes.length - 4], 0);
      expect(bytes[bytes.length - 3], 1);
    });

    test('应答解析出 A 记录与 TTL', () {
      final answers =
          parseDnsResponse(_aResponse([93, 184, 216, 34], ttl: 120));
      expect(answers, hasLength(1));
      expect(answers.first.address.address, '93.184.216.34');
      expect(answers.first.ttl, const Duration(seconds: 120));
    });

    test('畸形/错误应答返回空列表（交给调用方回退）', () {
      expect(parseDnsResponse(const []), isEmpty);
      expect(parseDnsResponse(List<int>.filled(12, 0)), isEmpty);
      // RCODE = 3（NXDOMAIN）
      final nx = _aResponse([1, 2, 3, 4]);
      nx[3] = 0x83;
      expect(parseDnsResponse(nx), isEmpty);
    });
  });

  group('解析器', () {
    test('通过 DoH 端点解析域名', () async {
      final server = await _startDoh(() => _aResponse([203, 0, 113, 7]));
      addTearDown(() => server.close(force: true));

      final resolver = DohResolver(
        enabled: true,
        endpoint: _endpoint(server),
      );
      final address = await resolver.lookup('example.test');
      expect(address?.address, '203.0.113.7');
    });

    test('POST断开时通过RFC8484 GET回退完成解析', () async {
      final methods = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        methods.add(request.method);
        if (request.method == 'POST') {
          final socket = await request.response.detachSocket();
          socket.destroy();
          return;
        }
        expect(request.uri.queryParameters['dns'], isNotEmpty);
        request.response
          ..statusCode = HttpStatus.ok
          ..add(_aResponse([203, 0, 113, 20]));
        await request.response.close();
      });
      final resolver = DohResolver(enabled: true, endpoint: _endpoint(server));
      expect((await resolver.lookup('example.test'))?.address, '203.0.113.20');
      expect(methods, ['POST', 'GET']);
    });

    test('命中缓存后不再打端点', () async {
      var hits = 0;
      final server = await _startDoh(() => _aResponse([203, 0, 113, 8]),
          onRequest: () => hits++);
      addTearDown(() => server.close(force: true));

      final resolver = DohResolver(enabled: true, endpoint: _endpoint(server));
      await resolver.lookup('example.test');
      await resolver.lookup('example.test');
      expect(hits, 1, reason: 'TTL 内的第二次解析应命中缓存');
    });

    test('并发查询合并成一次请求', () async {
      var hits = 0;
      final server = await _startDoh(
        () => _aResponse([203, 0, 113, 9]),
        delay: const Duration(milliseconds: 120),
        onRequest: () => hits++,
      );
      addTearDown(() => server.close(force: true));

      final resolver = DohResolver(enabled: true, endpoint: _endpoint(server));
      final results = await Future.wait([
        resolver.lookup('example.test'),
        resolver.lookup('example.test'),
      ]);
      expect(results.every((r) => r?.address == '203.0.113.9'), isTrue);
      expect(hits, 1, reason: '同一域名的并发查询必须合并');
    });

    test('端点失败时返回 null，并在负缓存期内不再重试', () async {
      var hits = 0;
      final server = await _startDoh(
        () => _aResponse([1, 2, 3, 4]),
        status: 500,
        onRequest: () => hits++,
      );
      addTearDown(() => server.close(force: true));

      final resolver = DohResolver(enabled: true, endpoint: _endpoint(server));
      expect(await resolver.lookup('example.test'), isNull);
      expect(await resolver.lookup('example.test'), isNull);
      // 首次失败会各试一次 A 与 AAAA（2 次），之后负缓存生效、不再打端点。
      expect(hits, 4, reason: '失败负缓存内不应反复打端点');
    });

    test('probe超时或端点异常时返回 null并及时结束', () async {
      final server = await _startDoh(
        () => _aResponse([203, 0, 113, 10]),
        delay: const Duration(milliseconds: 400),
      );
      addTearDown(() => server.close(force: true));
      final resolver = DohResolver(
        enabled: true,
        endpoint: _endpoint(server),
        timeout: const Duration(milliseconds: 40),
      );
      final watch = Stopwatch()..start();
      final result = await resolver
          .probe('example.test')
          .timeout(const Duration(seconds: 1));
      expect(result, isNull);
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 400)));

      final refused = DohResolver(
        enabled: true,
        endpoint: 'http://127.0.0.1:1/dns-query',
        timeout: const Duration(milliseconds: 40),
      );
      expect(await refused.probe('example.test'), isNull);
    });

    test('未开启时不做任何解析（交给系统 DNS）', () async {
      var hits = 0;
      final server = await _startDoh(() => _aResponse([1, 2, 3, 4]),
          onRequest: () => hits++);
      addTearDown(() => server.close(force: true));

      final resolver = DohResolver(
        enabled: false,
        endpoint: _endpoint(server),
      );
      expect(await resolver.lookup('example.test'), isNull);
      expect(hits, 0);
    });
  });

  group('应用网络接线', () {
    test('打开设置开关后，图片 HttpClient 的域名解析实际请求 DoH 端点', () async {
      var dnsHits = 0;
      final dns = await _startDoh(
        () => _aResponse(InternetAddress.loopbackIPv4.rawAddress),
        onRequest: () => dnsHits++,
      );
      addTearDown(() => dns.close(force: true));
      final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => target.close(force: true));
      target.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..write('image-ok');
        request.response.close();
      });
      await HiveSetup.settingsBox.put('app_settings', {
        'dohEnabled': true,
        'dohEndpoint': _endpoint(dns),
      });

      final client = createAppHttpClient(
        doh: DohResolver(),
      );
      addTearDown(() => client.close(force: true));
      final response = await (await client.getUrl(
        Uri.parse('http://image-doh.invalid:${target.port}/thumb'),
      ))
          .close();
      expect(await response.transform(const SystemEncoding().decoder).join(),
          'image-ok');
      expect(dnsHits, 1, reason: '图片客户端必须消费 DoH 设置，而非只测解析器本身');
    });

    test('关闭设置开关后不请求 DoH 并回退系统解析', () async {
      var dnsHits = 0;
      final dns = await _startDoh(
        () => _aResponse(InternetAddress.loopbackIPv4.rawAddress),
        onRequest: () => dnsHits++,
      );
      addTearDown(() => dns.close(force: true));
      await HiveSetup.settingsBox.put('app_settings', {
        'dohEnabled': false,
        'dohEndpoint': _endpoint(dns),
      });
      final resolver = DohResolver();
      expect(await resolver.lookup('ordinary.example'), isNull);
      expect(dnsHits, 0);
    });

    test('API Dio 的 HttpClient 同样消费设置端点', () async {
      var dnsHits = 0;
      final dns = await _startDoh(
        () => _aResponse(InternetAddress.loopbackIPv4.rawAddress),
        onRequest: () => dnsHits++,
      );
      addTearDown(() => dns.close(force: true));
      final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => target.close(force: true));
      target.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..write('api-ok');
        request.response.close();
      });
      await HiveSetup.settingsBox.put('app_settings', {
        'dohEnabled': true,
        'dohEndpoint': _endpoint(dns),
      });
      DioFactory.sharedDohResolver = DohResolver();
      final dio = DioFactory.createProbe();
      addTearDown(() {
        dio.close(force: true);
        DioFactory.sharedDohResolver = null;
      });
      final response = await dio.get<dynamic>(
        'http://api-doh.invalid:${target.port}/probe',
      );
      expect(response.statusCode, HttpStatus.ok);
      expect(dnsHits, 1);
    });
  });

  test('应用共享网络配置：启动创建后再打开 DoH，图片与 API 都发到选定端点', () async {
    var dnsHits = 0;
    final dns = await _startDoh(
      () => _aResponse(InternetAddress.loopbackIPv4.rawAddress),
      onRequest: () => dnsHits++,
    );
    addTearDown(() => dns.close(force: true));
    final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => target.close(force: true));
    target.listen((request) {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('ok');
      request.response.close();
    });
    await HiveSetup.settingsBox.put('app_settings', const {
      'dohEnabled': false,
    });

    installAppHttpOverrides();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(booruRegistryProvider);

    await HiveSetup.settingsBox.put('app_settings', {
      'dohEnabled': true,
      'dohEndpoint': _endpoint(dns),
    });

    final imageClient = HttpClient();
    addTearDown(() => imageClient.close(force: true));
    final image = await (await imageClient.getUrl(
      Uri.parse('http://shared-image.invalid:${target.port}/image'),
    ))
        .close();
    expect(image.statusCode, HttpStatus.ok);
    await image.drain<void>();

    // Registry 的 API/探测/Dio 工厂应注入相同解析器；以本地 Dio 的 connectionFactory
    // 运行同一个共享配置对象，保证测试不发外网请求。
    final apiClient = DioFactory.createProbe();
    addTearDown(() {
      apiClient.close(force: true);
      DioFactory.sharedDohResolver = null;
    });
    final response = await apiClient.get<dynamic>(
      'http://shared-api.invalid:${target.port}/api',
    );
    expect(response.statusCode, HttpStatus.ok);
    expect(dnsHits, 2, reason: '图片与 API 两条路径都应访问当前设置的 DoH');
  });
}
