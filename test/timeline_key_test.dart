import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(String server, String id) => PostSummary(
      id: id,
      serverId: server,
      thumbnailUrl: 'https://x.test/$id.jpg',
      sampleUrl: 'https://x.test/$id.jpg',
      originalUrl: '',
      tags: const [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );

void main() {
  late Directory directory;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('timeline_key');
    Hive.init(directory.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    directory.deleteSync(recursive: true);
  });

  testWidgets('首帖身份变化时网格使用新key并正常重建', (tester) async {
    final posts = ValueNotifier<List<PostSummary>>([
      _post('a', '1'),
      _post('a', '2'),
    ]);
    addTearDown(posts.dispose);
    Future<void> pump() => tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            home: CustomScrollView(
              slivers: [
                ValueListenableBuilder<List<PostSummary>>(
                  valueListenable: posts,
                  builder: (_, value, __) => Timeline(
                    posts: value,
                    crossAxisCount: 2,
                    onPostTap: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ));
    await pump();
    final before = tester
        .widget<AppSliverMasonryGrid>(
          find.byType(AppSliverMasonryGrid),
        )
        .key;
    posts.value = [_post('b', '1'), _post('b', '2')];
    await pump();
    final after = tester
        .widget<AppSliverMasonryGrid>(
          find.byType(AppSliverMasonryGrid),
        )
        .key;
    expect(after, isNot(before));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
