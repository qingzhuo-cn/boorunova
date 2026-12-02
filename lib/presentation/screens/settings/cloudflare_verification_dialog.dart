// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/network_transport.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Windows WebView2 共享环境缓存：
/// 1. 保证 `InAppWebView` 与 `CookieManager` 读写同一个可写 profile 目录；
/// 2. 同步应用内 HTTP / SOCKS5 代理参数，避免 WebView2 与 Dio 出口 IP 不一致导致 `cf_clearance` 失效。
class _WindowsWebViewEnvCache {
  _WindowsWebViewEnvCache._();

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

/// Cloudflare 人工验证与通用站点 WebView 登录抓 Cookie 窗。
class CloudflareVerificationDialog extends StatefulWidget {
  const CloudflareVerificationDialog({
    super.key,
    required this.uri,
    this.captureAllCookies = false,
    this.customUserAgent,
  });

  final Uri uri;

  /// 为 true 时支持提取全部站点登录会话 Cookie（如单站设置中的「网页登录/过盾」）。
  final bool captureAllCookies;

  /// 仅当调用方显式要求固定 UA 时指定；Windows 桌面端默认留空以保留原生 Edge WebView2 UA，
  /// 避免与 `Sec-CH-UA` / `navigator.platform` 冲突导致 Turnstile 死循环。
  final String? customUserAgent;

  @override
  State<CloudflareVerificationDialog> createState() =>
      _CloudflareVerificationDialogState();
}

class _CloudflareVerificationDialogState
    extends State<CloudflareVerificationDialog> {
  InAppWebViewController? _controller;
  WebViewEnvironment? _webViewEnvironment;
  bool _envReady = false;
  bool _checking = false;
  bool _hasClearance = false;
  bool _pageLoaded = false;
  String? _detectedUserAgent;
  late Uri _currentUri;
  Timer? _pollTimer;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// 无论 Android 还是 Windows，默认不强行覆盖 WebView 原生 User-Agent：
  /// 必须让系统 WebView 发出与本机 Chromium 内核版本、设备型号、`Sec-CH-UA` Client Hints
  /// 和 TLS 指纹 100% 一致的真实 UA（此前强行伪装成 Pixel 8 Chrome 126 会触发 Turnstile 死循环）。
  /// 验证完成后再通过 `navigator.userAgent` 读回真实 UA 写入 [CloudflareCookieStore] 供 Dio/Cronet 复用。
  String? get _webViewInitialUserAgent {
    final custom = widget.customUserAgent?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return null;
  }

  /// 验证页加载站点根路径：直接加载 API URL 只会看到 JSON/挑战，
  /// 用户无法完成浏览器式的人机验证。
  Uri get _verificationUri =>
      widget.uri.replace(path: '/', query: null, fragment: null);

  CookieManager get _cookieManager => _webViewEnvironment != null
      ? CookieManager.instance(webViewEnvironment: _webViewEnvironment)
      : CookieManager.instance();

  @override
  void initState() {
    super.initState();
    _currentUri = _verificationUri;
    if (_isWindows) {
      unawaited(_initWindowsEnv());
    } else {
      _envReady = true;
    }
    // Turnstile 验证常在 iframe/XHR 中写入 cf_clearance 而不触发顶层 onLoadStop，
    // 定期轻轮询确保通过瞬间立即点亮状态提示。
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => unawaited(_refreshCookieState()),
    );
  }

  Future<void> _initWindowsEnv() async {
    final env = await _WindowsWebViewEnvCache.obtain();
    if (!mounted) return;
    setState(() {
      _webViewEnvironment = env;
      _envReady = true;
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<String> _resolveEffectiveUserAgent() async {
    final explicit = _webViewInitialUserAgent;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (_detectedUserAgent != null && _detectedUserAgent!.isNotEmpty) {
      return _detectedUserAgent!;
    }
    try {
      final raw = await _controller?.evaluateJavascript(
        source: 'navigator.userAgent',
      );
      final ua = raw?.toString().trim() ?? '';
      if (ua.isNotEmpty && ua != 'null') {
        _detectedUserAgent = ua;
        return ua;
      }
    } catch (_) {}
    return DioFactory.browserUserAgent;
  }

  Future<bool> _isStillOnChallengePage() async {
    try {
      final raw = await _controller?.evaluateJavascript(
        source: 'document.title',
      );
      final title = raw?.toString().toLowerCase() ?? '';
      return title.contains('just a moment') ||
          title.contains('attention required') ||
          title.contains('checking browser') ||
          title.contains('ddos-guard');
    } catch (_) {
      return false;
    }
  }

  Future<List<Cookie>> _collectCookies() async {
    final urls = <String>{
      _verificationUri.toString(),
      _currentUri.replace(path: '/', query: null, fragment: null).toString(),
    };
    final byName = <String, Cookie>{};
    for (final rawUrl in urls) {
      try {
        final list = await _cookieManager.getCookies(url: WebUri(rawUrl));
        for (final c in list) {
          if (c.name.isNotEmpty) {
            byName[c.name] = c;
          }
        }
      } catch (_) {}
    }
    return byName.values.toList();
  }

  Future<void> _refreshCookieState() async {
    if (!mounted || !_envReady) return;
    try {
      final cookies = await _collectCookies();
      if (!mounted) return;
      final hasCf = cookies.any((c) => c.name == 'cf_clearance');
      final next = widget.captureAllCookies ? cookies.isNotEmpty : hasCf;
      if (next != _hasClearance) {
        setState(() => _hasClearance = next);
      }
    } catch (_) {}
  }

  Future<void> _complete() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final cookies = await _collectCookies();
      final cfMap = <String, String>{};
      final allMap = <String, String>{};
      for (final cookie in cookies) {
        final name = cookie.name;
        final value = cookie.value?.toString() ?? '';
        if (name.isEmpty || value.isEmpty) continue;
        allMap[name] = value;
        if (CloudflareCookieStore.isCloudflareCookieName(name)) {
          cfMap[name] = value;
        }
      }

      Map<String, String> toSave;
      if (widget.captureAllCookies) {
        toSave = allMap;
      } else if (cfMap.containsKey('cf_clearance')) {
        toSave = cfMap;
      } else if (allMap.isNotEmpty &&
          _pageLoaded &&
          !(await _isStillOnChallengePage())) {
        // 兼容非 Cloudflare 的浏览器挑战（如 nginx 503 Checking browser / DDoS-Guard）
        toSave = allMap;
      } else {
        toSave = const <String, String>{};
      }

      if (toSave.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.cloudflareNoCookie)),
        );
        return;
      }

