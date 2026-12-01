// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/network_transport.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  group('AppSettings & ProxyConfig persistence', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bn_v2_net_');
      await HiveSetup.init(dirPath: tmp.path);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    test('round-trips cronetEnabled and HTTP/SOCKS5 proxy settings', () async {
      const s = AppSettings(
        cronetEnabled: false,
        proxyMode: 'socks5',
        proxyHost: '192.168.1.8',
        proxyPort: 10808,
      );
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.cronetEnabled, isFalse);
      expect(restored.proxyMode, 'socks5');
      expect(restored.proxyHost, '192.168.1.8');
      expect(restored.proxyPort, 10808);

      await HiveSetup.settingsBox.put('app_settings', s.toJson());
      final live = ProxyConfig.readFromSettings();
      expect(live.isSocks5, isTrue);
      expect(live.isActive, isTrue);
      expect(live.cleanHost, '192.168.1.8');
      expect(live.port, 10808);
      expect(ProxyConfig.cronetEnabledFromSettings(), isFalse);
    });

    test('identifies loopback hosts for automatic proxy bypass', () {
      expect(isLoopbackHost('localhost'), isTrue);
      expect(isLoopbackHost('127.0.0.1'), isTrue);
      expect(isLoopbackHost('::1'), isTrue);
      expect(isLoopbackHost('cdn.example.test'), isFalse);
    });
  });

  group('Pure-Dart RFC 1928 SOCKS5 tunnel over loopback', () {
    late HttpServer targetHttp;
    late ServerSocket socksServer;
    String? requestedDomain;
    int? requestedPort;

    setUp(() async {
      targetHttp = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      targetHttp.listen((req) async {
        req.response
          ..statusCode = HttpStatus.ok
          ..write('hello-through-socks5');
        await req.response.close();
      });

      socksServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      socksServer.listen((client) {
        final buf = <int>[];
        var stage = 0;
        Socket? upstream;
        client.listen(
          (chunk) async {
            if (stage == 2 && upstream != null) {
              upstream!.add(chunk);
              return;
            }
            buf.addAll(chunk);
            if (stage == 0 && buf.length >= 3) {
              // Expect VER=5, NMETHODS=1, METHOD=0
              expect(buf.sublist(0, 3), const [0x05, 0x01, 0x00]);
              buf.removeRange(0, 3);
              stage = 1;
              client.add(const [0x05, 0x00]);
            }
            if (stage == 1 && buf.length >= 5) {
              final domainLen = buf[4];
              if (buf.length < 5 + domainLen + 2) return;
              expect(buf[0], 0x05);
              expect(buf[1], 0x01); // CONNECT
              expect(buf[3], 0x03); // ATYP DOMAIN
              requestedDomain = utf8.decode(buf.sublist(5, 5 + domainLen));
              requestedPort = (buf[5 + domainLen] << 8) | buf[6 + domainLen];
              buf.removeRange(0, 7 + domainLen);
              stage = 2;

              // Connect to our loopback target HTTP server
              upstream = await Socket.connect(
                InternetAddress.loopbackIPv4,
                targetHttp.port,
              );
              client.add(const [
                0x05, 0x00, 0x00, 0x01,
                127, 0, 0, 1,
                0, 0,
              ]);
              if (buf.isNotEmpty) {
                upstream!.add(Uint8List.fromList(buf));
                buf.clear();
              }
              upstream!.listen(
                client.add,
                onDone: client.destroy,
                onError: (_) => client.destroy(),
              );
            }
          },
          onDone: () => upstream?.destroy(),
          onError: (_) => upstream?.destroy(),
        );
      });
    });

    tearDown(() async {
      await socksServer.close();
      await targetHttp.close(force: true);
    });

    test('completes SOCKS5 CONNECT handshake and relays HTTP payload cleanly',
        () async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      client.connectionFactory = (uri, proxyHost, proxyPort) =>
          startSocks5Connect(
            targetUri: uri,
            proxyHost: '127.0.0.1',
            proxyPort: socksServer.port,
          );

      final req = await client.getUrl(
        Uri.parse('http://booru.remote.test:${targetHttp.port}/ping'),
      );
      final resp = await req.close();
      final body = await utf8.decoder.bind(resp).join();

      expect(resp.statusCode, HttpStatus.ok);
      expect(body, 'hello-through-socks5');
      expect(requestedDomain, 'booru.remote.test');
      expect(requestedPort, targetHttp.port);
    });
  });
}
