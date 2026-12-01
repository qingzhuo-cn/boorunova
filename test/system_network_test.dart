import 'dart:convert';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory temp;
  setUp(() async {
    temp = Directory.systemTemp.createTempSync('system_network');
    Hive.init(temp.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    temp.deleteSync(recursive: true);
  });

  Future<HttpServer> tlsServer() async {
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/network_test.crt')
      ..usePrivateKey('test/fixtures/network_test.key');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    server.listen((request) async {
      request.response.write('${request.headers.host}${request.uri}');
      await request.response.close();
    }, onError: (Object _) {});
    addTearDown(() => server.close(force: true));
    return server;
  }

  SecurityContext trustedContext() => SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificates('test/fixtures/network_test.crt');

  for (final enabled in [false, true]) {
    test(
        'DoH $enabled: HTTPS keeps native certificate trust and hostname checks',
        () async {
      final server = await tlsServer();
      final resolver = _LoopbackDoh(enabled: enabled);
      final client = createAppHttpClient(
        doh: resolver,
        context: trustedContext(),
      );
      addTearDown(() => client.close(force: true));
      final host = enabled ? 'mapped.test' : 'localhost';
      final response = await (await client.getUrl(
        Uri.parse('https://$host:${server.port}/image?signature=a%2Bb'),
      ))
          .close();
      expect(await response.transform(utf8.decoder).join(),
          '$host/image?signature=a%2Bb');
      expect(resolver.lookups, enabled ? 1 : 0);

      // Same trusted certificate, wrong hostname: a permissive callback would hide this.
      final wrongHost = enabled ? 'wrong.invalid' : '127.0.0.1';
      await expectLater(
        client.getUrl(Uri.parse('https://$wrongHost:${server.port}/')),
        throwsA(isA<HandshakeException>()),
      );
    });

    test('DoH $enabled: untrusted TLS certificate is rejected', () async {
      final server = await tlsServer();
      final client = createAppHttpClient(
        doh: _LoopbackDoh(enabled: enabled),
        context: SecurityContext(withTrustedRoots: false),
      );
      addTearDown(() => client.close(force: true));
      final host = enabled ? 'mapped.test' : 'localhost';
      await expectLater(
        client.getUrl(Uri.parse('https://$host:${server.port}/')),
        throwsA(isA<HandshakeException>()),
      );
    });
  }

  test('existing client switches off/on/off and rotates the same-host pool',
      () async {
    final target = await tlsServer();
    final resolver = _LoopbackDoh();
    final client = createAppHttpClient(
      doh: resolver,
      context: trustedContext(),
    );
    addTearDown(() => client.close(force: true));
    final uri = Uri.parse('https://localhost:${target.port}/same-host');
    Future<void> request() async {
      final response = await (await client.getUrl(uri)).close();
      expect(response.statusCode, HttpStatus.ok);
      await response.drain<void>();
    }

    await HiveSetup.settingsBox.put('app_settings', {'dohEnabled': false});
    await request();
    expect(resolver.lookups, 0);
    await HiveSetup.settingsBox.put('app_settings', {
      'dohEnabled': true,
      'dohEndpoint': 'https://first.invalid/dns-query',
    });
    await request();
    expect(resolver.lookups, 1);
    await HiveSetup.settingsBox.put('app_settings', {
      'dohEnabled': true,
      'dohEndpoint': 'https://second.invalid/dns-query',
    });
    await request();
    expect(resolver.lookups, 2);
    await HiveSetup.settingsBox.put('app_settings', {'dohEnabled': false});
    await request();
    expect(resolver.lookups, 2);
    expect(resolver.endpoints, [
      'https://first.invalid/dns-query',
      'https://second.invalid/dns-query',
    ]);
  });

  test('DoH lookup failure falls back to native system TLS', () async {
    final target = await tlsServer();
    final client = createAppHttpClient(
      doh: _LoopbackDoh(enabled: true, fail: true),
      context: trustedContext(),
    );
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(
      Uri.parse('https://localhost:${target.port}/fallback'),
    ))
        .close();
    expect(response.statusCode, HttpStatus.ok);
    await response.drain<void>();
  });
}

class _LoopbackDoh extends DohResolver {
  _LoopbackDoh({super.enabled, this.fail = false});
  final bool fail;
  int lookups = 0;
  final endpoints = <String>[];

  @override
  Future<InternetAddress?> lookup(String host) async {
    lookups++;
    endpoints.add(activeEndpoint);
    return fail ? null : InternetAddress.loopbackIPv4;
  }
}
