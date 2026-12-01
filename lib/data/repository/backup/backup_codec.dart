// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

/// 备份格式的**纯逻辑**：组装导出封套、校验版本、按段合并导入。
///
/// 抽出来的理由：H6 的四类缺陷（可达性/完整性/容错/语义）里，只有最后两类
/// 是可以用单测钉住的——合并语义和逐条容错一旦回归，用户丢的是数据，不是
/// 一次点击。放在页面里就只能靠手工点。
library;

import 'dart:convert';

import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/data/repository/favorites/smart_favorite_rules_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/foundation/util/pure_crypto.dart';

/// 当前支持的备份格式版本（v4 新增 SHA-256 完整性校验、智能规则与自定义词典）。
const int kBackupSchemaVersion = 4;

/// 备份里的数据段名（导出与导入共用一份，避免两边写错字符串）。
const String kBackupSectionSettings = 'settings';
const String kBackupSectionServers = 'servers';
const String kBackupSectionBlockedTags = 'blockedTags';
const String kBackupSectionFavorites = 'favorites';
const String kBackupSectionFavoriteCollections = 'favoriteCollections';
const String kBackupSectionSmartRules = 'smartRules';
const String kBackupSectionCustomTagDict = 'customTagDict';
const String kBackupSectionSearchHistory = 'searchHistory';
const String kBackupSectionDownloads = 'downloads';
const String kBackupSectionHistory = 'history';
const String kBackupSectionSavedSearches = 'savedSearches';
const String kBackupSectionPoolProgress = 'poolProgress';
const String kBackupSectionLegacyHosts = 'hosts';

/// 规范化 JSON 序列化（递归按 Map 键排序），用于稳定的 SHA-256 完整性校验。
String canonicalJsonEncode(Object? value) {
  Object? normalize(Object? node) {
    if (node is Map) {
      final keys = node.keys.map((k) => k.toString()).toList()..sort();
      return <String, Object?>{
        for (final k in keys) k: normalize(node[k]),
      };
    }
    if (node is List) {
      return node.map(normalize).toList(growable: false);
    }
    return node;
  }

  return jsonEncode(normalize(value));
}

/// 计算备份 `data` 段的 SHA-256 完整性校验摘要。
String computeBackupIntegrityDigest(Map<String, dynamic> data) =>
    PureCrypto.sha256Hex(utf8.encode(canonicalJsonEncode(data)));

/// 校验备份封套完整性：
/// - 含 `integritySha256` 字段时返回 `true`（一致）或 `false`（已篡改/损坏）
/// - 旧版 v1–v3 不含摘要字段时返回 `null`（兼容跳过校验）
bool? verifyBackupIntegrity(Map<String, dynamic> payload) {
  final expected = payload['integritySha256'];
  if (expected == null) return null;
  if (expected is! String || expected.trim().isEmpty) return false;
  final rawData = payload['data'];
  if (rawData is! Map) return false;
  final actual = computeBackupIntegrityDigest(Map<String, dynamic>.from(rawData));
  return PureCrypto.constantTimeEquals(
    utf8.encode(actual),
    utf8.encode(expected.trim().toLowerCase()),
  );
}

