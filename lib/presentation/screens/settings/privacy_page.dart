// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/privacy/app_lock_store.dart';
import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/home_widget_bridge.dart';
import 'package:boorunova/presentation/widgets/common/app_lock_gate.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/clear_confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class PrivacyPage extends ConsumerWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(T.privacyTitle)),
      body: ListView(children: [
        SectionHeader(title: T.sectionDataManage),
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(T.clearSearchHistory),
          subtitle: Text(T.clearSearchHistorySub),
          onTap: () async {
            final confirmation = await confirmClearDialog(
              context,
              title: T.clearSearchHistory,
              content: T.clearSearchHistorySub,
            );
            if (confirmation.confirmed && context.mounted) {
              await ref.read(searchHistoryRepoProvider).clear();
              if (!context.mounted) return;
              ref.invalidate(searchHistoryRepoProvider);
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(T.searchHistoryCleared)));
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.visibility_outlined),
          title: Text(T.clearViewHistory),
          subtitle: Text(T.clearViewHistorySub),
          onTap: () async {
            final confirmation = await confirmClearDialog(
              context,
              title: T.clearHistoryTitle,
              content: T.clearHistoryContent,
            );
            if (confirmation.confirmed && context.mounted) {
              await ref.read(userHistoryRepoProvider).clear();
              if (!context.mounted) return;
              // 必须 invalidate：历史是 static 缓存 + Provider 实例，
              // 不通知的话栈内还在看的浏览历史页会继续显示已删掉的条目。
              ref.invalidate(userHistoryRepoProvider);
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(T.viewHistoryCleared)));
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.download_done_outlined),
          title: Text(T.clearDownloadRecords),
          subtitle: Text(T.clearDownloadRecordsSub),
          onTap: () async {
            // 同一个「清除下载记录」动作，在下载页会问「是否连带删除本机
            // 文件」；这里此前直接清空。现在口径一致。
            final confirmation = await confirmClearDialog(
              context,
              title: T.clearDownloadHistoryTitle,
              content: T.clearDownloadHistoryContent,
              withFileOption: true,
            );
            if (confirmation.confirmed && context.mounted) {
              await ref.read(userDownloadsRepoProvider)
                  .clear(deleteLocalFiles: confirmation.deleteLocalFiles);
              if (!context.mounted) return;
              // 同理：不 invalidate 的话下载页仍显示已清空的记录。
              ref.invalidate(userDownloadsRepoProvider);
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(T.downloadRecordsCleared)));
            }
          },
        ),
        SectionHeader(title: T.sectionPrivacyNote),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off_outlined),
          title: Text(T.incognitoTitle),
          subtitle: Text(T.incognitoSub),
          value: ref.watch(settingsProvider.select((s) => s.incognitoMode)),
          onChanged: (v) =>
              ref.read(settingsProvider.notifier).setIncognitoMode(v),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.privacy_tip_outlined),
          title: Text(T.privacyScreenTitle),
          subtitle: Text(T.privacyScreenSub),
          value: ref.watch(settingsProvider.select((s) => s.privacyScreen)),
          onChanged: (v) =>
              ref.read(settingsProvider.notifier).setPrivacyScreen(v),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.lock_outline),
          title: Text(T.appLockTitle),
          subtitle: Text(T.appLockSub),
          value: ref.watch(settingsProvider.select((s) => s.appLockEnabled)),
          onChanged: (enabled) async {
            final store = ref.read(appLockStoreProvider);
            if (enabled) {
              final pin = await showSetupPinDialog(context);
              if (pin == null || !context.mounted) return;
              await store.setPin(pin);
              await ref
                  .read(settingsProvider.notifier)
                  .setAppLockEnabled(true);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(T.appLockSaved)),
              );
            } else {
              await store.clearPin();
              await ref
                  .read(settingsProvider.notifier)
                  .setAppLockEnabled(false);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(T.appLockDisabled)),
              );
            }
          },
        ),
        if (ref.watch(settingsProvider.select((s) => s.appLockEnabled))) ...[
          ListTile(
            leading: const Icon(Icons.password_outlined),
            title: Text(T.appLockChangePin),
            onTap: () async {
              final pin = await showSetupPinDialog(context);
              if (pin == null || !context.mounted) return;
              await ref.read(appLockStoreProvider).setPin(pin);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(T.appLockSaved)),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: Text(T.appLockTimeoutTitle),
            trailing: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text(
                    T.appLockTimeoutImmediate,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                ButtonSegment(
                  value: 60,
                  label: Text(
                    T.appLockTimeout1m,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                ButtonSegment(
                  value: 300,
                  label: Text(
                    T.appLockTimeout5m,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
              selected: {
                ref.watch(
                  settingsProvider.select((s) {
                    final t = s.appLockTimeoutSeconds;
                    if (t >= 300) return 300;
                    if (t >= 60) return 60;
                    return 0;
                  }),
                ),
              },
              onSelectionChanged: (v) => ref
                  .read(settingsProvider.notifier)
                  .setAppLockTimeoutSeconds(v.first),
            ),
          ),
        ],
        ListTile(
          leading: const Icon(Icons.widgets_outlined),
          title: Text(T.homeWidgetTitle),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                T.homeWidgetSub,
                style: const TextStyle(fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              SegmentedButton<WidgetFeedMode>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  ButtonSegment(
                    value: WidgetFeedMode.safeFavoritesOnly,
                    label: Text(T.homeWidgetSafeOnly,
                        style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: WidgetFeedMode.allFavorites,
                    label: Text(T.homeWidgetAllFavs,
                        style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: WidgetFeedMode.disabled,
                    label: Text(T.homeWidgetDisabled,
                        style: const TextStyle(fontSize: 11)),
                  ),
                ],
                selected: {
                  ref.watch(
                    settingsProvider.select((s) => s.widgetFeedMode),
                  ),
                },
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty) {
                    ref
                        .read(settingsProvider.notifier)
                        .setWidgetFeedMode(sel.first);
                  }
                },
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.add_to_home_screen_rounded, size: 16),
                  label: Text(T.homeWidgetPinAction),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final ok = await ref
                        .read(homeWidgetPlatformProvider)
                        .requestPinWidget();
                    if (!context.mounted) return;
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? T.homeWidgetPinRequested
                              : T.homeWidgetPinUnsupported,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.policy_outlined),
          title: Text(T.contentSourceEntry),
          subtitle: Text(T.contentSourceSub),
          onTap: () => context.push('/settings/content-source'),
        ),
        ListTile(
          leading: const Icon(Icons.shield_outlined),
          title: Text(T.dataCollection),
          subtitle: Text(T.dataCollectionSub),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_off_outlined),
          title: Text(T.networkRequests),
          subtitle: Text(T.networkRequestsSub),
        ),
      ]),
    );
  }
}
