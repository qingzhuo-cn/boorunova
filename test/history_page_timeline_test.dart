// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/screens/history/history_page.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 历史页统一 Timeline（OPT B3）：仍保留浏览时间、评级与单条删除。
PostSummary _post(String id) => PostSummary(
      id: id,
      serverId: 'srv',
      thumbnailUrl: 'https://x.test/$id-t.jpg',
      sampleUrl: 'https://x.test/$id-s.jpg',
      originalUrl: 'https://x.test/$id-o.jpg',
      tags: const ['tag'],
      aspectRatio: 2 / 3,
      width: 300,
      height: 450,
      rating: 's',
      score: 3,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_history_page');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox
        .put('app_settings', const {'reduceAnimations': true});
    await UserHistoryRepo().add(_post('42'));
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('历史页使用 Timeline，并显示评级与浏览时间', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: HistoryPage())),
    );
    await tester.pump();

    expect(find.byType(Timeline), findsOneWidget);
    expect(find.textContaining('S ·'), findsOneWidget,
        reason: '评级与相对时间必须仍在瓦片上可见');
    expect(tester.takeException(), isNull);
  });

  testWidgets('长按快捷菜单提供单条删除入口', (tester) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: HistoryPage())),
    );
    await tester.pump();

    await tester.longPress(find.byType(Hero).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(T.quickActions), findsOneWidget);
    expect(find.text(T.deleteAction), findsOneWidget,
        reason: '历史页从列表改成网格后，单条删除必须仍有可达入口');
    expect(find.text(T.actionSelect), findsOneWidget,
        reason: '历史页支持批量多选后，快捷菜单应提供有效的「选择」入口');
    await tester.tap(find.text(T.actionSelect));
    await tester.pumpAndSettle();
    expect(find.byTooltip(T.deleteSelected), findsOneWidget);
  });

  test('单条删除按 postId + serverId 精确移除', () async {
    final repo = UserHistoryRepo();
    expect(repo.count, 1);
    await repo.remove('42', serverId: 'srv');
    expect(repo.count, 0);
  });
}
