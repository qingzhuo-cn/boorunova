// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/settings/language_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(language: kLanguageSystem);
}

void main() {
  testWidgets('跟随系统时显示解析结果，未知语言明确说明回落', (tester) async {
    tester.binding.platformDispatcher.localeTestValue =
        const Locale('fr', 'CA');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_FakeSettings.new)],
        child: const MaterialApp(home: LanguageSettingsPage()),
      ),
    );
    await tester.pump();

    expect(find.text(T.langSystemName), findsOneWidget);
    expect(find.text(T.langSystemResolved(T.langZhName)), findsOneWidget);
    expect(find.text(T.langUnknownFallback('fr')), findsOneWidget);
  });
}
