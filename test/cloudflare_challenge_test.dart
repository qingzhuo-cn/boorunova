// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// Cloudflare 挑战识别与 Cookie 作用域。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_cloudflare');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('只有 CF 特征才判定为挑战，普通 403 不误判', () {
    expect(
      CloudflareChallengeDetector.isChallengeResponse(
        statusCode: 403,
        headers: {'server': 'cloudflare'},
        body: '<title>Just a moment...</title>',
      ),
      isTrue,
    );
    expect(
      CloudflareChallengeDetector.isChallengeResponse(
        statusCode: 403,
        headers: {'cf-mitigated': 'challenge'},
      ),
      isTrue,
    );
    expect(
      CloudflareChallengeDetector.isChallengeResponse(
        statusCode: 403,
        headers: {'server': 'nginx'},
        body: 'forbidden',
      ),
      isFalse,
    );
    expect(
      CloudflareChallengeDetector.isChallengeResponse(
        statusCode: 503,
        headers: {'server': 'nginx'},
        body: '<title>Checking browser...</title>Make sure cookies are enabled',
      ),
      isTrue,
    );
    expect(
      CloudflareChallengeDetector.isChallengeResponse(
        statusCode: 403,
        body: '<title>Just a moment...</title>'.codeUnits,
      ),
      isTrue,
    );
    expect(
      CloudflareChallengeBus.isHostChallenged(
        'zerochan.net',
        {'www.zerochan.net'},
      ),
      isTrue,
    );
  });

  test('图片请求发送与验证页一致的 Cookie 和 User-Agent', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final matched = request.headers.value('cookie') == 'cf_clearance=abc' &&
          request.headers.value('user-agent') == DioFactory.userAgent;
      request.response.statusCode = matched ? 200 : 403;
      await request.response.close();
    });
    final uri = Uri.parse('http://127.0.0.1:${server.port}/image');
    await CloudflareCookieStore.save(uri, {'cf_clearance': 'abc'});
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(uri);
    cloudflareHeadersForUrl(uri.toString())!.forEach(request.headers.set);
    final response = await request.close();
    expect(response.statusCode, 200);
    await response.drain<void>();
    expect(cloudflareHeadersForUrl('https://unverified.example/image'), isNull);
  });

  test('Cookie 按 host 保存，子域可以命中父域', () async {
    final uri = Uri.parse('https://www.example.com/posts');
    await CloudflareCookieStore.save(uri, {
      'cf_clearance': 'abc',
      '__cf_bm': 'def',
    });
    final header = CloudflareCookieStore.headerFor(uri);
    expect(header, contains('cf_clearance=abc'));
    expect(header, contains('__cf_bm=def'));
    expect(
      cloudflareHeadersForUrl('https://www.example.com/a.jpg')!['Cookie'],
      contains('cf_clearance=abc'),
    );
    await CloudflareCookieStore.clear();
    expect(CloudflareCookieStore.headerFor(uri), isNull);
    expect(cloudflareHeadersForUrl(uri.toString()), isNull);

    // www. 互查：存在 www.example.com 下时，example.com 同样命中
    await CloudflareCookieStore.save(
      Uri.parse('https://www.example.com/'),
      {'cf_clearance': 'xyz'},
      userAgent: 'NativeWebViewUA/135',
    );
    expect(
      CloudflareCookieStore.headerFor(Uri.parse('https://example.com/api')),
      contains('cf_clearance=xyz'),
    );
    expect(
      CloudflareCookieStore.userAgentFor(Uri.parse('https://example.com/api')),
      'NativeWebViewUA/135',
    );
  });
}
