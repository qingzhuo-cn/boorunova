// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:boorunova/data/repository/tags_blocker/booru_tags_blocker_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/presentation/screens/blacklist/blocked_tags_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 2.0 标签过滤管理：导入导出格式与编辑替换。
void main() {
  late Directory tempDir;

  setUp(() async {
    JsonListStore.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_blocklist');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('黑名单导出/解析保留站点作用域', () {
    final json = blockedTagsExportJson(
      const [
        BooruTag(name: 'cat'),
        BooruTag(serverId: 'srv-a', name: 'dog'),
      ],
      exportedAt: DateTime.utc(2026, 1, 1),
    );
    final parsed = parseBlockedTagsExport(json);
    expect(parsed.map((t) => '${t.serverId}|${t.name}'), [
      '|cat',
      'srv-a|dog',
    ]);
    expect(
      parseBlockedTagsExport(jsonEncode([const BooruTag(name: 'fox').toJson()]))
          .single
          .name,
      'fox',
    );
    expect(() => parseBlockedTagsExport('{"blockedTags": []}'),
        throwsFormatException);
  });

  test('编辑替换标签与作用域，重复值只保留一条', () async {
    final repo = BooruTagsBlockerRepo();
    await repo.pushAll(tags: ['cat', 'dog']);
    final original =
        repo.getAll().values.firstWhere((tag) => tag.name == 'dog');
    final key =
        repo.getAll().entries.firstWhere((e) => e.value.name == 'dog').key;
    await repo.replace(
      key,
      const BooruTag(serverId: 'srv-a', name: 'fox'),
    );
    final edited = repo.getAll().values;
    expect(edited.any((t) => t.name == 'dog'), isFalse);
    expect(
      edited.any((t) => t.name == 'fox' && t.serverId == 'srv-a'),
      isTrue,
    );

    final catKey =
        repo.getAll().entries.firstWhere((e) => e.value.name == 'cat').key;
    await repo.replace(
        catKey, original.copyWith(name: 'fox', serverId: 'srv-a'));
    expect(
      repo.getAll().values.where((t) => t.name == 'fox').length,
      1,
    );
  });
}
