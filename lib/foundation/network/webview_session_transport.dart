// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/network_transport.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Windows WebView2 共享环境缓存：
/// 1. 保证 `CloudflareVerificationDialog`、`CookieManager` 与 `WebViewSessionTransport`
///    读写同一个可写 profile 目录与 Cookie 池；
/// 2. 同步应用内 HTTP / SOCKS5 代理参数，避免出口 IP 不一致导致 `cf_clearance` 失效。
class WindowsWebViewEnvCache {
  WindowsWebViewEnvCache._();

  static WebViewEnvironment? _env;
  static String? _envKey;

  static Future<WebViewEnvironment?> obtain() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return null;
    }
    final proxy = ProxyConfig.readFromSettings();
    final proxyArg = proxy.isHttp
        ? '--proxy-server=http://${proxy.cleanHost}:${proxy.port}'
        : proxy.isSocks5
            ? '--proxy-server=socks5://${proxy.cleanHost}:${proxy.port}'
            : null;
    final dirPath = HiveSetup.dirPath;
    final userDataFolder = dirPath.isNotEmpty
        ? '$dirPath${Platform.pathSeparator}webview2_profile'
        : null;
    final key = '${userDataFolder ?? ''}|${proxyArg ?? ''}';
    if (_env != null && _envKey == key) {
      return _env;
    }
    try {
      final env = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: userDataFolder,
          additionalBrowserArguments: proxyArg,
        ),
      );
      _env = env;
      _envKey = key;
      return env;
    } catch (e) {
      debugPrint('WebViewEnvironment.create fallback to default: $e');
      return null;
    }
  }
}

/// 已通过用户人工验证站点的 WebView 会话通道（仅用于用户已手动过盾后的正常同源 API 请求）。
///
/// 原理：Cloudflare Managed Challenge（如 `safebooru.donmai.us`）会把 `cf_clearance`
/// 强绑定到颁证浏览器的 TLS JA4 + HTTP/2 指纹。即使把 `cf_clearance` 和完全一致的
/// `User-Agent` 复制给 Dart `HttpClient` 或旧版 `Cronet`，仍会因 TLS/HTTP2 指纹差异
/// 被再次返回 `403 Cf-Mitigated: challenge`，造成「明明验证完了却一直弹验证」的死循环。
///
/// 当用户在可见的 `CloudflareVerificationDialog` 中完成验证后，本通道复用同一个
/// WebView 引擎与 Cookie 池发起标准同源 `fetch(url, { credentials: 'include' })`，
/// 完整继承用户刚刚取得的合法会话与 TLS/HTTP2 栈；若凭证过期再次遇到挑战，立即清除标记
/// 并重新交给可见验证窗由用户人工验证。
class WebViewSessionTransport {
  WebViewSessionTransport._();

  static final Set<String> _verifiedHosts = <String>{};
  static HeadlessInAppWebView? _headless;
  static InAppWebViewController? _controller;
  static String? _loadedOrigin;
  static Completer<void>? _loadCompleter;
  static Future<void> _serialQueue = Future<void>.value();

