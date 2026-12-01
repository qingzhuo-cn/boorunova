// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';

/// 搜索历史里排序/评级/站点的展示口径。
///
/// 搜索页的筛选 chip 与历史管理页必须说同一套话：同一行记录在两处出现
/// 不同的标签，用户会以为自己点错了查询。
String searchHistorySortLabel(String sort) => switch (sort) {
      'order:score' => T.sortScore,
      'order:date' => T.sortDate,
      'order:rating' => T.sortRating,
      _ => T.sortRelevance,
    };

String searchHistoryRatingLabel(String? rating) => switch (rating) {
      's' => T.safe,
      'q' => T.questionable,
      'e' => T.explicit,
      'any' => T.all,
      _ => T.all,
    };

/// 完整重搜查询：关键词 + 排序元标签（评级仍走结构化参数）。
String searchHistoryQuery(SearchHistoryEntry entry) => [
      entry.query,
      if (entry.sort.isNotEmpty) entry.sort,
    ].join(' ').trim();

/// 一行元信息：排序 · 评级 · 站点名。空项直接省略。
String searchHistoryMeta(SearchHistoryEntry entry, {String? serverName}) {
  final parts = <String>[
    if (entry.sort.isNotEmpty) searchHistorySortLabel(entry.sort),
    if (entry.rating != null) searchHistoryRatingLabel(entry.rating),
    if (serverName != null && serverName.isNotEmpty) serverName,
  ];
  return parts.join(' · ');
}
