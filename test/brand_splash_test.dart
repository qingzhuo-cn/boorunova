import 'package:boorunova/presentation/widgets/common/brand_icon.dart';
import 'package:boorunova/presentation/widgets/common/brand_splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 启动过渡的行为约束：星耀画框各层按序展开并掠过流光、字标呈现后收尾，
/// 全程不抢触摸，且在 MaterialApp 之外（无 Directionality 祖先）也能安全渲染。
void main() {
  Future<void> pumpSplash(
    WidgetTester tester, {
    required void Function() onFinished,
    bool dark = false,
  }) async {
    await tester.pumpWidget(
      Stack(
        textDirection: TextDirection.ltr,
        children: [
          const SizedBox.expand(),
          BrandSplash(onFinished: onFinished, dark: dark),
        ],
      ),
    );
  }

  BrandIcon iconOf(WidgetTester tester) =>
      tester.widget<BrandIcon>(find.byType(BrandIcon));

  testWidgets('星耀画框依次展开、扫光并淡出收尾', (tester) async {
    var finished = false;
    await pumpSplash(tester, onFinished: () => finished = true);

    // 起手：画框尚未展开（flight = 0）
    expect(iconOf(tester).flight, 0.0);
    expect(iconOf(tester).shimmer, 0.0);

    await tester.pump(const Duration(milliseconds: 140));
    final early = iconOf(tester).flight;
    expect(early, greaterThan(0));
    expect(early, lessThan(0.3));

    await tester.pump(const Duration(milliseconds: 360));
    final mid = iconOf(tester).flight;
    expect(mid, greaterThan(early));
    expect(mid, lessThan(1.0));

    // 落位（> 880ms）：flight 收敛到 1，同时斜向流光正在掠过画框、字标已显现
    await tester.pump(const Duration(milliseconds: 440));
    expect(iconOf(tester).flight, 1.0);
    expect(iconOf(tester).shimmer, greaterThan(0.0));
    expect(find.text('Booru'), findsOneWidget);
    expect(find.text('Nova'), findsOneWidget);
    expect(finished, isFalse, reason: '退场淡出尚未结束');

    // 播完退场（总时长 1420ms）触发 onFinished
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump();
    expect(finished, isTrue);
  });

  testWidgets('过渡层不拦交互', (tester) async {
    await pumpSplash(tester, onFinished: () {});
    expect(
      find.descendant(
        of: find.byType(BrandSplash),
        matching: find.byType(IgnorePointer),
      ),
      findsOneWidget,
    );
  });

  testWidgets('深浅色背景与 BrandIcon 配色同步切换', (tester) async {
    await pumpSplash(tester, onFinished: () {}, dark: true);
    expect(iconOf(tester).onDark, isTrue);
    expect(iconOf(tester).withBackground, isFalse);

    final darkBox = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(BrandSplash),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (darkBox.decoration as BoxDecoration).color,
      BrandSplash.darkBackground,
    );

    await pumpSplash(tester, onFinished: () {}, dark: false);
    final lightBox = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(BrandSplash),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (lightBox.decoration as BoxDecoration).color,
      BrandSplash.lightBackground,
    );
  });
}