  static String _normalizeHost(Uri uri) {
    final h = uri.host.trim().toLowerCase();
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  /// 用户刚在可见验证窗完成过盾后登记该站点，后续同源 API 请求直接复用该 WebView 会话。
  static void markVerifiedHost(Uri uri) {
    final host = _normalizeHost(uri);
    if (host.isNotEmpty) {
      _verifiedHosts.add(host);
    }
  }

  static void unmarkHost(Uri uri) {
    final host = _normalizeHost(uri);
    if (host.isNotEmpty) {
      _verifiedHosts.remove(host);
    }
  }

  /// 是否应直接经由用户已验证的 WebView 会话发起该 GET API 请求。
  static bool shouldRouteDirectly(Uri uri) {
    if (kIsWeb) return false;
    final host = _normalizeHost(uri);
    if (host.isEmpty || !_verifiedHosts.contains(host)) return false;
    return CloudflareCookieStore.headerFor(uri) != null;
  }

  static bool isEligibleForRequest(RequestOptions options) {
    if (kIsWeb) return false;
    if (options.method.toUpperCase() != 'GET') return false;
    if (options.responseType == ResponseType.bytes ||
        options.responseType == ResponseType.stream) {
      return false;
    }
    final scheme = options.uri.scheme.toLowerCase();
    return scheme == 'https' || scheme == 'http';
  }

  /// 串行执行同源 `fetch` 请求，避免多个并发 API 请求互相打断 Headless WebView 导航。
  static Future<Response<dynamic>?> fetch(RequestOptions options) async {
    if (!isEligibleForRequest(options)) return null;
    if (CloudflareCookieStore.headerFor(options.uri) == null) return null;

    final completer = Completer<Response<dynamic>?>();
    final prev = _serialQueue;
    _serialQueue = prev.then((_) async {
      try {
        final res = await _performFetch(options);
        if (!completer.isCompleted) completer.complete(res);
      } catch (e) {
        debugPrint('WebViewSessionTransport.fetch failed: $e');
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  static Future<bool> _ensureOriginLoaded(Uri uri) async {
    final origin = '${uri.scheme}://${uri.authority}';
    if (_headless != null && _controller != null && _loadedOrigin == origin) {
      return true;
    }

    if (_headless == null) {
      final env = await WindowsWebViewEnvCache.obtain();
      final ready = Completer<void>();
      _loadCompleter = ready;
      final headless = HeadlessInAppWebView(
        webViewEnvironment: env,
        initialUrlRequest: URLRequest(url: WebUri('$origin/')),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          thirdPartyCookiesEnabled: true,
          useShouldOverrideUrlLoading: false,
          preferredContentMode: DesktopFileActions.isDesktop
              ? UserPreferredContentMode.DESKTOP
              : UserPreferredContentMode.MOBILE,
        ),
        onWebViewCreated: (controller) {
          _controller = controller;
        },
        onLoadStop: (controller, url) {
          _controller = controller;
          if (_loadCompleter != null && !_loadCompleter!.isCompleted) {
            _loadCompleter!.complete();
          }
        },
        onReceivedError: (_, __, ___) {
          if (_loadCompleter != null && !_loadCompleter!.isCompleted) {
            _loadCompleter!.complete();
          }
        },
      );
      _headless = headless;
      await headless.run();
      await ready.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () {},
      );
      _loadedOrigin = origin;
      return _controller != null;
    }

    final controller = _controller;
    if (controller == null) return false;
    final ready = Completer<void>();
    _loadCompleter = ready;
    await controller.loadUrl(urlRequest: URLRequest(url: WebUri('$origin/')));
    await ready.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {},
    );
    _loadedOrigin = origin;
    return true;
  }

  static Future<Response<dynamic>?> _performFetch(RequestOptions options) async {
    final uri = options.uri;
    final ok = await _ensureOriginLoaded(uri);
    final controller = _controller;
    if (!ok || controller == null) return null;

    // 仅传递安全的 API 请求头（如 Accept / Authorization）；Cookie 与 UA 由浏览器原生会话自动附带。
    final reqHeaders = <String, String>{};
    options.headers.forEach((key, value) {
      if (value == null) return;
      final lower = key.toLowerCase();
      if (lower == 'accept' ||
          lower == 'authorization' ||
          lower == 'x-requested-with') {
        reqHeaders[key] = value.toString();
      }
    });

    final result = await controller.callAsyncJavaScript(
      functionBody: '''
        const resp = await fetch(url, {
          method: 'GET',
          credentials: 'include',
          headers: reqHeaders || {}
        });
        const text = await resp.text();
        const hdrs = {};
        resp.headers.forEach((v, k) => { hdrs[k] = [v]; });
        return {
          status: resp.status,
          statusText: resp.statusText || '',
          contentType: resp.headers.get('content-type') || '',
          headers: hdrs,
          body: text
        };
      ''',
      arguments: <String, dynamic>{
        'url': uri.toString(),
        'reqHeaders': reqHeaders,
      },
    );

    final value = result?.value;
    if (value is! Map) return null;
    final status = (value['status'] as num?)?.toInt() ?? 0;
    final body = value['body']?.toString() ?? '';
    final contentType = value['contentType']?.toString().toLowerCase() ?? '';
    final rawHeaders = value['headers'];
    final headerMap = <String, List<String>>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        final key = k.toString().toLowerCase();
        if (v is List) {
          headerMap[key] = v.map((e) => e.toString()).toList();
        } else if (v != null) {
          headerMap[key] = <String>[v.toString()];
        }
      });
    }

    // 若即便是同源 WebView 会话依然收到 Cloudflare 挑战，说明 cf_clearance 已过期：
    // 清除会话登记并返回 null，让上层弹出可见验证窗由用户重新验证。
    if (CloudflareChallengeDetector.isChallengeResponse(
      statusCode: status,
      headers: headerMap,
      body: body,
    )) {
      unmarkHost(uri);
      return null;
    }

    if (status < 200 || status >= 400) {
      return null;
    }

    dynamic parsedData = body;
    if (options.responseType == ResponseType.json) {
      final trimmed = body.trim();
      final looksJson = contentType.contains('json') ||
          trimmed.startsWith('[') ||
          trimmed.startsWith('{');
      if (looksJson && trimmed.isNotEmpty) {
        try {
          parsedData = jsonDecode(trimmed);
        } catch (_) {
          parsedData = body;
        }
      }
    }

    return Response<dynamic>(
      requestOptions: options,
      statusCode: status,
      statusMessage: value['statusText']?.toString(),
      headers: Headers.fromMap(headerMap),
      data: parsedData,
    );
  }

  static void clearVerifiedHosts() {
    _verifiedHosts.clear();
  }
}
