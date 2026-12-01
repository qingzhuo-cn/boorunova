// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/raw_http_client.dart';
import 'package:flutter/foundation.dart';

/// 内置的 DoH 服务商。
///
/// Cloudflare / Google / Quad9 用**IP 直连的 URL**：DoH 自己不能依赖系统
/// DNS，否则域名被污染时连解析器都连不上（鸡生蛋），这三家的 IP 端点证书
/// 都覆盖了对应 IP。其余服务商使用各自的 DoH 域名端点——国内外都有部署，
/// 用户可结合当前网络自行切换。
class DohPreset {
  const DohPreset(this.id, this.label, this.endpoint);

  final String id;
  final String label;
  final String endpoint;
}

const List<DohPreset> kDohPresets = <DohPreset>[
  DohPreset('cloudflare', 'Cloudflare', 'https://1.1.1.1/dns-query'),
  DohPreset('google', 'Google', 'https://8.8.8.8/dns-query'),
  DohPreset('quad9', 'Quad9', 'https://9.9.9.9/dns-query'),
  DohPreset('adguard', 'AdGuard', 'https://dns.adguard-dns.com/dns-query'),
  DohPreset('opendns', 'OpenDNS', 'https://doh.opendns.com/dns-query'),
  DohPreset('alidns', 'AliDNS', 'https://dns.alidns.com/dns-query'),
  DohPreset('dnspod', 'DNSPod', 'https://doh.pub/dns-query'),
  DohPreset('oaifree', 'oaifree', 'https://SSS.ddd.oaifree.com/query-dns'),
];

/// DoH 默认端点：AliDNS。
const String kDefaultDohEndpoint = 'https://dns.alidns.com/dns-query';

/// DNS 应答里的一条 A/AAAA 记录。
class DohAnswer {
  const DohAnswer({required this.address, required this.ttl});

  final InternetAddress address;
  final Duration ttl;
}

/// 解析结果：地址 + 可直接展示的耗时。
class DohResult {
  const DohResult({
    required this.address,
    required this.elapsed,
    required this.fromCache,
  });

  final InternetAddress address;
  final Duration elapsed;
  final bool fromCache;
}

/// DoH 预设服务商测速结果。
class DohBenchmarkResult {
  const DohBenchmarkResult({
    required this.preset,
    required this.ok,
    this.address,
    this.elapsed,
  });

  final DohPreset preset;
  final bool ok;
  final InternetAddress? address;
  final Duration? elapsed;
}

/// 基于 DNS over HTTPS 的域名解析器（RFC 8484，wire-format）。
///
/// 设计取舍：
/// - **只做解析，不改 URL**：调用方拿到 IP 后仍用原域名建连（SNI/证书不变）；
/// - **失败即回退**：任何异常/超时都返回 null，调用方回落到系统 DNS，
///   不让「开了 DoH 反而更连不上」发生；
/// - **缓存与合并**：按应答 TTL 缓存（60s–1h），失败负缓存 15s，
///   同一域名的并发查询合并成一次请求；
/// - 配置默认从设置里现读（与 hosts 开关同一套做法），改开关不需要重建解析器。
class DohResolver {
  DohResolver({
    this.enabled,
    this.endpoint,
    Duration timeout = const Duration(milliseconds: 1200),
    DateTime Function()? clock,
    HttpClient Function()? clientFactory,
  })  : _timeout = timeout,
        _clock = clock ?? DateTime.now,
        // DoH 查询本身不能被全局 HttpOverrides 接管（会递归）。
        _clientFactory = clientFactory ?? newRawHttpClient;

  /// 显式指定时优先；null 表示读设置（[enabledFromSettings]）。
  final bool? enabled;
  final String? endpoint;
  final Duration _timeout;
  final DateTime Function() _clock;
  final HttpClient Function() _clientFactory;
  HttpClient? _sharedClient;
  int _createdClientCount = 0;

  HttpClient _obtainClient() {
    final existing = _sharedClient;
    if (existing != null) return existing;
    _createdClientCount++;
    final created = _clientFactory()
      ..idleTimeout = const Duration(seconds: 30)
      ..connectionTimeout = _timeout;
    _sharedClient = created;
    return created;
  }

  /// 释放复用的持久 HTTP 连接池（下次查询会自动懒重建）。
  void close({bool force = false}) {
    final c = _sharedClient;
    _sharedClient = null;
    c?.close(force: force);
  }

  @visibleForTesting
  int get createdClientCount => _createdClientCount;

  static const Duration _minTtl = Duration(seconds: 60);
  static const Duration _maxTtl = Duration(hours: 1);
  static const Duration _negativeTtl = Duration(seconds: 15);
  static const int _maxCacheEntries = 256;

