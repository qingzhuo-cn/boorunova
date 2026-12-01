// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:cronet_http/cronet_http.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 用户网络代理配置（支持直连 / HTTP / SOCKS5，自动绕过回环地址）。
@immutable
class ProxyConfig {
  const ProxyConfig({
    this.mode = 'none',
    this.host = '127.0.0.1',
    this.port = 7890,
  });

  final String mode; // 'none' | 'http' | 'socks5'
  final String host;
  final int port;

  bool get isHttp => mode == 'http' && isValidEndpoint;
  bool get isSocks5 => mode == 'socks5' && isValidEndpoint;
  bool get isActive => isHttp || isSocks5;

  bool get isValidEndpoint =>
      host.trim().isNotEmpty && port >= 1 && port <= 65535;

  String get cleanHost =>
      host.replaceAll(RegExp(r'[\r\n\s]'), '').trim();

  static String normalizeMode(String? raw) => switch (raw) {
        'http' => 'http',
        'socks5' => 'socks5',
        _ => 'none',
      };

  /// 解析单站点独立代理地址（如 `socks5://127.0.0.1:10808` 或 `http://127.0.0.1:7890`）。
  static ProxyConfig? tryParseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty || !uri.hasPort) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'socks5' || scheme == 'socks5h') {
      return ProxyConfig(
        mode: 'socks5',
        host: uri.host,
        port: uri.port.clamp(1, 65535),
      );
    }
    if (scheme == 'http' || scheme == 'https') {
      return ProxyConfig(
        mode: 'http',
        host: uri.host,
        port: uri.port.clamp(1, 65535),
      );
    }
    return null;
  }

  static ProxyConfig readFromSettings() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      if (raw is Map) {
        final mode = normalizeMode(raw['proxyMode']?.toString());
        final host = raw['proxyHost']?.toString().trim() ?? '127.0.0.1';
        final rawPort = raw['proxyPort'];
        final port = rawPort is num
            ? rawPort.toInt().clamp(1, 65535)
            : (int.tryParse(rawPort?.toString() ?? '') ?? 7890).clamp(1, 65535);
        return ProxyConfig(
          mode: mode,
          host: host.isEmpty ? '127.0.0.1' : host,
          port: port,
        );
      }
    } catch (_) {}
    return const ProxyConfig();
  }

  static bool cronetEnabledFromSettings() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      if (raw is Map && raw.containsKey('cronetEnabled')) {
        return raw['cronetEnabled'] == true;
      }
    } catch (_) {}
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is ProxyConfig &&
      mode == other.mode &&
      host == other.host &&
      port == other.port;

  @override
  int get hashCode => Object.hash(mode, host, port);
}

/// 判断目标主机是否为本机回环（本地 Hydrus / 单元测试服务不走外部代理与 Cronet）。
bool isLoopbackHost(String host) {
  final h = host.trim().toLowerCase();
  return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '[::1]';
}

