// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server_preferences.dart';
import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/foundation/network/host_rate_limiter.dart';
import 'package:boorunova/foundation/network/mirror_failover.dart';
import 'package:boorunova/foundation/network/network_transport.dart';
import 'package:boorunova/foundation/network/raw_http_client.dart';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';

///统一 Dio工厂：一处配置超时、UA和 DoH，全项目共用。
class DioFactory {
  DioFactory._();

  /// API、图片和下载共用解析器；配置在每次请求前读取。
  static DohResolver? sharedDohResolver;

  /// 默认客户端 User-Agent 兜底值（用于明确要求客户端署名的公开 API，如 e621 / Hydrus）。
  static const String fallbackUserAgent = 'BooruNova/1.0';

  /// 现代移动端浏览器标准 User-Agent（智能分流下用于网页解析/流媒体站点，防止源站 WAF 一刀切封禁自定义 UA）。
  static const String browserUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  static String _userAgent = fallbackUserAgent;
  static bool _userAgentRequested = false;

  /// 当前默认客户端 User-Agent（测试可直接读取）。
  static String get userAgent => _userAgent;

  /// 按引擎与单站点偏好决策最终发送的 User-Agent。
  static String resolveUserAgentForEngine(
    BooruType type, [
    ServerPreferences preferences = const ServerPreferences(),
  ]) {
    _primeUserAgent();
    final mode = preferences.uaMode ?? 'smart';
    if (mode == 'custom' && preferences.customUserAgent.trim().isNotEmpty) {
      return preferences.customUserAgent.trim();
    }
    if (mode == 'browser') return browserUserAgent;
    if (mode == 'app') return _userAgent;

    // smart 智能分流：公开声明要求客户端署名的 API 走合规客户端 UA，其余一律伪装标准移动端浏览器 UA
    if (type == BooruType.e621 ||
        type == BooruType.philomena ||
        type == BooruType.hydrus) {
      return _userAgent;
    }
    return browserUserAgent;
  }

  /// 是否在智能/浏览器模式下自动附加同源 `Referer`。
  static bool shouldAttachSameOriginReferer(
    BooruType type, [
    ServerPreferences preferences = const ServerPreferences(),
  ]) {
    final mode = preferences.uaMode ?? 'smart';
    if (mode == 'app') return false;
    if (mode == 'browser') return true;
    return type != BooruType.e621 &&
        type != BooruType.philomena &&
        type != BooruType.hydrus;
  }

  /// 将单站点网络分流偏好解析为 [ProxyConfig]（null 代表跟随全局设置）。
  static ProxyConfig? resolveProxyOverride(ServerPreferences preferences) {
    if (preferences.proxyOverride == 'direct') {
      return const ProxyConfig(mode: 'none');
    }
    if (preferences.proxyOverride == 'custom') {
      return ProxyConfig.tryParseUrl(preferences.customProxyUrl);
    }
    return null;
  }

  /// 首次使用时后台取一次版本号并静态缓存。
  ///
  /// 修复前的故障：createProbe/createDownload 完全没有 User-Agent，
  /// e621/sankaku 的 CDN 会直接 403，探测也会因默认 UA 被挡而误判。
  ///
  /// Dio 的构造是同步的，而 PackageInfo.fromPlatform() 是异步的，同步 API
  /// 等不了：这里先用兜底值把 Dio 建出来，取到真实版本后覆盖缓存，之后创建
  /// 的 Dio 都会带 BooruNova/版本号。取不到（测试/桌面无平台通道）就永久
  /// 使用兜底常量，绝不把异常抛给调用方。
  static void _primeUserAgent() {
    if (_userAgentRequested) return;
    _userAgentRequested = true;
    PackageInfo.fromPlatform().then((info) {
      final version = info.version;
      if (version.isNotEmpty) _userAgent = 'BooruNova/$version';
    }).catchError((Object _) {
      // 平台通道不可用：保留兜底值
    });
  }

  /// 合并默认 UA 与调用方 headers：调用方同名键优先，引擎仍可覆盖 UA。
  static Map<String, dynamic> _mergeDefaultHeaders(
    Map<String, dynamic>? headers,
  ) {
    _primeUserAgent();
    return <String, dynamic>{
      'User-Agent': _userAgent,
      ...?headers,
    };
  }

  /// 引擎 API 请求：长接收超时（图站列表可能慢）
  static Dio create({
    String? baseUrl,
    Map<String, dynamic>? headers,
    ProxyConfig? proxyOverride,
  }) {
    final dio = Dio(BaseOptions(
      baseUrl: baseUrl ?? '',
      headers: _mergeDefaultHeaders(headers),
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
      sendTimeout: const Duration(seconds: 30),
    ));
    _installNetworkAdapter(dio, proxyOverride: proxyOverride);
    dio.interceptors.add(const AuthoritativeHttpDateInterceptor());
    dio.interceptors.add(RateLimitInterceptor(HostRateLimiter.shared));
    dio.interceptors.add(const CloudflareInterceptor());
    dio.interceptors.add(MirrorFailoverInterceptor(dio));
    dio.interceptors.add(RetryInterceptor(dio));
    return dio;
  }

