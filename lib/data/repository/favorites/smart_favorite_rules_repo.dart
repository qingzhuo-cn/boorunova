// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final smartFavoriteRulesRepoProvider = Provider<SmartFavoriteRulesRepo>((ref) {
  return SmartFavoriteRulesRepo();
});

/// 收藏夹排序方式。
enum FavoriteSortMode {
  newest,
  oldest,
  scoreDesc,
  resolutionDesc,
  random,
}

/// 用户自定义智能画集规则（纯本地动态过滤，支持多条件组合）。
class SmartFavoriteRule {
  const SmartFavoriteRule({
    required this.id,
    required this.name,
    this.includeTags = const [],
    this.excludeTags = const [],
    this.rating,
    this.serverId,
    this.minWidth,
    this.minHeight,
    this.minScore,
    this.orientation = 'any',
    this.mediaKind = 'any',
    this.downloadedOnly = false,
  });

  factory SmartFavoriteRule.fromJson(Map<String, dynamic> json) =>
      SmartFavoriteRule(
        id: json['id']?.toString() ?? const Uuid().v4(),
        name: json['name']?.toString().trim() ?? '',
        includeTags: json['includeTags'] is List
            ? (json['includeTags'] as List)
                .map((e) => e.toString().trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
            : const [],
        excludeTags: json['excludeTags'] is List
            ? (json['excludeTags'] as List)
                .map((e) => e.toString().trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
            : const [],
        rating: _optNonEmpty(json['rating']),
        serverId: _optNonEmpty(json['serverId']),
        minWidth: (json['minWidth'] as num?)?.toInt(),
        minHeight: (json['minHeight'] as num?)?.toInt(),
        minScore: (json['minScore'] as num?)?.toInt(),
        orientation: const ['any', 'portrait', 'landscape', 'square']
                .contains(json['orientation'])
            ? json['orientation'] as String
            : 'any',
        mediaKind: const ['any', 'image', 'video'].contains(json['mediaKind'])
            ? json['mediaKind'] as String
            : 'any',
        downloadedOnly: json['downloadedOnly'] == true,
      );

  static String? _optNonEmpty(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  final String id;
  final String name;
  final List<String> includeTags;
  final List<String> excludeTags;
  final String? rating;
  final String? serverId;
  final int? minWidth;
  final int? minHeight;
  final int? minScore;
  final String orientation;
  final String mediaKind;
  final bool downloadedOnly;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (includeTags.isNotEmpty) 'includeTags': includeTags,
        if (excludeTags.isNotEmpty) 'excludeTags': excludeTags,
        if (rating != null) 'rating': rating,
        if (serverId != null) 'serverId': serverId,
        if (minWidth != null) 'minWidth': minWidth,
        if (minHeight != null) 'minHeight': minHeight,
        if (minScore != null) 'minScore': minScore,
        if (orientation != 'any') 'orientation': orientation,
        if (mediaKind != 'any') 'mediaKind': mediaKind,
        if (downloadedOnly) 'downloadedOnly': true,
      };
}

/// 纯函数判断单条收藏是否满足自定义智能规则。
bool matchesSmartRule(
  BooruPost post,
  SmartFavoriteRule rule, {
  Set<String> downloadedKeys = const {},
}) {
  if (rule.rating != null &&
      post.rating.toLowerCase() != rule.rating!.toLowerCase()) {
    return false;
  }
  if (rule.serverId != null && post.serverId != rule.serverId) {
    return false;
  }
  if (rule.minWidth != null && post.width > 0 && post.width < rule.minWidth!) {
    return false;
  }
  if (rule.minHeight != null &&
      post.height > 0 &&
      post.height < rule.minHeight!) {
    return false;
  }
  if (rule.minScore != null && post.score < rule.minScore!) {
    return false;
  }

  final isVideo = isVideoPost(PostSummary.fromBooruPost(post));
  if (rule.mediaKind == 'video' && !isVideo) return false;
  if (rule.mediaKind == 'image' && isVideo) return false;

  if (rule.orientation != 'any') {
    final ratio = (post.width > 0 && post.height > 0)
        ? (post.width / post.height)
        : post.aspectRatio;
    switch (rule.orientation) {
      case 'portrait':
        if (ratio > 0.85) return false;
      case 'landscape':
        if (ratio < 1.2) return false;
      case 'square':
        if (ratio < 0.85 || ratio > 1.2) return false;
    }
  }

  if (rule.downloadedOnly) {
    final key = '${post.serverId}|${post.id}';
    if (!downloadedKeys.contains(key)) return false;
  }

  if (rule.includeTags.isNotEmpty || rule.excludeTags.isNotEmpty) {
    final lowerTags =
        post.tags.map((t) => t.trim().toLowerCase()).toSet();
    for (final inc in rule.includeTags) {
      if (!lowerTags.any((t) => t == inc || t.contains(inc))) return false;
    }
    for (final exc in rule.excludeTags) {
      if (lowerTags.any((t) => t == exc || t.contains(exc))) return false;
    }
  }
  return true;
}

/// 纯函数对收藏结果集按 [mode] 排序（不修改输入列表）。
List<BooruPost> sortFavorites(
  List<BooruPost> posts,
  FavoriteSortMode mode, {
  int? randomSeed,
}) {
  if (posts.length <= 1 || mode == FavoriteSortMode.newest) {
    return List<BooruPost>.of(posts, growable: false);
  }
  final copy = List<BooruPost>.of(posts);
  switch (mode) {
    case FavoriteSortMode.newest:
      return copy;
    case FavoriteSortMode.oldest:
      return copy.reversed.toList(growable: false);
    case FavoriteSortMode.scoreDesc:
      copy.sort((a, b) => b.score.compareTo(a.score));
      return copy;
    case FavoriteSortMode.resolutionDesc:
      copy.sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));
      return copy;
    case FavoriteSortMode.random:
      copy.shuffle(math.Random(randomSeed));
      return copy;
  }
}

/// 自定义智能画集规则仓库（持久化于 Hive `settingsBox`）。
class SmartFavoriteRulesRepo {
  static const String _key = 'smart_favorite_rules_v1';

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  List<SmartFavoriteRule> getAll() {
    try {
      return _store
          .read()
          .map(SmartFavoriteRule.fromJson)
          .where((r) => r.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsert(SmartFavoriteRule rule) async {
    await _store.update((items) {
      final filtered = items
          .where((m) => m['id']?.toString() != rule.id)
          .toList();
      filtered.add(rule.toJson());
      return filtered;
    });
  }

  Future<void> delete(String id) async {
    await _store.update(
      (items) => items.where((m) => m['id']?.toString() != id).toList(),
    );
  }

  Future<void> replaceAll(List<SmartFavoriteRule> rules) async {
    await _store.write(rules.map((r) => r.toJson()).toList());
  }
}
