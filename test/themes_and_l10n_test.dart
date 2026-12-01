import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/app_theme.dart';
import 'package:boorunova/presentation/screens/home/search/search_bar.dart';
import 'package:boorunova/presentation/screens/settings/appearance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  Future<void> setThemeMode(AppThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
  }

  @override
  Future<void> setVideoFeedLayout(String layout) async {
    state = state.copyWith(videoFeedLayout: layout == 'grid' ? 'grid' : 'card');
  }
}

void main() {
  tearDown(() => T.setLocale('zh'));

  group('新增多套主题与克制排版', () {
    test('暖纸 / 北欧蓝灰 / 绯樱暗调 / 松林深绿各自拥有独立底色与明暗属性', () {
      final sepia = AppTheme.lightFor(0xFF1976D2, mode: AppThemeMode.sepia);
      expect(sepia.brightness, Brightness.light);
      expect(sepia.colorScheme.surface, const Color(0xFFF6F1E7));

      final nord = AppTheme.darkFor(AppThemeMode.nord, 0xFF1976D2);
      final rose = AppTheme.darkFor(AppThemeMode.rose, 0xFF1976D2);
      final forest = AppTheme.darkFor(AppThemeMode.forest, 0xFF1976D2);

      expect(nord.brightness, Brightness.dark);
      expect(rose.brightness, Brightness.dark);
      expect(forest.brightness, Brightness.dark);

      final surfaces = {
        nord.scaffoldBackgroundColor,
        rose.scaffoldBackgroundColor,
        forest.scaffoldBackgroundColor,
      };
      expect(surfaces, hasLength(3), reason: '三套暗色新主题必须各自拥有独立底色');
      expect(nord.appBarTheme.titleTextStyle?.fontSize, 17);
    });

    testWidgets('外观设置页可切换新主题模式', (tester) async {
      final container = ProviderContainer(
        overrides: [settingsProvider.overrideWith(_MemSettings.new)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AppearanceSettingsPage()),
        ),
      );
      await tester.pump();

      expect(find.text(T.modeSepia), findsOneWidget);
      expect(find.text(T.modeNord), findsOneWidget);
      expect(find.text(T.modeRose), findsOneWidget);
      expect(find.text(T.modeForest), findsOneWidget);

      await tester.tap(find.text(T.modeNord));
      await tester.pump();
      expect(container.read(settingsProvider).themeMode, AppThemeMode.nord);
    });
  });

  group('多语言切换（简中 / 繁中 / 英 / 日 / 韩）', () {
    test('切换语言后文案正确映射到对应语种', () {
      T.setLocale('zh');
      expect(T.settings, '设置');
      expect(T.modeSepia, '暖纸');

      T.setLocale('zh_Hant');
      expect(T.settings, '設定');
      expect(T.modeSepia, '暖紙護眼');

      T.setLocale('en');
      expect(T.settings, 'Settings');
      expect(T.modeSepia, 'Warm Paper');
      expect(T.isEn, isTrue);

      T.setLocale('ja');
      expect(T.settings, '設定');
      expect(T.modeSepia, 'ウォームペーパー');

      T.setLocale('ko');
      expect(T.settings, '설정');
      expect(T.modeSepia, '웜 페이퍼');
    });
  });

  group('搜索栏交互优化', () {
    testWidgets('有搜索词时显示一键清除按钮，视频站点显示视图切换而非列数', (tester) async {
      var cleared = false;
      final container = ProviderContainer(
        overrides: [settingsProvider.overrideWith(_MemSettings.new)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: HomeSearchBar(
                hintText: 'hint',
                currentQuery: 'hatsune_miku',
                isVideoSite: true,
                onSubmitted: (_) {},
                onClear: () => cleared = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(cleared, isTrue);

      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pump();
      expect(container.read(settingsProvider).videoFeedLayout, 'grid');
      expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
    });
  });
}
