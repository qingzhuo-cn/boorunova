// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:collection';

import 'package:boorunova/boorus/engine/site_presets.dart';

/// 本地诊断日志：只在内存里保留最近若干条错误，供用户**主动**导出分享。
///
/// 为什么不上报：应用的核心承诺是「数据不出设备」。此前 release 下的未捕获
/// 异常只走 debugPrint —— 用户看到白屏/闪退，开发者一无所知。折中方案是
/// 本地滚动记录 + 设置页「导出诊断」（用户主动通过系统分享面板发给我们），
/// 既不违反承诺，又让偶发崩溃可被定位。
class DiagnosticLog {
  DiagnosticLog._();

  /// 保留条数上限（环形）。日志是内存对象，无上限会在长会话里一直涨。
  static const int maxEntries = 50;

  static final Queue<_Entry> _entries = Queue<_Entry>();

  static final RegExp _sensitiveQueryParam = RegExp(
    r'([?&](?:api_key|password|password_hash|token|access_token|auth|secret|user_id|login)=)([^&\s]+)',
    caseSensitive: false,
  );
  static final RegExp _sensitiveHeader = RegExp(
    r'((?:authorization|cookie|set-cookie|x-api-key)\s*:\s*)([^\r\n]+)',
    caseSensitive: false,
  );
  static final RegExp _sensitiveCookieValue = RegExp(
    r'((?:cf_clearance|__cf_bm|session_?id|auth_?token)=)([^;\s,]+)',
    caseSensitive: false,
  );

  static final RegExp _urlWithHost = RegExp(
    r'(https?://)([a-zA-Z0-9.-]+\.[a-zA-Z]{2,})(:\d+)?',
    caseSensitive: false,
  );

  static final Set<String> _safeExportHosts = <String>{
    for (final p in kSitePresets)
      if (Uri.tryParse(p.baseUrl)?.host.isNotEmpty ?? false)
        Uri.parse(p.baseUrl).host.toLowerCase(),
    'github.com',
    'api.github.com',
    'dns.google',
    'cloudflare-dns.com',
    '1.1.1.1',
    'saucenao.com',
    'iqdb.org',
    'api.trace.moe',
  };

  /// 脱敏诊断文本中的敏感凭据与 Cookie，防止导出日志时泄露 API Key 等机密。
  static String redact(String text) => text
      .replaceAllMapped(_sensitiveQueryParam, (m) => '${m.group(1)}[REDACTED]')
      .replaceAllMapped(_sensitiveHeader, (m) => '${m.group(1)}[REDACTED]')
      .replaceAllMapped(_sensitiveCookieValue, (m) => '${m.group(1)}[REDACTED]');

  /// 导出给公开 Issue 前脱敏非预设第三方站点域名，保护用户隐私并避免无关域名污染仓库。
  static String redactThirdPartyHosts(String text) =>
      text.replaceAllMapped(_urlWithHost, (m) {
        final scheme = m.group(1) ?? 'https://';
        final host = (m.group(2) ?? '').toLowerCase();
        final port = m.group(3) ?? '';
        if (_safeExportHosts.contains(host) ||
            host == 'localhost' ||
            host.endsWith('.local')) {
          return '$scheme$host$port';
        }
        return '$scheme[custom-host]$port';
      });

  static void record(Object error, [StackTrace? stackTrace]) {
    final now = DateTime.now();
    final buffer = StringBuffer('[${now.toIso8601String()}] ${redact('$error')}');
    if (stackTrace != null) {
      // 栈只留前若干行：完整栈对定位足够了，太长反而没人看
      final lines = stackTrace.toString().split('\n');
      buffer.write('\n  ${redact(lines.take(12).join('\n  '))}');
    }
    _entries.addLast(_Entry(now, buffer.toString()));
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
  }

  /// 已记录的条数。
  static int get length => _entries.length;

  static bool get isEmpty => _entries.isEmpty;

  /// 导出为可直接贴进 issue 的文本（最新在后）。
  static String export() {
    if (_entries.isEmpty) return '';
    final buffer = StringBuffer('BooruNova diagnostics\n');
    buffer.writeln('entries: ${_entries.length}');
    buffer.writeln('-' * 40);
    for (final entry in _entries) {
      buffer.writeln(redactThirdPartyHosts(entry.text));
    }
    return buffer.toString();
  }

  /// 导出文件名（时间戳避免多次导出互相覆盖）。
  static String exportFileName() =>
      'boorunova_diagnostics_${DateTime.now().millisecondsSinceEpoch}.txt';

  static void clear() => _entries.clear();
}

class _Entry {
  _Entry(this.at, this.text);
  final DateTime at;
  final String text;
}
