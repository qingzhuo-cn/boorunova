// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/server_pins_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:boorunova/presentation/screens/server/server_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

/// 站点管理页的入口重排（OPT B1-5）：整行点击 = 切到该站。
///
/// 此前整行没有 onTap，换站点只能回首页点搜索栏的小图标；编辑还要先进 ⋮。
///
/// 注意：写 Hive 是真实 I/O，放在 setUp（真异步）里完成——在 testWidgets
/// 的 FakeAsync 区里 await Hive 写会直接挂死。
void main() {
  late Directory tempDir;
  late BooruServer server;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_server_page');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    server = BooruServer.create(
      name: 'Example',
      baseUrl: 'https://example.test',
      type: BooruType.danbooru,
    );
    await UserServerRepo().save(server);
    await UserServerRepo().save(BooruServer.create(
      name: 'Another',
      baseUrl: 'https://another.test',
      type: BooruType.moebooru,
    ));
    // 置顶「Example」：它字母序在 Another 之后，能区分「置顶优先」与字母序。
    // 写 Hive 放在 setUp（真异步区），避免 testWidgets 的 FakeAsync 挂死。
    await ServerPinsRepo().toggle(server.id);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('点站点整行：发出切站请求并回到首页', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/servers',
      routes: [
        GoRoute(path: '/servers', builder: (_, __) => const ServerPage()),
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('home')),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    // 不要用 pumpAndSettle：站点图标是网络图，加载中的进度条是无限动画。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Example'), findsOneWidget);
    await tester.tap(find.text('Example'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('home'), findsOneWidget, reason: '点整行应直接回首页');
    expect(
      container.read(pendingServerSwitchProvider),
      server.id,
      reason: '首页据此切换活动站点（测试里没有首页消费者，值应保留）',
    );
  });

  testWidgets('站点搜索：按名称过滤，只留匹配项', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/servers',
      routes: [
        GoRoute(path: '/servers', builder: (_, __) => const ServerPage()),
        GoRoute(path: '/', builder: (_, __) => const Scaffold()),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Example'), findsOneWidget);
    expect(find.text('Another'), findsOneWidget);

    // 打开搜索并输入
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'another');
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Another'), findsOneWidget);
    expect(find.text('Example'), findsNothing,
        reason: '搜索应只留下匹配的站点');
  });

  testWidgets('置顶站点排在最前，且带图钉标记', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/servers',
      routes: [
        GoRoute(path: '/servers', builder: (_, __) => const ServerPage()),
        GoRoute(path: '/', builder: (_, __) => const Scaffold()),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byIcon(Icons.push_pin), findsOneWidget,
        reason: '被置顶的站点要带图钉');
    final pinnedY = tester.getTopLeft(find.text('Example')).dy;
    final normalY = tester.getTopLeft(find.text('Another')).dy;
    expect(pinnedY, lessThan(normalY),
        reason: '置顶站点应排在未置顶之前（Example 字母序在后，排在前才说明是置顶生效）');
  });
}
