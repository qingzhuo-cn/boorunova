// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/history/search_history_filter.dart';
import 'package:boorunova/presentation/screens/search/search_history_labels.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 搜索历史管理页。
///
/// 历史不再是一串裸关键词：每条记录带排序、评级与站点，可置顶、编辑、
/// 删除，点一下按当初的筛选条件重跑。置顶项始终排在最前。
class SearchHistoryPage extends ConsumerStatefulWidget {
  const SearchHistoryPage({super.key});

  @override
  ConsumerState<SearchHistoryPage> createState() => _SearchHistoryPageState();
}

class _SearchHistoryPageState extends ConsumerState<SearchHistoryPage>
    with SelectionModeMixin<SearchHistoryPage> {
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _removeSelected(List<SearchHistoryEntry> shown) async {
    final selected = shown
        .where((e) => selectedKeys.contains(searchHistoryEntryKey(e)))
        .toList(growable: false);
    if (selected.isEmpty) return;
    final repo = ref.read(searchHistoryRepoProvider);
    for (final entry in selected) {
      await repo.removeEntry(entry);
    }
    if (!mounted) return;
    ref.invalidate(searchHistoryRepoProvider);
    exitSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.searchHistoryRemoved(selected.length))),
    );
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.clearSearchHistory),
        content: Text(T.clearSearchHistorySub),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(T.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(T.clear),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    await ref.read(searchHistoryRepoProvider).clear();
    if (!mounted) return;
    ref.invalidate(searchHistoryRepoProvider);
  }

  Future<void> _edit(SearchHistoryEntry entry) async {
    final edited = await showDialog<String>(
      context: context,
      builder: (_) => _EditSearchHistoryDialog(initial: entry.query),
    );
    final query = edited?.trim() ?? '';
    if (query.isEmpty || query == entry.query || !mounted) return;
    await ref.read(searchHistoryRepoProvider).replaceEntry(
          entry,
          entry.copyWith(query: query, updatedAt: DateTime.now()),
        );
    if (!mounted) return;
    ref.invalidate(searchHistoryRepoProvider);
  }

  void _rerun(SearchHistoryEntry entry) {
    final notifier = ref.read(booruPageStateProvider.notifier);
    final serverId = ref.read(booruPageStateProvider).serverId;
    final prefs = ref.read(userServerRepoProvider).preferencesOf(serverId);
    notifier.search(
      searchHistoryQuery(entry),
      rating: effectiveRatingForServer(
        settings: ref.read(settingsProvider),
        preferences: prefs,
        chosen: entry.rating,
      ),
    );
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(searchHistoryRepoProvider).getEntries();
    final servers = ref.watch(userServerRepoProvider);
    final serverNames = <String, String>{};
    for (final entry in history) {
      final name = servers.getById(entry.serverId)?.name;
      if (name != null && name.isNotEmpty) {
        serverNames[entry.serverId] = name;
      }
    }
    final shown = filterSearchHistoryEntries(
      history,
      query: _query,
      serverNames: serverNames,
    );
    return Scaffold(
      appBar: AppBar(
        title: selectionMode
            ? SelectionCountTitle(count: selectedKeys.length)
            : _searching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: T.searchHint,
                      border: InputBorder.none,
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  )
                : Text(T.searchHistoryTitle),
        actions: selectionMode
            ? [
                SelectionActionBar(
                  onSelectAll: () =>
                      selectAllKeys(shown.map(searchHistoryEntryKey)),
                  onClose: exitSelection,
                  actions: [
                    SelectionActionButton(
                      icon: Icons.delete_outline,
                      tooltip: T.deleteSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _removeSelected(shown),
                    ),
                  ],
                ),
              ]
            : [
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
                else if (history.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: T.searchAction,
                    onPressed: () => setState(() => _searching = true),
                  ),
                if (history.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.checklist),
                    tooltip: T.actionSelect,
                    onPressed: () => setState(() => selectionMode = true),
                  ),
                if (history.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.delete_sweep),
                    tooltip: T.clearSearchHistoryTip,
                    onPressed: _clearAll,
                  ),
              ],
      ),
      body: history.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.history,
                title: T.noSearchHistory,
                hint: T.searchHistoryHint,
              ),
            )
          : shown.isEmpty
              ? Center(
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: T.noSearchHistoryMatch,
                    action: TextButton(
                      onPressed: () => setState(() {
                        _searchController.clear();
                        _query = '';
                      }),
                      child: Text(T.clearFilters),
                    ),
                  ),
                )
              : ListView.separated(
                  key: searchHistoryScrollStorageKey,
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final entry = shown[i];
                    final key = searchHistoryEntryKey(entry);
                    final selected = selectedKeys.contains(key);
                    final meta = searchHistoryMeta(
                      entry,
                      serverName: servers.getById(entry.serverId)?.name,
                    );
                    return ListTile(
                      selected: selected,
                      selectedTileColor:
                          Theme.of(context).colorScheme.secondaryContainer,
                      onLongPress: () =>
                          enterSelection(searchHistoryEntryKey(entry)),
                      leading: selectionMode
                          ? Checkbox(
                              value: selected,
                              onChanged: (_) =>
                                  toggleSelection(searchHistoryEntryKey(entry)),
                            )
                          : Icon(
                              entry.pinned ? Icons.push_pin : Icons.history,
                              size: 20,
                              color: entry.pinned
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                      title: Text(entry.query,
                          style: const TextStyle(fontSize: 14)),
                      subtitle: meta.isEmpty
                          ? null
                          : Text(meta, style: const TextStyle(fontSize: 12)),
                      trailing: selectionMode
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    entry.pinned
                                        ? Icons.push_pin
                                        : Icons.push_pin_outlined,
                                    size: 18,
                                  ),
                                  tooltip: entry.pinned
                                      ? T.searchHistoryUnpin
                                      : T.searchHistoryPin,
                                  onPressed: () async {
                                    await ref
                                        .read(searchHistoryRepoProvider)
                                        .setPinned(entry, !entry.pinned);
                                    if (!mounted) return;
                                    ref.invalidate(searchHistoryRepoProvider);
                                  },
                                ),
                                IconButton(
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                  tooltip: T.edit,
                                  onPressed: () => _edit(entry),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 16),
                                  tooltip: T.deleteAction,
                                  onPressed: () async {
                                    await ref
                                        .read(searchHistoryRepoProvider)
                                        .removeEntry(entry);
                                    if (!mounted) return;
                                    ref.invalidate(searchHistoryRepoProvider);
                                  },
                                ),
                              ],
                            ),
                      onTap: selectionMode
                          ? () => toggleSelection(searchHistoryEntryKey(entry))
                          : () => _rerun(entry),
                    );
                  },
                ),
    );
  }
}

class _EditSearchHistoryDialog extends StatefulWidget {
  const _EditSearchHistoryDialog({required this.initial});

  final String initial;

  @override
  State<_EditSearchHistoryDialog> createState() =>
      _EditSearchHistoryDialogState();
}

class _EditSearchHistoryDialogState extends State<_EditSearchHistoryDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(T.searchHistoryEditTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: T.searchTagHint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(T.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(T.save),
        ),
      ],
    );
  }
}
