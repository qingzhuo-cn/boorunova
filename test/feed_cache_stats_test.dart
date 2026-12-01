// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/feed_cache/feed_cache_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 2.0 离线缓存中心：快照数量/帖子数统计与分类清理。
void main() {
  late Directory tempDir;

  setUp(() async {
    JsonListStore.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_feed_stats');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  PostSummary post(String id) => PostSummary(
        id: id,
        serverId: 'srv',
        thumbnailUrl: 'https://x.test/$id.jpg',
        sampleUrl: '',
        originalUrl: '',
        tags: const ['cat'],
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: 's',
        score: 0,
      );

  test('统计快照数、帖子数与最近保存时间', () async {
    final repo = FeedCacheRepo();
    expect(repo.statistics().isEmpty, isTrue);
    await repo.save('srv|cat', [post('1'), post('2')]);
    await repo.save('srv|dog', [post('3')]);
    final stats = repo.statistics();
    expect(stats.feedCount, 2);
    expect(stats.postCount, 3);
    expect(stats.newestSavedAt, isNotNull);
    expect(stats.isEmpty, isFalse);
  });

  test('清除离线快照后统计归零', () async {
    final repo = FeedCacheRepo();
    await repo.save('srv|cat', [post('1')]);
    await repo.clear();
    expect(repo.statistics().isEmpty, isTrue);
  });
}
