// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/media/post_inspector_pane.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:video_player/video_player.dart';

PostSummary _summary(String id, {bool isVideo = false}) => PostSummary(
      id: id,
      serverId: 's1',
      thumbnailUrl: 'https://cdn.test/t_$id.jpg',
      sampleUrl: isVideo ? '' : 'https://cdn.test/s_$id.jpg',
      originalUrl: isVideo ? 'https://cdn.test/$id.mp4' : 'https://cdn.test/o_$id.jpg',
      tags: ['1girl', 'tag_$id'],
      aspectRatio: 1.0,
      width: 1200,
      height: 1200,
      rating: 's',
      score: 12,
      isVideo: isVideo,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bn_sprint4d_');
    HiveSetup.resetForTest();
    await HiveSetup.init(dirPath: tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('useMasterDetailLayout respects breakpoint (840dp) and setting toggle', () async {
    expect(useMasterDetailLayout(width: 800, enabled: true), isFalse);
    expect(useMasterDetailLayout(width: 839.9, enabled: true), isFalse);
    expect(useMasterDetailLayout(width: 840, enabled: true), isTrue);
    expect(useMasterDetailLayout(width: 1200, enabled: false), isFalse);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(settingsProvider).masterDetailSplit, isTrue);
    await container.read(settingsProvider.notifier).setMasterDetailSplit(false);
    expect(container.read(settingsProvider).masterDetailSplit, isFalse);
    await container.read(settingsProvider.notifier).resetPreferences();
    expect(container.read(settingsProvider).masterDetailSplit, isTrue);
  });

  testWidgets('narrow viewport (800x600) stays single-pane; wide viewport (1200x800) updates inspector without rebuilding master',
      (tester) async {
    final posts = [_summary('101'), _summary('202', isVideo: true)];
    final selected = ValueNotifier<PostSummary?>(null);
    var masterBuilds = 0;

    Widget buildHarness(Size size) {
      return ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: size),
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  final showSplit = useMasterDetailLayout(
                    width: MediaQuery.sizeOf(context).width,
                    enabled: true,
                  );
                  return MasterDetailScaffold(
                    showDetailPane: showSplit,
                    master: Builder(
                      builder: (_) {
                        masterBuilds++;
                        return ListView(
                          children: [
                            for (final p in posts)
                              ListTile(
                                title: Text('Post ${p.id}'),
                                onTap: () => selected.value = p,
                              ),
                          ],
                        );
                      },
                    ),
                    detailBuilder: (_) => ValueListenableBuilder<PostSummary?>(
                      valueListenable: selected,
                      builder: (_, post, __) => PostInspectorPane(
                        post: post,
                        onClose: () => selected.value = null,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    // 1. Narrow (800x600) -> no PostInspectorPane
    await tester.binding.setSurfaceSize(const Size(800, 600));
    await tester.pumpWidget(buildHarness(const Size(800, 600)));
    expect(find.byType(PostInspectorPane), findsNothing);

    // 2. Wide (1200x800) -> renders PostInspectorPane alongside master
    masterBuilds = 0;
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpWidget(buildHarness(const Size(1200, 800)));
    expect(find.byType(PostInspectorPane), findsOneWidget);
    expect(masterBuilds, 1);

    // 3. Selecting a post updates inspector WITHOUT rebuilding master pane!
    await tester.tap(find.text('Post 101'));
    await tester.pump();
    expect(find.text('#101'), findsOneWidget);
    expect(masterBuilds, 1);

    // 4. Selecting a video post shows play overlay and NEVER initializes VideoPlayer
    await tester.tap(find.text('Post 202'));
    await tester.pump();
    expect(find.text('#202'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(masterBuilds, 1);

    // Reset surface size and unmount cleanly
    await tester.binding.setSurfaceSize(null);
    await tester.pumpWidget(const SizedBox());
    selected.dispose();
  });
}
