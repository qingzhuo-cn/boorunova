import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/daily_hot.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/provider/booru/trending_tags.dart';
import 'package:boorunova/presentation/screens/explore/explore_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(String id, String server) => PostSummary(
      id: id,
      serverId: server,
      thumbnailUrl: '',
      sampleUrl: '',
      originalUrl: '',
      tags: const [],
      aspectRatio: 1,
      width: 100,
      height: 100,
      rating: 's',
      score: 0,
    );

class _Repo implements BooruRepository {
  _Repo(this.serverId);
  @override
  final String serverId;
  final requests = <BooruQuery>[];
  bool failPageTwo = false;
  Completer<BooruPageResult>? first;
  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) async {
    requests.add(query);
    if (query.page == 1 && first != null) return first!.future;
    if (query.page == 2 && failPageTwo) throw StateError('offline');
    return BooruPageResult(
      posts: query.page == 1
          ? [for (var i = 0; i < 24; i++) _post('first_$i', serverId)]
          : [_post('${query.page}', serverId)],
      hasMore: query.page == 1,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Page extends BooruPageNotifier {
  _Page(_Repo repo) {
    setRepo(repo);
  }
  _Repo? _repository;
  void setRepo(_Repo repo) {
    _repository = repo;
    state = BooruPageState(serverId: repo.serverId, hasMore: false);
  }

  @override
  BooruRepository? get repository => _repository;
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('explore_feedback');
    Hive.init(dir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'safeMode': false,
      'reduceAnimations': true,
    });
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  Future<ProviderContainer> pumpPage(WidgetTester tester, _Repo repo) async {
    final page = _Page(repo);
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => page),
      dailyHotProvider.overrideWith((ref) async => const []),
      trendingTagsProvider.overrideWith((ref) async => const []),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ExplorePage()),
    ));
    await tester.pump();
    return container;
  }

  testWidgets('翻页失败保留内容并能重试同一页', (tester) async {
    final repo = _Repo('a')..failPageTwo = true;
    await pumpPage(tester, repo);
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView).first);
    scroll.controller!.jumpTo(scroll.controller!.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(repo.requests.any((request) => request.page == 2), isTrue);
    scroll.controller!.jumpTo(scroll.controller!.position.maxScrollExtent);
    await tester.pump();
    expect(find.text(T.loadMoreFailed), findsOneWidget);
    expect(find.byType(Timeline), findsOneWidget);
    final count = repo.requests.length;
    await tester.drag(
        find.byType(CustomScrollView).first, const Offset(0, -40));
    await tester.pump();
    expect(repo.requests.length, count);
    repo.failPageTwo = false;
    await tester.tap(find.text(T.retryLoadMore));
    await tester.pump();
    await tester.pump();
    expect(find.text(T.loadMoreFailed), findsNothing);
    final timeline = tester.widget<Timeline>(find.byType(Timeline));
    expect(timeline.posts.length, 25);
    expect(timeline.posts.last.id, '2');
    expect(repo.requests.last.page, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('切换站点后迟到响应不覆盖新站列表', (tester) async {
    final old = _Repo('a')..first = Completer<BooruPageResult>();
    final container = await pumpPage(tester, old);
    final next = _Repo('b');
    (container.read(booruPageStateProvider.notifier) as _Page).setRepo(next);
    await tester.pump();
    await tester.pump();
    old.first!.complete(
        BooruPageResult(posts: [_post('stale', 'a')], hasMore: false));
    await tester.pump();
    final timelines = tester.widgetList<Timeline>(find.byType(Timeline));
    expect(timelines, isNotEmpty);
    expect(
        timelines.every((t) => t.posts.every((post) => post.serverId == 'b')),
        isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
