import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/home/home_content.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shimmer/shimmer.dart';

class _Page extends BooruPageNotifier {
  _Page() {
    state = BooruPageState(
      serverId: 'smoothness',
      hasMore: false,
      posts: [
        for (var i = 0; i < 48; i++)
          PostSummary(
            id: '$i',
            serverId: 'smoothness',
            thumbnailUrl: '',
            sampleUrl: '',
            originalUrl: '',
            tags: const [],
            aspectRatio: 1,
            width: 100,
            height: 100,
            rating: 's',
            score: 0,
          ),
      ],
    );
  }
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('ui_smoothness');
    Hive.init(dir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'reduceAnimations': true,
      'glassBlur': false,
      'safeMode': false,
    });
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  testWidgets('收起搜索栏与无关设置变化不重建首页网格', (tester) async {
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => _Page()),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomeContent())),
    ));
    await tester.pump();
    final timeline = tester.widget<Timeline>(find.byType(Timeline));
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(100);
    await tester.pump();
    expect(find.byTooltip(T.backToTop), findsOneWidget);
    expect(tester.widget<Timeline>(find.byType(Timeline)), same(timeline));

    await tester.runAsync(
        () => container.read(settingsProvider.notifier).setDohEnabled(true));
    await tester.pump();
    expect(tester.widget<Timeline>(find.byType(Timeline)), same(timeline));
    expect(scroll.controller!.offset, 100);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('减少动画即时停用占位闪动，关闭后恢复', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
            body: CustomScrollView(slivers: [
          Timeline(posts: const [], isLoading: true, onPostTap: (_) {}),
        ])),
      ),
    ));
    await tester.pump();
    expect(find.byType(Shimmer), findsWidgets);
    expect(
        tester
            .widgetList<Shimmer>(find.byType(Shimmer))
            .every((shimmer) => !shimmer.enabled),
        isTrue);
    await tester.runAsync(() =>
        container.read(settingsProvider.notifier).setReduceAnimations(false));
    await tester.pump();
    expect(
        tester
            .widgetList<Shimmer>(find.byType(Shimmer))
            .every((shimmer) => shimmer.enabled),
        isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