  final Map<({String host, String endpoint}), _CacheEntry> _cache =
      <({String host, String endpoint}), _CacheEntry>{};

  void _putCache(
    ({String host, String endpoint}) key,
    _CacheEntry entry,
  ) {
    _cache.remove(key);
    while (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = entry;
  }
  final Map<({String host, String endpoint}), Future<InternetAddress?>>
      _inflight =
      <({String host, String endpoint}), Future<InternetAddress?>>{};

  bool get isEnabled => enabled ?? enabledFromSettings();

  String get activeEndpoint {
    final custom = endpoint ?? endpointFromSettings();
    return custom.trim().isEmpty ? kDefaultDohEndpoint : custom.trim();
  }

  /// 设置读取失败（测试/未初始化）时按“关闭”处理，绝不让异常冒到网络层。
  static bool enabledFromSettings() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      return raw is Map && raw['dohEnabled'] == true;
    } catch (_) {
      return false;
    }
  }

  static String endpointFromSettings() {
    try {
      final raw = HiveSetup.settingsBox.get('app_settings');
      if (raw is Map && raw['dohEndpoint'] is String) {
        return raw['dohEndpoint'] as String;
      }
    } catch (_) {}
    return kDefaultDohEndpoint;
  }

  /// 解析域名。失败返回 null（调用方回退系统 DNS）。
  Future<InternetAddress?> lookup(String host) {
    if (host.isEmpty || !isEnabled) return Future<InternetAddress?>.value();
    // 字面量 IP 不需要解析
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      return Future<InternetAddress?>.value(literal);
    }

    final key = (host: host.toLowerCase(), endpoint: activeEndpoint);
    final cached = _cache[key];
    if (cached != null && cached.expiresAt.isAfter(_clock())) {
      return Future<InternetAddress?>.value(cached.address);
    }

    return _inflight[key] ??= _queryWithFallback(key).whenComplete(() {
      _inflight.remove(key);
    });
  }

  Future<InternetAddress?> _queryWithFallback(
    ({String host, String endpoint}) key,
  ) async {
    final deadline = _clock().add(_timeout);
    try {
      final address =
          await _query(key.host, key.endpoint, deadline).timeout(_timeout);
      if (address == null) {
        // 端点正常回包但没有可用记录（或 5xx）：同样要负缓存，
        // 否则每次连接都会把 A + AAAA 各打一遍。
        _putCache(
          key,
          _CacheEntry(
            address: null,
            expiresAt: _clock().add(_negativeTtl),
          ),
        );
      }
      return address;
    } catch (_) {
      // 负缓存：同一域名在 15s 内不再反复打解析器
      _putCache(
        key,
        _CacheEntry(
          address: null,
          expiresAt: _clock().add(_negativeTtl),
        ),
      );
      return null;
    }
  }

  Future<InternetAddress?> _query(
    String host,
    String endpoint,
    DateTime deadline,
  ) async {
    // 先 A，再 AAAA；超过总截止时间立即放弃，避免在后台继续发僵尸请求。
    final a = await _queryType(host, 1, endpoint, deadline);
    if (a != null) return a;
    if (!deadline.isAfter(_clock())) return null;
    return _queryType(host, 28, endpoint, deadline);
  }

  Future<InternetAddress?> _queryType(
    String host,
    int type,
    String endpoint,
    DateTime deadline,
  ) async {
    if (!deadline.isAfter(_clock())) return null;
    try {
      final result = await _queryTypeWithMethod(
        host,
        type,
        endpoint,
        deadline,
        useGet: false,
      );
      if (result != null) return result;
    } catch (_) {
      // 部分 DoH 服务会断开 POST，若尚有剩余时间则继续尝试 RFC 8484 GET。
    }
    if (!deadline.isAfter(_clock())) return null;
    return _queryTypeWithMethod(
      host,
      type,
      endpoint,
      deadline,
      useGet: true,
    );
  }

  Future<InternetAddress?> _queryTypeWithMethod(
    String host,
    int type,
    String endpoint,
    DateTime deadline, {
    required bool useGet,
  }) async {
    final remaining = deadline.difference(_clock());
    if (remaining <= Duration.zero) return null;
    final client = _obtainClient();
    HttpClientRequest? activeRequest;
    final timeoutTimer = Timer(remaining, () {
      try {
        activeRequest?.abort();
      } catch (_) {}
    });
    try {
      final uri = Uri.parse(endpoint);
      final query = buildDnsQuery(host, type: type);
      final request = useGet
          ? await client
              .getUrl(uri.replace(queryParameters: {
                ...uri.queryParameters,
                'dns': base64UrlEncode(query).replaceAll('=', ''),
              }))
              .timeout(remaining)
          : await client.postUrl(uri).timeout(remaining);
      activeRequest = request;
      if (!useGet) {
        request.headers.set('content-type', 'application/dns-message');
      }
      request.headers.set('accept', 'application/dns-message');
      if (!useGet) request.add(query);
      final response = await request.close().timeout(remaining);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().timeout(remaining);
        return null;
      }
      final body = await response.fold<List<int>>(<int>[], (all, chunk) {
        all.addAll(chunk);
        return all;
      }).timeout(remaining);
      final answers = parseDnsResponse(body);
      if (answers.isEmpty) return null;
      final best = answers.first;
      final ttl = best.ttl < _minTtl
          ? _minTtl
          : (best.ttl > _maxTtl ? _maxTtl : best.ttl);
      _putCache(
        (host: host, endpoint: endpoint),
        _CacheEntry(
          address: best.address,
          expiresAt: _clock().add(ttl),
        ),
      );
      return best.address;
    } finally {
      timeoutTimer.cancel();
    }
  }

  /// 解析一次并把耗时/是否命中缓存一起返回（给设置页的“测试解析”用）。
  Future<DohResult?> probe(String host, {int type = 1}) async {
    final started = _clock();
    final key = (host: host.toLowerCase(), endpoint: activeEndpoint);
    final cached = _cache[key];
    if (cached != null &&
        cached.address != null &&
        cached.expiresAt.isAfter(_clock())) {
      return DohResult(
        address: cached.address!,
        elapsed: Duration.zero,
        fromCache: true,
      );
    }
    _cache.remove(key);
    final deadline = _clock().add(_timeout);
    InternetAddress? address;
    try {
      address = await _queryType(key.host, type, key.endpoint, deadline)
          .timeout(_timeout);
    } catch (_) {
      return null;
    }
    if (address == null) return null;
    return DohResult(
      address: address,
      elapsed: _clock().difference(started),
      fromCache: false,
    );
  }

  /// 预热指定域名列表的 DoH 缓存（并发限流，永不抛异常）。
  Future<int> warmUp(
    Iterable<String> hosts, {
    int maxConcurrency = 4,
  }) async {
    if (!isEnabled) return 0;
    final unique = <String>[];
    final seen = <String>{};
    for (final raw in hosts) {
      final h = raw.trim().toLowerCase();
      if (h.isEmpty || InternetAddress.tryParse(h) != null) continue;
      if (seen.add(h)) unique.add(h);
    }
    if (unique.isEmpty) return 0;
    final limit = maxConcurrency.clamp(1, 8);
    var okCount = 0;
    for (var i = 0; i < unique.length; i += limit) {
      final end = math.min(i + limit, unique.length);
      final batch = unique.sublist(i, end);
      await Future.wait(batch.map((host) async {
        try {
          final ip = await lookup(host);
          if (ip != null) okCount++;
        } catch (_) {}
      }));
    }
    return okCount;
  }

  /// 并发测速内置 DoH 预设服务商，并按可用性优先、耗时升序排列。
  static Future<List<DohBenchmarkResult>> benchmarkPresets({
    required String testHost,
    List<DohPreset> presets = kDohPresets,
    Duration timeout = const Duration(milliseconds: 1800),
    DohResolver Function(DohPreset preset)? resolverFactory,
  }) async {
    final host = testHost.trim();
    if (host.isEmpty || presets.isEmpty) return const [];
    final results = await Future.wait(presets.map((preset) async {
      final resolver = resolverFactory?.call(preset) ??
          DohResolver(
            enabled: true,
            endpoint: preset.endpoint,
            timeout: timeout,
          );
      try {
        final probed = await resolver.probe(host);
        if (probed == null) {
          return DohBenchmarkResult(preset: preset, ok: false);
        }
        return DohBenchmarkResult(
          preset: preset,
          ok: true,
          address: probed.address,
          elapsed: probed.elapsed,
        );
      } catch (_) {
        return DohBenchmarkResult(preset: preset, ok: false);
      } finally {
        resolver.close(force: true);
      }
    }));

    results.sort((a, b) {
      if (a.ok != b.ok) return a.ok ? -1 : 1;
      final msA = a.elapsed?.inMicroseconds ?? 1 << 60;
      final msB = b.elapsed?.inMicroseconds ?? 1 << 60;
      return msA.compareTo(msB);
    });
    return results;
  }

  void clearCache() => _cache.clear();

  @visibleForTesting
  int get cacheSize => _cache.length;
}

