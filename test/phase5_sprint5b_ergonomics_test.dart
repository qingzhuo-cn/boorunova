// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/privacy/app_lock_store.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/widgets/common/app_lock_gate.dart';
import 'package:boorunova/presentation/widgets/timeline/grid_keyboard_navigator.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _InMemoryLockStore implements AppLockStore {
  _InMemoryLockStore(this._pin);
  final String _pin;

  @override
  Future<bool> verifyPin(String candidate) async => candidate == _pin;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PostSummary _post(int id) => PostSummary(
      id: '$id',
      serverId: 's1',
      thumbnailUrl: 'https://cdn.test/t_$id.jpg',
      sampleUrl: 'https://cdn.test/s_$id.jpg',
      originalUrl: 'https://cdn.test/o_$id.jpg',
      tags: ['1girl', 'tag_$id'],
      aspectRatio: 1.0,
      width: 1000,
      height: 1000,
      rating: 's',
      score: id,
    );

void main() {
  group('nextGridIndex spatial traversal', () {
    test('handles empty grid, initial null, all 4 directions, and boundary clamping', () {
      expect(
        nextGridIndex(
          current: null,
          direction: TraversalDirection.right,
          crossAxisCount: 3,
          itemCount: 0,
        ),
        isNull,
      );
      expect(
        nextGridIndex(
          current: null,
          direction: TraversalDirection.down,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        0,
      );
      expect(
        nextGridIndex(
          current: 0,
          direction: TraversalDirection.left,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        0,
      );
      expect(
        nextGridIndex(
          current: 0,
          direction: TraversalDirection.right,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        1,
      );
      expect(
        nextGridIndex(
          current: 1,
          direction: TraversalDirection.down,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        4,
      );
      expect(
        nextGridIndex(
          current: 4,
          direction: TraversalDirection.up,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        1,
      );
      expect(
        nextGridIndex(
          current: 8,
          direction: TraversalDirection.down,
          crossAxisCount: 3,
          itemCount: 10,
        ),
        9,
      );
    });
  });

  group('Sprint 5B ergonomics widgets', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bn_sprint5b_');
      HiveSetup.resetForTest();
      await HiveSetup.init(dirPath: tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('GridKeyboardNavigator moves focus and ignores single-letter keys inside TextField',
        (tester) async {
      final focused = ValueNotifier<int?>(null);
      var favCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridKeyboardNavigator(
              itemCount: 6,
              crossAxisCount: 3,
              focusedIndexListenable: focused,
              onFocusChanged: (idx) => focused.value = idx,
              onFavorite: (_) => favCount++,
              child: Column(
                children: [
                  const TextField(key: ValueKey('input')),
                  ElevatedButton(
                    key: const ValueKey('grid_btn'),
                    onPressed: () {},
                    child: const Text('Grid'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Focus non-text child so GridKeyboardNavigator receives keys
      await tester.tap(find.byKey(const ValueKey('grid_btn')));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focused.value, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focused.value, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focused.value, 4);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(favCount, 1);

      // Now focus TextField -> typing 'f' MUST NOT trigger favorite shortcut!
      await tester.tap(find.byKey(const ValueKey('input')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(favCount, 1);

      focused.dispose();
    });

    testWidgets('Timeline supports right-click secondary tap and scoped focus highlight',
        (tester) async {
      final focused = ValueNotifier<int?>(0);
      int? rightClickedIdx;
      final posts = [_post(1), _post(2)];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  Timeline(
                    posts: posts,
                    crossAxisCount: 2,
                    focusedIndexListenable: focused,
                    onPostTap: (_) {},
                    onSecondaryTap: (idx, _) => rightClickedIdx = idx,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Secondary click on first tile
      final firstHero = find.byType(Hero).first;
      final center = tester.getCenter(firstHero);
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pump();

      expect(rightClickedIdx, 0);
      focused.value = 1;
      await tester.pump();
      expect(tester.takeException(), isNull);
      focused.dispose();
    });

    testWidgets('AppLockGate unlocks via hardware keyboard digits + backspace + Enter',
        (tester) async {
      var unlocked = false;
      await tester.pumpWidget(
        AppLockGate(
          store: _InMemoryLockStore('1234'),
          onUnlocked: () => unlocked = true,
        ),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit9); // typo
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace); // delete typo
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(unlocked, isTrue);
    });
  });
}
