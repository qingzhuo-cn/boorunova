// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 网络失败时用最近一次成功快照兜底（OPT B3 离线缓存浏览）。
class _FakeRepo implements BooruRepository {
  _FakeRepo(this.posts);

  bool fail = false;
  final List<PostSummary> posts;

  @override
  String get serverId => 'fake';

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    if (fail) throw StateError('network down');
    return BooruPageResult(posts: posts, hasMore: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PostSummary _post(String id) => PostSummary(
      id: id,
      serverId: 'fake',
      thumbnailUrl: 'https://x.test/$id-t.jpg',
      sampleUrl: 'https://x.test/$id-s.jpg',
      originalUrl: 'https://x.test/$id-o.jpg',
      tags: const ['tag'],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 1,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    JsonListStore.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_offline_feed');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('在线成功写入快照，之后断网返回同一批帖子并标记 fromCache', () async {
    final repo = _FakeRepo([_post('a'), _post('b')]);
    final notifier = BooruPageNotifier();
    addTearDown(notifier.dispose);

    await notifier.switchServer(repo);
    await notifier.search('cat');
    expect(notifier.state.posts.map((p) => p.id), ['a', 'b']);
    expect(notifier.state.fromCache, isFalse);

    repo.fail = true;
    await notifier.search('cat');
    expect(notifier.state.posts.map((p) => p.id), ['a', 'b']);
    expect(notifier.state.fromCache, isTrue);
    expect(notifier.state.error, isNull,
        reason: '有离线快照时不该同时显示错误页');

    // 网络恢复后重试：快照标记必须清掉
    repo.fail = false;
    await notifier.search('cat');
    expect(notifier.state.fromCache, isFalse);
  });

  test('没有对应快照时仍按原行为显示错误', () async {
    final repo = _FakeRepo([_post('a')])..fail = true;
    final notifier = BooruPageNotifier();
    addTearDown(notifier.dispose);

    await notifier.switchServer(repo);
    await notifier.search('never-cached');
    expect(notifier.state.posts, isEmpty);
    expect(notifier.state.error, isNotNull);
    expect(notifier.state.fromCache, isFalse);
  });
}