  /// 第 [attempt] 次重试前应等待的时长（0 基）：1s / 2s / 4s。
  ///
  /// 下载不在拦截器里重试（dio 的 download() 在拦截器之外把流写进文件，
  /// 用 fetch 重发拿到的响应没人落盘），所以下载侧自己用它做退避——
  /// 两处共用同一个口径，不会各自长出一套。
  /// 从响应里读服务器的 `Retry-After`（OPT §3.8）。
  ///
  /// RFC 7231 允许两种写法，都要认：
  /// - 秒数：`Retry-After: 120`
  /// - HTTP 日期：`Retry-After: Wed, 21 Oct 2015 07:28:00 GMT`
  ///
  /// 读不出来（没给/写错）返回 null，调用方回退到指数退避 [retryDelayFor]。
  /// 上限 60s：站点偶尔回 `3600`（「一小时后再来」），照做的话界面看起来就是
  /// 卡死——宁可退化成重试失败，也不要让用户对着不动的进度条等一小时。
  static Duration? retryAfterOf(Response<dynamic>? response) {
    final raw = response?.headers.value('retry-after')?.trim();
    if (raw == null || raw.isEmpty) return null;

    var seconds = int.tryParse(raw);
    if (seconds == null) {
      // HTTP 日期写法：算出还有多久
      try {
        final at = HttpDate.parse(raw);
        seconds = at.difference(DateTime.now()).inSeconds;
      } catch (_) {
        return null;
      }
    }
    return Duration(seconds: seconds.clamp(1, 60));
  }

  static Duration retryDelayFor(int attempt) =>
      const Duration(seconds: 1) * (1 << attempt.clamp(0, 5));

  /// 引擎探测：短超时快速失败。
  ///
  /// headers 供引擎覆盖探测请求头；不传时也会带上默认 UA。
  ///探测与浏览、下载共用 DoH策略。
  static Dio createProbe({
    Map<String, dynamic>? headers,
  }) {
    final dio = Dio(BaseOptions(
      headers: _mergeDefaultHeaders(headers),
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      validateStatus: (s) => s == 200,
    ));
    _installNetworkAdapter(dio);
    dio.interceptors.add(const AuthoritativeHttpDateInterceptor());
    dio.interceptors.add(const CloudflareInterceptor());
    return dio;
  }

  ///文件下载：无接收超时限制，共用 DoH策略。
  ///
  /// headers 供调用方覆盖；不传时也会带上默认 UA（此前裸下载没有 UA，
  /// e621/sankaku 等 CDN 直接 403）。
  static Dio createDownload({
    Map<String, dynamic>? headers,
    ProxyConfig? proxyOverride,
  }) {
    final dio = Dio(BaseOptions(
      headers: _mergeDefaultHeaders(headers),
      connectTimeout: const Duration(seconds: 30),
    ));
    _installNetworkAdapter(dio, proxyOverride: proxyOverride);
    dio.interceptors.add(const AuthoritativeHttpDateInterceptor());
    dio.interceptors.add(const CloudflareInterceptor());
    return dio;
  }

  static void _installNetworkAdapter(
    Dio dio, {
    ProxyConfig? proxyOverride,
  }) {
    final doh = sharedDohResolver ??= DohResolver();
    dio.httpClientAdapter = HybridAppHttpClientAdapter(
      doh: doh,
      proxyOverride: proxyOverride,
      createIoClient: () => createAppHttpClient(
        doh: doh,
        proxyOverride: proxyOverride,
      ),
    );
  }
}

/// 零成本防改系统时间拦截器：从任意正常 HTTP 响应头提取权威 GMT `Date` 同步给配额账本。
class AuthoritativeHttpDateInterceptor extends Interceptor {
  const AuthoritativeHttpDateInterceptor();

  static void _observeHeaders(Headers? headers) {
    final raw = headers?.value('date')?.trim();
    if (raw == null || raw.isEmpty) return;
    try {
      final parsed = HttpDate.parse(raw).toUtc();
      EntitlementRegistry.instance.observeAuthoritativeHttpDate(parsed);
    } catch (_) {}
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _observeHeaders(response.headers);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _observeHeaders(err.response?.headers);
    handler.next(err);
  }
}

