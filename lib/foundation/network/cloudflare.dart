// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/webview_session_transport.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Cloudflare 挑战识别：只在「Cloudflare 响应 + 挑战特征」同时出现时返回 true，
/// 避免把普通 403（登录失败/权限不足）误判成需要验证。
class CloudflareChallengeDetector {
  CloudflareChallengeDetector._();

  static String _extractText(Object? body) {
    if (body is String) return body.toLowerCase();
    if (body is List<int> && body.isNotEmpty) {
      final slice = body.length > 4096 ? body.sublist(0, 4096) : body;
      return utf8.decode(slice, allowMalformed: true).toLowerCase();
    }
    return '';
  }

  static bool isChallengeResponse({
    required int? statusCode,
    Map<String, dynamic>? headers,
    Object? body,
  }) {
    if (statusCode != 403 && statusCode != 503 && statusCode != 429) {
      return false;
    }
    final normalized = <String, String>{
      for (final entry in (headers ?? const {}).entries)
        entry.key.toLowerCase(): entry.value.toString().toLowerCase(),
    };
    final mitigated = normalized['cf-mitigated'] ?? '';
    final text = _extractText(body);
    final hasCloudflareMarker = text.contains('just a moment') ||
        text.contains('cf-chl') ||
        text.contains('_cf_chl_opt') ||
        text.contains('challenge-platform') ||
        text.contains('cf-turnstile') ||
        text.contains('challenges.cloudflare.com') ||
        text.contains('attention required') ||
        text.contains('enable javascript and cookies to continue');
    final hasGenericBrowserCheck =
        (text.contains('checking browser') && text.contains('cookies')) ||
            text.contains('ddos-guard');
    return mitigated.contains('challenge') ||
        hasCloudflareMarker ||
        hasGenericBrowserCheck;
  }

  static bool isChallenge(DioException error) => isChallengeResponse(
        statusCode: error.response?.statusCode,
        headers: error.response?.headers.map,
        body: error.response?.data,
      );
}

/// 验证事件：网络层不直接拿 UI context，通过总线交给根组件弹窗。
class CloudflareChallengeEvent {
  const CloudflareChallengeEvent(this.uri);

  final Uri uri;
}

class CloudflareChallengeBus {
  CloudflareChallengeBus._();

  static final StreamController<CloudflareChallengeEvent> _controller =
      StreamController<CloudflareChallengeEvent>.broadcast();
  static final StreamController<Uri> _verifiedController =
      StreamController<Uri>.broadcast();

  /// 当前处于 Cloudflare 挑战阻断中的域名集合（供首页横幅与健康面板感知）。
  static final ValueNotifier<Set<String>> activeChallengeHosts =
      ValueNotifier<Set<String>>(const <String>{});

  static Uri? _lastUri;
  static DateTime? _lastAt;
  static int _suppressDepth = 0;

  static Stream<CloudflareChallengeEvent> get stream => _controller.stream;
  static Stream<Uri> get verifiedStream => _verifiedController.stream;

  /// 在后台巡检（如 Watchlist）期间静默抑制自动弹窗，避免打断用户当前页面。
  static Future<T> runSuppressed<T>(Future<T> Function() action) async {
    _suppressDepth++;
    try {
      return await action();
    } finally {
      if (_suppressDepth > 0) _suppressDepth--;
    }
  }

  static void report(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.isNotEmpty && !activeChallengeHosts.value.contains(host)) {
      activeChallengeHosts.value = <String>{
        ...activeChallengeHosts.value,
        host,
      };
    }
    if (_suppressDepth > 0) return;
    final now = DateTime.now();
    // 同一 URL 的并发请求只弹一次；避免一页里多个 403 叠对话框。
    if (_lastUri == uri &&
        _lastAt != null &&
        now.difference(_lastAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastUri = uri;
    _lastAt = now;
    _controller.add(CloudflareChallengeEvent(uri));
  }

  /// 判断站点 host 是否命中当前处于挑战中的域名（兼容 `www.` 前缀差异）。
  static bool isHostChallenged(String host, Set<String> activeHosts) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty || activeHosts.isEmpty) return false;
    if (activeHosts.contains(normalized)) return true;
    final stripped = normalized.startsWith('www.')
        ? normalized.substring(4)
        : normalized;
    for (final candidate in activeHosts) {
      final c = candidate.trim().toLowerCase();
      if (c == stripped || c == 'www.$stripped') return true;
      if (c.startsWith('www.') && c.substring(4) == stripped) return true;
    }
    return false;
  }

  /// 验证通过后清除活跃挑战标记并广播给订阅方触发自动重试。
  static void notifyVerified(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.isNotEmpty && activeChallengeHosts.value.isNotEmpty) {
      final stripped = host.startsWith('www.') ? host.substring(4) : host;
      final next = activeChallengeHosts.value.where((h) {
        final lower = h.toLowerCase();
        return lower != host &&
            lower != stripped &&
            lower != 'www.$stripped';
      }).toSet();
      if (next.length != activeChallengeHosts.value.length) {
        activeChallengeHosts.value = next;
      }
    }
    WebViewSessionTransport.markVerifiedHost(uri);
    _verifiedController.add(uri);
  }

  @visibleForTesting
  static void resetForTest() {
    _lastUri = null;
    _lastAt = null;
    _suppressDepth = 0;
    activeChallengeHosts.value = const <String>{};
    WebViewSessionTransport.clearVerifiedHosts();
  }
}

