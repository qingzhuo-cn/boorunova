// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ViewerSettingsPage extends ConsumerWidget {
  const ViewerSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(T.viewerEntry)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionHeader(title: T.sectionSwipe),
          SwitchListTile(
            title: Text(T.horizontalSwipe),
            subtitle: Text(T.horizontalSwipeSub),
            value: settings.viewerSwipeMode,
            onChanged: (v) async {
              await ref.read(settingsProvider.notifier).setViewerSwipeMode(v);
            },
          ),
          SwitchListTile(
            title: Text(T.viewerFit),
            subtitle: Text(T.fitCover),
            value: settings.viewerFit == 'cover',
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setViewerFit(v ? 'cover' : 'contain'),
          ),
          SwitchListTile(
            title: Text(T.videoLoop),
            subtitle: Text(T.videoLoopSub),
            value: settings.videoLooping,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setVideoLooping(v),
          ),
          ListTile(
            title: Text(T.videoEngineTitle),
            subtitle: Text(
              T.videoEngineSub,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (value, label) in [
                  ('mpv', T.videoEngineMpv),
                  ('system', T.videoEngineSystem),
                ])
                  ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12.5)),
                    selected: settings.videoEngine == value,
                    onSelected: (_) =>
                        ref.read(settingsProvider.notifier).setVideoEngine(value),
                  ),
              ],
            ),
          ),
          const Divider(),
          SectionHeader(title: T.readingModeSection),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (value, label) in [
                  ('pager', T.readingModePager),
                  ('webtoonStrip', T.readingModeStrip),
                  ('mangaLtr', T.readingModeMangaLtr),
                  ('mangaRtl', T.readingModeMangaRtl),
                ])
                  ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12.5)),
                    selected: settings.viewerReadingMode == value,
                    onSelected: (_) => ref
                        .read(settingsProvider.notifier)
                        .setViewerReadingMode(value),
                  ),
              ],
            ),
          ),
          SwitchListTile(
            title: Text(T.webtoonGapTitle),
            subtitle: Text(T.webtoonGapSub),
            value: settings.webtoonStripGap >= 4.0,
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setWebtoonStripGap(v ? 8.0 : 0.0),
          ),
          SwitchListTile(
            title: Text(T.mangaCoverSoloTitle),
            subtitle: Text(T.mangaCoverSoloSub),
            value: settings.mangaFirstPageSolo,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setMangaFirstPageSolo(v),
          ),
          SwitchListTile(
            title: Text(T.viewerFilmstripTitle),
            subtitle: Text(T.viewerFilmstripSub),
            value: settings.viewerFilmstripVisible,
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setViewerFilmstripVisible(v),
          ),
          const Divider(),
          SectionHeader(title: T.sectionSlideshow),
          ListTile(
            title: Text(T.autoInterval),
            subtitle: Text('${settings.slideshowInterval} ${T.seconds}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: T.decrease,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: settings.slideshowInterval > 1
                      ? () => ref.read(settingsProvider.notifier).setSlideshowInterval(settings.slideshowInterval - 1)
                      : null,
                ),
                Text('${settings.slideshowInterval}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                IconButton(
                  tooltip: T.increase,
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: settings.slideshowInterval < 60
                      ? () => ref.read(settingsProvider.notifier).setSlideshowInterval(settings.slideshowInterval + 1)
                      : null,
                ),
              ],
            ),
          ),
          // 预加载直接影响翻页手感与流量：0 关闭、越大越顺滑但更费流量。
          // 只预取当前页前后各 N 张，不预取整页画廊。
          ListTile(
            title: Text(T.viewerPreload),
            subtitle: Text(T.viewerPreloadSub(settings.viewerPreloadCount)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: T.decrease,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: settings.viewerPreloadCount > minViewerPreloadCount
                      ? () => ref.read(settingsProvider.notifier).setViewerPreloadCount(settings.viewerPreloadCount - 1)
                      : null,
                ),
                Text('${settings.viewerPreloadCount}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                IconButton(
                  tooltip: T.increase,
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: settings.viewerPreloadCount < maxViewerPreloadCount
                      ? () => ref.read(settingsProvider.notifier).setViewerPreloadCount(settings.viewerPreloadCount + 1)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
