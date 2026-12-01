import 'dart:io';

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/doh_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Settings extends SettingsNotifier {
  @override
  Future<void> setDohEndpoint(String endpoint) async {
    state = state.copyWith(dohEndpoint: endpoint.trim());
  }

  @override
  Future<void> setDohEnabled(bool enabled) async {
    state = state.copyWith(dohEnabled: enabled);
  }
}

void main() {
  late Directory dir;
  late ProviderContainer container;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('doh_ui');
    Hive.init(dir.path);
    await Hive.openBox(HiveSetup.settingsBoxName);
    await HiveSetup.settingsBox.put('app_settings', const {'dohEnabled': true});
    container = ProviderContainer(
        overrides: [settingsProvider.overrideWith(_Settings.new)]);
  });
  tearDown(() async {
    container.dispose();
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });
  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: DohSection())))));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  test('自定义端点经真实设置仓库持久化', () async {
    const custom = 'https://custom.example/query?profile=test';
    final original = ProviderContainer();
    await original.read(settingsProvider.notifier).setDohEndpoint(custom);
    original.dispose();
    final restored = ProviderContainer();
    expect(restored.read(settingsProvider).dohEndpoint, custom);
    restored.dispose();
  });

  testWidgets('关闭 DoH 时仍可选服务商并诊断，诊断不会启用 DoH', (tester) async {
    await container.read(settingsProvider.notifier).setDohEnabled(false);
    await pump(tester);
    expect(find.byType(Switch), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsOneWidget);
    expect(find.text(T.dohDiagnosticNotice), findsOneWidget);
    await choose(tester, 'DNSPod');
    expect(container.read(settingsProvider).dohEndpoint,
        'https://doh.pub/dns-query');
    expect(container.read(settingsProvider).dohEnabled, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('服务商压缩在单个选择器并移除360百度', (tester) async {
    await pump(tester);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(DropdownButton<String>), findsOneWidget);
    final dropdown = tester
        .widget<DropdownButton<String>>(find.byType(DropdownButton<String>));
    expect(dropdown.items, hasLength(9));
    expect(dropdown.items!.map((item) => item.value), isNot(contains('360')));
    expect(dropdown.items!.map((item) => item.value), isNot(contains('baidu')));
    await choose(tester, 'DNSPod');
    expect(container.read(settingsProvider).dohEndpoint,
        'https://doh.pub/dns-query');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('自定义取消不改变当前端点，非法地址不保存', (tester) async {
    await pump(tester);
    await choose(tester, T.dohCustom);
    expect(container.read(settingsProvider).dohEndpoint, kDefaultDohEndpoint);
    await tester.enterText(
        find.byType(TextFormField), 'http://dns.example.com/query');
    await tester.tap(find.text(T.save));
    await tester.pump();
    expect(find.text(T.dohEndpointInvalid), findsOneWidget);
    expect(container.read(settingsProvider).dohEndpoint, kDefaultDohEndpoint);
    await tester.tap(find.text(T.cancel));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).dohEndpoint, kDefaultDohEndpoint);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('自定义HTTPS端点保存后可编辑并用于测试', (tester) async {
    await pump(tester);
    await choose(tester, T.dohCustom);
    const custom = 'https://resolver.example.com/query?profile=personal';
    await tester.enterText(find.byType(TextFormField), '  $custom  ');
    await tester.runAsync(() async {
      await tester.tap(find.text(T.save));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).dohEndpoint, custom);
    expect(find.text(custom), findsOneWidget);
    await tester.tap(find.byTooltip(T.edit));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, custom), findsOneWidget);
    await tester.tap(find.text(T.cancel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(T.dohTest));
    await tester.pumpAndSettle();
    expect(tester.widget<DohTestDialog>(find.byType(DohTestDialog)).endpoint,
        custom);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('旧的已移除服务商作为自定义配置保留', (tester) async {
    await container
        .read(settingsProvider.notifier)
        .setDohEndpoint('https://doh.360.cn/dns-query');
    await pump(tester);
    expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        'custom');
    expect(container.read(settingsProvider).dohEndpoint,
        'https://doh.360.cn/dns-query');
    await tester.pumpWidget(const SizedBox());
  });
}
