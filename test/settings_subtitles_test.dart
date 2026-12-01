// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/screens/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// 设置入口副标题显示「当前值」（OPT B2-6）。
///
/// 此前是固定说明文案，想确认「现在横滑还是纵滑」必须逐页点进去。
class _FixedSettings extends SettingsNotifier {
  _FixedSettings(this.initial);

  final AppSettings initial;

  @override
  AppSettings build() => initial;
}

void main() {
  test('关闭方向：非法值回落 down，合法值能读写', () {
    final both = AppSettings.fromJson(const {'dismissDirection': 'both'});
    expect(both.dismissDirection, 'both');
    expect(AppSettings.fromJson(both.toJson()).dismissDirection, 'both');

    expect(
        AppSettings.fromJson(const {'dismissDirection': 'wat'})
            .dismissDirection,
        'down');
    expect(const AppSettings().dismissDirection, 'down');
  });

  testWidgets('设置页入口副标题显示当前值', (tester) async {
    const settings = AppSettings(
      themeMode: AppThemeMode.midnight,
      gridColumns: 5,
      viewerSwipeMode: true,
      viewerFit: 'cover',
      tapAction: 'hideUi',
      tagSuggestionLimit: 16,
      downloadConcurrency: 5,
      downloadQuality: 'sample',
      dohEnabled: true,
      dismissDirection: 'up',
    );

    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(path: '/settings', builder: (_, __) => const SettingsPage()),
        GoRoute(
          path: '/settings/:path',
          builder: (_, __) => const Scaffold(),
        ),
        GoRoute(path: '/servers', builder: (_, __) => const Scaffold()),
        GoRoute(path: '/blacklist', builder: (_, __) => const Scaffold()),
        GoRoute(path: '/search-history', builder: (_, __) => const Scaffold()),
      ],
    );

    // ListView 是懒构建的：把测试视口拉高，让所有入口一次都渲染出来。
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _FixedSettings(settings)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    expect(find.text(T.settingsSubTheme(T.modeMidnight, 5)), findsOneWidget);
    expect(
      find.text(T.settingsSubViewer(T.horizontalSwipe, T.fitCover)),
      findsOneWidget,
    );
    expect(find.text(T.settingsSubGestures(T.tapHideUi)), findsOneWidget);
    expect(find.text(T.settingsSubSearch(16)), findsOneWidget);
    expect(
      find.text(T.settingsSubDownload(5, T.qualitySample)),
      findsOneWidget,
    );
    expect(find.text(T.settingsSubDoh(T.stateOn)), findsOneWidget);
  });
}
