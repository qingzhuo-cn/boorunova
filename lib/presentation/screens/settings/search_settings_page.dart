// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart'
    show SectionHeader;
import 'package:boorunova/presentation/widgets/settings/tag_dictionary_browser_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SearchSettingsPage extends ConsumerWidget {
  const SearchSettingsPage({super.key});

  Future<void> _importDictionary(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'json', 'txt'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    try {
      final content = file.bytes != null
          ? utf8.decode(file.bytes!)
          : await File(file.path!).readAsString();
      final count =
          await ref.read(tagTranslationRepoProvider).importText(content);
      ref.invalidate(tagTranslationRepoProvider);
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            count > 0 ? T.tagDictImported(count) : T.tagDictImportEmpty,
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(T.friendlyError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final limit = settings.tagSuggestionLimit;
    final dict = ref.watch(tagTranslationRepoProvider);
    return Scaffold(
      appBar: AppBar(title: Text(T.searchEntry)),
      body: ListView(children: [
        SectionHeader(title: T.sectionTagSuggest),
        ListTile(
          title: Text(T.suggestionCount),
          subtitle: Text('$limit${T.countUnit}'),
          trailing: SizedBox(
            width: 140,
            child: Slider(
              value: limit.toDouble(),
              min: minTagSuggestionLimit.toDouble(),
              max: maxTagSuggestionLimit.toDouble(),
              divisions: maxTagSuggestionLimit - minTagSuggestionLimit,
              label: '$limit',
              onChanged: (v) => ref
                  .read(settingsProvider.notifier)
                  .setTagSuggestionLimit(v.round()),
            ),
          ),
        ),
        SectionHeader(title: T.tagDictSection),
        ListTile(
          title: Text(T.tagDisplayModeTitle),
          trailing: SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'original',
                label: Text(
                  T.tagDisplayOriginal,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              ButtonSegment(
                value: 'bilingual',
                label: Text(
                  T.tagDisplayBilingual,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              ButtonSegment(
                value: 'translated',
                label: Text(
                  T.tagDisplayTranslated,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
            selected: {settings.tagDisplayMode},
            onSelectionChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setTagDisplayMode(v.first),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: Text(T.tagDictManageTitle),
          subtitle: Text(
            T.tagDictManageSub,
            style: const TextStyle(fontSize: 11),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showTagDictionaryBrowserSheet(context),
        ),
        ListTile(
          leading: const Icon(Icons.translate_outlined),
          title: Text(T.tagDictImport),
          subtitle: Text(
            '${T.tagDictStats(dict.builtinCount, dict.customCount)}\n${T.tagDictImportSub}',
            style: const TextStyle(fontSize: 11),
          ),
          isThreeLine: true,
          trailing: const Icon(Icons.file_open_outlined),
          onTap: () => _importDictionary(context, ref),
        ),
        if (dict.customCount > 0)
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: Text(T.tagDictClearCustom),
            onTap: () async {
              await ref.read(tagTranslationRepoProvider).clearCustom();
              ref.invalidate(tagTranslationRepoProvider);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(T.tagDictCleared)),
              );
            },
          ),
      ]),
    );
  }
}