      final resolvedUa = await _resolveEffectiveUserAgent();
      await CloudflareCookieStore.save(
        widget.uri,
        toSave,
        userAgent: resolvedUa,
      );
      if (_currentUri.host.isNotEmpty &&
          _currentUri.host.toLowerCase() != widget.uri.host.toLowerCase()) {
        await CloudflareCookieStore.save(
          _currentUri,
          toSave,
          userAgent: resolvedUa,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Widget _buildWebView(ThemeData theme) {
    if (!_envReady) {
      return const Center(child: CircularProgressIndicator());
    }
    return InAppWebView(
      webViewEnvironment: _webViewEnvironment,
      initialUrlRequest: URLRequest(url: WebUri(_verificationUri.toString())),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        thirdPartyCookiesEnabled: true,
        javaScriptCanOpenWindowsAutomatically: true,
        useShouldOverrideUrlLoading: false,
        preferredContentMode: DesktopFileActions.isDesktop
            ? UserPreferredContentMode.DESKTOP
            : UserPreferredContentMode.MOBILE,
        userAgent: _webViewInitialUserAgent,
      ),
      onWebViewCreated: (controller) {
        _controller = controller;
      },
      onUpdateVisitedHistory: (_, url, __) {
        final parsed = url != null ? Uri.tryParse(url.toString()) : null;
        if (parsed != null && parsed.host.isNotEmpty) {
          _currentUri = parsed;
        }
        unawaited(_refreshCookieState());
      },
      onLoadStop: (controller, url) async {
        _controller = controller;
        _pageLoaded = true;
        final parsed = url != null ? Uri.tryParse(url.toString()) : null;
        if (parsed != null && parsed.host.isNotEmpty) {
          _currentUri = parsed;
        }
        if (_detectedUserAgent == null) {
          unawaited(_resolveEffectiveUserAgent());
        }
        await _refreshCookieState();
      },
    );
  }

  Widget _buildBody(ThemeData theme, {required bool isDesktop}) {
    final cs = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, isDesktop ? 10 : 10, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(Icons.shield_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  T.cloudflareHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              if (isDesktop) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: T.desktopRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  onPressed: () => unawaited(_controller?.reload()),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _buildWebView(theme)),
        const Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: isDesktop
                ? Row(
                    children: [
                      if (_hasClearance)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle,
                                  size: 15, color: cs.primary),
                              const SizedBox(width: 6),
                              Text(
                                T.cloudflareDetected,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Spacer(),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(T.cancel),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: _checking ? null : _complete,
                        icon: _checking
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.verified_user_outlined,
                                size: 18),
                        label: Text(T.cloudflareComplete),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_hasClearance)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.check_circle,
                                  size: 14, color: cs.primary),
                              const SizedBox(width: 4),
                              Text(
                                T.cloudflareDetected,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _checking ? null : _complete,
                          icon: _checking
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.verified_user_outlined),
                          label: Text(T.cloudflareComplete),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = DesktopFileActions.isDesktop &&
        MediaQuery.sizeOf(context).width >= 760;

    if (isDesktop) {
      final cs = theme.colorScheme;
      return Dialog(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960, maxHeight: 700),
          child: Column(
            children: [
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                color: cs.surfaceContainerHigh,
                child: Row(
                  children: [
                    Icon(Icons.verified_user_outlined,
                        size: 18, color: cs.primary),
                    const SizedBox(width: 10),
                    Text(
                      T.cloudflareTitle,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _currentUri.host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: T.cancel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(child: _buildBody(theme, isDesktop: true)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(T.cloudflareTitle),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: T.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: T.desktopRefresh,
            onPressed: () => unawaited(_controller?.reload()),
          ),
        ],
      ),
      body: _buildBody(theme, isDesktop: false),
    );
  }
}