/// 连接类错误的统一重试策略。
///
/// 只重试两类：**连接没建起来**（connectError/connectTimeout/receiveTimeout）
/// 与**服务端明确说稍后再来**（429）。它们与请求内容无关，重试是安全的。
/// 其余 4xx 与业务错误不重试——重试只会把同一次失败重复一遍。
///
/// 仅用于 API 请求（[DioFactory.create]）。文件下载不能用拦截器重试：
/// dio 的 `download()` 在拦截器之外把响应流写进文件，拦截器里用
/// `fetch()` 重发得到的响应没有人落盘，会写出空文件。
class RetryInterceptor extends Interceptor {
  RetryInterceptor(
    this._dio, {
    this.maxAttempts = 3,
    this.delayFor = DioFactory.retryDelayFor,
  });

  final Dio _dio;

  /// 最多重试几次（不含首次请求）。
  final int maxAttempts;

  /// 退避时长的来源。默认与下载侧共用 [DioFactory.retryDelayFor]；
  /// 测试注入零延迟，避免用例真的要等 1s+2s。
  final Duration Function(int attempt) delayFor;

  static const String _attemptKey = 'boorunovaRetryAttempt';

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final cancelToken = options.cancelToken;
    if (cancelToken?.isCancelled ?? false) {
      return handler.next(err);
    }
    final attempt = (options.extra[_attemptKey] as int?) ?? 0;
    if (attempt >= maxAttempts || !_shouldRetry(err)) {
      return handler.next(err);
    }
    // 429 听服务器的 Retry-After，其余走 1s / 2s / 4s。
    // 解析收在 [DioFactory.retryAfterOf]：下载侧要走同一份口径。
    final delay = DioFactory.retryAfterOf(err.response) ?? delayFor(attempt);
    final cancelled = await _waitOrCancel(delay, cancelToken);
    if (cancelled || (cancelToken?.isCancelled ?? false)) {
      return handler.next(
        cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: options,
              reason: 'cancelled during retry backoff',
            ),
      );
    }

    options.extra[_attemptKey] = attempt + 1;
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    } catch (e) {
      handler.next(DioException(requestOptions: options, error: e));
    }
  }

  /// 等待退避时长，期间若 [cancelToken] 触发取消则立即提前唤醒并返回 true。
  Future<bool> _waitOrCancel(Duration delay, CancelToken? cancelToken) async {
    if (delay <= Duration.zero) return cancelToken?.isCancelled ?? false;
    if (cancelToken == null) {
      await Future<void>.delayed(delay);
      return false;
    }
    if (cancelToken.isCancelled) return true;
    final completer = Completer<bool>();
    final timer = Timer(delay, () {
      if (!completer.isCompleted) completer.complete(false);
    });
    unawaited(cancelToken.whenCancel.then((_) {
      timer.cancel();
      if (!completer.isCompleted) completer.complete(true);
    }));
    return completer.future;
  }

  bool _shouldRetry(DioException err) {
    switch (err.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.receiveTimeout:
        return true;
      case DioExceptionType.badResponse:
        if (CloudflareChallengeDetector.isChallenge(err)) {
          // 遇到人机/WAF 挑战时立即停止重试，避免 503/429 退避白等 7 秒才交给验证窗。
          return false;
        }
        final status = err.response?.statusCode;
        if (status == 429) return true;
        // 仅对幂等 GET 重试瞬时上游网关错误（502/503/504，CDN 波动常见）
        if ((status == 502 || status == 503 || status == 504) &&
            err.requestOptions.method.toUpperCase() == 'GET') {
          return true;
        }
        return false;
      default:
        return false;
    }
  }
}

///默认使用原生系统 DNS/TLS；仅在启用 DoH时接管解析与连接。
HttpClient createAppHttpClient({
  DohResolver? doh,
  SecurityContext? context,
  ProxyConfig? proxyOverride,
}) =>
    _AppHttpClient(doh ?? DohResolver(), context, proxyOverride);

class _AppHttpClient implements HttpClient {
  _AppHttpClient(this._doh, this._context, [this._proxyOverride]);

  final DohResolver _doh;
  final SecurityContext? _context;
  final ProxyConfig? _proxyOverride;
  final _configure = <Object, void Function(HttpClient)>{};
  HttpClient? _active;
  Object? _configuration;
  bool _closed = false;
  bool Function(X509Certificate, String, int)? _badCertificate;
  void Function(String)? _keyLog;