/// 组装导出封套。
///
/// 不含凭据（apiKey/login）：见 [BooruServer.toBackupJson]。
Map<String, dynamic> buildBackupPayload({
  required Map<String, dynamic> settings,
  required List<BooruServer> servers,
  required List<BooruTag> blockedTags,
  required List<BooruPost> favorites,
  List<FavoriteCollection> favoriteCollections = const [],
  List<SmartFavoriteRule> smartRules = const [],
  Map<String, Map<String, String>> customTagDict = const {},
  required List<dynamic> searchHistory,
  required List<DownloadEntry> downloads,
  required List<HistoryEntry> history,
  List<SavedSearch> savedSearches = const [],
  List<PoolProgress> poolProgress = const [],
  Set<String>? includedSections,
  DateTime? timestamp,
}) {
  bool include(String section) =>
      includedSections == null || includedSections.contains(section);

  final data = <String, dynamic>{
    if (include(kBackupSectionSettings)) kBackupSectionSettings: settings,
    if (include(kBackupSectionServers)) ...{
      'serverCount': servers.length,
      kBackupSectionServers: servers.map((s) => s.toBackupJson()).toList(),
    },
    if (include(kBackupSectionBlockedTags))
      kBackupSectionBlockedTags: blockedTags.map((t) => t.toJson()).toList(),
    if (include(kBackupSectionFavorites))
      kBackupSectionFavorites: favorites.map((f) => f.toJson()).toList(),
    if (include(kBackupSectionFavoriteCollections) &&
        favoriteCollections.isNotEmpty)
      kBackupSectionFavoriteCollections:
          favoriteCollections.map((c) => c.toJson()).toList(),
    if (include(kBackupSectionSmartRules) && smartRules.isNotEmpty)
      kBackupSectionSmartRules: smartRules.map((r) => r.toJson()).toList(),
    if (include(kBackupSectionCustomTagDict) && customTagDict.isNotEmpty)
      kBackupSectionCustomTagDict: customTagDict,
    if (include(kBackupSectionSearchHistory))
      kBackupSectionSearchHistory: searchHistory,
    if (include(kBackupSectionDownloads))
      kBackupSectionDownloads: downloads.map((d) => d.toJson()).toList(),
    if (include(kBackupSectionHistory))
      kBackupSectionHistory: history.map((h) => h.toJson()).toList(),
    if (include(kBackupSectionSavedSearches))
      kBackupSectionSavedSearches:
          savedSearches.map((s) => s.toJson()).toList(),
    if (include(kBackupSectionPoolProgress))
      kBackupSectionPoolProgress: poolProgress.map((p) => p.toJson()).toList(),
  };

  return <String, dynamic>{
    'version': kBackupSchemaVersion,
    'timestamp': (timestamp ?? DateTime.now()).toIso8601String(),
    'integritySha256': computeBackupIntegrityDigest(data),
    'data': data,
  };
}

/// 备份版本是否可导入：比当前代码更新的格式必须拒绝，
/// 否则等于用新结构的数据去写旧结构。
bool isBackupVersionSupported(Object? version) {
  final value = version is num ? version.toInt() : 1;
  return value <= kBackupSchemaVersion;
}

/// 一段导入的结果：合并后的完整列表 + 成功/跳过计数。
class SectionImport<T> {
  const SectionImport(this.items, {required this.ok, required this.skipped});

  final List<T> items;
  final int ok;
  final int skipped;

  int get total => ok + skipped;
}

/// 各段的合并规则。
///
/// 统一口径：**逐条容错**（坏记录只跳过它自己，不像此前那样一条坏记录就
/// 中断整段并让已写入的部分没有提示），**合并而非替换**（除了设置，
/// 它有覆盖语义是刻意的）。
class BackupMerger {
  BackupMerger._();

  /// 逐条解析：单条坏记录只跳过它自己。
  static SectionImport<T> parse<T>(
    List<dynamic> raw,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    final out = <T>[];
    var ok = 0;
    var skipped = 0;
    for (final item in raw) {
      try {
        if (item is! Map) throw const FormatException('not an object');
        out.add(fromJson(Map<String, dynamic>.from(item)));
        ok++;
      } catch (_) {
        skipped++;
      }
    }
    return SectionImport(out, ok: ok, skipped: skipped);
  }

  /// 服务器：按 id 去重合并（同 id 以已有的为准）。
  static SectionImport<BooruServer> servers(
    List<BooruServer> existing,
    List<dynamic> raw,
  ) {
    final parsed = parse(raw, BooruServer.fromJson);
    final merged = [...existing];
    final seen = merged.map((s) => s.id).toSet();
    for (final server in parsed.items) {
      if (seen.add(server.id)) merged.add(server);
    }
    return SectionImport(merged, ok: parsed.ok, skipped: parsed.skipped);
  }