/// 纯 Dart RFC 1928 SOCKS5 隧道握手（域名由代理端解析，防本地 DNS 泄漏）。
///
/// 通过一次性本机回环中继把原生 `Socket` 桥接到 SOCKS5 隧道，使 `HttpClient` 与
/// `SecureSocket.secure`（TLS 1.3 SNI + 证书校验）均操作真实原生套接字，
/// 同时兼容 `http://` 与 `https://`，连接建立后立即关闭监听端口，零残留句柄。
Future<ConnectionTask<Socket>> startSocks5Connect({
  required Uri targetUri,
  required String proxyHost,
  required int proxyPort,
  SecurityContext? securityContext,
  bool Function(X509Certificate, String, int)? badCertificateCallback,
  void Function(String)? keyLog,
  Duration timeout = const Duration(seconds: 20),
}) async {
  var cancelled = false;
  Socket? upstream;
  ServerSocket? relayServer;

  Future<Socket> dial() async {
    final socket = await Socket.connect(proxyHost, proxyPort, timeout: timeout);
    upstream = socket;
    if (cancelled) {
      socket.destroy();
      throw const SocketException('SOCKS5 connection cancelled');
    }

    final reader = _SocketByteReader(socket);
    try {
      // 1. Greeting: VER=5, NMETHODS=1, METHOD=0 (No Auth)
      socket.add(const [0x05, 0x01, 0x00]);
      await socket.flush();
      final greetingReply = await reader.readExact(2, timeout);
      if (greetingReply[0] != 0x05 || greetingReply[1] != 0x00) {
        throw SocketException(
          'SOCKS5 handshake rejected (method=${greetingReply[1]})',
        );
      }

      // 2. CONNECT Request: VER=5, CMD=1 (CONNECT), RSV=0, ATYP=3 (DOMAIN)
      final hostBytes = utf8.encode(targetUri.host);
      if (hostBytes.isEmpty || hostBytes.length > 255) {
        throw SocketException('Invalid SOCKS5 target host: ${targetUri.host}');
      }
      final port = targetUri.port > 0
          ? targetUri.port
          : (targetUri.scheme == 'https' ? 443 : 80);
      final req = BytesBuilder(copy: false)
        ..add(const [0x05, 0x01, 0x00, 0x03])
        ..addByte(hostBytes.length)
        ..add(hostBytes)
        ..addByte((port >> 8) & 0xFF)
        ..addByte(port & 0xFF);
      socket.add(req.takeBytes());
      await socket.flush();

      // 3. CONNECT Reply header: VER, REP, RSV, ATYP
      final replyHead = await reader.readExact(4, timeout);
      if (replyHead[0] != 0x05 || replyHead[1] != 0x00) {
        throw SocketException('SOCKS5 connect failed (code=${replyHead[1]})');
      }
      final atyp = replyHead[3];
      if (atyp == 0x01) {
        await reader.readExact(4 + 2, timeout); // IPv4 + port
      } else if (atyp == 0x04) {
        await reader.readExact(16 + 2, timeout); // IPv6 + port
      } else if (atyp == 0x03) {
        final lenByte = await reader.readExact(1, timeout);
        await reader.readExact(lenByte[0] + 2, timeout); // domain + port
      } else {
        throw SocketException('SOCKS5 unknown address type: $atyp');
      }

      // 4. 建立一次性本机回环桥接，确保交还给 HttpClient / SecureSocket 的是原生 Socket
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      relayServer = server;
      final peerAccepted = Completer<Socket>();
      server.listen((peer) {
        if (!peerAccepted.isCompleted) {
          peerAccepted.complete(peer);
        } else {
          peer.destroy();
        }
        unawaited(server.close());
      });

      final local = await Socket.connect(
        InternetAddress.loopbackIPv4,
        server.port,
        timeout: timeout,
      );
      final peer = await peerAccepted.future.timeout(timeout);

      // 双向透传字节流（先转发握手后可能提前到达的尾包）
      reader.pipeTo(peer, onDone: peer.destroy);
      peer.listen(
        socket.add,
        onError: (_) => socket.destroy(),
        onDone: socket.destroy,
        cancelOnError: true,
      );

      if (targetUri.scheme != 'https') return local;
      return await SecureSocket.secure(
        local,
        host: targetUri.host,
        context: securityContext,
        onBadCertificate: badCertificateCallback == null
            ? null
            : (cert) => badCertificateCallback(cert, targetUri.host, port),
        keyLog: keyLog,
      );
    } catch (_) {
      await reader.cancel();
      socket.destroy();
      unawaited(relayServer?.close());
      rethrow;
    }
  }

  final future = dial();
  return ConnectionTask.fromSocket(future, () {
    cancelled = true;
    upstream?.destroy();
    unawaited(relayServer?.close());
  });
}

/// 单次缓冲读取器：精确消费 SOCKS5 协议头后无缝切换为直通转发模式。
class _SocketByteReader {
  _SocketByteReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        final sink = _forwardSink;
        if (sink != null) {
          try {
            sink.add(chunk);
          } catch (_) {
            _onForwardDone?.call();
          }
          return;
        }
        _buf.addAll(chunk);
        _signal();
      },
      onError: (Object err) {
        _error = err;
        _signal();
        _onForwardDone?.call();
      },
      onDone: () {
        _done = true;
        _signal();
        _onForwardDone?.call();
      },
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buf = <int>[];
  Completer<void>? _waiter;
  Object? _error;
  bool _done = false;
  Socket? _forwardSink;
  VoidCallback? _onForwardDone;

  void _signal() {
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<List<int>> readExact(int count, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (_buf.length < count) {
      if (_error != null) throw _error!;
      if (_done) {
        throw const SocketException('Unexpected EOF during SOCKS5 handshake');
      }
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw const SocketException('SOCKS5 handshake timed out');
      }
      _waiter = Completer<void>();
      await _waiter!.future.timeout(left);
    }
    final out = _buf.sublist(0, count);
    _buf.removeRange(0, count);
    return out;
  }

  void pipeTo(Socket sink, {required VoidCallback onDone}) {
    _forwardSink = sink;
    _onForwardDone = onDone;
    if (_buf.isNotEmpty) {
      try {
        sink.add(Uint8List.fromList(_buf));
      } catch (_) {
        onDone();
      }
      _buf.clear();
    }
    if (_done || _error != null) {
      onDone();
    }
  }

  Future<void> cancel() async {
    try {
      await _sub.cancel();
    } catch (_) {}
  }
}

