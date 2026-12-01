// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 透明网络连通性与 DoH 边界提示卡（可选附带「付费前一键实测已配站点连通性」按钮）。
class NetworkConnectivityNoticeCard extends ConsumerStatefulWidget {
  const NetworkConnectivityNoticeCard({
    super.key,
    this.showPrecheckButton = true,
  });

  final bool showPrecheckButton;

  @override
  ConsumerState<NetworkConnectivityNoticeCard> createState() =>
      _NetworkConnectivityNoticeCardState();
}

class _NetworkConnectivityNoticeCardState
    extends ConsumerState<NetworkConnectivityNoticeCard> {
  bool _testing = false;
  int? _okCount;
  int? _totalCount;

  Future<void> _runConnectivityTest() async {
    if (_testing) return;
    final servers = ref.read(userServerRepoProvider).getAll();
    if (servers.isEmpty) {
      setState(() {
        _okCount = 0;
        _totalCount = 0;
      });
      return;
    }

    setState(() {
      _testing = true;
      _okCount = null;
      _totalCount = servers.length;
    });

    var ok = 0;
    final sample = servers.take(6).toList();
    final dio = DioFactory.createProbe();
    try {
      await Future.wait(sample.map((server) async {
        try {
          final resp = await dio.get<dynamic>(
            server.baseUrl,
            options: Options(
              receiveTimeout: const Duration(seconds: 6),
              sendTimeout: const Duration(seconds: 6),
              validateStatus: (code) => code != null && code < 500,
              headers: <String, dynamic>{
                'User-Agent': DioFactory.resolveUserAgentForEngine(
                  server.type,
                  server.preferences,
                ),
              },
            ),
          );
          if ((resp.statusCode ?? 500) < 500) ok++;
        } catch (_) {}
      }));
    } finally {
      dio.close(force: true);
    }

    if (!mounted) return;
    setState(() {
      _testing = false;
      _okCount = ok;
      _totalCount = sample.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasResult = _okCount != null && _totalCount != null && _totalCount! > 0;
    final passed = hasResult && _okCount! > 0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: scheme.surfaceContainerHighest.withOpacity(0.55),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.public_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    T.networkBoundaryNoticeTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              T.networkBoundaryNoticeBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            if (widget.showPrecheckButton) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _testing ? null : _runConnectivityTest,
                  icon: _testing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.bolt_outlined, size: 18),
                  label: Text(T.networkPrecheckButton),
                ),
              ),
              if (hasResult) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      passed
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      size: 16,
                      color: passed ? Colors.green.shade700 : scheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        passed
                            ? T.networkPrecheckPass(_okCount!, _totalCount!)
                            : T.networkPrecheckFail(_totalCount!),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: passed ? Colors.green.shade700 : scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