  /// 收藏：按 serverId|id 去重（不同站点的同号帖子是两条）。
  static SectionImport<BooruPost> favorites(
    List<BooruPost> existing,
    List<dynamic> raw,
  ) {
    final parsed = parse(raw, BooruPost.fromJson);
    final merged = [...existing];
    final seen = merged.map(_postKey).toSet();
    for (final post in parsed.items) {
      if (seen.add(_postKey(post))) merged.add(post);
    }
    return SectionImport(merged, ok: parsed.ok, skipped: parsed.skipped);
  }

  /// 下载记录：按 serverId|postId 去重。
  ///
  /// 此前只比 postId：不同站点的同号帖子会被当成重复而少导入。
  static SectionImport<DownloadEntry> downloads(
    List<DownloadEntry> existing,
    List<dynamic> raw,
  ) {
    final parsed = parse(raw, DownloadEntry.fromJson);
    final merged = [...existing];
    final seen = merged.map((d) => '${d.serverId}|${d.postId}').toSet();
    for (final entry in parsed.items) {
      if (seen.add('${entry.serverId}|${entry.postId}')) merged.add(entry);
    }
    return SectionImport(merged, ok: parsed.ok, skipped: parsed.skipped);
  }

  /// 浏览历史：按 serverId|postId 合并，保留 viewedAt **较新**的一条，
  /// 按时间倒序，上限 [max]。
  static SectionImport<HistoryEntry> history(
    List<HistoryEntry> existing,
    List<dynamic> raw, {
    required int max,
  }) {
    final parsed = parse(raw, HistoryEntry.fromJson);
    final merged = <String, HistoryEntry>{
      for (final entry in existing) _historyKey(entry): entry,
    };
    for (final entry in parsed.items) {
      final key = _historyKey(entry);
      final older = merged[key];
      if (older == null || entry.viewedAt.isAfter(older.viewedAt)) {
        merged[key] = entry;
      }
    }
    final list = merged.values.toList()
      ..sort((a, b) => b.viewedAt.compareTo(a.viewedAt));
    if (list.length > max) list.removeRange(max, list.length);
    return SectionImport(list, ok: parsed.ok, skipped: parsed.skipped);
  }

  /// 保存搜索：按 id 或 query/rating/serverId 去重，本地条目优先。
  static SectionImport<SavedSearch> savedSearches(
    List<SavedSearch> existing,
    List<dynamic> raw,
  ) {
    var skipped = 0;
    final merged = [...existing];
    for (final item in raw) {
      try {
        if (item is! Map) throw const FormatException('not an object');
        final entry = SavedSearch.fromJson(Map<String, dynamic>.from(item));
        if (entry == null) {
          skipped++;
          continue;
        }
        final duplicate = merged.any((old) =>
            old.id == entry.id ||
            (old.query == entry.query &&
                (old.rating ?? '') == (entry.rating ?? '') &&
                old.serverId == entry.serverId));
        if (!duplicate) merged.add(entry);
      } catch (_) {
        skipped++;
      }
    }
    final limited = merged.length > SavedSearchRepo.maxEntries
        ? merged.sublist(0, SavedSearchRepo.maxEntries)
        : merged;
    return SectionImport(limited, ok: raw.length - skipped, skipped: skipped);
  }

  /// 图集进度：按 serverId|poolId 合并，保留最新位置并限制仓库容量。
  static SectionImport<PoolProgress> poolProgress(
    List<PoolProgress> existing,
    List<dynamic> raw, {
    int max = PoolProgressRepo.maxEntries,
  }) {
    final parsed = parse(raw, (json) {
      final entry = PoolProgress.fromJson(json);
      if (entry == null) throw const FormatException('missing pool id');
      return entry;
    });
    final merged = <String, PoolProgress>{
      for (final entry in existing) _poolProgressKey(entry): entry,
    };
    for (final entry in parsed.items) {
      final key = _poolProgressKey(entry);
      final old = merged[key];
      if (old == null || entry.updatedAt.isAfter(old.updatedAt)) {
        merged[key] = entry;
      }
    }
    final items = merged.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (items.length > max) items.removeRange(max, items.length);
    return SectionImport(items, ok: parsed.ok, skipped: parsed.skipped);
  }