class _CacheEntry {
  const _CacheEntry({required this.address, required this.expiresAt});

  final InternetAddress? address;
  final DateTime expiresAt;
}

// ---------------------------------------------------------------------------
// DNS 报文（wire-format）编解码
// ---------------------------------------------------------------------------

/// 随机 ID 只用于匹配请求/应答；用固定种子的实现会让缓存投毒更容易，
/// 这里取系统随机数。
final math.Random _random = math.Random.secure();

/// 构造一个 A/AAAA 查询报文。
List<int> buildDnsQuery(String host, {int type = 1}) {
  final labels = host
      .split('.')
      .where((label) => label.isNotEmpty)
      .map((label) => label.codeUnits)
      .toList();
  final bytes = <int>[
    (_random.nextInt(1 << 16) >> 8) & 0xFF,
    _random.nextInt(1 << 8),
    // flags: 标准查询 + 期望递归
    0x01,
    0x00,
    // QDCOUNT=1, ANCOUNT=NSCOUNT=ARCOUNT=0
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
  ];
  for (final label in labels) {
    if (label.length > 63 || label.any((b) => b > 0xFF)) {
      throw FormatException('Invalid DNS label in host: $host');
    }
    bytes
      ..add(label.length)
      ..addAll(label);
  }
  bytes
    ..add(0x00)
    ..add((type >> 8) & 0xFF)
    ..add(type & 0xFF)
    // QCLASS=IN
    ..add(0x00)
    ..add(0x01);
  return bytes;
}

