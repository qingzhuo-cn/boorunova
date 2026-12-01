// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/entitlement/entitlement_spi.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class _SettingEntry {
  const _SettingEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
}

class _Section {
  const _Section(this.title, this.entries);
  final String title;
  final List<_SettingEntry> entries;
}

/// 单个设置项：自己一块玻璃，而不是铺在页面底色上的一条 ListTile。
///
/// 口径与侧栏的 GlassNavTile 对齐（18 圆角、半透填充、外侧投影），
/// 于是「从侧栏那一格点进设置页」时，列表读起来是同一层玻璃的延续，
/// 而不是换了一种材质。
///
/// blur 传 false 的理由和侧栏一样：设置页背后是纯色页面底，叠一层
/// BackdropFilter 采不到任何纹理，观感不变却要为整页每一项各付一次
/// 模糊合成——玻璃的其余要素（半透填充、描边、顶部高光、投影）都在，
/// 每一项依然是独立的一块玻璃。
class _GlassSettingTile extends StatelessWidget {
  const _GlassSettingTile({required this.entry});

  final _SettingEntry entry;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: _radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(dark ? 0.14 : 0.05),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: GlassContainer(
          borderRadius: _radius,
          tint: dark ? Colors.black : Colors.white,
          fillOpacity: dark ? 0.26 : 0.36,
          blur: false,
          child: ClipRRect(
            borderRadius: _radius,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: _radius,
                onTap: () => context.push(entry.route),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                  child: Row(
                    children: [
                      Icon(entry.icon, size: 20, color: colorScheme.primary),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              entry.subtitle,
                              // 允许两行：系统字号放大后，单行会把中文副标题
                              // 直接省略成「…」，用户看不到当前值。
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize: AppDimens.fontS,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colorScheme.onSurfaceVariant.withOpacity(0.6),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 按标题或副标题过滤；命中时保留所在分组。
  List<_Section> _filter(List<_Section> sections, String query) {
    if (query.isEmpty) return sections;
    final q = query.toLowerCase();
    return [
      for (final section in sections)
        if (section.entries.any((e) =>
            e.title.toLowerCase().contains(q) ||
            e.subtitle.toLowerCase().contains(q)))
          _Section(
            section.title,
            section.entries
                .where((e) =>
                    e.title.toLowerCase().contains(q) ||
                    e.subtitle.toLowerCase().contains(q))
                .toList(),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    // 语言切换后整树重建，这里每次 build 重新取文案。
    // 入口副标题显示**当前值**（此前是固定说明，想确认设置必须逐页点进去）。
    final s = ref.watch(settingsProvider);
    final themeLabel = switch (s.themeMode) {
      AppThemeMode.system => T.modeSystem,
      AppThemeMode.light => T.modeLight,
      AppThemeMode.sepia => T.modeSepia,
      AppThemeMode.dark => T.modeDark,
      AppThemeMode.midnight => T.modeMidnight,
      AppThemeMode.nord => T.modeNord,
      AppThemeMode.rose => T.modeRose,
      AppThemeMode.forest => T.modeForest,
    };
    final axis = s.viewerSwipeMode ? T.horizontalSwipe : T.verticalSwipe;
    final fit = s.viewerFit == 'cover' ? T.fitCover : T.fitContain;
    final tapLabel = switch (s.tapAction) {
      'hideUi' => T.tapHideUi,
      'none' => T.actionNone,
      _ => T.actionDetail,
    };
    final quality =
        s.downloadQuality == 'sample' ? T.qualitySample : T.qualityOriginal;
    final dohState = s.dohEnabled ? T.stateOn : T.stateOff;

    final sections = [
      _Section(T.sectionGeneral, [
        _SettingEntry(
            icon: Icons.palette_outlined,
            title: T.appearance,
            subtitle: T.settingsSubTheme(themeLabel, s.gridColumns),
            route: '/settings/appearance'),
        _SettingEntry(
            icon: Icons.language_outlined,
            title: T.language,
            subtitle: T.languageSub,
            route: '/settings/language'),
      ]),
      _Section(T.sectionBrowsing, [
        _SettingEntry(
            icon: Icons.image_outlined,
            title: T.viewerEntry,
            subtitle: T.settingsSubViewer(axis, fit),
            route: '/settings/viewer'),
        _SettingEntry(
            icon: Icons.gesture_outlined,
            title: T.gestures,
            subtitle: T.settingsSubGestures(tapLabel),
            route: '/settings/gestures'),
        _SettingEntry(
            icon: Icons.search_outlined,
            title: T.searchEntry,
            subtitle: T.settingsSubSearch(s.tagSuggestionLimit),
            route: '/settings/search'),
        _SettingEntry(
            icon: Icons.history_outlined,
            title: T.searchHistoryEntry,
            subtitle: T.searchHistoryEntrySub,
            route: '/search-history'),
      ]),
      _Section(T.sectionData, [
        _SettingEntry(
            icon: Icons.download_outlined,
            title: T.downloadEntry,
            subtitle: T.settingsSubDownload(s.downloadConcurrency, quality),
            route: '/settings/download'),
        _SettingEntry(
            icon: Icons.storage_outlined,
            title: T.dataAndStorage,
            subtitle: T.dataAndStorageSub,
            route: '/settings/data'),
        _SettingEntry(
            icon: Icons.backup_outlined,
            title: T.backup,
            subtitle: T.backupSub,
            route: '/settings/backup'),
      ]),
      _Section(T.sectionServer, [
        _SettingEntry(
            icon: Icons.dns_outlined,
            title: T.serverManage,
            subtitle: T.serverManageSub,
            route: '/servers'),
        _SettingEntry(
            icon: Icons.block_outlined,
            title: T.blacklist,
            subtitle: T.blacklistSub,
            route: '/blacklist'),
        _SettingEntry(
            icon: Icons.enhanced_encryption_outlined,
            title: T.dohTitle,
            subtitle: T.settingsSubDoh(dohState),
            route: '/settings/doh'),
      ]),
      _Section(T.sectionOther, [
        _SettingEntry(
            icon: Icons.shield_outlined,
            title: T.privacyTitle,
            subtitle: T.privacyEntrySub,
            route: '/settings/privacy'),
        _SettingEntry(
            icon: Icons.info_outline,
            title: T.about,
            subtitle: T.aboutSub,
            route: '/settings/about'),
      ]),
    ];

    final query = _searchController.text.trim();
    final shown = _filter(sections, query);

    final page = Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: T.searchSettingsHint,
                  border: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
              )
            : Text(T.settings),
        actions: [
          if (_searching)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: T.cancel,
              onPressed: () => setState(() {
                _searching = false;
                _searchController.clear();
              }),
            )
          else
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: T.searchAction,
              onPressed: () => setState(() => _searching = true),
            ),
        ],
      ),
      body: ListView(
        // 左右留白由每一项自带的 10dp 提供，与侧栏菜单的贴边距离一致。
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
        children: [
          if (!_searching)
            if (ref
                    .watch(entitlementSpiProvider)
                    .buildMembershipSettingsTile(context)
                case final Widget membershipTile)
              membershipTile,
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(T.noSettingMatch)),
            ),
          for (final section in shown) ...[
            SectionHeader(title: section.title),
            for (final entry in section.entries)
              _GlassSettingTile(entry: entry),
            // 组间留白大于组内（组内是每格自带的 3dp）：独立玻璃块之间
            // 不再画分割线，否则视觉上又会被串回一张长列表。
            const SizedBox(height: 10),
          ],
          _ResetPreferencesTile(onReset: () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(T.resetPreferences),
                content: Text(T.resetPreferencesSub),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(T.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(T.confirmAction),
                  ),
                ],
              ),
            );
            if (confirmed != true) return;
            await ref.read(settingsProvider.notifier).resetPreferences();
          }),
          const SizedBox(height: 24),
        ],
      ),
    );
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_searching) {
          setState(() {
            _searching = false;
            _searchController.clear();
          });
        }
      },
      child: page,
    );
  }
}

/// 「恢复默认偏好」：单独一块玻璃，和设置入口同一口径，但不清除环境配置。
class _ResetPreferencesTile extends StatelessWidget {
  const _ResetPreferencesTile({required this.onReset});

  final Future<void> Function() onReset;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: AppDimens.brXL,
          onTap: onReset,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Icon(Icons.restore, size: 22, color: colorScheme.error),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(T.resetPreferences,
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w500)),
                      const SizedBox(height: 2),
                      Text(
                        T.resetPreferencesSubHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
