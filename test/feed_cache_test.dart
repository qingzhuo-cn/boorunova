// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/feed_cache/feed_cache_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 离线快照（OPT B3）的存储口径：按站点+查询隔离、帖子能往返、有上限。
void main() {
  late Directory tempDir;

  setUp(() async {
    JsonListStore.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_feed_cache');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  PostSummary post(String id, {String serverId = 'srv'}) => PostSummary(
        id: id,
        serverId: serverId,
        thumbnailUrl: 'https://x.test/$id-t.jpg',
        sampleUrl: 'https://x.test/$id-s.jpg',
        originalUrl: 'https://x.test/$id-o.jpg',
        tags: const ['tag'],
        tagArtist: const ['artist'],
        aspectRatio: 1.5,
        width: 300,
        height: 200,
        rating: 's',
        score: 7,
        source: 'https://source.test/$id',
        postUrl: 'https://x.test/$id',
        isVideo: false,
      );

  test('快照能存能读，字段完整往返', () async {
    final repo = FeedCacheRepo();
    await repo.save('srv|cat|s', [post('1'), post('2')]);

    final cached = repo.load('srv|cat|s');
    expect(cached, isNotNull);
    expect(cached!.posts.map((p) => p.id), ['1', '2']);
    final first = cached.posts.first;
    expect(first.serverId, 'srv');
    expect(first.tags, ['tag']);
    expect(first.tagArtist, ['artist']);
    expect(first.aspectRatio, 1.5);
    expect(first.width, 300);
    expect(first.postUrl, 'https://x.test/1');
    expect(cached.savedAt.year, greaterThan(2000));
  });

  test('不同查询互不串用，同一查询保存时覆盖旧快照', () async {
    final repo = FeedCacheRepo();
    await repo.save('srv|cat|s', [post('cat1')]);
    await repo.save('srv|dog|s', [post('dog1')]);
    await repo.save('srv|cat|s', [post('cat2')]);

    expect(repo.load('srv|cat|s')!.posts.single.id, 'cat2');
    expect(repo.load('srv|dog|s')!.posts.single.id, 'dog1');
    expect(repo.load('srv|missing|s'), isNull);
  });

  test('每份快照最多保留 80 条，坏条目只跳过自己', () async {
    final repo = FeedCacheRepo();
    await repo.save('srv|big|s', [
      for (var i = 0; i < 100; i++) post('p$i'),
    ]);
    expect(repo.load('srv|big|s')!.posts, hasLength(FeedCacheRepo.maxPosts));

    // 手工塞一条坏帖子，读到时不应整份失败
    final box = HiveSetup.settingsBox;
    final raw = box.get('feed_cache') as String;
    await box.put(
      'feed_cache',
      raw.replaceFirst('{"id":"p0"', '{"id":42,"bad":true},{"id":"p0"'),
    );
    final cached = repo.load('srv|big|s');
    expect(cached, isNotNull);
  });
}
