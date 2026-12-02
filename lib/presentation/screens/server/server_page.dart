// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/server_pins_repo.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/server_health.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/screens/server/booru_site_template.dart';
import 'package:boorunova/presentation/screens/server/network_diagnostics_sheet.dart';
import 'package:boorunova/presentation/screens/server/server_grouping.dart';
import 'package:boorunova/presentation/screens/server/server_health_summary.dart';
import 'package:boorunova/presentation/screens/server/source_pack_sheet.dart';
import 'package:boorunova/presentation/screens/settings/cloudflare_verification_dialog.dart';
import 'package:boorunova/presentation/widgets/common/incoming_intent_coordinator.dart';
import 'package:boorunova/presentation/widgets/common/server_favicon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class ServerPage extends ConsumerStatefulWidget {
  const ServerPage({super.key});

  @override
  ConsumerState<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends ConsumerState<ServerPage> {
  static final Set<String> _promptedClipboardCodes = <String>{};

  bool _reorderMode = false;

  /// 站点搜索：站点多了以后按名称/域名过滤（不进 ⚙ 也要能一眼找到）。
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();

  /// 折叠的引擎家族（内存态：分组是浏览辅助，不写设置）。
  final Set<BooruType> _collapsedFamilies = <BooruType>{};

  bool _selectionMode = false;
  final Set<String> _selectedServers = <String>{};
  String? _clipboardDetectedCode;
  int _clipboardNewCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_consumePendingImport()) {
        _probeClipboardCode();
      }
    });
  }

  bool _consumePendingImport() {
    if (!mounted) return false;
    final pending = ref.read(pendingSourcePackImportProvider);
    if (pending == null || pending.trim().isEmpty) return false;
    ref.read(pendingSourcePackImportProvider.notifier).state = null;
    final servers = ref.read(userServerRepoProvider).getAll();
    showSourcePackSheet(context, servers, initialRawInput: pending);
    return true;
  }

  Future<void> _probeClipboardCode() async {
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      final code = SourcePackCodec.extractShareCode(text);
      if (code == null || !_promptedClipboardCodes.add(code)) return;
      final pack = SourcePackCodec.decode(code);
      if (!mounted) return;
      final existing = ref
          .read(userServerRepoProvider)
          .getAll()
          .map((s) => _normUrl(s.baseUrl))
          .toSet();
      final newCount = pack.entries
          .where((e) => !existing.contains(_normUrl(e.baseUrl)))
          .length;
      if (newCount > 0) {
        setState(() {
          _clipboardDetectedCode = code;
          _clipboardNewCount = newCount;
        });
      }
    } catch (_) {}
  }

  Future<void> _acceptClipboardPack() async {
    final code = _clipboardDetectedCode;
    if (code == null) return;
    setState(() => _clipboardDetectedCode = null);
    if (!mounted) return;
    final servers = ref.read(userServerRepoProvider).getAll();
    await showSourcePackSheet(context, servers, initialRawInput: code);
  }

  Future<void> _pasteQuickImport(List<BooruServer> servers) async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim();
    if (!mounted) return;
    await showSourcePackSheet(
      context,
      servers,
      initialRawInput: (text != null && text.isNotEmpty) ? text : null,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(pendingSourcePackImportProvider, (_, next) {
      if (next == null || next.trim().isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _consumePendingImport();
      });
    });
    final repo = ref.watch(userServerRepoProvider);
    final servers = repo.getAll();
    final theme = Theme.of(context);
    final health = ref.watch(serverHealthProvider);
    final healthSummary = summarizeServerHealth(servers, health);
    final query = _searchController.text.trim().toLowerCase();
    final pins = ref.watch(serverPinsRepoProvider).ids;
    final defaultServerId =
        ref.watch(settingsProvider.select((s) => s.defaultServerId));
    // 置顶排前面（组内保持原有排序）；搜索时同样适用。
    final ordered = [
      ...servers.where((s) => pins.contains(s.id)),
      ...servers.where((s) => !pins.contains(s.id)),
    ];
    final visible = query.isEmpty
        ? ordered
        : ordered
            .where((s) =>
                s.name.toLowerCase().contains(query) ||
                s.baseUrl.toLowerCase().contains(query) ||
                s.type.name.toLowerCase().contains(query))
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? Text('${_selectedServers.length} ${T.selected}')
            : _searching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: T.searchHint,
                      border: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : Text(T.servers),
        actions: _selectionMode
            ? [
                IconButton(
                  icon: const Icon(Icons.select_all),
                  tooltip: T.selectAll,
                  onPressed: () => setState(() {
                    _selectedServers.addAll(visible.map((s) => s.id));
                  }),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: T.deleteSelected,
                  onPressed: _selectedServers.isEmpty
                      ? null
                      : () => _deleteSelected(context, ref, servers),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: T.cancel,
                  onPressed: _exitSelection,
                ),
              ]
            : [
                if (!_searching && servers.length >= 2)
                  IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: T.searchAction,
                    onPressed: () => setState(() => _searching = true),
                  ),
                if (_searching)
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: T.cancel,
                    onPressed: () => setState(() {
                      _searching = false;
                      _searchController.clear();
                    }),
                  ),
                // 一次检查全部站点（OPT §5.4 健康面板）
                IconButton(
                  icon: const Icon(Icons.content_paste_go_outlined),
                  tooltip: T.serverPasteQuickAction,
                  onPressed: () => _pasteQuickImport(servers),
                ),
                IconButton(
                  icon: const Icon(Icons.hub_outlined),
                  tooltip: T.sourcePackTitle,
                  onPressed: () => showSourcePackSheet(context, servers),
                ),
                IconButton(
                  icon: const Icon(Icons.monitor_heart_outlined),
                  tooltip: T.checkAllServers,
                  onPressed: servers.isEmpty
                      ? null
                      : () => ref
                          .read(serverHealthProvider.notifier)
                          .checkAll(servers),
                ),
                if (servers.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.network_check_outlined),
                    tooltip: T.mirrorDiagnosticsTitle,
                    onPressed: () =>
                        showNetworkDiagnosticsSheet(context, servers),
                  ),
                if (servers.length >= 2 && !_reorderMode)
                  IconButton(
                    icon: const Icon(Icons.checklist),
                    tooltip: T.actionSelect,
                    onPressed: () => setState(() => _selectionMode = true),
                  ),
                if (servers.length >= 2)
                  IconButton(
                    icon: Icon(_reorderMode
                        ? Icons.check
                        : Icons.format_list_numbered),
                    tooltip: _reorderMode ? T.done : T.reorder,
                    onPressed: () => setState(() {
                      _reorderMode = !_reorderMode;
                      if (_reorderMode) {
                        _selectionMode = false;
                        _selectedServers.clear();
                      }
                    }),
                  ),
              ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'custom_server',
        onPressed: () {
          context.push('/servers/scan');
        },
        child: const Icon(Icons.add),
      ),
      body: _reorderMode && servers.length >= 2 && !_searching
          ? ReorderableListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (var i = 0; i < servers.length; i++)
                  _ServerTile(
                    key: ValueKey(servers[i].id),
                    pinned: pins.contains(servers[i].id),
                    isDefault: servers[i].id == defaultServerId,
                    onTogglePin: () => _togglePin(ref, servers[i]),
                    onToggleDefault: () => _toggleDefault(
                        ref, servers[i], servers[i].id == defaultServerId),
                    onCopyInfo: () => _copyServerInfo(context, servers[i]),
                    dragHandle: true,
                    server: servers[i],
                    onSwitch: () => _switchTo(context, ref, servers[i]),
                    onEdit: () => _editServer(servers[i]),
                    onDelete: () => _delete(context, ref, servers[i]),
                    onPreferences: () => context.push('/servers/preferences',
                        extra: {'serverId': servers[i].id}),
                    health: health[servers[i].id],
                    onCheckHealth: () => ref
                        .read(serverHealthProvider.notifier)
                        .check(servers[i]),
                  ),
              ],
              onReorder: (oldIndex, newIndex) async {
                await ref
                    .read(userServerRepoProvider)
                    .reorder(oldIndex, newIndex);
                if (!mounted) return;
                ref.invalidate(userServerRepoProvider);
              },
            )
          : ListView(
              key: ValueKey('server_list_${servers.length}'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (_clipboardDetectedCode != null)
                  Card(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    color: theme.colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              T.sourcePackClipboardDetected(_clipboardNewCount),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _acceptClipboardPack,
                            child: Text(T.sourcePackImportNow),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(
                                () => _clipboardDetectedCode = null),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (query.isEmpty && healthSummary.hasData)
                  _HealthSummaryCard(
                    summary: healthSummary,
                    onCheckAll: () => ref
                        .read(serverHealthProvider.notifier)
                        .checkAll(servers),
                    onTap: () => _showHealthDetail(context, servers),
                  ),
                if (visible.isEmpty && query.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(child: Text(T.noServerMatch)),
                  ),
                if (visible.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      servers.length >= 2
                          ? '${T.myServers} · ${T.reorder}'
                          : T.myServers,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: theme.colorScheme.primary),
                    ),
                  ),
                  for (final family in groupServersByFamily(visible)) ...[
                    _FamilyHeader(
                      key: ValueKey('family_${family.type.value}'),
                      label: BooruSiteTemplate.findByType(family.type)?.name ??
                          family.type.value,
                      count: family.servers.length,
                      collapsed: _collapsedFamilies.contains(family.type),
                      onTap: () => setState(() {
                        if (!_collapsedFamilies.remove(family.type)) {
                          _collapsedFamilies.add(family.type);
                        }
                      }),
                    ),
                    if (!_collapsedFamilies.contains(family.type))
                      for (final s in family.servers)
                        _ServerTile(
                          server: s,
                          pinned: pins.contains(s.id),
                          isDefault: s.id == defaultServerId,
                          selectionMode: _selectionMode,
                          selected: _selectedServers.contains(s.id),
                          onSelectionToggle: () => _toggleSelection(s.id),
                          onLongPress: () => _enterSelection(s.id),
                          onTogglePin: () => _togglePin(ref, s),
                          onToggleDefault: () =>
                              _toggleDefault(ref, s, s.id == defaultServerId),
                          onCopyInfo: () => _copyServerInfo(context, s),
                          onSwitch: () => _switchTo(context, ref, s),
                          onEdit: () => _editServer(s),
                          onDelete: () => _delete(context, ref, s),
                          onPreferences: () => context.push(
                              '/servers/preferences',
                              extra: {'serverId': s.id}),
                          health: health[s.id],
                          onCheckHealth: () =>
                              ref.read(serverHealthProvider.notifier).check(s),
                        ),
                  ],
                  const Divider(height: 32),
                  const SizedBox(height: 16),
                ] else
                  const SizedBox(height: 8),
                // 搜索时只显示匹配结果，模板区会干扰判断。
                if (query.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      T.popularSites,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: theme.colorScheme.primary),
                    ),
                  ),
                  ...BooruSiteTemplate.all.map((t) {
                    // 按**规范化 baseUrl** 判定，而不是引擎 type：
                    // gelbooruV2 家族有 5 个模板、moebooru 有 2 个，按 type 判会
                    // 让「添加 Gelbooru 后其余镜像站全显示已添加」，点下去还只会
                    // 编辑 Gelbooru 那一个。
                    final normalized = _normUrl(t.baseUrl);
                    final matches = servers
                        .where((s) => _normUrl(s.baseUrl) == normalized)
                        .toList();
                    return _TemplateTile(
                      key: ValueKey('tpl_${t.baseUrl}'),
                      template: t,
                      added: matches.isNotEmpty,
                      // 主入口永远是「新增」：同引擎的镜像站本来就应该能各自添加
                      onTap: () => context
                          .push('/servers/editor', extra: {'template': t}),
                      // 次入口只在确实存在同一个 URL 的服务器时出现（精确匹配）
                      onEditExisting: matches.isEmpty
                          ? null
                          : () => _editServer(matches.first),
                    );
                  }),
                ],
              ],
            ),
    );
  }

  void _editServer(BooruServer server) {
    context.push('/servers/editor', extra: {'serverId': server.id});
  }

  /// 点整行 = 切到该站：把请求交给首页（它持有活动站点与仓库缓存），
  /// 然后回到首页。此前整行点击没有任何反应，编辑还要先进 ⋮。
  Future<void> _togglePin(WidgetRef ref, BooruServer server) async {
    await ref.read(serverPinsRepoProvider).toggle(server.id);
    if (!mounted) return;
    ref.invalidate(serverPinsRepoProvider);
  }

  Future<void> _toggleDefault(
    WidgetRef ref,
    BooruServer server,
    bool isDefault,
  ) async {
    await ref
        .read(settingsProvider.notifier)
        .setDefaultServerId(isDefault ? null : server.id);
  }

  /// 复制站点名称与地址（不包含任何登录凭据 / API Key）。
  void _copyServerInfo(BuildContext context, BooruServer server) {
    Clipboard.setData(
      ClipboardData(text: '${server.name}\n${server.baseUrl}'),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.serverInfoCopied)),
    );
  }

  void _showHealthDetail(BuildContext context, List<BooruServer> servers) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _HealthDetailSheet(servers: servers),
    );
  }

  void _enterSelection(String id) {
    setState(() {
      _selectionMode = true;
      _selectedServers.add(id);
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selectedServers.add(id)) _selectedServers.remove(id);
      if (_selectedServers.isEmpty) _selectionMode = false;
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedServers.clear();
    });
  }

  Future<void> _deleteSelected(
    BuildContext context,
    WidgetRef ref,
    List<BooruServer> servers,
  ) async {
    final selected = servers
        .where((s) => _selectedServers.contains(s.id))
        .toList(growable: false);
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.deleteSelected),
        content: Text(T.deleteServersConfirm(selected.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(T.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(userServerRepoProvider);
    final currentDefault = ref.read(settingsProvider).defaultServerId;
    for (final server in selected) {
      await repo.delete(server.id);
      if (currentDefault == server.id) {
        await ref.read(settingsProvider.notifier).setDefaultServerId(null);
      }
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userServerRepoProvider);
    setState(() {
      _selectionMode = false;
      _selectedServers.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.serversDeleted)),
    );
  }

  void _switchTo(BuildContext context, WidgetRef ref, BooruServer server) {
    ref.read(pendingServerSwitchProvider.notifier).state = server.id;
    context.go('/');
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, BooruServer server) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.removeServer),
        content: Text('${T.deleteConfirm}${server.name}${T.deleteConfirmEnd}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(T.delete),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await ref.read(userServerRepoProvider).delete(server.id);
      if (ref.read(settingsProvider).defaultServerId == server.id) {
        await ref.read(settingsProvider.notifier).setDefaultServerId(null);
      }
      if (!mounted) return;
      ref.invalidate(userServerRepoProvider);
    }
  }
}

