// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/history/search_history_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 搜索历史管理（新功能迭代）：搜索无结果与长按多选。
void main() {
  late Directory tempDir;

  setUp(() async {
    JsonListStore.resetForTest();
    SearchHistoryRepo.resetForTest();
    tempDir = Directory.systemTemp.createTempSync('boorunova_search_manage');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await SearchHistoryRepo().addEntry(SearchHistoryEntry.create(
      query: 'cat_ears',
      updatedAt: DateTime(2026),
    ));
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('搜索无结果显示清除入口，长按进入多选', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SearchHistoryPage())),
    );
    await tester.pump();

    await tester.tap(find.byTooltip(T.searchAction));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'no_such');
    await tester.pump();
    expect(find.text(T.noSearchHistoryMatch), findsOneWidget);
    expect(find.text(T.clearFilters), findsOneWidget);

    await tester.tap(find.text(T.clearFilters));
    await tester.pump();
    expect(find.text('cat_ears'), findsOneWidget);

    await tester.longPress(find.text('cat_ears'));
    await tester.pump();
    expect(find.text('1 ${T.selected}'), findsOneWidget);
    expect(find.byTooltip(T.deleteSelected), findsOneWidget);
  });
}
