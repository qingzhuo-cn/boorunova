// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/registry.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

class ServerScanPage extends ConsumerStatefulWidget {
  const ServerScanPage({super.key, this.initialUrl = ''});

  final String initialUrl;

  @override
  ConsumerState<ServerScanPage> createState() => _ServerScanPageState();
}

class _ServerScanPageState extends ConsumerState<ServerScanPage> {
  final _urlController = TextEditingController();
  final _logs = <_LogEntry>[];
  bool _scanning = false;
  bool _done = false;
  bool _cancelRequested = false;
  BooruType? _result;
  bool _requiresApiKey = false;

  @override
  void initState() {
    super.initState();
    _urlController.text = widget.initialUrl;
    if (widget.initialUrl.isNotEmpty) {
      Future.microtask(_startScan);
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _startScan() async {
    if (_scanning) return;

    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      _addLog(T.probeInputHint, LogType.info);
      return;
    }

    final url = BooruRegistry.normalizeRootBaseUrl(raw);
    if (url.isNotEmpty && url != raw) {
      _urlController.text = url;
    }

    setState(() {
      _scanning = true;
      _done = false;
      _result = null;
      _requiresApiKey = false;
      _cancelRequested = false;
      _logs.clear();
    });

    final registry = ref.read(booruRegistryProvider);
    _addLog('> scan start: $url', LogType.header);
    if (url != raw) {
      _addLog('> normalized root origin from pasted URL', LogType.info);
    }
    _addLog('> probing compatible protocols concurrently ...', LogType.info);

    try {
      final outcome = await registry.probeDetailed(url);
      if (!mounted) return;
      if (_cancelRequested) {
        _addLog('> scan cancelled', LogType.info);
        setState(() {
          _scanning = false;
          _done = true;
        });
        return;
      }
      if (outcome != null) {
        final engineName =
            registry.get(outcome.type)?.booru.name ?? outcome.type.name;
        _addLog('✓ ${outcome.type.name} matched! ($engineName)', LogType.success);
        if (outcome.requiresApiKey) {
          _addLog('! ${T.dapiAuthRequiredBanner}', LogType.header);
        }
        setState(() {
          _result = outcome.type;
          _requiresApiKey = outcome.requiresApiKey;
          _scanning = false;
          _done = true;
        });
        return;
      }
    } catch (e) {
      if (!mounted) return;
      _addLog('  probe error - $e', LogType.fail);
    }

    if (!mounted) return;
    _addLog('> scan done: no match found', LogType.fail);
    setState(() {
      _scanning = false;
      _done = true;
    });
  }

  void _addLog(String msg, LogType type) {
    if (mounted) {
      _logs.add(_LogEntry(msg, type));
      setState(() {});
    }
  }

  /// 从剪贴板取地址：可能是一整段文本，取第一条非空行里的 http(s) 地址。
  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    String candidate = '';
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final start = trimmed.indexOf('http');
      if (start >= 0) {
        candidate = trimmed.substring(start).trim();
        break;
      }
    }
    if (candidate.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(T.pasteFailed)));
      return;
    }
    if (!mounted) return;
    setState(() {
      _urlController.text = candidate;
    });
  }

  @override
  Widget build(BuildContext context) {
    final first = _logs.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(T.scanTitle),
        leading: _scanning
            ? null
            : IconButton(
                icon: const Icon(Icons.close),
                tooltip: T.scanClose,
                onPressed: () => context.pop(),
              ),
      ),
      body: Column(
        children: [
          if (_scanning)
            const LinearProgressIndicator(),
          if (first && !_scanning)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(T.scanIdleHint,
                    style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant)),
              ),
            ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0A0A0A),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: _logs.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 1),
                  child: Text(
                    e.text,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.5,
                      color: e.type == LogType.success
                          ? Colors.greenAccent
                          : e.type == LogType.fail
                              ? Colors.red.shade300
                              : e.type == LogType.header
                                  ? Colors.cyanAccent
                                  : Colors.grey.shade400,
                    ),
                  ),
                )).toList(),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlController,
                      decoration: InputDecoration(
                        labelText: T.serverUrl,
                        hintText: T.serverUrlHint,
                        border: const OutlineInputBorder(),
                        isDense: true,
                        // 探测经常是「在别处看到站点地址」的场景：允许直接
                        // 从剪贴板粘进来，不用手打。
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.content_paste, size: 18),
                          tooltip: T.pasteUrl,
                          onPressed: _scanning ? null : _pasteFromClipboard,
                        ),
                      ),
                      keyboardType: TextInputType.url,
                      enabled: !_scanning,
                      onSubmitted: (_) => _startScan(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (_scanning)
                    OutlinedButton(
                      // 只置取消标志，不在这里把 _scanning 置回 false：
                      // 置回后「探测」按钮马上又可选，而上一轮循环可能还卡在
                      // 某个引擎 15s 的超时里 —— 两个扫描就并发跑起来了。
                      // 循环在下一轮开头看到标志后退出，由末尾统一收尾并恢复按钮。
                      // 按下后按钮置灰，直观表示「正在停」；循环退出时
                      // 末尾的 setState 会把它换回可点的「探测」。
                      onPressed: _cancelRequested
                          ? null
                          : () {
                              _cancelRequested = true;
                              _addLog('> cancelling ...', LogType.info);
                            },
                      child: Text(T.scanCancel),
                    )
                  else if (_done && _result != null)
                    FilledButton.icon(
                      onPressed: () {
                        final url = _urlController.text.trim();
                        context.pushReplacement('/servers/editor', extra: {
                          'initialUrl': url,
                          'initialType': _result,
                        });
                      },
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text(T.scanContinue),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _startScan,
                      icon: const Icon(Icons.search, size: 18),
                      label: Text(T.scanStart),
                    ),
                ],
              ),
            ),
          ),
          if (_done && !_scanning && _result != null && _requiresApiKey)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        T.dapiAuthRequiredBanner,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onTertiaryContainer,
                            ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.vpn_key_outlined, size: 16),
                        label: Text(T.dapiOpenKeyPage),
                        onPressed: () {
                          final root = BooruRegistry.normalizeRootBaseUrl(
                            _urlController.text,
                          );
                          final uri = Uri.tryParse(
                            '$root/index.php?page=account&s=options',
                          );
                          if (uri != null) {
                            launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_done && !_scanning && _result == null)
            SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: TextButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(T.manualAdd),
                    onPressed: () => context.pushReplacement('/servers/editor',
                        extra: {
                          'initialUrl': _urlController.text.trim(),
                        }),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum LogType { info, success, fail, header }

class _LogEntry {
  _LogEntry(this.text, this.type);
  final String text;
  final LogType type;
}
