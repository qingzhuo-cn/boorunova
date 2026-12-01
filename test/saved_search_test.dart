// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 保存的搜索（OPT B2-1）。
///
/// 关键行为：
///  1. 新增/列出/删除/改名；
///  2. 同一 (query, rating, serverId) 再次保存等于更新，不会出现两条一样的；
///  3. 上限 50，超出丢最旧的；
///  4. 损坏/缺字段的记录不会让整个列表读不出来。
SavedSearch _entry(
  String query, {
  String? name,
  String? rating,
  String serverId = '',
  DateTime? at,
}) =>
    SavedSearch.create(
      name: name ?? query,
      query: query,
      rating: rating,
      serverId: serverId,
    ).copyWithForTest(createdAt: at ?? DateTime.now());

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_saved_search');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('保存后能列出来，按时间倒序', () async {
    final repo = SavedSearchRepo();
    await repo.save(_entry('cat', name: '猫猫', at: DateTime(2026, 1, 1)));
    await repo.save(_entry('dog', name: '狗狗', at: DateTime(2026, 1, 2)));

    final all = repo.getAll();
    expect(all.map((e) => e.name), ['狗狗', '猫猫']);
    expect(all.first.query, 'dog');
  });

  test('同查询重复保存等于更新（不会出现两条）', () async {
    final repo = SavedSearchRepo();
    await repo.save(_entry('cat', name: '旧名字'));
    await repo.save(_entry('cat', name: '新名字'));

    final all = repo.getAll();
    expect(all, hasLength(1));
    expect(all.single.name, '新名字');
  });

  test('同查询不同站点/评级算两条', () async {
    final repo = SavedSearchRepo();
    await repo.save(_entry('cat', serverId: 'a'));
    await repo.save(_entry('cat', serverId: 'b'));
    await repo.save(_entry('cat', rating: 's', serverId: 'a'));
    expect(repo.getAll(), hasLength(3));
  });

  test('删除与改名', () async {
    final repo = SavedSearchRepo();
    await repo.save(_entry('cat', name: '猫猫'));
    final id = repo.getAll().single.id;

    await repo.rename(id, '  改过的名字  ');
    expect(repo.getAll().single.name, '改过的名字');

    await repo.remove(id);
    expect(repo.getAll(), isEmpty);
  });

  test('replaceAll 持久化并限制在仓库容量内', () async {
    final repo = SavedSearchRepo();
    final items = [
      for (var i = 0; i < SavedSearchRepo.maxEntries + 2; i++)
        _entry('replace$i', at: DateTime(2026, 1, 1, 0, 0, i)),
    ];
    await repo.replaceAll(items);
    expect(repo.getAll(), hasLength(SavedSearchRepo.maxEntries));
    expect(repo.getAll().map((e) => e.query),
        isNot(contains('replace${SavedSearchRepo.maxEntries}')));
  });

  test('mergeAll与排队中的保存合并不丢新记录', () async {
    final repo = SavedSearchRepo();
    final saving = repo.save(_entry('local'));
    final remote = _entry('remote');
    final merging = repo.mergeAll(
      (current) => BackupMerger.savedSearches(
        current,
        [remote.toJson()],
      ).items,
    );
    await Future.wait([saving, merging]);
    expect(repo.getAll().map((entry) => entry.query),
        containsAll(<String>['local', 'remote']));
  });

  test('上限 50 条：超出的丢最旧', () async {
    final repo = SavedSearchRepo();
    for (var i = 0; i < SavedSearchRepo.maxEntries + 5; i++) {
      await repo.save(_entry('q$i', at: DateTime(2026, 1, 1, 0, 0, i)));
    }
    final all = repo.getAll();
    expect(all, hasLength(SavedSearchRepo.maxEntries));
    expect(all.map((e) => e.query), isNot(contains('q0')));
    expect(all.map((e) => e.query),
        contains('q${SavedSearchRepo.maxEntries + 4}'));
  });

  test('坏记录不会毒化整个列表', () async {
    final repo = SavedSearchRepo();
    await repo.save(_entry('good'));
    // 直接塞一条缺 query 的记录
    await HiveSetup.settingsBox.put('saved_searches', '''
{"_v":2,"items":[{"query":""},{"query":"good","name":"ok"}]}
''');
    final all = repo.getAll();
    expect(all, hasLength(1));
    expect(all.single.query, 'good');
  });
}

/// 测试里需要固定 createdAt（create 用 DateTime.now() 会让排序不稳定）。
extension on SavedSearch {
  SavedSearch copyWithForTest({DateTime? createdAt}) => SavedSearch(
        id: id,
        name: name,
        query: query,
        rating: rating,
        serverId: serverId,
        createdAt: createdAt ?? this.createdAt,
      );
}
