// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/favorites/smart_favorite_rules_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

/// 弹窗创建或编辑自定义智能画集规则。
Future<SmartFavoriteRule?> showSmartRuleEditorSheet(
  BuildContext context, {
  SmartFavoriteRule? existing,
}) {
  return showModalBottomSheet<SmartFavoriteRule>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SmartRuleEditorBody(existing: existing),
  );
}

class _SmartRuleEditorBody extends StatefulWidget {
  const _SmartRuleEditorBody({this.existing});

  final SmartFavoriteRule? existing;

  @override
  State<_SmartRuleEditorBody> createState() => _SmartRuleEditorBodyState();
}

class _SmartRuleEditorBodyState extends State<_SmartRuleEditorBody> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _includeCtrl;
  late final TextEditingController _excludeCtrl;
  late final TextEditingController _minScoreCtrl;
  String? _rating;
  String _orientation = 'any';
  String _mediaKind = 'any';
  bool _downloadedOnly = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _includeCtrl = TextEditingController(text: e?.includeTags.join(' ') ?? '');
    _excludeCtrl = TextEditingController(text: e?.excludeTags.join(' ') ?? '');
    _minScoreCtrl =
        TextEditingController(text: e?.minScore?.toString() ?? '');
    _rating = e?.rating;
    _orientation = e?.orientation ?? 'any';
    _mediaKind = e?.mediaKind ?? 'any';
    _downloadedOnly = e?.downloadedOnly ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _includeCtrl.dispose();
    _excludeCtrl.dispose();
    _minScoreCtrl.dispose();
    super.dispose();
  }

  List<String> _splitTags(String raw) => raw
      .trim()
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((s) => s.isNotEmpty)
      .toList(growable: false);

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final rule = SmartFavoriteRule(
      id: widget.existing?.id ?? const Uuid().v4(),
      name: name,
      includeTags: _splitTags(_includeCtrl.text),
      excludeTags: _splitTags(_excludeCtrl.text),
      rating: _rating,
      minScore: int.tryParse(_minScoreCtrl.text.trim()),
      orientation: _orientation,
      mediaKind: _mediaKind,
      downloadedOnly: _downloadedOnly,
    );
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + inset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null
                    ? T.smartRuleCreateTitle
                    : T.smartRuleEditTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: T.smartRuleNameLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _includeCtrl,
                decoration: InputDecoration(
                  labelText: T.smartRuleIncludeTags,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _excludeCtrl,
                decoration: InputDecoration(
                  labelText: T.smartRuleExcludeTags,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _minScoreCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: T.smartRuleMinScore,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (value, label) in [
                    (null, T.all),
                    ('s', T.safe),
                    ('q', T.questionable),
                    ('e', T.explicit),
                  ])
                    ChoiceChip(
                      label: Text(label, style: const TextStyle(fontSize: 12)),
                      selected: _rating == value,
                      onSelected: (_) => setState(() => _rating = value),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (value, label) in [
                    ('any', T.all),
                    ('portrait', T.collectionPortrait),
                    ('landscape', T.collectionLandscape),
                  ])
                    ChoiceChip(
                      label: Text(label, style: const TextStyle(fontSize: 12)),
                      selected: _orientation == value,
                      onSelected: (_) => setState(() => _orientation = value),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(T.smartRuleDownloadedOnly),
                value: _downloadedOnly,
                onChanged: (v) => setState(() => _downloadedOnly = v),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _save,
                child: Text(T.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
