// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';

/// 搜索历史的唯一身份：与仓库 `sameIdentity` 完全一致。
String searchHistoryEntryKey(SearchHistoryEntry entry) => [
      entry.query,
      entry.sort,
      entry.rating ?? '',
      entry.serverId,
    ].join('\u0000');

/// 搜索历史筛选：多关键词 AND，匹配关键词/排序/评级/站点 id 与站点名。
List<SearchHistoryEntry> filterSearchHistoryEntries(
  List<SearchHistoryEntry> entries, {
  String query = '',
  Map<String, String> serverNames = const {},
}) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return entries;
  return entries.where((entry) {
    final haystack = <String>[
      entry.query,
      entry.sort,
      entry.rating ?? '',
      entry.serverId,
      serverNames[entry.serverId] ?? '',
    ].map((v) => v.toLowerCase()).toList();
    return tokens.every((token) => haystack.any((v) => v.contains(token)));
  }).toList(growable: false);
}
