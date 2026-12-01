// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/util/json_safe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final searchHistoryRepoProvider = Provider<SearchHistoryRepo>((ref) {
  return SearchHistoryRepo();
});

/// 一条搜索历史。
///
/// 此前历史只是裸字符串，用户点回一条旧记录时排序与评级已经丢了，只能拿
/// 当前页面的筛选条件重跑——「再搜一次」和当初那次并不是同一个查询。
/// 这里把上下文一起存下来；站点也只记 id，重搜时能显示来源而不必猜测。
class SearchHistoryEntry {
  const SearchHistoryEntry({
    required this.query,
    this.sort = '',
    this.rating,
    this.serverId = '',
    this.pinned = false,
    required this.updatedAt,
  });

  /// 用户输入的原始关键词（不含排序元标签）。
  final String query;

  /// 排序元标签（`order:score` 等）；空串表示站点默认排序。
  final String sort;

  /// 结构化评级短码（`s`/`q`/`e`/`any`）；null 表示未显式筛选。
  final String? rating;

  /// 所属站点 id；空串表示未记录（老数据）。
  final String serverId;

  /// 置顶：始终排在未置顶记录之前，且不会被条数上限轻易挤掉。
  final bool pinned;

  final DateTime updatedAt;

  static SearchHistoryEntry create({
    required String query,
    String sort = '',
    String? rating,
    String serverId = '',
    bool pinned = false,
    DateTime? updatedAt,
  }) =>
      SearchHistoryEntry(
        query: query,
        sort: sort,
        rating: rating,
        serverId: serverId,
        pinned: pinned,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  /// 同一条历史的身份：关键词 + 排序 + 评级 + 站点。
  ///
  /// 同一关键词在不同评级/排序下是两个有用的查询，不应互相覆盖。
  bool sameIdentity(SearchHistoryEntry other) =>
      query == other.query &&
      sort == other.sort &&
      (rating ?? '') == (other.rating ?? '') &&
      serverId == other.serverId;

  SearchHistoryEntry copyWith({
    String? query,
    String? sort,
    String? rating,
    String? serverId,
    bool? pinned,
    DateTime? updatedAt,
  }) =>
      SearchHistoryEntry(
        query: query ?? this.query,
        sort: sort ?? this.sort,
        rating: rating ?? this.rating,
        serverId: serverId ?? this.serverId,
        pinned: pinned ?? this.pinned,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static SearchHistoryEntry? fromJson(Map<String, dynamic> json) {
    final query = (json['q'] ?? json['query'])?.toString().trim() ?? '';
    if (query.isEmpty) return null;
    final at = DateTime.tryParse(json['at']?.toString() ?? '');
    return SearchHistoryEntry(
      query: query,
      sort: json['sort']?.toString() ?? '',
      rating: (json['rating']?.toString().isEmpty ?? true)
          ? null
          : json['rating'].toString(),
      serverId: json['serverId']?.toString() ?? '',
      pinned: json['pinned'] == true,
      updatedAt: at ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'q': query,
        if (sort.isNotEmpty) 'sort': sort,
        if (rating != null) 'rating': rating,
        if (serverId.isNotEmpty) 'serverId': serverId,
        if (pinned) 'pinned': true,
        'at': updatedAt.toIso8601String(),
      };
}

/// 搜索历史仓库。
///
/// 迁移到 [JsonListStore] 的理由：此前是「读全量 → 改 → 整键覆写」，两个
/// 入口并发（搜索页 add + 设置页清除）会互相覆盖；解码失败还会被当成空列表，
/// 紧接着一次 add 就把用户的历史整键写没。
class SearchHistoryRepo {
  static const _key = 'search_history';

  /// 历史条数上限。
  static const int maxEntries = 20;

  /// 老格式（裸字符串数组）是否已转换。
  static bool _legacyConverted = false;

  static JsonListStore get _store =>
      JsonListStore(HiveSetup.settingsBox, _key);

  /// 元素在 JSON 里的键名（沿用老格式的 `q`）。
  static const String _field = 'q';

  /// 老格式是 `jsonEncode(List<String>)`。
  ///
  /// [JsonListStore.read] 只认 Map 元素，直接切过去会把现有历史**全部丢掉**
  /// 并在下一次写入时把空结果固化——所以第一次访问时先原地转换一次：
  /// `['a','b']` → `{'_v':2,'items':[{'q':'a'},{'q':'b'}]}`。
  static void _convertLegacyIfNeeded() {
    if (_legacyConverted) return;
    _legacyConverted = true;
    final raw = asStringOrNull(HiveSetup.settingsBox.get(_key));
    if (raw == null || raw.isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      // 畸形值交给 JsonListStore 的隔离逻辑处理
      return;
    }
    // 已经是封套（Map）就不是老格式
    if (decoded is! List) return;
    final now = DateTime.now();
    final items = <Map<String, dynamic>>[
      for (var i = 0; i < decoded.length; i++)
        if (decoded[i] is String && (decoded[i] as String).isNotEmpty)
          SearchHistoryEntry.create(
            query: decoded[i] as String,
            // 老数组第一项最新：用递减时间保留原顺序，避免排序后次序打乱。
            updatedAt: now.subtract(Duration(milliseconds: i)),
          ).toJson(),
    ];
    // put 先更新内存值再落盘，读路径立刻能看到转换结果
    HiveSetup.settingsBox.put(
      _key,
      jsonEncode(<String, dynamic>{
        '_v': JsonListStore.schemaVersion,
        'items': items,
      }),
    );
  }

  /// 兼容旧调用方：只取关键词（备份 v1 / 计数等仍可直接使用）。
  ///
  /// 需要排序、评级、站点与置顶状态时用 [getEntries]。
  List<String> getAll() => getEntries().map((e) => e.query).toList();

  /// 全部历史，置顶优先，其余按最近使用时间倒序。
  List<SearchHistoryEntry> getEntries() {
    _convertLegacyIfNeeded();
    final parsed = <(int, SearchHistoryEntry)>[];
    final raw = _store.read();
    for (var i = 0; i < raw.length; i++) {
      final entry = SearchHistoryEntry.fromJson(raw[i]);
      if (entry != null) parsed.add((i, entry));
    }
    parsed.sort((a, b) {
      if (a.$2.pinned != b.$2.pinned) return a.$2.pinned ? -1 : 1;
      final byTime = b.$2.updatedAt.compareTo(a.$2.updatedAt);
      if (byTime != 0) return byTime;
      // 时间相同（例如刚从老格式转换）时保留存储顺序，读起来不会乱跳。
      return a.$1.compareTo(b.$1);
    });
    return parsed.map((e) => e.$2).toList();
  }

  /// 追加一条历史（按完整身份去重并刷新到最前）。
  ///
  /// 兼容旧调用方的简便写法；新代码应传完整上下文，避免重搜时丢失筛选。
  Future<void> add(
    String query, {
    String sort = '',
    String? rating,
    String serverId = '',
  }) =>
      addEntry(SearchHistoryEntry.create(
        query: query,
        sort: sort,
        rating: rating,
        serverId: serverId,
      ));

  Future<void> addEntry(SearchHistoryEntry entry) {
    _convertLegacyIfNeeded();
    if (entry.query.trim().isEmpty) return Future<void>.value();
    return _store.update((items) {
      // 时间戳必须严格递增：同一毫秒内连续 add（测试、快速连点、批量脚本）
      // 会得到相同时间，排序退化成存储顺序，取消置顶后「最近使用」看起来
      // 就排错了。以现有最大时间为基准，至少 +1ms。
      final now = DateTime.now();
      var latest = now;
      for (final m in items) {
        final existing = SearchHistoryEntry.fromJson(m);
        if (existing != null && existing.updatedAt.isAfter(latest)) {
          latest = existing.updatedAt;
        }
      }
      final normalized = entry.copyWith(
        query: entry.query.trim(),
        updatedAt: now.isAfter(latest)
            ? now
            : latest.add(const Duration(milliseconds: 1)),
      );
      final next = items.where((m) {
        final existing = SearchHistoryEntry.fromJson(m);
        return existing == null || !existing.sameIdentity(normalized);
      }).toList()
        ..insert(0, normalized.toJson());
      return _trim(next);
    });
  }

  /// 替换一条历史（编辑查询/修改筛选时用）：按 [oldEntry] 的身份定位。
  Future<void> replaceEntry(
    SearchHistoryEntry oldEntry,
    SearchHistoryEntry newEntry,
  ) {
    _convertLegacyIfNeeded();
    if (newEntry.query.trim().isEmpty) return Future<void>.value();
    return _store.update((items) {
      final next = items.where((m) {
        final existing = SearchHistoryEntry.fromJson(m);
        return existing == null || !existing.sameIdentity(oldEntry);
      }).toList()
        ..insert(0, newEntry.copyWith(query: newEntry.query.trim()).toJson());
      return _trim(next);
    });
  }

  /// 置顶 / 取消置顶。
  Future<void> setPinned(SearchHistoryEntry entry, bool pinned) =>
      replaceEntry(entry, entry.copyWith(pinned: pinned));

  Future<void> removeEntry(SearchHistoryEntry entry) {
    _convertLegacyIfNeeded();
    return _store.update((items) => items.where((m) {
          final existing = SearchHistoryEntry.fromJson(m);
          return existing == null || !existing.sameIdentity(entry);
        }).toList());
  }

  /// 兼容旧入口：按关键词删除所有同一关键词的记录。
  Future<void> remove(String query) {
    _convertLegacyIfNeeded();
    return _store.update((items) => items
        .where((m) => m[_field]?.toString() != query)
        .toList());
  }

  Future<void> clear() => _store.clear();

  Future<void> replaceAll(List<String> items) {
    _convertLegacyIfNeeded();
    final now = DateTime.now();
    return replaceEntries([
      for (var i = 0; i < items.length; i++)
        if (items[i].isNotEmpty)
          SearchHistoryEntry.create(
            query: items[i],
            updatedAt: now.subtract(Duration(milliseconds: i)),
          ),
    ]);
  }

  /// 备份导入用：按给定顺序整批写入（保留排序/评级/站点/置顶）。
  Future<void> replaceEntries(List<SearchHistoryEntry> entries) {
    _convertLegacyIfNeeded();
    return _store.write(_trim([
      for (final entry in entries.take(maxEntries))
        if (entry.query.trim().isNotEmpty) entry.toJson(),
    ]));
  }

  /// 超出上限时优先丢弃最旧的**未置顶**记录，置顶项留在用户眼前。
  static List<Map<String, dynamic>> _trim(List<Map<String, dynamic>> items) {
    if (items.length <= maxEntries) return items;
    final next = [...items];
    for (var i = next.length - 1; i >= 0 && next.length > maxEntries; i--) {
      if (next[i]['pinned'] != true) next.removeAt(i);
    }
    if (next.length > maxEntries) next.removeRange(maxEntries, next.length);
    return next;
  }

  /// 仅供测试：重置迁移标记（静态状态会跨用例残留）。
  @visibleForTesting
  static void resetForTest() => _legacyConverted = false;
}
