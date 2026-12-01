import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/batch_selection.dart';
import 'package:boorunova/presentation/provider/booru/daily_hot.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/trending_tags.dart';
import 'package:boorunova/presentation/screens/explore/explore_page.dart';
import 'package:boorunova/presentation/screens/home/home_content.dart';
import 'package:boorunova/presentation/screens/home/home_page.dart';
import 'package:boorunova/presentation/screens/home/search/search_bar.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(String id) => PostSummary(
      id: id,
      serverId: 'layout',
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

class _Page extends BooruPageNotifier {
  _Page() {
    state =
        BooruPageState(serverId: 'layout', hasMore: false, posts: [_post('1')]);
  }
}

class _NoopHistory extends UserHistoryRepo {
  @override
  Future<void> add(PostSummary post) async {}
}

void main() {
  late Directory directory;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('layout_regression');
    Hive.init(directory.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    directory.deleteSync(recursive: true);
  });

  testWidgets('320dp查看器顶栏无溢出且更多菜单保留操作', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);
    await tester.pumpWidget(ProviderScope(
      overrides: [userHistoryRepoProvider.overrideWithValue(_NoopHistory())],
      child: MaterialApp(
        home: PostViewer(posts: [_post('1'), _post('2')], initialIndex: 0),
      ),
    ));
    await tester.pump();
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(T.share), findsOneWidget);
    expect(find.text(T.autoSlideshow), findsOneWidget);
    expect(find.text(T.postDetails), findsOneWidget);
    expect(
      errors.where(
        (error) => error.exception.toString().contains('RenderFlex overflowed'),
      ),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('首页顶栏保留可点击高度', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: HomePage()),
    ));
    await tester.pump();
    expect(tester.widget<AppBar>(find.byType(AppBar)).toolbarHeight, 48);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('矮横屏隐藏探索快捷区保留主列表空间', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Future<void> pump(double height) async {
      tester.view.physicalSize = Size(800, height);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dailyHotProvider.overrideWith((ref) async => const []),
          trendingTagsProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: ExplorePage()),
      ));
      await tester.pump();
    }

    await pump(360);
    expect(find.byType(ExploreQuickPanel), findsNothing);
    await pump(800);
    expect(find.byType(ExploreQuickPanel), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('320dp两倍字体多选操作可换行且不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => _Page()),
    ]);
    addTearDown(container.dispose);
    container.read(batchSelectionProvider.notifier).selectAll(['layout/1']);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(body: HomeContent()),
          ),
        )));
    await tester.pump();
    expect(find.byType(Wrap), findsWidgets);
    expect(
      errors.where(
        (error) => error.exception.toString().contains('RenderFlex overflowed'),
      ),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('首页底部控件避让系统导航区', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userHistoryRepoProvider.overrideWithValue(_NoopHistory()),
        booruPageStateProvider.overrideWith((ref) => _Page()),
      ],
      child: const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(viewPadding: EdgeInsets.only(bottom: 48)),
          child: Scaffold(body: HomeContent()),
        ),
      ),
    ));
    await tester.pump();
    final positioned = tester.widget<Positioned>(
      find
          .ancestor(
            of: find.byType(HomeSearchBar),
            matching: find.byType(Positioned),
          )
          .first,
    );
    expect(positioned.bottom, 60);
    final hasBottomPadding = tester
        .widgetList<SliverPadding>(find.byType(SliverPadding))
        .any((padding) =>
            padding.padding.resolve(TextDirection.ltr).bottom == 144);
    expect(hasBottomPadding, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