/// 站点 Cloudflare Cookie 通行证的本地时效状态。
enum CloudflareClearanceState { none, valid, expiringSoon }

class CloudflareClearanceStatus {
  const CloudflareClearanceStatus({
    required this.state,
    this.savedAt,
    this.host,
  });

  static const CloudflareClearanceStatus none =
      CloudflareClearanceStatus(state: CloudflareClearanceState.none);

  final CloudflareClearanceState state;
  final DateTime? savedAt;
  final String? host;
}

/// 按 host 保存验证后的 Cookie（重点是 HttpOnly 的 cf_clearance）。
class CloudflareCookieStore {
  CloudflareCookieStore._();

  static const String _key = 'cloudflare_cookies';
  static String? _cachedRaw;
  static Map<String, dynamic> _cachedData = <String, dynamic>{};

  /// 只保留 Cloudflare 验证相关 Cookie，避免把站点的登录态/会话 Cookie 一起落盘。
  static bool isCloudflareCookieName(String name) {
    final lower = name.trim().toLowerCase();
    return lower == 'cf_clearance' ||
        lower == '__cf_bm' ||
        lower == '__cfwaitingroom' ||
        lower.startsWith('cf_') ||
        lower.startsWith('__cf');
  }

  static Map<String, dynamic> _read() {
    try {
      final raw = HiveSetup.settingsBox.get(_key);
      if (raw is! String || raw.isEmpty) {
        _cachedRaw = null;
        _cachedData = <String, dynamic>{};
        return _cachedData;
      }
      if (raw == _cachedRaw) return _cachedData;
      final decoded = jsonDecode(raw);
      _cachedRaw = raw;
      _cachedData = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
      return _cachedData;
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static Map<String, dynamic>? _findEntryForHost(
    Map<String, dynamic> data,
    String rawHost,
  ) {
    final normalized = rawHost.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    final candidates = <String>[
      normalized,
      if (normalized.startsWith('www.'))
        normalized.substring(4)
      else
        'www.$normalized',
    ];
    for (final start in candidates) {
      var host = start;
      while (host.contains('.')) {
        final item = data[host];
        if (item is Map) {
          return Map<String, dynamic>.from(item);
        }
        host = host.substring(host.indexOf('.') + 1);
      }
    }
    return null;
  }

  static String? headerFor(Uri uri) {
    final data = _read();
    final isHttps = uri.scheme.toLowerCase() == 'https';
    final item = _findEntryForHost(data, uri.host);
    if (item == null) return null;
    final secure = item['secure'] == true;
    if (secure && !isHttps) return null;
    final header = item['header']?.toString() ?? '';
    return header.isNotEmpty ? header : null;
  }

  /// 查询某站点的 Cloudflare 通行证有效状态（20 分钟内视为有效，超过则提示即将过期）。
  static CloudflareClearanceStatus statusFor(
    Uri uri, {
    DateTime Function()? clock,
  }) {
    final data = _read();
    final now = (clock ?? DateTime.now)();
    var host = uri.host.toLowerCase();
    while (host.contains('.')) {
      final item = data[host];
      if (item is Map) {
        final header = item['header']?.toString() ?? '';
        if (header.isNotEmpty) {
          final savedAt = DateTime.tryParse(item['savedAt']?.toString() ?? '');
          if (savedAt == null) {
            return CloudflareClearanceStatus(
              state: CloudflareClearanceState.expiringSoon,
              host: host,
            );
          }
          final age = now.difference(savedAt);
          return CloudflareClearanceStatus(
            state: age < const Duration(minutes: 20)
                ? CloudflareClearanceState.valid
                : CloudflareClearanceState.expiringSoon,
            savedAt: savedAt,
            host: host,
          );
        }
      }
      host = host.substring(host.indexOf('.') + 1);
    }
    return CloudflareClearanceStatus.none;
  }

  static String? userAgentFor(Uri uri) {
    final data = _read();
    final item = _findEntryForHost(data, uri.host);
    final ua = item?['userAgent']?.toString() ?? '';
    return ua.isNotEmpty ? ua : null;
  }

  static Future<void> save(
    Uri uri,
    Map<String, String> cookies, {
    String? userAgent,
  }) async {
    if (cookies.isEmpty) return;
    final header = cookies.entries
        .where((e) => e.key.isNotEmpty && e.value.isNotEmpty)
        .map((e) => '${e.key}=${e.value}')
        .join('; ');
    if (header.isEmpty) return;
    final data = Map<String, dynamic>.from(_read());
    data[uri.host.toLowerCase()] = <String, dynamic>{
      'header': header,
      'secure': uri.scheme.toLowerCase() == 'https',
      'savedAt': DateTime.now().toIso8601String(),
      if (userAgent != null && userAgent.trim().isNotEmpty)
        'userAgent': userAgent.trim(),
    };
    final encoded = jsonEncode(data);
    try {
      await HiveSetup.settingsBox.put(_key, encoded);
      _cachedRaw = encoded;
      _cachedData = data;
    } catch (_) {}
  }

  static Future<void> clear() async {
    _cachedRaw = null;
    _cachedData = <String, dynamic>{};
    try {
      await HiveSetup.settingsBox.delete(_key);
    } catch (_) {}
  }
}

/// 给图片请求提供验证 Cookie 和与验证页一致的 User-Agent。
/// 没有对应域名的验证 Cookie 时返回 null，不改变普通图片请求。
Map<String, String>? cloudflareHeadersForUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final cookie = CloudflareCookieStore.headerFor(uri);
  final ua = CloudflareCookieStore.userAgentFor(uri) ?? DioFactory.userAgent;
  return cookie == null
      ? null
      : <String, String>{
          'Cookie': cookie,
          'User-Agent': ua,
        };
}

class CloudflareInterceptor extends Interceptor {
  const CloudflareInterceptor();

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // 若用户刚在可见验证窗通过该站点的 Cloudflare 挑战，且该站点绑定了浏览器 TLS/HTTP2 指纹，
    // 直接复用同源 WebView 会话发起 GET API 请求，避免每次先撞一次 403 再重试。
    if (WebViewSessionTransport.shouldRouteDirectly(options.uri) &&
        WebViewSessionTransport.isEligibleForRequest(options) &&
        options.extra['_wvSessionTried'] != true) {
      options.extra['_wvSessionTried'] = true;
      final wvResp = await WebViewSessionTransport.fetch(options);
      if (wvResp != null) {
        return handler.resolve(wvResp);
      }
    }