  HttpClient get _client {
    if (_closed) throw StateError('Client is closed');
    final useDoh = _doh.isEnabled;
    final proxy = _proxyOverride ?? ProxyConfig.readFromSettings();
    final configuration = (useDoh ? _doh.activeEndpoint : null, proxy);
    if (_active != null && configuration == _configuration) return _active!;
    final previous = _active;
    if (previous != null) {
      previous.close();
    }
    final client = newRawHttpClient(_context);
    _active = client;
    _configuration = configuration;
    for (final configure in _configure.values) {
      configure(client);
    }
    if (proxy.isHttp) {
      final endpoint = '${proxy.cleanHost}:${proxy.port}';
      client.findProxy = (uri) =>
          isLoopbackHost(uri.host) ? 'DIRECT' : 'PROXY $endpoint';
    } else if (proxy.isSocks5) {
      client.findProxy = (_) => 'DIRECT';
      client.connectionFactory = (url, proxyHost, proxyPort) async {
        if (isLoopbackHost(url.host)) {
          return Socket.startConnect(url.host, url.port);
        }
        return startSocks5Connect(
          targetUri: url,
          proxyHost: proxy.cleanHost,
          proxyPort: proxy.port,
          securityContext: _context,
          badCertificateCallback: _badCertificate,
          keyLog: _keyLog,
        );
      };
    } else if (useDoh) {
      client.connectionFactory = (url, proxyHost, proxyPort) async {
        // 系统配置了 HTTP 代理时，直接连代理服务器，不要绕过代理直连目标。
        if (proxyHost != null && proxyHost.isNotEmpty) {
          return Socket.startConnect(proxyHost, proxyPort ?? 80);
        }
        final address = await _doh.lookup(url.host);
        if (address == null && url.scheme == 'https') {
          return SecureSocket.startConnect(
            url.host,
            url.port,
            context: _context,
            onBadCertificate: _badCertificate == null
                ? null
                : (cert) => _badCertificate!(cert, url.host, url.port),
            keyLog: _keyLog,
          );
        }
        final task = await Socket.startConnect(address ?? url.host, url.port);
        if (url.scheme != 'https') return task;
        final secured = task.socket.then<Socket>(
          (socket) => SecureSocket.secure(
            socket,
            host: url.host,
            context: _context,
            onBadCertificate: _badCertificate == null
                ? null
                : (cert) => _badCertificate!(cert, url.host, url.port),
            keyLog: _keyLog,
          ),
        );
        return ConnectionTask.fromSocket(secured, () {
          task.cancel();
          secured.then((socket) => socket.destroy(), onError: (_) {});
        });
      };
    }
    return client;
  }

  void _set(Object key, void Function(HttpClient) configure) {
    _configure[key] = configure;
    final active = _active;
    if (active != null) configure(active);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _client.openUrl(method, url);
  @override
  Future<HttpClientRequest> open(
          String method, String host, int port, String path) =>
      _client.open(method, host, port, path);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);
  @override
  Duration get idleTimeout => _client.idleTimeout;
  @override
  set idleTimeout(Duration value) =>
      _set('idleTimeout', (c) => c.idleTimeout = value);
  @override
  Duration? get connectionTimeout => _client.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) =>
      _set('connectionTimeout', (c) => c.connectionTimeout = value);
  @override
  int? get maxConnectionsPerHost => _client.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) =>
      _set('maxConnectionsPerHost', (c) => c.maxConnectionsPerHost = value);
  @override
  bool get autoUncompress => _client.autoUncompress;
  @override
  set autoUncompress(bool value) =>
      _set('autoUncompress', (c) => c.autoUncompress = value);
  @override
  String? get userAgent => _client.userAgent;
  @override
  set userAgent(String? value) => _set('userAgent', (c) => c.userAgent = value);
  @override
  set badCertificateCallback(
      bool Function(X509Certificate, String, int)? value) {
    _badCertificate = value;
    _set('badCertificateCallback', (c) => c.badCertificateCallback = value);
  }

  @override
  set keyLog(void Function(String)? value) {
    _keyLog = value;
    _set('keyLog', (c) => c.keyLog = value);
  }

  @override
  set authenticate(Future<bool> Function(Uri, String, String?)? value) =>
      _set('authenticate', (c) => c.authenticate = value);
  @override
  set authenticateProxy(
          Future<bool> Function(String, int, String, String?)? value) =>
      _set('authenticateProxy', (c) => c.authenticateProxy = value);
  @override
  set findProxy(String Function(Uri)? value) =>
      _set('findProxy', (c) => c.findProxy = value);
  @override
  set connectionFactory(
          Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? value) =>
      _set('connectionFactory', (c) => c.connectionFactory = value);
  @override
  void addCredentials(
          Uri url, String realm, HttpClientCredentials credentials) =>
      _set((url, realm), (c) => c.addCredentials(url, realm, credentials));
  @override
  void addProxyCredentials(String host, int port, String realm,
          HttpClientCredentials credentials) =>
      _set((host, port, realm),
          (c) => c.addProxyCredentials(host, port, realm, credentials));
  @override
  void close({bool force = false}) {
    _closed = true;
    _active?.close(force: force);
  }
}
