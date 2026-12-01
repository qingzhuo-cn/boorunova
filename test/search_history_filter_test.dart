// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/presentation/screens/history/search_history_filter.dart';
import 'package:flutter_test/flutter_test.dart';

/// 搜索历史筛选（新功能迭代）：关键词/排序/评级/站点多关键词 AND。
void main() {
  SearchHistoryEntry entry(
    String query, {
    String sort = '',
    String? rating,
    String serverId = 'srv-a',
  }) =>
      SearchHistoryEntry.create(
        query: query,
        sort: sort,
        rating: rating,
        serverId: serverId,
        updatedAt: DateTime(2026),
      );

  test('身份键区分关键词/排序/评级/站点', () {
    final a = entry('cat');
    final b = entry('cat', rating: 's');
    final c = entry('cat', serverId: 'srv-b');
    expect(searchHistoryEntryKey(a), isNot(searchHistoryEntryKey(b)));
    expect(searchHistoryEntryKey(a), isNot(searchHistoryEntryKey(c)));
  });

  test('多关键词 AND 匹配关键词/排序/评级/站点名', () {
    final entries = [
      entry('cat', sort: 'order:score', rating: 's'),
      entry('dog', serverId: 'srv-b'),
      entry('fox', rating: 'e'),
    ];
    expect(filterSearchHistoryEntries(entries), hasLength(3));
    expect(
      filterSearchHistoryEntries(entries, query: 'cat score')
          .map((e) => e.query),
      ['cat'],
    );
    expect(
      filterSearchHistoryEntries(entries, query: 'srv-b').map((e) => e.query),
      ['dog'],
    );
    expect(
      filterSearchHistoryEntries(
        entries,
        query: 'second',
        serverNames: {'srv-b': 'Second Site'},
      ).map((e) => e.query),
      ['dog'],
    );
    expect(filterSearchHistoryEntries(entries, query: 'missing'), isEmpty);
  });
}
