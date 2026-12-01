// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/analytics/library_insights.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// 离线图库洞察看板：100% 本地统计，严格遵守安全模式与黑名单过滤。
class LibraryInsightsPage extends ConsumerWidget {
  const LibraryInsightsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = ref.watch(userFavoritesRepoProvider).getAll();
    final history = ref.watch(userHistoryRepoProvider).getAll();
    final safeMode = ref.watch(settingsProvider.select((s) => s.safeMode));
    final blacklist = ref.watch(compiledBlacklistProvider);
    final servers = () {
      try {
        return {
          for (final s in ref.watch(userServerRepoProvider).getAll()) s.id: s.name,
        };
      } catch (_) {
        return const <String, String>{};
      }
    }();

    final snapshot = computeLibraryInsights(
      favorites: favs,
      history: history,
      safeMode: safeMode,
      blacklist: blacklist,
    );
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(T.libraryInsightsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _StatCard(
                icon: Icons.favorite_outline,
                label: T.favorites,
                value: '${snapshot.totalFavorites}',
              ),
              _StatCard(
                icon: Icons.history,
                label: T.history,
                value: '${snapshot.totalHistory}',
              ),
              _StatCard(
                icon: Icons.hd_outlined,
                label: T.insightsHighRes,
                value: '${snapshot.highResCount}',
              ),
              _StatCard(
                icon: Icons.ondemand_video_outlined,
                label: T.collectionVideos,
                value: '${snapshot.videoCount}',
              ),
            ],
          ),
          const SizedBox(height: 16),
          SectionHeader(title: T.insightsRatingBreakdown),
          for (final (code, label, color) in [
            ('s', T.safe, Colors.green),
            ('q', T.questionable, Colors.orange),
            ('e', T.explicit, Colors.red),
          ])
            _DistributionRow(
              label: label,
              count: snapshot.ratingBreakdown[code] ?? 0,
              total: snapshot.totalFavorites,
              color: color,
            ),
          if (snapshot.serverBreakdown.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(title: T.insightsByServer),
            for (final entry in snapshot.serverBreakdown.entries)
              _DistributionRow(
                label: servers[entry.key] ?? entry.key,
                count: entry.value,
                total: snapshot.totalFavorites,
                color: cs.primary,
              ),
          ],
          if (snapshot.topTags.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(title: T.insightsTopTags),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in snapshot.topTags)
                  ActionChip(
                    label: Text(
                      '${item.tag} (${item.count})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => context.push(
                      '/search',
                      extra: <String, dynamic>{'initialQuery': item.tag},
                    ),
                  ),
              ],
            ),
          ],
          if (snapshot.topArtists.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(title: T.insightsTopArtists),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in snapshot.topArtists)
                  ActionChip(
                    avatar: const Icon(Icons.brush_outlined, size: 15),
                    label: Text(
                      '${item.tag} (${item.count})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => context.push(
                      '/search',
                      extra: <String, dynamic>{'initialQuery': item.tag},
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 152,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withOpacity(0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: cs.primary),
          const SizedBox(height: 6),
          Text(
            value,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _DistributionRow extends StatelessWidget {
  const _DistributionRow({
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });

  final String label;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ratio = total > 0 ? (count / total).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
              Text(
                '$count (${(ratio * 100).round()}%)',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              color: color,
              backgroundColor: color.withOpacity(0.14),
            ),
          ),
        ],
      ),
    );
  }
}
