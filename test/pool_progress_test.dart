// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 图集阅读位置（OPT B2-3）。
///
/// 关键是身份：`(serverId, poolId)`。不同站点的 pool id 会撞号，
/// 只按 poolId 记会把 A 站的进度套到 B 站。
PoolProgress _p(
  String pool, {
  String server = 's1',
  String post = 'p1',
  int index = 3,
}) =>
    PoolProgress(
      poolId: pool,
      serverId: server,
      postId: post,
      index: index,
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_pool_progress');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('保存后能按站点+图集取回', () async {
    final repo = PoolProgressRepo();
    await repo.save(_p('pool1', post: 'abc', index: 7));

    final found = repo.find(poolId: 'pool1', serverId: 's1');
    expect(found, isNotNull);
    expect(found!.postId, 'abc');
    expect(found.index, 7);
  });

  test('不同站点同 poolId 互不覆盖', () async {
    final repo = PoolProgressRepo();
    await repo.save(_p('pool1', server: 's1', index: 1));
    await repo.save(_p('pool1', server: 's2', index: 9));

    expect(repo.find(poolId: 'pool1', serverId: 's1')!.index, 1);
    expect(repo.find(poolId: 'pool1', serverId: 's2')!.index, 9);
  });

  test('同一图集再次保存等于更新', () async {
    final repo = PoolProgressRepo();
    await repo.save(_p('pool1', post: 'old', index: 1));
    await repo.save(_p('pool1', post: 'new', index: 5));

    final found = repo.find(poolId: 'pool1', serverId: 's1');
    expect(found!.postId, 'new');
    expect(found.index, 5);
  });

  test('删除后读不到', () async {
    final repo = PoolProgressRepo();
    await repo.save(_p('pool1'));
    await repo.remove(poolId: 'pool1', serverId: 's1');
    expect(repo.find(poolId: 'pool1', serverId: 's1'), isNull);
  });

  test('getAll 和 replaceAll 往返并限制仓库容量', () async {
    final repo = PoolProgressRepo();
    final items = [
      for (var i = 0; i < PoolProgressRepo.maxEntries + 2; i++)
        PoolProgress(
            poolId: 'pool$i',
            serverId: 's1',
            postId: 'p$i',
            index: i,
            updatedAt: DateTime(2026, 1, 1, 0, 0, i)),
    ];
    await repo.replaceAll(items);
    expect(repo.getAll(), hasLength(PoolProgressRepo.maxEntries));
    expect(
        repo.find(poolId: 'pool${PoolProgressRepo.maxEntries}', serverId: 's1'),
        isNull);
  });

  test('上限：不会无界增长，最旧的先丢', () async {
    final repo = PoolProgressRepo();
    for (var i = 0; i < PoolProgressRepo.maxEntries + 5; i++) {
      await repo.save(_p('pool$i', index: i));
    }
    // 刚存的还在，最旧的被淘汰
    expect(
        repo.find(
            poolId: 'pool${PoolProgressRepo.maxEntries + 4}', serverId: 's1'),
        isNotNull);
    expect(repo.find(poolId: 'pool0', serverId: 's1'), isNull);
  });

  test('mergeAll与排队中的进度保存合并不丢新记录', () async {
    final repo = PoolProgressRepo();
    final saving = repo.save(_p('local'));
    final remote = _p('remote');
    final merging = repo.mergeAll(
      (current) => BackupMerger.poolProgress(
        current,
        [remote.toJson()],
      ).items,
    );
    await Future.wait([saving, merging]);
    expect(repo.getAll().map((entry) => entry.poolId),
        containsAll(<String>['local', 'remote']));
  });

  test('getAll跳过非法进度并接受数字字符串下标', () async {
    final repo = PoolProgressRepo();
    await HiveSetup.settingsBox.put(
      'pool_progress',
      '{"_v":2,"items":['
          '{"poolId":"good","index":"7"},'
          '{"poolId":"bad","index":"bad"}]}',
    );
    expect(repo.getAll().single.poolId, 'good');
    expect(repo.getAll().single.index, 7);
  });

  test('坏记录不影响读取', () async {
    final repo = PoolProgressRepo();
    await repo.save(_p('good'));
    await HiveSetup.settingsBox.put(
      'pool_progress',
      '{"_v":2,"items":[{},{"poolId":"good","serverId":"s1","postId":"x","index":-3}]}',
    );
    final found = repo.find(poolId: 'good', serverId: 's1');
    expect(found, isNotNull);
    expect(found!.index, 0, reason: '负下标要被夹到 0');
  });
}
