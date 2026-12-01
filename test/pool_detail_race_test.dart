import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/credential_store.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/booru/page_state.dart';
import 'package:boorunova/presentation/screens/pools/pool_detail_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

PostSummary _post(String serverId, int page) => PostSummary(
      id: '$serverId-$page',
      serverId: serverId,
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
  _Repo(this.serverId, {this.delayPage = 0});

  @override
  final String serverId;
  final int delayPage;
  final requests = <int>[];
  final gates = <int, Completer<BooruPageResult>>{};

  BooruPageResult pageResult(int page) => BooruPageResult(
        posts: [_post(serverId, page)],
        hasMore: serverId == 'a' && page == 1,
      );

  @override
  Future<BooruPageResult> searchPosts(BooruQuery query) {
    requests.add(query.page);
    if (query.page == delayPage) {
      final gate = Completer<BooruPageResult>();
      gates[query.page] = gate;
      return gate.future;
    }
    return Future.value(pageResult(query.page));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Page extends BooruPageNotifier {
  _Page(this.repo) {
    state = const BooruPageState(serverId: 'a', hasMore: false);
  }

  _Repo repo;

  @override
  BooruRepository get repository => repo;

  void switchTo(_Repo next) {
    repo = next;
    state = state.copyWith(serverId: next.serverId);
  }
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('pool_race');
    Hive.init(directory.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {
      'safeMode': false,
      'reduceAnimations': true,
    });
    UserServerRepo.useCredentialStore(InMemoryCredentialStore());
    for (final id in ['a', 'b']) {
      await UserServerRepo().save(BooruServer(
        id: id,
        name: id,
        baseUrl: 'https://$id.test',
        type: BooruType.danbooru,
        createdAt: DateTime(2026),
      ));
    }
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    directory.deleteSync(recursive: true);
  });

  Future<_Page> pumpPool(WidgetTester tester, _Repo repo) async {
    final page = _Page(repo);
    final container = ProviderContainer(overrides: [
      booruPageStateProvider.overrideWith((ref) => page),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: PoolDetailPage(poolId: '1')),
    ));
    return page;
  }

  List<String> visibleIds(WidgetTester tester) => tester
      .widget<Timeline>(find.byType(Timeline))
      .posts
      .map((post) => post.id)
      .toList();

  testWidgets('旧站首载迟到时不会覆盖新站结果', (tester) async {
    final a = _Repo('a', delayPage: 1);
    final b = _Repo('b');
    final page = await pumpPool(tester, a);
    await tester.pump();
    expect(a.requests, [1]);

    page.switchTo(b);
    await tester.pump();
    await tester.pump();
    expect(visibleIds(tester), ['b-1']);

    a.gates[1]!.complete(a.pageResult(1));
    await tester.pump();
    await tester.pump();
    expect(visibleIds(tester), ['b-1']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('旧站第二页迟到时不会追加进新站列表', (tester) async {
    final a = _Repo('a', delayPage: 2);
    final b = _Repo('b');
    final page = await pumpPool(tester, a);
    for (var i = 0; i < 6 && !a.requests.contains(2); i++) {
      await tester.pump();
    }
    expect(a.requests, contains(2));

    page.switchTo(b);
    await tester.pump();
    await tester.pump();
    expect(visibleIds(tester), ['b-1']);

    a.gates[2]!.complete(a.pageResult(2));
    await tester.pump();
    await tester.pump();
    expect(visibleIds(tester), ['b-1']);
    await tester.pumpWidget(const SizedBox());
  });
}