/// 解析应答报文，返回 A/AAAA 记录（按应答顺序）。
///
/// 只认标准应答（QR=1、RCODE=0）。压缩指针只支持“跳到报文内某处”的最常见
/// 形态；遇到畸形报文一律返回空列表，由调用方回退系统 DNS。
List<DohAnswer> parseDnsResponse(List<int> bytes) {
  if (bytes.length < 12) return const [];
  final flags = (bytes[2] << 8) | bytes[3];
  final isResponse = (flags & 0x8000) != 0;
  final rcode = flags & 0x000F;
  if (!isResponse || rcode != 0) return const [];
  final qdCount = (bytes[4] << 8) | bytes[5];
  final anCount = (bytes[6] << 8) | bytes[7];

  var offset = 12;
  for (var i = 0; i < qdCount; i++) {
    offset = _skipName(bytes, offset);
    if (offset < 0 || offset + 4 > bytes.length) return const [];
    offset += 4; // QTYPE + QCLASS
  }

  final answers = <DohAnswer>[];
  for (var i = 0; i < anCount; i++) {
    offset = _skipName(bytes, offset);
    if (offset < 0 || offset + 10 > bytes.length) break;
    final type = (bytes[offset] << 8) | bytes[offset + 1];
    final ttl = ((bytes[offset + 4] << 24) |
            (bytes[offset + 5] << 16) |
            (bytes[offset + 6] << 8) |
            bytes[offset + 7]) &
        0xFFFFFFFF;
    final rdLength = (bytes[offset + 8] << 8) | bytes[offset + 9];
    final rdStart = offset + 10;
    if (rdStart + rdLength > bytes.length) break;
    if (type == 1 && rdLength == 4) {
      answers.add(DohAnswer(
        address: InternetAddress(
          '${bytes[rdStart]}.${bytes[rdStart + 1]}.'
          '${bytes[rdStart + 2]}.${bytes[rdStart + 3]}',
        ),
        ttl: Duration(seconds: ttl),
      ));
    } else if (type == 28 && rdLength == 16) {
      final groups = <String>[];
      for (var g = 0; g < 8; g++) {
        groups.add(((bytes[rdStart + g * 2] << 8) | bytes[rdStart + g * 2 + 1])
            .toRadixString(16)
            .padLeft(4, '0'));
      }
      answers.add(DohAnswer(
        address: InternetAddress(groups.join(':')),
        ttl: Duration(seconds: ttl),
      ));
    }
    offset = rdStart + rdLength;
  }
  return answers;
}

/// 跳过 DNS 名字（支持 0xC0 压缩指针），返回下一个字段的偏移；畸形返回 -1。
int _skipName(List<int> bytes, int offset) {
  var cursor = offset;
  var jumps = 0;
  while (cursor < bytes.length) {
    final len = bytes[cursor];
    if (len == 0) return cursor + 1;
    if ((len & 0xC0) == 0xC0) {
      if (cursor + 1 >= bytes.length) return -1;
      // 指针即名字结束；压缩目标不校验（我们只关心偏移推进）
      return cursor + 2;
    }
    cursor += 1 + len;
    if (++jumps > 128) return -1;
  }
  return -1;
}

/// 把十六进制响应转成字节（测试与诊断日志用）。
List<int> decodeDohBody(String base64Body) => base64Decode(base64Body);

String encodeDohBody(List<int> bytes) => base64Encode(bytes);
