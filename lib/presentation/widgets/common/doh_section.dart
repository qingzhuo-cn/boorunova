// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 所有 DoH 服务商共用一个选择器，自定义地址确认后才写入设置。
class DohSection extends ConsumerWidget {
  const DohSection({super.key});

  Future<void> _editCustom(BuildContext context, WidgetRef ref) async {
    final current = ref.read(settingsProvider).dohEndpoint;
    var draft =
        kDohPresets.any((preset) => preset.endpoint == current) ? '' : current;
    final form = GlobalKey<FormState>();
    void submit(BuildContext dialogContext) {
      if (form.currentState!.validate()) {
        Navigator.of(dialogContext).pop(draft.trim());
      }
    }

    final endpoint = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(T.dohCustom),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: draft,
            onChanged: (value) => draft = value,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: T.dohEndpointLabel,
              hintText: 'https://dns.example.com/dns-query',
              helperText: T.dohCustomHint,
              helperMaxLines: 3,
            ),
            validator: (value) {
              final uri = Uri.tryParse(value?.trim() ?? '');
              try {
                if (uri == null ||
                    uri.scheme != 'https' ||
                    uri.host.isEmpty ||
                    uri.userInfo.isNotEmpty ||
                    uri.hasFragment ||
                    uri.host.contains(RegExp(r'\s')) ||
                    (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
                  return T.dohEndpointInvalid;
                }
              } on FormatException {
                return T.dohEndpointInvalid;
              }
              return null;
            },
            onFieldSubmitted: (_) => submit(dialogContext),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () => submit(dialogContext),
            child: Text(T.save),
          ),
        ],
      ),
    );
    if (endpoint != null && context.mounted) {
      await ref.read(settingsProvider.notifier).setDohEndpoint(endpoint);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider.select(
      (settings) =>
          (enabled: settings.dohEnabled, endpoint: settings.dohEndpoint),
    ));
    final preset = kDohPresets
        .where(
          (preset) => preset.endpoint == settings.endpoint,
        )
        .firstOrNull;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.security_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
                child: Text(T.dohTitle,
                    style: Theme.of(context).textTheme.titleSmall)),
            Switch(
              value: settings.enabled,
              onChanged: ref.read(settingsProvider.notifier).setDohEnabled,
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 0, 8, 4),
            child: Text(T.dohSub,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 4, 8, 0),
            child: Text(
              T.dohDiagnosticNotice,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 4, 8, 0),
            child: Row(children: [
              Expanded(
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: T.dohProvider,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: preset?.id ?? 'custom',
                      isExpanded: true,
                      items: [
                        for (final option in kDohPresets)
                          DropdownMenuItem(
                              value: option.id, child: Text(option.label)),
                        DropdownMenuItem(
                            value: 'custom', child: Text(T.dohCustom)),
                      ],
                      onChanged: (value) {
                        if (value == 'custom') {
                          _editCustom(context, ref);
                        } else if (value != null) {
                          ref.read(settingsProvider.notifier).setDohEndpoint(
                                kDohPresets
                                    .firstWhere((preset) => preset.id == value)
                                    .endpoint,
                              );
                        }
                      },
                    ),
                  ),
                ),
              ),
              if (preset == null)
                IconButton(
                  tooltip: T.edit,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _editCustom(context, ref),
                ),
            ]),
          ),
          if (preset == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 4, 8, 0),
              child: Text(settings.endpoint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 4, 8, 0),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.network_check, size: 18),
                  label: Text(T.dohTest),
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) =>
                          DohTestDialog(endpoint: settings.endpoint)),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.speed_rounded, size: 18),
                  label: Text(T.dohBenchmark),
                  onPressed: () async {
                    final servers = ref.read(userServerRepoProvider).getAll();
                    final defaultHost = servers
                            .map((s) => Uri.tryParse(s.baseUrl)?.host ?? '')
                            .where((h) => h.isNotEmpty)
                            .firstOrNull ??
                        'example.com';
                    final selected = await showDialog<String>(
                      context: context,
                      builder: (_) => _DohBenchmarkDialog(
                        initialHost: defaultHost,
                      ),
                    );
                    if (selected != null && context.mounted) {
                      await ref
                          .read(settingsProvider.notifier)
                          .setDohEndpoint(selected);
                    }
                  },
                ),
                Text(T.dohChainHint,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          const Divider(height: 16),
        ],
      ),
    );
  }
}

