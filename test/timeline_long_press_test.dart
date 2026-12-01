// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/post_quick_actions.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 长按行为回归（OPT 体验大更新 B1）。
///
/// 修复前：瓦片的长按被「速览放大镜」无条件抢占，调用方传入的 onLongPress
/// 永远不触发，而首页的多选只能由「已有选中」推出——于是批量下载/批量操作
/// 整块不可达。这里锁住三件事：
///  1. 有显式长按回调时，长按走回调，不再弹速览；
///  2. 多选模式下长按不触发任何弹层（点按才是勾选）；
///  3. 快捷菜单里能看到操作项，「选择」能真正进入多选。
PostSummary _post({String id = '42'}) => PostSummary(
      id: id,
      serverId: 'srv',
      thumbnailUrl: 'https://x.test/t.jpg',
      sampleUrl: '',
      originalUrl: 'https://x.test/o.jpg',
      tags: const ['sample_tag'],
      aspectRatio: 2 / 3,
      width: 300,
      height: 450,
      rating: 's',
      score: 0,
    );

Future<void> _pumpTimeline(
  WidgetTester tester, {
  required PostSummary post,
  void Function(int)? onLongPress,
  bool enablePeekPreview = true,
  bool selectionMode = false,
  void Function(int)? onSelectionToggle,
}) async {
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            Timeline(
              posts: [post],
              onPostTap: (_) {},
              enablePeekPreview: enablePeekPreview,
              selectionMode: selectionMode,
              selectedIds: const {},
              onLongPress: onLongPress,
              onSelectionToggle: onSelectionToggle,
            ),
          ],
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_timeline_longpress');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
    await HiveSetup.settingsBox
        .put('app_settings', const {'reduceAnimations': true});
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  testWidgets('有显式长按回调时长按走回调，速览不再抢占', (tester) async {
    var longPressed = 0;
    await _pumpTimeline(
      tester,
      post: _post(),
      onLongPress: (_) => longPressed++,
    );

    // 长按瓦片本身：Timeline 的中心落在空白区域，按 Timeline 会点空。
    await tester.longPress(find.byType(Hero).first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(longPressed, 1, reason: '调用方的长按入口必须可达，否则多选/菜单永远进不去');
    // 速览是 showGeneralDialog，打开时会带出第二个 Hero（同一 tag）；
    // 只有瓦片自己那一个才说明没弹速览。
    expect(find.byType(Hero), findsOneWidget,
        reason: '有菜单入口时不该同时弹出速览浮层');
  });

  testWidgets('多选模式下长按不弹任何浮层', (tester) async {
    var toggled = 0;
    await _pumpTimeline(
      tester,
      post: _post(),
      selectionMode: true,
      onSelectionToggle: (_) => toggled++,
    );

    await tester.longPress(find.byType(Hero).first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(Hero), findsOneWidget);
    // 多选模式下没有绑定长按动作：长按会退化成一次普通点按（勾选），
    // 这是 Flutter 手势识别的正常行为，不属于副作用——关键是别弹浮层。
    expect(toggled, 1);
  });

  testWidgets('快捷菜单列出操作，点「选择」进入多选', (tester) async {
    var selected = false;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: TextButton(
                onPressed: () => showPostQuickActions(
                  context,
                  ref,
                  post: _post(),
                  onSelect: () => selected = true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(T.actionAddFavorite), findsOneWidget);
    expect(find.text(T.actionDownload), findsOneWidget);
    expect(find.text(T.actionCopyTags), findsOneWidget);
    expect(find.text(T.actionCopyLink), findsOneWidget);
    expect(find.text(T.actionBlockTag), findsOneWidget);
    expect(find.text(T.actionSelect), findsOneWidget);

    await tester.tap(find.text(T.actionSelect));
    await tester.pumpAndSettle();

    expect(selected, isTrue, reason: '「选择」必须真的把用户送进多选模式');
    expect(find.text(T.actionSelect), findsNothing, reason: '菜单应随之关闭');
  });
}
