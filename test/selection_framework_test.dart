// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2.0 跨页面批量操作框架：选择状态与统一操作栏。
void main() {
  testWidgets('SelectionModeMixin 统一进入/切换/全选/退出', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Harness()));
    expect(find.text('off:0'), findsOneWidget);

    await tester.tap(find.text('enter'));
    await tester.pump();
    expect(find.text('on:1'), findsOneWidget);

    await tester.tap(find.text('toggle'));
    await tester.pump();
    expect(find.text('off:0'), findsOneWidget);

    await tester.tap(find.text('all'));
    await tester.pump();
    expect(find.text('on:2'), findsOneWidget);

    await tester.tap(find.text('exit'));
    await tester.pump();
    expect(find.text('off:0'), findsOneWidget);
  });

  testWidgets('SelectionActionBar 提供全选、退出与自定义动作', (tester) async {
    var selectedAll = false;
    var closed = false;
    var custom = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              SelectionActionBar(
                onSelectAll: () => selectedAll = true,
                onClose: () => closed = true,
                actions: [
                  SelectionActionButton(
                    icon: Icons.delete_outline,
                    tooltip: T.deleteSelected,
                    onPressed: () => custom = true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip(T.selectAll));
    await tester.tap(find.byTooltip(T.deleteSelected));
    await tester.tap(find.byTooltip(T.cancel));
    expect(selectedAll, isTrue);
    expect(custom, isTrue);
    expect(closed, isTrue);
  });
}

class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> with SelectionModeMixin<_Harness> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('${selectionMode ? 'on' : 'off'}:${selectedKeys.length}'),
          TextButton(
            onPressed: () => enterSelection('a'),
            child: const Text('enter'),
          ),
          TextButton(
            onPressed: () => toggleSelection('a'),
            child: const Text('toggle'),
          ),
          TextButton(
            onPressed: () => selectAllKeys(['a', 'b']),
            child: const Text('all'),
          ),
          TextButton(
            onPressed: exitSelection,
            child: const Text('exit'),
          ),
        ],
      ),
    );
  }
}
