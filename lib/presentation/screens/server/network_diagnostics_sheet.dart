// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/foundation/network/mirror_failover.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 镜像健康与网络诊断面板（纯手动触发只读 HEAD/GET，绝不自动后台联网）。
Future<void> showNetworkDiagnosticsSheet(
  BuildContext context,
  List<BooruServer> servers,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _NetworkDiagnosticsBody(servers: servers),
  );
}

class _NetworkDiagnosticsBody extends ConsumerStatefulWidget {
  const _NetworkDiagnosticsBody({required this.servers});

  final List<BooruServer> servers;

  @override
  ConsumerState<_NetworkDiagnosticsBody> createState() =>
      _NetworkDiagnosticsBodyState();
}

class _NetworkDiagnosticsBodyState
    extends ConsumerState<_NetworkDiagnosticsBody> {
  final Map<String, List<MirrorProbeResult>> _results =
      <String, List<MirrorProbeResult>>{};
  final Set<String> _probing = <String>{};

  Future<void> _probeServer(BooruServer server) async {
    if (_probing.contains(server.id)) return;
    setState(() => _probing.add(server.id));
    try {
      final list = await probeMirrors(
        primaryBaseUrl: server.baseUrl,
        mirrors: server.mirrorUrls,
      );
      if (mounted) {
        setState(() => _results[server.id] = list);
      }
    } finally {
      if (mounted) {
        setState(() => _probing.remove(server.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final sticky = MirrorFailoverCoordinator.shared.activeStickySnapshot();
    final cs = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Icon(Icons.network_check_outlined, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    T.mirrorDiagnosticsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    settings.dohEnabled ? 'DoH ON' : 'DoH OFF',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: widget.servers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final server = widget.servers[index];
                final activeSticky = sticky[server.id];
                final probeList = _results[server.id];
                final isProbing = _probing.contains(server.id);
                return Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    server.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    server.baseUrl,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (activeSticky != null)
                              TextButton(
                                onPressed: () {
                                  MirrorFailoverCoordinator.shared
                                      .clearServer(server.id);
                                  setState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(T.mirrorStickyCleared),
                                    ),
                                  );
                                },
                                child: Text(
                                  T.mirrorResetSticky,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            FilledButton.tonalIcon(
                              onPressed:
                                  isProbing ? null : () => _probeServer(server),
                              icon: isProbing
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.speed, size: 15),
                              label: Text(
                                T.mirrorRunProbe,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        if (server.mirrorUrls.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              T.mirrorNoMirrorsConfigured,
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        if (probeList != null) ...[
                          const SizedBox(height: 8),
                          for (final r in probeList)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Icon(
                                    r.reachable
                                        ? Icons.check_circle_outline
                                        : Icons.error_outline,
                                    size: 16,
                                    color:
                                        r.reachable ? Colors.green : cs.error,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${r.isPrimary ? '[${T.mirrorPrimaryBadge}] ' : ''}${r.baseUrl}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  if (activeSticky != null &&
                                      activeSticky.toLowerCase() ==
                                          r.baseUrl.toLowerCase())
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Text(
                                        T.mirrorActiveBadge,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: cs.primary,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    r.reachable
                                        ? '${r.statusCode ?? ''} · ${r.latencyMs ?? 0}ms'
                                        : T.dohBenchmarkFailed,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: r.reachable
                                          ? cs.onSurfaceVariant
                                          : cs.error,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
