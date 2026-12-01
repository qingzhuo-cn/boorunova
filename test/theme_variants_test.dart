// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/screens/settings/appearance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// 外观设置的回归（OPT B1-2）。
///
/// 锁住三件事：
///  1. 老设置（没有 amoledBlack / glassBlur 键）读进来是「纯黑关、玻璃开」；
///  2. 纯黑真的落到 #000000；「跟随系统」的深色不再被当成午夜；
///  3. 外观页能改这三项，改完真的写回设置。
///
/// 注意：写 Hive 是真实 I/O，放在普通 `test()`（真异步）里跑；widget 测试
/// 用内存版 notifier，避免 FakeAsync 等真实 I/O 把用例挂死。
class _FakeSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> setAmoledBlack(bool enabled) async {
    state = state.copyWith(amoledBlack: enabled);
  }

  @override
  Future<void> setGlassBlur(bool enabled) async {
    state = state.copyWith(glassBlur: enabled);
  }

  @override
  Future<void> setGridColumns(int columns) async {
    state = state.copyWith(
      gridColumns: columns.clamp(minGridColumns, maxGridColumns),
    );
  }

  @override
  Future<void> setAccentColor(int color) async {
    state = state.copyWith(accentColor: color);
  }

  @override
  Future<void> setThemeMode(AppThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
  }

  @override
  Future<void> setReduceAnimations(bool enabled) async {
    state = state.copyWith(reduceAnimations: enabled);
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boorunova_theme');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await Hive.openBox(HiveSetup.serversBoxName);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('老设置迁移：纯黑默认关、玻璃默认开', () {
    final legacy = AppSettings.fromJson(const {
      'themeMode': 'dark',
      'accentColor': 0xFF1976D2,
      'reduceAnimations': true,
      'gridColumns': 4,
    });
    expect(legacy.amoledBlack, isFalse);
    expect(legacy.glassBlur, isTrue);
    expect(legacy.reduceAnimations, isTrue, reason: '老键仍然有效');
    expect(legacy.gridColumns, 4);
  });

  test('新设置能存能读回', () {
    final s = AppSettings.fromJson(const {
      'amoledBlack': true,
      'glassBlur': false,
    });
    expect(s.amoledBlack, isTrue);
    expect(s.glassBlur, isFalse);
    final round = AppSettings.fromJson(s.toJson());
    expect(round.amoledBlack, isTrue);
    expect(round.glassBlur, isFalse);
  });

  test('改完写盘，新容器能读回来', () async {
    final first = ProviderContainer();
    await first.read(settingsProvider.notifier).setAmoledBlack(true);
    await first.read(settingsProvider.notifier).setGlassBlur(false);
    await first.read(settingsProvider.notifier).setGridColumns(5);
    first.dispose();

    final second = ProviderContainer();
    addTearDown(second.dispose);
    final restored = second.read(settingsProvider);
    expect(restored.amoledBlack, isTrue);
    expect(restored.glassBlur, isFalse);
    expect(restored.gridColumns, 5);
  });

  test('查看器填充方式能存能读，非法值回落 contain', () {
    final cover = AppSettings.fromJson(const {'viewerFit': 'cover'});
    expect(cover.viewerFit, 'cover');
    expect(AppSettings.fromJson(cover.toJson()).viewerFit, 'cover');
    expect(AppSettings.fromJson(const {'viewerFit': 'wat'}).viewerFit,
        'contain');
    expect(const AppSettings().viewerFit, 'contain');
  });

  test('纯黑主题的底色是 #000000，普通午夜不是', () {
    final black = AppTheme.midnight(amoled: true);
    expect(black.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(black.colorScheme.surface, const Color(0xFF000000));

    final grey = AppTheme.midnight();
    expect(grey.scaffoldBackgroundColor, const Color(0xFF121212));
  });

  test('「跟随系统」的深色就是普通深色，不再隐式变午夜', () {
    final systemDark = AppTheme.darkFor(AppThemeMode.system, 0xFF1976D2);
    final midnight = AppTheme.darkFor(AppThemeMode.midnight, 0xFF1976D2);
    expect(systemDark.brightness, Brightness.dark);
    expect(
      systemDark.scaffoldBackgroundColor,
      isNot(midnight.scaffoldBackgroundColor),
      reason: '跟随系统与午夜是两种外观，混在一起用户会以为设置失灵',
    );
  });

  testWidgets('外观页能改纯黑/玻璃/列数', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      settingsProvider.overrideWith(_FakeSettings.new),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AppearanceSettingsPage()),
      ),
    );
    await tester.pump();

    expect(find.text(T.amoledBlack), findsOneWidget);
    expect(find.text(T.glassBlur), findsOneWidget);
    expect(find.text(T.gridColumns), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    expect(container.read(settingsProvider).amoledBlack, isFalse);
    await tester.tap(find.widgetWithText(SwitchListTile, T.amoledBlack));
    await tester.pump();
    expect(container.read(settingsProvider).amoledBlack, isTrue);

    expect(container.read(settingsProvider).glassBlur, isTrue);
    await tester.tap(find.widgetWithText(SwitchListTile, T.glassBlur));
    await tester.pump();
    expect(container.read(settingsProvider).glassBlur, isFalse);

    expect(container.read(settingsProvider).gridColumns, 3);
    await tester.drag(find.byType(Slider), const Offset(200, 0));
    await tester.pump();
    expect(container.read(settingsProvider).gridColumns, greaterThan(3));
  });
}
