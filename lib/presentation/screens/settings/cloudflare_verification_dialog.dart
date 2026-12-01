// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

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

  /// 与本次 WebView 会话绑定的 User-Agent（默认使用移动端 Chrome UA）。
  final String? customUserAgent;

  @override
  State<CloudflareVerificationDialog> createState() =>
      _CloudflareVerificationDialogState();
}

class _CloudflareVerificationDialogState
    extends State<CloudflareVerificationDialog> {
  bool _checking = false;
  bool _hasClearance = false;

  String get _effectiveUserAgent {
    final custom = widget.customUserAgent?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return DioFactory.browserUserAgent;
  }

  /// 验证页加载站点根路径：直接加载 API URL 只会看到 JSON/挑战，
  /// 用户无法完成浏览器式的人机验证。
  Uri get _verificationUri =>
      widget.uri.replace(path: '/', query: null, fragment: null);

  Future<void> _refreshCookieState() async {
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(_verificationUri.toString()),
      );
      if (!mounted) return;
      setState(() {
        _hasClearance = widget.captureAllCookies
            ? cookies.isNotEmpty
            : cookies.any((c) => c.name == 'cf_clearance');
      });
    } catch (_) {}
  }

  Future<void> _complete() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(_verificationUri.toString()),
      );
      final map = <String, String>{};
      for (final cookie in cookies) {
        final name = cookie.name;
        final value = cookie.value?.toString() ?? '';
        if (name.isEmpty || value.isEmpty) continue;
        if (widget.captureAllCookies ||
            CloudflareCookieStore.isCloudflareCookieName(name)) {
          map[name] = value;
        }
      }
      final valid =
          widget.captureAllCookies ? map.isNotEmpty : map.containsKey('cf_clearance');
      if (!valid) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.cloudflareNoCookie)),
        );
        return;
      }
      await CloudflareCookieStore.save(
        widget.uri,
        map,
        userAgent: _effectiveUserAgent,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(T.cloudflareTitle),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: T.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    T.cloudflareHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest:
                  URLRequest(url: WebUri(_verificationUri.toString())),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
                useShouldOverrideUrlLoading: false,
                // cf_clearance 与 UA 绑定：必须和 Dio 请求使用同一个 UA，
                // 否则验证通过后 API 仍然会判定 cookie 无效。
                userAgent: _effectiveUserAgent,
              ),
              onLoadStop: (_, __) => _refreshCookieState(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_hasClearance)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle,
                              size: 14, color: theme.colorScheme.primary),
                          const SizedBox(width: 4),
                          Text(T.cloudflareDetected,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                              )),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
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
      ),
    );
  }
}