/// 引擎家族分组头：点整行折叠/展开。
class _FamilyHeader extends StatelessWidget {
  const _FamilyHeader({
    super.key,
    required this.label,
    required this.count,
    required this.collapsed,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(
          children: [
            Icon(
              collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: scheme.primary,
                    ),
              ),
            ),
            Text(
              '$count',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 站点健康概览卡片：只在至少一次检查后出现，避免占满首屏。
class _HealthSummaryCard extends StatelessWidget {
  const _HealthSummaryCard({
    required this.summary,
    required this.onCheckAll,
    required this.onTap,
  });

  final ServerHealthSummary summary;
  final VoidCallback onCheckAll;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <(Color, String, int)>[
      (Colors.green, T.healthOk, summary.healthy),
      (Colors.orange, T.healthSlow, summary.slow),
      (Colors.red, T.healthRejected, summary.rejected),
      (Colors.red, T.healthError, summary.error),
      (Colors.red, T.healthUnreachable, summary.unreachable),
      if (summary.checking > 0)
        (scheme.primary, T.healthChecking, summary.checking),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        color: scheme.surfaceContainerHighest.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Icon(Icons.monitor_heart_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      for (final (color, label, count) in items)
                        if (count > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Text('$label $count',
                                  style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: onCheckAll,
                  child: Text(T.checkAllServers,
                      style: const TextStyle(fontSize: 12)),
                ),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 健康详情：按严重程度列出所有站点，支持逐站重查/全部重查。
class _HealthDetailSheet extends ConsumerWidget {
  const _HealthDetailSheet({required this.servers});

  final List<BooruServer> servers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = ref.watch(serverHealthProvider);
    final ordered = sortedServersByHealth(servers, health);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Icon(Icons.monitor_heart_outlined,
                  size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(T.healthDetail,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(serverHealthProvider.notifier).checkAll(servers),
                child: Text(T.checkAllServers),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: ordered.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final server = ordered[index];
              final item = health[server.id];
              final (color, label) = _healthStyle(
                item?.status ?? ServerHealthStatus.unknown,
                scheme,
              );
              final detail = item?.latencyMs == null
                  ? label
                  : '$label · ${item!.latencyMs} ms';
              final serverUri = Uri.tryParse(server.baseUrl);
              final cfStatus = serverUri != null
                  ? CloudflareCookieStore.statusFor(serverUri)
                  : CloudflareClearanceStatus.none;
              final cfBadge = switch (cfStatus.state) {
                CloudflareClearanceState.valid => T.cloudflareStatusValid,
                CloudflareClearanceState.expiringSoon =>
                  T.cloudflareStatusExpiring,
                CloudflareClearanceState.none => null,
              };
              final showVerify = serverUri != null &&
                  (item?.status == ServerHealthStatus.rejected ||
                      cfStatus.state == CloudflareClearanceState.expiringSoon);
              return ListTile(
                leading:
                    ServerFavicon(baseUrl: server.baseUrl, type: server.type),
                title: Text(server.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration:
                          BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        cfBadge == null ? detail : '$detail · $cfBadge',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showVerify)
                      TextButton(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) =>
                                CloudflareVerificationDialog(uri: serverUri),
                          );
                          if (ok ?? false) {
                            CloudflareChallengeBus.notifyVerified(serverUri);
                            await ref
                                .read(serverHealthProvider.notifier)
                                .check(server);
                          }
                        },
                        child: Text(T.cloudflareVerifyAction),
                      ),
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 18),
                      tooltip: T.retry,
                      onPressed: () =>
                          ref.read(serverHealthProvider.notifier).check(server),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  (Color, String) _healthStyle(ServerHealthStatus status, ColorScheme scheme) =>
      switch (status) {
        ServerHealthStatus.ok => (Colors.green, T.healthOk),
        ServerHealthStatus.slow => (Colors.orange, T.healthSlow),
        ServerHealthStatus.rejected => (Colors.red, T.healthRejected),
        ServerHealthStatus.error => (Colors.red, T.healthError),
        ServerHealthStatus.unreachable => (Colors.red, T.healthUnreachable),
        ServerHealthStatus.checking => (scheme.primary, T.healthChecking),
        ServerHealthStatus.unknown => (scheme.outline, T.healthUnknown),
      };
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({
    super.key,
    this.dragHandle = false,
    this.selectionMode = false,
    this.selected = false,
    this.isDefault = false,
    this.onSelectionToggle,
    this.onLongPress,
    this.onToggleDefault,
    this.onCopyInfo,
    required this.server,
    required this.pinned,
    required this.onTogglePin,
    required this.onSwitch,
    required this.onEdit,
    required this.onDelete,
    required this.onPreferences,
    required this.health,
    required this.onCheckHealth,
  });

  final bool dragHandle;
  final bool selectionMode;
  final bool selected;
  final bool isDefault;
  final VoidCallback? onSelectionToggle;
  final VoidCallback? onLongPress;
  final VoidCallback? onToggleDefault;
  final VoidCallback? onCopyInfo;
  final BooruServer server;
  final bool pinned;
  final VoidCallback onTogglePin;
  final VoidCallback onSwitch;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// 站点级偏好入口（§6.4）。放二级菜单第一项：既不挤掉「编辑」，也不必
  /// 让用户为改一个画质先点进编辑页。
  final VoidCallback onPreferences;

  /// 最近一次健康检查结果（null = 还没查过）。
  final ServerHealth? health;

  /// 点健康指示器时重查这一个站点。
  final VoidCallback onCheckHealth;

  /// 站点偏好摘要：只显示「改过默认值」的项，避免每条都一样。
  String _prefsSummary(BooruServer server) {
    final parts = <String>[];
    final p = server.preferences;
    final rating = p.visibleRating;
    if (rating != null && rating.isNotEmpty) {
      parts.add('${T.ratingLabel} ${rating.toUpperCase()}');
    }
    if (p.previewQuality != null) {
      parts.add('${T.previewLabel} ${p.previewQuality}');
    }
    if (p.downloadSubdir.isNotEmpty) {
      parts.add(p.downloadSubdir);
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      onLongPress: onLongPress,
      leading: selectionMode
          ? Checkbox(
              value: selected,
              onChanged: (_) => onSelectionToggle?.call(),
            )
          : ServerFavicon(baseUrl: server.baseUrl, type: server.type),
      title: Row(
        children: [
          if (pinned)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(Icons.push_pin,
                  size: 14, color: Theme.of(context).colorScheme.primary),
            ),
          Flexible(
            child: Text(
              server.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isDefault) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                T.defaultServerBadge,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ],
      ),
      onTap: selectionMode ? onSelectionToggle : onSwitch,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(server.baseUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (_prefsSummary(server).isNotEmpty)
            Text(
              _prefsSummary(server),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      trailing: selectionMode
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _HealthIndicator(
                  health: health,
                  onTap: onCheckHealth,
                ),
                if (dragHandle)
                  Icon(Icons.drag_handle,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 20),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'pin':
                        onTogglePin();
                      case 'default':
                        onToggleDefault?.call();
                      case 'copy':
                        onCopyInfo?.call();
                      case 'prefs':
                        onPreferences();
                      case 'edit':
                        onEdit();
                      case 'delete':
                        onDelete();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'pin',
                      child: Row(children: [
                        Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined,
                            size: 18),
                        const SizedBox(width: 8),
                        Text(pinned ? T.unpinServer : T.pinServer),
                      ]),
                    ),
                    if (onToggleDefault != null)
                      PopupMenuItem(
                        value: 'default',
                        child: Row(children: [
                          Icon(
                            isDefault ? Icons.star : Icons.star_border,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(isDefault
                              ? T.unsetDefaultServer
                              : T.setDefaultServer),
                        ]),
                      ),
                    PopupMenuItem(
                      value: 'prefs',
                      child: Row(children: [
                        const Icon(Icons.tune, size: 18),
                        const SizedBox(width: 8),
                        Text(T.serverPreferences),
                      ]),
                    ),
                    if (onCopyInfo != null)
                      PopupMenuItem(
                        value: 'copy',
                        child: Row(children: [
                          const Icon(Icons.copy_outlined, size: 18),
                          const SizedBox(width: 8),
                          Text(T.copyServerInfo),
                        ]),
                      ),
                    PopupMenuItem(value: 'edit', child: Text(T.edit)),
                    PopupMenuItem(value: 'delete', child: Text(T.delete)),
                  ],
                ),
              ],
            ),
    );
  }
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({
    super.key,
    required this.template,
    required this.added,
    required this.onTap,
    this.onEditExisting,
  });

  final BooruSiteTemplate template;
  final bool added;
  final VoidCallback onTap;

  /// 「已添加」时的次入口：打开与模板 baseUrl 完全相同的那一个服务器。
  final VoidCallback? onEditExisting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final needsProxy =
        template.accessibility == SiteNetworkAccessibility.proxyRequired;
    final netLabel =
        needsProxy ? T.siteNetworkProxyBadge : T.siteNetworkDohBadge;
    final netColor = needsProxy ? Colors.deepOrange : Colors.amber.shade800;
    return ListTile(
      leading: ServerFavicon(baseUrl: template.baseUrl, type: template.type),
      title: Row(
        children: [
          Flexible(
            child: Text(
              template.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: netColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              netLabel,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: netColor,
              ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        added
            ? '${template.description ?? template.baseUrl} · ${T.addAnotherHint}'
            : (template.description ?? template.baseUrl),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (added && onEditExisting != null)
            TextButton(
              onPressed: onEditExisting,
              child: Text(T.editExisting),
            ),
          Icon(
            added ? Icons.check_circle : Icons.add_circle_outline,
            color: added ? scheme.primary : scheme.onSurfaceVariant,
            size: 20,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// 规范化 baseUrl 用于「是否已添加」的比较：忽略大小写、首尾空白与尾部斜杠。
///
/// 只做规范化比较，不做等价域名推断——不同 URL 就是不同站点。
String _normUrl(String url) {
  var value = url.trim().toLowerCase();
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// 站点健康指示器（OPT §5.4）。点它只重查这一个站点。
class _HealthIndicator extends StatelessWidget {
  const _HealthIndicator({required this.health, required this.onTap});

  final ServerHealth? health;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = health?.status ?? ServerHealthStatus.unknown;

    if (current == ServerHealthStatus.checking) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final (Color color, String label) = switch (current) {
      ServerHealthStatus.ok => (Colors.green, T.healthOk),
      ServerHealthStatus.slow => (Colors.orange, T.healthSlow),
      ServerHealthStatus.rejected => (Colors.red, T.healthRejected),
      ServerHealthStatus.error => (Colors.red, T.healthError),
      ServerHealthStatus.unreachable => (Colors.red, T.healthUnreachable),
      _ => (scheme.outline, T.healthUnknown),
    };
    final latency = health?.latencyMs;
    final text =
        current == ServerHealthStatus.ok || current == ServerHealthStatus.slow
            ? (latency == null ? label : T.healthLatency(latency))
            : label;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            if (text.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(text,
                  style:
                      TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }
}
