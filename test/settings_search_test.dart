// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/server/server_pins_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

/// 设置搜索（OPT B2-6）与站点置顶（OPT B1-5 顺延项）。
class _FakeSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_settings_search');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  group('站点置顶', () {
    test('toggle 增加/移除，并跨实例保留', () async {
      final repo = ServerPinsRepo();
      expect(repo.isPinned('a'), isFalse);

      await repo.toggle('a');
      await repo.toggle('b');
      expect(repo.ids, {'a', 'b'});

      // 新实例读同一份存储
      expect(ServerPinsRepo().isPinned('a'), isTrue);

      await repo.toggle('a');
      expect(repo.isPinned('a'), isFalse);
      expect(repo.ids, {'b'});

      await repo.clear();
      expect(repo.ids, isEmpty);
    });
  });

  group('设置搜索', () {
    Future<void> pump(WidgetTester tester) async {
      // ListView 懒构建：拉高视口让所有入口一次渲染
      tester.view.physicalSize = const Size(1080, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(path: '/settings', builder: (_, __) => const SettingsPage()),
          GoRoute(
              path: '/settings/:path', builder: (_, __) => const Scaffold()),
          GoRoute(path: '/servers', builder: (_, __) => const Scaffold()),
          GoRoute(path: '/blacklist', builder: (_, __) => const Scaffold()),
          GoRoute(
              path: '/search-history', builder: (_, __) => const Scaffold()),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(_FakeSettings.new)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
    }

    testWidgets('按关键词过滤入口', (tester) async {
      await pump(tester);
      expect(find.text(T.language), findsOneWidget);

      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      // 「列」出现在外观的当前值副标题里（系统 · 3 列）
      await tester.enterText(find.byType(TextField), '列');
      await tester.pump();

      expect(find.text(T.appearance), findsOneWidget);
      expect(find.text(T.language), findsNothing, reason: '不匹配的入口应被过滤掉');
    });

    testWidgets('搜索状态下返回只关闭搜索而不离开设置', (tester) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '列');
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.text(T.appearance), findsOneWidget);
    });

    testWidgets('订阅入口已移除，搜索也没有匹配', (tester) async {
      await pump(tester);
      expect(find.byIcon(Icons.workspace_premium_outlined), findsNothing);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      for (final query in ['订阅', 'subscription']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expect(find.text(T.noSettingMatch), findsOneWidget);
      }
    });

    testWidgets('无匹配时给明确提示', (tester) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'zzzz-not-exist');
      await tester.pump();

      expect(find.text(T.noSettingMatch), findsOneWidget);
    });
  });
}
