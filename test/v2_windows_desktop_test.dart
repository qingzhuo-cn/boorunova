// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/data/repository/server/entity/server.dart';
import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/media_gallery_saver.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/widgets/common/desktop_smooth_scroll.dart';
import 'package:boorunova/presentation/widgets/common/desktop_workspace_shell.dart';
import 'package:boorunova/presentation/widgets/common/master_detail_scaffold.dart';
import 'package:boorunova/presentation/widgets/media/mpv_engine_bridge.dart';
import 'package:boorunova/presentation/widgets/timeline/grid_keyboard_navigator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Windows Desktop CLI deep links & Explorer utilities', () {
    test('extracts boorunova:// URI and quoted args from Windows CLI launch', () {
      expect(
        DesktopFileActions.extractInitialDeepLinkFromArgs(const [
          '--some-flag',
          '"boorunova://import?code=BN1\$abcdef12345678"',
        ]),
        'boorunova://import?code=BN1\$abcdef12345678',
      );

      final server = BooruServer.create(
        name: 'Safebooru',
        baseUrl: 'https://safebooru.org',
        type: BooruType.safebooru,
      );
      final code = SourcePackCodec.encodeShareCode([server]);
      expect(
        DesktopFileActions.extractInitialDeepLinkFromArgs([code]),
        code,
      );
      expect(
        DesktopFileActions.extractInitialDeepLinkFromArgs(const ['--debug']),
        isNull,
      );
    });
  });

  group('Windows Desktop platform branches', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      MpvEngineBridge.setReadyForTest(false);
    });

    test('shouldUseMpvVideoEngine always prefers libmpv on Windows when ready', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      MpvEngineBridge.setReadyForTest(true);
      expect(shouldUseMpvVideoEngine('system'), isTrue);
      expect(shouldUseMpvVideoEngine('mpv'), isTrue);
      MpvEngineBridge.setReadyForTest(false);
      expect(shouldUseMpvVideoEngine('mpv'), isFalse);
    });

    test('MediaGallerySaver grants access and avoids duplicating persistent files on Windows', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(await MediaGallerySaver.ensureAccess(), isTrue);

      final tmpDir = await Directory.systemTemp.createTemp('bn_win_saver_');
      try {
        final f = File('${tmpDir.path}${Platform.pathSeparator}sample.png');
        await f.writeAsBytes(const [1, 2, 3, 4]);
        final saved = await MediaGallerySaver.saveImage(
          f.path,
          alreadyPersistent: true,
        );
        expect(saved, f.path);
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });

    testWidgets('GridKeyboardNavigator handles Ctrl+F search and F5 refresh', (tester) async {
      var searchTriggered = 0;
      var refreshTriggered = 0;
      final focusNotifier = ValueNotifier<int?>(null);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridKeyboardNavigator(
              itemCount: 3,
              crossAxisCount: 3,
              focusedIndexListenable: focusNotifier,
              onFocusChanged: (_) {},
              onActivate: (_) {},
              onFocusSearch: () => searchTriggered++,
              onRefresh: () => refreshTriggered++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(searchTriggered, 1);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(refreshTriggered, 1);

      focusNotifier.dispose();
    });

    testWidgets('Desktop theme & DesktopWorkspaceShell render Windows Fluent UI cleanly', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final theme = AppTheme.dark();
      expect(theme.splashFactory, NoSplash.splashFactory);

      var searchClicked = 0;
      var refreshClicked = 0;
      final server = BooruServer.create(
        name: 'Safebooru',
        baseUrl: 'https://safebooru.org',
        type: BooruType.safebooru,
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: DesktopWorkspaceShell(
            activeServer: server,
            incognitoActive: false,
            onDisableIncognito: () {},
            onOpenServerSwitcher: (_, __) {},
            onOpenSearch: () => searchClicked++,
            onOpenAggregatedSearch: () {},
            onRefresh: () => refreshClicked++,
            workspaceItems: [
              DesktopNavEntry(
                icon: Icons.grid_view_outlined,
                activeIcon: Icons.grid_view_rounded,
                label: 'Gallery',
                isActive: true,
                onTap: () {},
              ),
            ],
            discoverItems: const [],
            bottomItems: const [],
            body: const Center(child: Text('Canvas')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BooruNova'), findsOneWidget);
      expect(find.text('Safebooru'), findsOneWidget);
      expect(find.text('Ctrl+F'), findsOneWidget);
      expect(find.text('Canvas'), findsOneWidget);

      await tester.tap(find.text('Ctrl+F'));
      await tester.pump();
      expect(searchClicked, 1);

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();
      expect(refreshClicked, 1);

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('On-demand MasterDetailScaffold hides empty right gap until item selected, then springs open', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final selected = ValueNotifier<String?>(null);
      addTearDown(selected.dispose);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: MasterDetailScaffold(
              showDetailPane: true,
              selectionListenable: selected,
              onDismissDetail: () => selected.value = null,
              master: GestureDetector(
                onTap: () => selected.value = 'post-42',
                child: const SizedBox.expand(
                  key: Key('gallery-canvas'),
                  child: Center(child: Text('Full Bleed Gallery')),
                ),
              ),
              detailBuilder: (_) => ValueListenableBuilder<String?>(
                valueListenable: selected,
                builder: (_, id, __) => Center(child: Text('Inspector $id')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Launch state: ZERO empty right pane; gallery fills full 1280px width!
      expect(find.textContaining('Inspector'), findsNothing);
      expect(tester.getSize(find.byKey(const Key('gallery-canvas'))).width, 1280.0);

      // Click item -> spring drawer smoothly slides in!
      await tester.tap(find.text('Full Bleed Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Inspector post-42'), findsOneWidget);
      // Gallery still 1280px wide (zero masonry reflow jank!)
      expect(tester.getSize(find.byKey(const Key('gallery-canvas'))).width, 1280.0);

      // Dismiss -> spring drawer smoothly retracts and unmounts!
      selected.value = null;
      await tester.pumpAndSettle();
      expect(find.textContaining('Inspector'), findsNothing);

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('SmoothScrollController interpolates mouse wheel scroll smoothly', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final controller = SmoothScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: 80,
              itemExtent: 50,
              itemBuilder: (_, i) => Text('Item $i'),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.byType(ListView));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump(const Duration(milliseconds: 16));
      final midOffset = controller.offset;
      await tester.pumpAndSettle();
      final endOffset = controller.offset;

      expect(midOffset, greaterThan(0));
      expect(midOffset, lessThan(endOffset));
      expect(endOffset, closeTo(138.0, 2.0));

      debugDefaultTargetPlatformOverride = null;
    });
  });
}
