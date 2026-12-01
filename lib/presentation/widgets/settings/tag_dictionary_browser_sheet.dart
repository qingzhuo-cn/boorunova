// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 离线标签词典浏览与自定义词条增删改查面板。
Future<void> showTagDictionaryBrowserSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _TagDictBrowserBody(),
  );
}

class _TagDictBrowserBody extends ConsumerStatefulWidget {
  const _TagDictBrowserBody();

  @override
  ConsumerState<_TagDictBrowserBody> createState() => _TagDictBrowserBodyState();
}

class _TagDictBrowserBodyState extends ConsumerState<_TagDictBrowserBody> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _editEntry({TagTranslationEntry? existing}) async {
    final tagCtrl = TextEditingController(text: existing?.tag ?? '');
    final zhCtrl = TextEditingController(text: existing?.zh ?? '');
    final jaCtrl = TextEditingController(text: existing?.ja ?? '');
    final koCtrl = TextEditingController(text: existing?.ko ?? '');
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            existing == null ? T.tagDictAddEntry : T.tagDictEditEntry,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: tagCtrl,
                enabled: existing == null,
                decoration: InputDecoration(
                  labelText: T.tagDictTagField,
                  hintText: 'hatsune_miku',
                ),
              ),
              TextField(
                controller: zhCtrl,
                decoration: const InputDecoration(labelText: 'ZH (zh)'),
              ),
              TextField(
                controller: jaCtrl,
                decoration: const InputDecoration(labelText: 'JA (ja)'),
              ),
              TextField(
                controller: koCtrl,
                decoration: const InputDecoration(labelText: 'KO (ko)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(T.save),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final tag = tagCtrl.text.trim();
      if (tag.isEmpty) return;
      await ref.read(tagTranslationRepoProvider).upsertCustomEntry(
            tag: tag,
            zh: zhCtrl.text.trim(),
            ja: jaCtrl.text.trim(),
            ko: koCtrl.text.trim(),
          );
      if (mounted) {
        ref.invalidate(tagTranslationRepoProvider);
        setState(() {});
      }
    } finally {
      tagCtrl.dispose();
      zhCtrl.dispose();
      jaCtrl.dispose();
      koCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(tagTranslationRepoProvider);
    final entries = _query.trim().isEmpty
        ? repo.getAllCustomEntries()
        : repo.search(_query, limit: 60);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${T.tagDictManageTitle} (${repo.customCount}/${repo.totalCount})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _editEntry,
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(T.tagDictAddEntry),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: T.searchHint,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(child: Text(T.tagDictNoCustomEntries))
                : ListView.builder(
                    controller: scrollController,
                    itemCount: entries.length,
                    itemBuilder: (context, i) {
                      final e = entries[i];
                      final isCustom = repo.hasCustomEntry(e.tag);
                      return ListTile(
                        dense: true,
                        title: Text(e.tag),
                        subtitle: Text(
                          [
                            if (e.zh.isNotEmpty) 'ZH: ${e.zh}',
                            if (e.ja.isNotEmpty) 'JA: ${e.ja}',
                            if (e.ko.isNotEmpty) 'KO: ${e.ko}',
                          ].join(' · '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _editEntry(existing: e),
                            ),
                            if (isCustom)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () async {
                                  await repo.removeCustomEntry(e.tag);
                                  if (mounted) {
                                    ref.invalidate(tagTranslationRepoProvider);
                                    setState(() {});
                                  }
                                },
                              ),
                          ],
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
