import 'dart:convert';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/home/home_content.dart';
import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(int i, {bool blocked = false}) => PostSummary(
    id: '$i',
    serverId: 'fill',
    thumbnailUrl: '',
    sampleUrl: '',
    originalUrl: '',
    tags: blocked ? const ['blocked'] : const [],
    aspectRatio: 1,
    width: 100,
    height: 100,
    rating: 's',
    score: 0);

class _Page extends BooruPageNotifier {
  _Page({bool loading = false, this.fail = false, this.blockedFirst = false}) {
    state = BooruPageState(
        serverId: 'fill',
        isLoading: loading,
        posts: loading
            ? const []
            : [for (var i = 0; i < 3; i++) _post(i, blocked: blockedFirst)],
        hasMore: true);
  }
  bool fail;
  final bool blockedFirst;
  int calls = 0;
  @override
  Future<void> retryLoadMore() async {
    if (state.isLoading) return;
    state = state.copyWith(pagingFailed: false);
    await loadMore();
  }

  @override
  Future<void> loadMore() async {
    if (state.isLoading || state.pagingFailed || !state.hasMore) return;
    calls++;
    state = state.copyWith(isLoading: true);
    await Future<void>.value();
    if (fail) {
      state = state.copyWith(isLoading: false, pagingFailed: true);
    } else {
      state = state.copyWith(
          isLoading: false,
          posts: [
            ...state.posts,
            for (var i = 0; i < 3; i++) _post(calls * 3 + i)
          ],
          hasMore: calls < 20);
    }
  }
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('home_fill');
    Hive.init(dir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    resetResumePromptSlot();
    await HiveSetup.settingsBox.put(
      'blocked_tags',
      jsonEncode([
        {'name': 'blocked', 'serverId': ''}
      ]),
    );
    await HiveSetup.settingsBox.put('app_settings', const {
      'reduceAnimations': false,
      'safeMode': false,
      'glassBlur': false,
    });
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });
  Future<void> pumpHome(WidgetTester tester, _Page page) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      booruPageStateProvider.overrideWith((ref) => page),
    ], child: const MaterialApp(home: Scaffold(body: HomeContent()))));
    for (var i = 0; i < 15; i++) {
      await tester.pump();
    }
  }

  testWidgets('进入首页无需滚动，短页自动连续补满视口', (tester) async {
    final page = _Page();
    await pumpHome(tester, page);
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    expect(page.calls, greaterThan(1));
    expect(scroll.controller!.position.extentAfter, greaterThanOrEqualTo(400));
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('分页失败停止自动补载，不形成请求循环', (tester) async {
    final page = _Page(fail: true);
    await pumpHome(tester, page);
    expect(page.calls, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('全局批次活动时不提示续跑并保留队列', (tester) async {
    final item = PendingDownload(
      url: 'https://x.test/active.jpg',
      postId: 'active',
      namespace: 'fill',
      addedAt: DateTime.now(),
    );
    await tester.runAsync(() => DownloadQueueStore().add([item]));
    final page = _Page();
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => page),
    ]);
    addTearDown(container.dispose);
    container.read(batchDownloadControlProvider.notifier).begin(
          control: BatchControl(),
          cancelToken: CancelToken(),
        );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: HomeContent())),
    ));
    for (var i = 0; i < 15; i++) {
      await tester.pump();
    }
    expect(find.text(T.resumeDownloadsTitle), findsNothing);
    final pending = await tester.runAsync(() => DownloadQueueStore().pending());
    expect(pending, hasLength(1));
    expect(pending?.single.key, item.key);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('全屏蔽空态在翻页失败后使用真正的重试入口', (tester) async {
    final page = _Page(fail: true, blockedFirst: true);
    await pumpHome(tester, page);
    expect(page.calls, 1);
    expect(find.text(T.retryLoadMore), findsOneWidget);

    page.fail = false;
    await tester.tap(find.text(T.retryLoadMore));
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(page.calls, greaterThan(1));
    expect(tester.widget<Timeline>(find.byType(Timeline)).posts, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('初始加载的占位覆盖屏幕而非半屏转圈', (tester) async {
    final page = _Page(loading: true);
    await pumpHome(tester, page);
    final timeline = tester.widget<Timeline>(find.byType(Timeline));
    expect(timeline.isLoading, isTrue);
    final grid =
        tester.widget<AppSliverMasonryGrid>(find.byType(AppSliverMasonryGrid));
    expect(grid.childCount, greaterThan(6));
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    expect(scroll.controller!.position.maxScrollExtent, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });
}
