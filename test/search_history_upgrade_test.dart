// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/search/search_history_labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 搜索历史升级（OPT B2-1 的历史部分）：记录不再只有关键词。
///
/// 守三件事：
///  1. 排序/评级/站点/置顶能往返，同关键词不同筛选是两条；
///  2. 老裸字符串历史仍读得出来，不丢顺序；
///  3. 置顶不被 20 条上限挤掉，展示口径（排序/评级/站点）两页一致。
void main() {
  late Directory tempDir;
  late Box box;

  setUp(() async {
    JsonListStore.resetForTest();
    SearchHistoryRepo.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_search_history');
    Hive.init(tempDir.path);
    box = await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  SearchHistoryEntry entry(
    String query, {
    String sort = '',
    String? rating,
    String serverId = '',
    bool pinned = false,
    DateTime? at,
  }) =>
      SearchHistoryEntry.create(
        query: query,
        sort: sort,
        rating: rating,
        serverId: serverId,
        pinned: pinned,
        updatedAt: at ?? DateTime(2026, 1, 1),
      );

  test('排序/评级/站点/置顶能存能读', () async {
    final repo = SearchHistoryRepo();
    await repo.addEntry(entry(
      'cat',
      sort: 'order:score',
      rating: 's',
      serverId: 'srv-a',
    ));

    final restored = repo.getEntries().single;
    expect(restored.query, 'cat');
    expect(restored.sort, 'order:score');
    expect(restored.rating, 's');
    expect(restored.serverId, 'srv-a');
    expect(restored.pinned, isFalse);
    expect(SearchHistoryRepo().getEntries().single.rating, 's',
        reason: '换一个仓库实例也要读到同一份数据');
  });

  test('同关键词不同评级/排序是两条，同身份只保留一条', () async {
    final repo = SearchHistoryRepo();
    await repo.addEntry(entry('cat', rating: 's'));
    await repo.addEntry(entry('cat', rating: 'e'));
    await repo.addEntry(entry('cat', rating: 's'));

    final all = repo.getEntries();
    expect(all, hasLength(2));
    expect(all.where((e) => e.rating == 's'), hasLength(1));
    expect(all.where((e) => e.rating == 'e'), hasLength(1));
  });

  test('置顶排在最前，取消后按最近使用排序', () async {
    final repo = SearchHistoryRepo();
    await repo.addEntry(entry('old'));
    await repo.addEntry(entry('new'));
    final old = repo.getEntries().firstWhere((e) => e.query == 'old');
    await repo.setPinned(old, true);

    expect(repo.getEntries().first.query, 'old');
    final pinned = repo.getEntries().first;
    await repo.setPinned(pinned, false);
    expect(repo.getEntries().first.query, 'new');
  });

  test('编辑查询后旧记录消失，新记录带原上下文', () async {
    final repo = SearchHistoryRepo();
    await repo.addEntry(entry(
      'cat',
      sort: 'order:date',
      rating: 'q',
      serverId: 'srv-b',
    ));
    final old = repo.getEntries().single;
    await repo.replaceEntry(old, old.copyWith(query: 'dog'));

    final all = repo.getEntries();
    expect(all, hasLength(1));
    expect(all.single.query, 'dog');
    expect(all.single.sort, 'order:date');
    expect(all.single.rating, 'q');
    expect(all.single.serverId, 'srv-b');
  });

  test('置顶记录不会被 20 条上限挤掉', () async {
    final repo = SearchHistoryRepo();
    for (var i = 0; i < 20; i++) {
      await repo.addEntry(entry('q$i'));
    }
    final target = repo.getEntries().firstWhere((e) => e.query == 'q0');
    await repo.setPinned(target, true);
    for (var i = 20; i < 25; i++) {
      await repo.addEntry(entry('q$i'));
    }

    final all = repo.getEntries();
    expect(all, hasLength(SearchHistoryRepo.maxEntries));
    expect(all.first.query, 'q0');
    expect(all.first.pinned, isTrue);
  });

  test('老裸字符串历史读得出来，顺序不变且字段有默认值', () async {
    await box.put('search_history', jsonEncode(['old1', 'old2']));
    final repo = SearchHistoryRepo();

    expect(repo.getAll(), ['old1', 'old2']);
    final entries = repo.getEntries();
    expect(entries.map((e) => e.query), ['old1', 'old2']);
    expect(entries.first.sort, '');
    expect(entries.first.rating, isNull);
    expect(entries.first.serverId, '');
    expect(entries.first.pinned, isFalse);

    await repo.add('new');
    expect(repo.getAll(), ['new', 'old1', 'old2']);
  });

  test('展示口径：完整查询串与元信息一致', () {
    final e = entry(
      'cat',
      sort: 'order:score',
      rating: 's',
      serverId: 'srv-a',
    );
    expect(searchHistoryQuery(e), 'cat order:score');
    expect(
      searchHistoryMeta(e, serverName: 'Site A'),
      '${T.sortScore} · ${T.safe} · Site A',
    );
    expect(
      searchHistoryMeta(entry('plain')),
      isEmpty,
      reason: '没有筛选和站点时不该冒出一行空元信息',
    );
  });
}
