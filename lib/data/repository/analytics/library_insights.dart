// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/blacklist_rule.dart';

/// 本地标签频次统计条目。
class TagFrequencyItem {
  const TagFrequencyItem({required this.tag, required this.count});

  final String tag;
  final int count;
}

/// 本地标签共现推荐条目。
class CooccurringTagSuggestion {
  const CooccurringTagSuggestion({
    required this.tag,
    required this.coCount,
    required this.score,
  });

  final String tag;
  final int coCount;
  final double score;
}

/// 本地离线图库洞察快照（100% 本机计算，严格遵守安全模式与黑名单过滤）。
class LibraryInsightsSnapshot {
  const LibraryInsightsSnapshot({
    required this.totalFavorites,
    required this.totalHistory,
    required this.ratingBreakdown,
    required this.serverBreakdown,
    required this.topTags,
    required this.topArtists,
    required this.videoCount,
    required this.highResCount,
  });

  final int totalFavorites;
  final int totalHistory;
  final Map<String, int> ratingBreakdown;
  final Map<String, int> serverBreakdown;
  final List<TagFrequencyItem> topTags;
  final List<TagFrequencyItem> topArtists;
  final int videoCount;
  final int highResCount;
}

/// 纯函数计算本地图库洞察统计（支持安全模式与黑名单过滤）。
LibraryInsightsSnapshot computeLibraryInsights({
  required List<BooruPost> favorites,
  required List<HistoryEntry> history,
  bool safeMode = false,
  CompiledBlacklist? blacklist,
  int topLimit = 15,
}) {
  bool allowedPost(PostSummary post) {
    if (safeMode && post.rating.toLowerCase() != 's') return false;
    if (blacklist != null && isPostBlocked(post, blacklist)) {
      return false;
    }
    return true;
  }

  final visibleFavs = <BooruPost>[];
  for (final fav in favorites) {
    if (allowedPost(PostSummary.fromBooruPost(fav))) visibleFavs.add(fav);
  }
  final visibleHistory = <HistoryEntry>[];
  for (final entry in history) {
    if (allowedPost(entry.toPostSummary())) visibleHistory.add(entry);
  }

  final ratingCounts = <String, int>{'s': 0, 'q': 0, 'e': 0};
  final serverCounts = <String, int>{};
  final tagCounts = <String, int>{};
  final artistCounts = <String, int>{};
  var videoCount = 0;
  var highResCount = 0;

  for (final fav in visibleFavs) {
    final r = fav.rating.toLowerCase();
    ratingCounts[r] = (ratingCounts[r] ?? 0) + 1;
    final srv = fav.serverId.isEmpty ? 'unknown' : fav.serverId;
    serverCounts[srv] = (serverCounts[srv] ?? 0) + 1;

    final summary = PostSummary.fromBooruPost(fav);
    if (isVideoPost(summary)) videoCount++;
    if (fav.width >= 1920 || fav.height >= 1920) highResCount++;

    final seenTags = <String>{};
    for (final raw in fav.tags) {
      final tag = raw.trim().toLowerCase();
      if (tag.isNotEmpty && seenTags.add(tag)) {
        tagCounts[tag] = (tagCounts[tag] ?? 0) + 1;
      }
    }
    final seenArtists = <String>{};
    for (final raw in fav.tagArtist) {
      final artist = raw.trim().toLowerCase();
      if (artist.isNotEmpty && seenArtists.add(artist)) {
        artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
      }
    }
  }

  List<TagFrequencyItem> topOf(Map<String, int> map) {
    final sorted = map.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });
    return sorted
        .take(topLimit)
        .map((e) => TagFrequencyItem(tag: e.key, count: e.value))
        .toList(growable: false);
  }

  return LibraryInsightsSnapshot(
    totalFavorites: visibleFavs.length,
    totalHistory: visibleHistory.length,
    ratingBreakdown: ratingCounts,
    serverBreakdown: serverCounts,
    topTags: topOf(tagCounts),
    topArtists: topOf(artistCounts),
    videoCount: videoCount,
    highResCount: highResCount,
  );
}

/// 纯离线标签共现推荐：基于用户本地收藏与历史统计与 [seedTags] 共同出现的关联标签。
///
/// 评分采用归一化余弦相似度：`coCount / sqrt(freq[candidate] * seedPostCount)`，
/// 既能找出精准搭配标签，又不会让 `1girl` / `solo` 等超高频泛化标签霸榜。
List<CooccurringTagSuggestion> rankCooccurringTags({
  required List<PostSummary> corpus,
  required Iterable<String> seedTags,
  bool safeMode = false,
  CompiledBlacklist? blacklist,
  int limit = 10,
}) {
  final seeds = seedTags
      .map((t) => t.trim().toLowerCase())
      .where((t) => t.isNotEmpty && !t.startsWith('-') && !t.contains(':'))
      .toSet();
  if (seeds.isEmpty || corpus.isEmpty) return const [];

  final filtered = <List<String>>[];
  final globalFreq = <String, int>{};

  for (final post in corpus) {
    if (safeMode && post.rating.toLowerCase() != 's') continue;
    if (blacklist != null && isPostBlocked(post, blacklist)) continue;
    final tags = post.tags
        .map((t) => t.trim().toLowerCase())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (tags.isEmpty) continue;
    filtered.add(tags);
    for (final t in tags) {
      globalFreq[t] = (globalFreq[t] ?? 0) + 1;
    }
  }

  var seedPostCount = 0;
  final coCounts = <String, int>{};
  for (final tags in filtered) {
    final tagSet = tags.toSet();
    final matchedSeed = seeds.any(tagSet.contains);
    if (!matchedSeed) continue;
    seedPostCount++;
    for (final candidate in tagSet) {
      if (seeds.contains(candidate)) continue;
      coCounts[candidate] = (coCounts[candidate] ?? 0) + 1;
    }
  }

  if (seedPostCount == 0 || coCounts.isEmpty) return const [];
  final minCoCount = filtered.length >= 20 ? 2 : 1;

  final scored = <CooccurringTagSuggestion>[];
  for (final entry in coCounts.entries) {
    if (entry.value < minCoCount) continue;
    final freq = globalFreq[entry.key] ?? entry.value;
    final denom = math.sqrt(freq * seedPostCount);
    final score = denom > 0 ? entry.value / denom : 0.0;
    scored.add(CooccurringTagSuggestion(
      tag: entry.key,
      coCount: entry.value,
      score: score,
    ));
  }

  scored.sort((a, b) {
    final cmp = b.score.compareTo(a.score);
    if (cmp != 0) return cmp;
    final c2 = b.coCount.compareTo(a.coCount);
    return c2 != 0 ? c2 : a.tag.compareTo(b.tag);
  });

  return scored.length > limit ? scored.sublist(0, limit) : scored;
}