/// 解析测试弹窗：输入域名，显示 IP 与耗时。
class DohTestDialog extends StatefulWidget {
  const DohTestDialog({super.key, required this.endpoint});

  final String endpoint;

  @override
  State<DohTestDialog> createState() => _DohTestDialogState();
}

class _DohTestDialogState extends State<DohTestDialog> {
  final TextEditingController _host = TextEditingController();
  bool _busy = false;
  String? _result;
  bool _failed = false;

  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final host = _host.text.trim();
    if (host.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _result = null;
      _failed = false;
    });
    final resolver = DohResolver(enabled: true, endpoint: widget.endpoint);
    DohResult? result;
    try {
      result = await resolver.probe(host);
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = result == null;
      _result = result == null
          ? null
          : '${result.address.address}  ·  ${result.elapsed.inMilliseconds} ms';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(T.dohTest),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _host,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(hintText: T.dohTestHint),
            onSubmitted: (_) => _run(),
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_result != null)
            Text('${T.dohTestResult}：$_result',
                style: const TextStyle(fontSize: 13)),
          if (_failed)
            Text(
              T.dohTestFailed,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(T.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _run,
          child: Text(T.dohTest),
        ),
      ],
    );
  }
}

/// DoH 预设服务商并发测速弹窗：展示各节点延迟，支持一键切换到最快可用节点。
class _DohBenchmarkDialog extends StatefulWidget {
  const _DohBenchmarkDialog({required this.initialHost});

  final String initialHost;

  @override
  State<_DohBenchmarkDialog> createState() => _DohBenchmarkDialogState();
}

class _DohBenchmarkDialogState extends State<_DohBenchmarkDialog> {
  late final TextEditingController _hostCtrl;
  bool _running = false;
  List<DohBenchmarkResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController(text: widget.initialHost);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_runBenchmark());
    });
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    super.dispose();
  }

  Future<void> _runBenchmark() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty || _running) return;
    setState(() {
      _running = true;
      _results = const [];
    });
    final list = await DohResolver.benchmarkPresets(testHost: host);
    if (!mounted) return;
    setState(() {
      _results = list;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fastest = _results.where((r) => r.ok).firstOrNull;
    return AlertDialog(
      title: Text(T.dohBenchmark),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _hostCtrl,
              decoration: InputDecoration(
                hintText: T.dohTestHint,
                isDense: true,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: _running ? null : _runBenchmark,
                ),
              ),
              onSubmitted: (_) => _runBenchmark(),
            ),
            const SizedBox(height: 12),
            if (_running) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(
                T.dohBenchmarkRunning,
                style: const TextStyle(fontSize: 12),
              ),
            ] else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  itemBuilder: (_, i) {
                    final r = _results[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.preset.label,
                          style: const TextStyle(fontSize: 13)),
                      trailing: Text(
                        r.ok && r.elapsed != null
                            ? '${r.elapsed!.inMilliseconds} ms'
                            : T.dohBenchmarkFailed,
                        style: TextStyle(
                          fontSize: 12,
                          color: r.ok
                              ? Colors.green
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
                      onTap: r.ok
                          ? () => Navigator.of(context).pop(r.preset.endpoint)
                          : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(T.cancel),
        ),
        if (fastest != null)
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(fastest.preset.endpoint),
            child: Text('${T.dohUseFastest} (${fastest.preset.label})'),
          ),
      ],
    );
  }
}