    final hasCookie = options.headers.keys
        .any((key) => key.toLowerCase() == 'cookie');
    if (!hasCookie) {
      final cookie = CloudflareCookieStore.headerFor(options.uri);
      if (cookie != null) {
        options.headers['Cookie'] = cookie;
        final savedUa = CloudflareCookieStore.userAgentFor(options.uri);
        if (savedUa != null && savedUa.isNotEmpty) {
          options.headers
              .removeWhere((key, _) => key.toLowerCase() == 'user-agent');
          options.headers['User-Agent'] = savedUa;
        }
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (CloudflareChallengeDetector.isChallenge(err)) {
      final options = err.requestOptions;
      final hasVerifiedCookie =
          CloudflareCookieStore.headerFor(options.uri) != null;
      if (hasVerifiedCookie &&
          WebViewSessionTransport.isEligibleForRequest(options) &&
          options.extra['_wvSessionTried'] != true) {
        options.extra['_wvSessionTried'] = true;
        final wvResp = await WebViewSessionTransport.fetch(options);
        if (wvResp != null) {
          WebViewSessionTransport.markVerifiedHost(options.uri);
          return handler.resolve(wvResp);
        }
      }
      WebViewSessionTransport.unmarkHost(options.uri);
      CloudflareChallengeBus.report(options.uri);
    }
    handler.next(err);
  }
}
