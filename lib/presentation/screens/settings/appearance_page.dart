// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _colorValues = [
  0xFF1976D2, // Ocean Blue
  0xFF3F51B5, // Indigo
  0xFF00838F, // Cyan Teal
  0xFF2E7D32, // Forest Green
  0xFFE65100, // Deep Orange
  0xFFF59E0B, // Warm Amber
  0xFFAD1457, // Berry Rose
  0xFFE91E63, // Sakura Pink
  0xFF6A1B9A, // Royal Violet
  0xFF546E7A, // Cool Slate
];

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(T.appearance)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SectionHeader(title: T.themeMode),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _themeChip(T.modeSystem, AppThemeMode.system,
                    Icons.brightness_auto, null, s.themeMode, ref),
                _themeChip(T.modeLight, AppThemeMode.light, Icons.light_mode,
                    const Color(0xFFFDFBFF), s.themeMode, ref),
                _themeChip(T.modeSepia, AppThemeMode.sepia, Icons.menu_book_outlined,
                    const Color(0xFFF6F1E7), s.themeMode, ref),
                _themeChip(T.modeDark, AppThemeMode.dark, Icons.dark_mode,
                    const Color(0xFF1C1B1F), s.themeMode, ref),
                _themeChip(T.modeMidnight, AppThemeMode.midnight,
                    Icons.nights_stay, const Color(0xFF0C0C0C), s.themeMode, ref),
                _themeChip(T.modeNord, AppThemeMode.nord, Icons.ac_unit_rounded,
                    const Color(0xFF2E3440), s.themeMode, ref),
                _themeChip(T.modeRose, AppThemeMode.rose, Icons.local_florist_outlined,
                    const Color(0xFF281E25), s.themeMode, ref),
                _themeChip(T.modeForest, AppThemeMode.forest, Icons.park_outlined,
                    const Color(0xFF1C2823), s.themeMode, ref),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              T.themeModeSystemNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SectionHeader(title: T.accentColor),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _colorValues.map((c) {
                final sel = s.accentColor == c;
                return Semantics(
                  button: true,
                  selected: sel,
                  label: T.accentColor,
                  child: InkResponse(
                    radius: 22,
                    onTap: () =>
                        ref.read(settingsProvider.notifier).setAccentColor(c),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: sel ? 38 : 34,
                          height: sel ? 38 : 34,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: sel
                                  ? theme.colorScheme.onSurface
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: sel
                              ? const Icon(Icons.check,
                                  color: Colors.white, size: 18)
                              : null,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          SwitchListTile(
            title: Text(T.amoledBlack),
            subtitle: Text(T.amoledBlackSub),
            value: s.amoledBlack,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setAmoledBlack(v),
          ),
          SwitchListTile(
            title: Text(T.glassBlur),
            subtitle: Text(T.glassBlurSub),
            value: s.glassBlur,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setGlassBlur(v),
          ),
          SwitchListTile(
            title: Text(T.reduceAnimations),
            subtitle: Text(T.reduceAnimationsSub),
            value: s.reduceAnimations,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setReduceAnimations(v),
          ),
          SwitchListTile(
            title: Text(T.masterDetailSplitTitle),
            subtitle: Text(T.masterDetailSplitSub),
            value: s.masterDetailSplit,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setMasterDetailSplit(v),
          ),
          SectionHeader(title: T.gridColumns),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    min: minGridColumns.toDouble(),
                    max: maxGridColumns.toDouble(),
                    divisions: maxGridColumns - minGridColumns,
                    value: s.gridColumns.toDouble(),
                    label: '${s.gridColumns}',
                    onChanged: (v) => ref
                        .read(settingsProvider.notifier)
                        .setGridColumns(v.round()),
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: Text(
                    '${s.gridColumns}',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          SectionHeader(title: T.uiScale),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final scale in const [0.9, 1.0, 1.15, 1.3])
                  ChoiceChip(
                    label: Text('${(scale * 100).round()}%'),
                    selected: (s.uiScale - scale).abs() < 0.01,
                    onSelected: (_) =>
                        ref.read(settingsProvider.notifier).setUiScale(scale),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              T.gridColumnsSub,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _themeChip(
  String label,
  AppThemeMode mode,
  IconData icon,
  Color? swatch,
  AppThemeMode current,
  WidgetRef ref,
) {
  return ChoiceChip(
    label: Text(label),
    selected: current == mode,
    avatar: swatch != null
        ? Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: swatch,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.grey.withOpacity(0.5), width: 1),
            ),
          )
        : Icon(icon, size: 15),
    onSelected: (_) => ref.read(settingsProvider.notifier).setThemeMode(mode),
  );
}