/// Android Chromium Cronet HTTP/2 + HTTP/3 (QUIC) 引擎全局懒初始化管理。
class CronetEngineBridge {
  CronetEngineBridge._();

  static CronetEngine? _engine;
  static CronetClient? _client;
  static bool _failed = false;

  static CronetClient? obtainClient() {
    if (!Platform.isAndroid || _failed) return null;
    if (_client != null) return _client;
    try {
      _engine = CronetEngine.build(
        cacheMode: CacheMode.memory,
        cacheMaxSize: 8 * 1024 * 1024,
        enableHttp2: true,
        enableQuic: true,
        enableBrotli: true,
        userAgent:
            'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      );
      _client = CronetClient.fromCronetEngine(_engine!);
      return _client;
    } catch (e) {
      debugPrint('CronetEngineBridge: fallback to IOHttpClient ($e)');
      _failed = true;
      return null;
    }
  }
}

/// 混合传输适配器：
/// - Android 直连且开启 Cronet 时走 Chromium Cronet（原生 HTTP/2 + HTTP/3 QUIC 多路复用 + 浏览器级 TLS）；
/// - 启用自定义 HTTP/SOCKS5 代理、启用 DoH、请求本机回环或非 Android 平台时自动走 `IOHttpClientAdapter`。
class HybridAppHttpClientAdapter implements HttpClientAdapter {
  HybridAppHttpClientAdapter({
    required this.doh,
    required HttpClient Function() createIoClient,
    this.proxyOverride,
  }) : _ioAdapter = IOHttpClientAdapter(createHttpClient: createIoClient);

  final DohResolver doh;
  final ProxyConfig? proxyOverride;
  final IOHttpClientAdapter _ioAdapter;

  bool _shouldUseCronet(Uri uri) {
    if (!Platform.isAndroid) return false;
    if (isLoopbackHost(uri.host)) return false;
    if (doh.isEnabled) return false;
    final effectiveProxy = proxyOverride ?? ProxyConfig.readFromSettings();
    if (effectiveProxy.isActive) return false;
    if (!ProxyConfig.cronetEnabledFromSettings()) return false;
    return CronetEngineBridge.obtainClient() != null;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!_shouldUseCronet(options.uri)) {
      return _ioAdapter.fetch(options, requestStream, cancelFuture);
    }
    final cronet = CronetEngineBridge.obtainClient();
    if (cronet == null) {
      return _ioAdapter.fetch(options, requestStream, cancelFuture);
    }

    final req = http.StreamedRequest(options.method, options.uri)
      ..followRedirects = options.followRedirects
      ..maxRedirects = options.maxRedirects;

    options.headers.forEach((key, value) {
      if (value != null) {
        req.headers[key] = value.toString();
      }
    });

    if (requestStream != null) {
      unawaited(
        requestStream
            .forEach(req.sink.add)
            .then((_) => req.sink.close())
            .catchError((Object _) => req.sink.close()),
      );
    } else {
      unawaited(req.sink.close());
    }

    final sendFuture = cronet.send(req);
    final http.StreamedResponse resp;
    if (cancelFuture != null) {
      resp = await Future.any<http.StreamedResponse>([
        sendFuture,
        cancelFuture.then(
          (_) => throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'cancelled',
          ),
        ),
      ]);
    } else {
      resp = await sendFuture;
    }

    final respHeaders = <String, List<String>>{};
    resp.headers.forEach((k, v) {
      respHeaders[k.toLowerCase()] = <String>[v];
    });
    return ResponseBody(
      resp.stream.map(Uint8List.fromList),
      resp.statusCode,
      headers: respHeaders,
      statusMessage: resp.reasonPhrase,
      isRedirect: resp.isRedirect,
    );
  }

  @override
  void close({bool force = false}) {
    _ioAdapter.close(force: force);
  }
}