  static String _poolProgressKey(PoolProgress entry) =>
      '${entry.serverId}|${entry.poolId}';

  /// 搜索历史：**合并**而非替换（此前 replaceAll 会把当前记录静默清空）：
  /// 现有条目在前，导入条目去重后追加，保留前 [max] 条。
  ///
  /// 同时接受两种元素：v1 的裸关键词字符串，以及 v2 带排序/评级/站点的
  /// Map。老备份不会被判成坏数据，新备份也不会把上下文丢在导入这一步。
  static SectionImport<SearchHistoryEntry> searchHistory(
    List<SearchHistoryEntry> existing,
    List<dynamic> raw, {
    int max = 20,
  }) {
    var skipped = 0;
    final merged = <SearchHistoryEntry>[];
    void add(SearchHistoryEntry entry) {
      if (entry.query.trim().isEmpty) return;
      if (merged.any((e) => e.sameIdentity(entry))) return;
      merged.add(entry);
    }

    for (final entry in existing) {
      add(entry);
    }
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is String) {
        final query = item.trim();
        if (query.isEmpty) {
          skipped++;
          continue;
        }
        // v1 没有时间字段：给导入项一个足够旧的时间，避免把本地刚刚搜过
        // 的记录挤到列表底部（最终展示仍按置顶 + 最近使用排序）。
        add(SearchHistoryEntry.create(
          query: query,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0)
              .subtract(Duration(milliseconds: i)),
        ));
        continue;
      }
      if (item is Map) {
        try {
          final parsed =
              SearchHistoryEntry.fromJson(Map<String, dynamic>.from(item));
          if (parsed == null) {
            skipped++;
          } else {
            add(parsed);
          }
        } catch (_) {
          skipped++;
        }
        continue;
      }
      skipped++;
    }
    final limited = merged.length > max ? merged.sublist(0, max) : merged;
    return SectionImport(
      limited,
      ok: raw.length - skipped,
      skipped: skipped,
    );
  }

  static SectionImport<FavoriteCollection> favoriteCollections(
    List<FavoriteCollection> existing,
    List<dynamic> raw, {
    int max = FavoriteCollectionsRepo.maxCollections,
  }) {
    final parsed = parse(raw, (json) {
      final entry = FavoriteCollection.fromJson(json);
      if (entry == null) throw const FormatException('invalid collection');
      return entry;
    });
    final merged = [...existing];
    for (final col in parsed.items) {
      final idx = merged.indexWhere(
        (c) => c.id == col.id || c.name.toLowerCase() == col.name.toLowerCase(),
      );
      if (idx >= 0) {
        final cur = merged[idx];
        final seen = cur.postKeys.toSet();
        final combinedKeys = <String>[
          ...cur.postKeys,
          for (final k in col.postKeys)
            if (seen.add(k)) k,
        ];
        merged[idx] = cur.copyWith(postKeys: combinedKeys);
      } else if (merged.length < max) {
        merged.add(col);
      }
    }
    return SectionImport(merged, ok: parsed.ok, skipped: parsed.skipped);
  }

  /// 智能收藏规则：按 id 或同名去重合并（保留已有本地条目）。
  static SectionImport<SmartFavoriteRule> smartRules(
    List<SmartFavoriteRule> existing,
    List<dynamic> raw,
  ) {
    final parsed = parse(raw, (json) {
      final entry = SmartFavoriteRule.fromJson(json);
      if (entry.name.isEmpty) throw const FormatException('empty rule name');
      return entry;
    });
    final merged = [...existing];
    for (final rule in parsed.items) {
      final dup = merged.any(
        (r) => r.id == rule.id || r.name.toLowerCase() == rule.name.toLowerCase(),
      );
      if (!dup) merged.add(rule);
    }
    return SectionImport(merged, ok: parsed.ok, skipped: parsed.skipped);
  }

  static String _postKey(BooruPost post) => '${post.serverId}|${post.id}';

  static String _historyKey(HistoryEntry entry) =>
      '${entry.serverId}|${entry.postId}';
}
