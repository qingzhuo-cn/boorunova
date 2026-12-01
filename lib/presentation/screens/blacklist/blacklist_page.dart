// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/screens/blacklist/blocked_tags_export.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 拆分黑名单输入：先把 `a + b` 折叠为单条组合规则 `a+b`，再按空白拆分为多条规则。
List<String> splitBlockedTagInput(String text) => text
    .trim()
    .replaceAll(RegExp(r'\s*\+\s*'), '+')
    .split(RegExp(r'\s+'))
    .where((token) => token.isNotEmpty)
    .toList();

class BlacklistPage extends ConsumerStatefulWidget {
  const BlacklistPage({super.key});

  @override
  ConsumerState<BlacklistPage> createState() => _BlacklistPageState();
}

class _BlacklistPageState extends ConsumerState<BlacklistPage> {
  final _controller = TextEditingController();
  final _searchController = TextEditingController();

  /// 当前选择的屏蔽作用域：'' = 全局，否则是 serverId（OPT §6.4）。
  String _scope = '';
  bool _searching = false;
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addTags(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(tagsBlockerStateProvider.notifier).pushAll(
          serverId: _scope,
          tags: splitBlockedTagInput(trimmed),
        );
    _controller.clear();
    if (!mounted) return;
    if (!ok) {
      messenger.showSnackBar(
        SnackBar(content: Text(T.blockedTagUpdateFailed)),
      );
    }
  }

