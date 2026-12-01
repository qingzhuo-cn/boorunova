// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/favorites/favorites_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 收藏页统一到 Timeline（OPT B3）。
///
/// 此前收藏是写死的正方形 GridView：列数、圆角、长按菜单都与首页/探索/
/// 图集不一致。现在至少保证：
///  1. 渲染的是同一个 Timeline 瀑布流，不再有独立 GridView；
///  2. 点瓦片仍能打开原来的收藏详情弹层；
///  3. 长按能出快捷菜单，且没有多选上下文的页面不显示「选择」。
PostSummary _post() => const PostSummary(
      id: '42',
      serverId: 'srv',
      thumbnailUrl: 'https://x.test/t.jpg',
      sampleUrl: '',
      originalUrl: 'https://x.test/o.jpg',
      tags: ['sample_tag'],
      aspectRatio: 2 / 3,
      width: 300,
      height: 450,
      rating: 's',
      score: 0,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_favorites');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox
        .put('app_settings', const {'reduceAnimations': true});
    await UserFavoritesRepo().toggle(_post().toPost());
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: FavoritesPage())),
    );
    await tester.pump();
  }

  testWidgets('收藏页使用 Timeline，不再渲染独立 GridView', (tester) async {
    await pumpPage(tester);

    expect(find.byType(Timeline), findsOneWidget);
    expect(find.byTooltip(T.importFavorites), findsOneWidget);
    expect(find.byType(GridView), findsNothing);
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .cacheExtent,
      kTimelineCacheExtent,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点瓦片打开收藏详情弹层', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(Hero).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(T.openFullViewer), findsOneWidget);
    expect(find.text(T.downloads), findsWidgets);
  });

  testWidgets('搜索收藏：无匹配时显示清除筛选入口', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip(T.searchAction));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'no_such_tag');
    await tester.pump();

    expect(find.text(T.noFavoriteMatch), findsOneWidget);
    expect(find.text(T.clearFilters), findsOneWidget);
    await tester.tap(find.text(T.clearFilters));
    await tester.pump();
    expect(find.byType(Timeline), findsOneWidget);
  });

  testWidgets('长按可进入多选，AppBar 显示已选数量', (tester) async {
    await pumpPage(tester);

    await tester.longPress(find.byType(Hero).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(T.quickActions), findsOneWidget);
    expect(find.text(T.actionRemoveFavorite), findsOneWidget);
    expect(find.text(T.actionDownload), findsOneWidget);

    await tester.tap(find.text(T.actionSelect));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('1 ${T.selected}'), findsOneWidget);
    expect(find.byTooltip(T.actionRemoveFavorite), findsOneWidget);
    expect(find.byTooltip(T.batchShare), findsOneWidget);
    expect(find.byTooltip(T.downloadSelected), findsOneWidget);
    expect(find.byTooltip(T.selectAll), findsOneWidget);
    expect(find.byTooltip(T.cancel), findsOneWidget);
  });
}
