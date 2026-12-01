// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/query_dialect.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';

/// 可视化高级搜索构建器弹层：通过芯片和档位无痛组合包含/排除标签、画幅、
/// 分辨率、最低评分与媒体类型，实时预览生成的 Booru 查询串。
Future<String?> showQueryBuilderSheet(
  BuildContext context, {
  required String initialQuery,
}) async {
  final parsed = AdvancedQueryDraft.parse(initialQuery);
  final includes = [...parsed.includeTags];
  final excludes = [...parsed.excludeTags];
  var orientation = parsed.orientation;
  var minRes = parsed.minResolution;
  var minScore = parsed.minScore;
  var mediaType = parsed.mediaType;
  final excludeCtrl = TextEditingController();

  try {
    return await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setState) {
          final compiled = AdvancedQueryDraft(
            includeTags: includes,
            excludeTags: excludes,
            orientation: orientation,
            minResolution: minRes,
            minScore: minScore,
            mediaType: mediaType,
          ).compile();
          final theme = Theme.of(ctx);

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                16 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            T.queryBuilderTitle,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            includes.clear();
                            excludes.clear();
                            orientation = 'any';
                            minRes = 'any';
                            minScore = 0;
                            mediaType = 'any';
                          }),
                          child: Text(T.clearFilters),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      T.qbExcludeTags,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: excludeCtrl,
                            decoration: InputDecoration(
                              hintText: T.qbExcludeHint,
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                            onSubmitted: (v) {
                              final tag = v.trim().replaceAll(' ', '_');
                              if (tag.isNotEmpty && !excludes.contains(tag)) {
                                setState(() {
                                  excludes.add(tag);
                                  excludeCtrl.clear();
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          onPressed: () {
                            final tag = excludeCtrl.text
                                .trim()
                                .replaceAll(' ', '_');
                            if (tag.isNotEmpty && !excludes.contains(tag)) {
                              setState(() {
                                excludes.add(tag);
                                excludeCtrl.clear();
                              });
                            }
                          },
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                    if (excludes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final tag in excludes)
                            InputChip(
                              label: Text(
                                '-$tag',
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              onDeleted: () =>
                                  setState(() => excludes.remove(tag)),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      T.qbOrientation,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final (v, label) in [
                          ('any', T.all),
                          ('portrait', T.qbPortrait),
                          ('landscape', T.qbLandscape),
                          ('square', T.qbSquare),
                        ])
                          ChoiceChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: orientation == v,
                            onSelected: (_) => setState(() => orientation = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      T.qbMinResolution,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final (v, label) in [
                          ('any', T.all),
                          ('hd', 'HD 1280+'),
                          ('fhd', 'FHD 1920+'),
                          ('uhd', '4K 3840+'),
                        ])
                          ChoiceChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: minRes == v,
                            onSelected: (_) => setState(() => minRes = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      T.qbMinScore,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final score in const [0, 20, 50, 100, 500])
                          ChoiceChip(
                            label: Text(
                              score == 0 ? T.all : '$score+',
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: minScore == score,
                            onSelected: (_) => setState(() => minScore = score),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      T.qbMediaType,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final (v, label) in [
                          ('any', T.all),
                          ('image', T.qbImagesOnly),
                          ('video', T.qbVideosOnly),
                        ])
                          ChoiceChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: mediaType == v,
                            onSelected: (_) => setState(() => mediaType = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withOpacity(0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        compiled.isEmpty ? T.searchTagHint : compiled,
                        style: TextStyle(
                          fontSize: 12,
                          color: compiled.isEmpty
                              ? theme.colorScheme.onSurfaceVariant
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(compiled),
                        child: Text(T.qbApply),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  } finally {
    excludeCtrl.dispose();
  }
}