  Future<void> _editTag(
    int key,
    BooruTag tag,
    List<BooruServer> servers,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final nameController = TextEditingController(text: tag.name);
    var scope = tag.serverId;
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(T.editBlockedTag),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: InputDecoration(labelText: T.addBlockedTag),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: scope,
                decoration: InputDecoration(labelText: T.blockScope),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(T.scopeGlobal,
                        style: const TextStyle(fontSize: 13)),
                  ),
                  for (final server in servers)
                    DropdownMenuItem(
                      value: server.id,
                      child: Text(
                        T.blockScopeFor(server.name),
                        style: const TextStyle(fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setDialogState(() => scope = v ?? ''),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) return;
                Navigator.of(ctx).pop((name, scope));
              },
              child: Text(T.save),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    if (result == null) return;
    final ok = await ref.read(tagsBlockerStateProvider.notifier).replace(
          key,
          BooruTag(serverId: result.$2, name: result.$1),
        );
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(ok ? T.blockedTagUpdated : T.blockedTagUpdateFailed),
      ),
    );
  }

  Future<void> _importBlockedTags() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    try {
      final file = picked.files.single;
      final source = file.bytes != null
          ? utf8.decode(file.bytes!)
          : await File(file.path!).readAsString();
      final tags = parseBlockedTagsExport(source);
      final grouped = <String, List<String>>{};
      for (final tag in tags) {
        (grouped[tag.serverId] ??= []).add(tag.name);
      }
      var ok = true;
      final notifier = ref.read(tagsBlockerStateProvider.notifier);
      for (final entry in grouped.entries) {
        ok = await notifier.pushAll(serverId: entry.key, tags: entry.value) &&
            ok;
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ok ? T.importedBlockedTags(tags.length) : T.blockedTagsImportFailed,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(T.blockedTagsImportFailed)),
      );
    }
  }

  Future<void> _exportBlockedTags() async {
    final tags = ref.read(tagsBlockerStateProvider).values.toList();
    if (tags.isEmpty) return;
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/boorunova_blocklist_'
      '${DateTime.now().millisecondsSinceEpoch}.json',
    );
    await file.writeAsString(blockedTagsExportJson(tags));
    await Share.shareXFiles([XFile(file.path)]);
  }

  void _insertSyntaxToken(String token) {
    final current = _controller.text;
    final next = '$current$token';
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(tagsBlockerStateProvider);
    final blacklistMode = ref.watch(
      settingsProvider.select((s) => s.blacklistMode),
    );
    final servers = ref.watch(userServerRepoProvider).getAll();
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final entries = tags.entries.where((entry) {
      if (query.isEmpty) return true;
      final scopeName = entry.value.serverId.isEmpty
          ? T.scopeGlobal
          : servers
                  .where((s) => s.id == entry.value.serverId)
                  .map((s) => s.name)
                  .firstOrNull ??
              entry.value.serverId;
      return entry.value.name.toLowerCase().contains(query) ||
          scopeName.toLowerCase().contains(query);
    }).toList(growable: false);

    // 站点被删掉后，作用域下拉里不该继续留着它；退回全局避免「存下一个
    // 指向已删站点的作用域」。
    if (_scope.isNotEmpty && !servers.any((s) => s.id == _scope)) {
      _scope = '';
    }

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: T.searchBlockedTags,
                ),
                onChanged: (value) => setState(() => _query = value),
              )
            : Text(T.blacklistTitle),
        actions: [
          if (_searching)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: T.cancel,
              onPressed: () => setState(() {
                _searching = false;
                _searchController.clear();
                _query = '';
              }),
            )
          else
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: T.searchAction,
              onPressed: () => setState(() => _searching = true),
            ),
          IconButton(
            icon: const Icon(Icons.file_open_outlined),
            tooltip: T.importBlockedTags,
            onPressed: _importBlockedTags,
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: T.exportBlockedTags,
            onPressed: tags.isEmpty ? null : _exportBlockedTags,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _controller,
            decoration: InputDecoration(
              labelText: T.addBlockedTag,
              hintText: T.addBlockedTagHint,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const Icon(Icons.add),
                tooltip: T.add,
                onPressed: () => _addTags(_controller.text),
              ),
            ),
            onSubmitted: _addTags,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  T.blacklistRuleSyntaxHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 11.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ActionChip(
                label: const Text('+', style: TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onPressed: () => _insertSyntaxToken(' + '),
              ),
              const SizedBox(width: 4),
              ActionChip(
                label: const Text('*', style: TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onPressed: () => _insertSyntaxToken('*'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SizedBox(width: 4),
              Text(T.blacklistModeTitle, style: theme.textTheme.labelLarge),
              const Spacer(),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  ButtonSegment(
                    value: 'hide',
                    icon: const Icon(Icons.visibility_off_outlined, size: 15),
                    label: Text(T.blacklistModeHide,
                        style: const TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 'blur',
                    icon: const Icon(Icons.blur_on_outlined, size: 15),
                    label: Text(T.blacklistModeBlur,
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
                selected: {blacklistMode},
                onSelectionChanged: (selected) {
                  if (selected.isNotEmpty) {
                    ref
                        .read(settingsProvider.notifier)
                        .setBlacklistMode(selected.first);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 作用域选择：各站标签体系不同，「这个词只想在某站屏蔽」是常见需求
          Row(
            children: [
              const SizedBox(width: 4),
              Text(T.blockScope, style: theme.textTheme.labelLarge),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _scope,
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(T.scopeGlobal,
                          style: const TextStyle(fontSize: 13)),
                    ),
                    for (final server in servers)
                      DropdownMenuItem(
                        value: server.id,
                        child: Text(
                          T.blockScopeFor(server.name),
                          style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _scope = v ?? ''),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              T.scopeSiteHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (tags.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Column(
                  children: [
                    Icon(Icons.block,
                        size: 48,
                        color: theme.colorScheme.onSurface.withOpacity(0.3)),
                    const SizedBox(height: 12),
                    Text(T.noBlockedTags,
                        style: theme.textTheme.titleMedium?.copyWith(
                            color:
                                theme.colorScheme.onSurface.withOpacity(0.5))),
                  ],
                ),
              ),
            )
          else if (entries.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Text(T.noBlockedTagsMatch,
                    style:
                        TextStyle(color: theme.colorScheme.onSurfaceVariant)),
              ),
            ),
          for (final entry in entries)
            Builder(
              builder: (context) {
                final rule = BlacklistRule.parse(
                  entry.value.name,
                  serverId: entry.value.serverId,
                );
                final scopeText = entry.value.serverId.isEmpty
                    ? T.scopeGlobalShort
                    : T.blockScopeFor(
                        servers
                                .where((s) => s.id == entry.value.serverId)
                                .map((s) => s.name)
                                .firstOrNull ??
                            // 站点已删：旧条目仍按作用域存着，如实显示 id
                            entry.value.serverId,
                      );
                return ListTile(
                  title: Text(formatBlacklistRuleLabel(entry.value.name)),
                  leading: const Icon(Icons.block, size: 20),
                  subtitle: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(scopeText, style: const TextStyle(fontSize: 11)),
                      if (rule?.isCombo ?? false)
                        _RuleKindChip(
                          label: T.blacklistRuleComboBadge,
                          color: theme.colorScheme.primary,
                        ),
                      if (rule?.isWildcard ?? false)
                        _RuleKindChip(
                          label: T.blacklistRuleWildcardBadge,
                          color: theme.colorScheme.tertiary,
                        ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: T.removeAction,
                    onPressed: () {
                      ref
                          .read(tagsBlockerStateProvider.notifier)
                          .delete(entry.key);
                    },
                  ),
                  dense: true,
                  onTap: () => _editTag(entry.key, entry.value, servers),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _RuleKindChip extends StatelessWidget {
  const _RuleKindChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
