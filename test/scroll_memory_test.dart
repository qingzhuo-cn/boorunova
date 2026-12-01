// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/common/scroll_memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 返回位置保持（OPT B3）：同一份内容用同一个 PageStorageKey，换站/换查询
/// 各用各的键。这里先钉键的口径，再用真实滚动验证 PageStorage 确实恢复。
void main() {
  test('同一站点 + 查询 + 评级得到同一个键，任一变化都换键', () {
    final base = homeScrollStorageKey(
      serverId: 'srv-a',
      query: 'cat',
      rating: 's',
    );
    expect(
      homeScrollStorageKey(
        serverId: 'srv-a',
        query: 'cat',
        rating: 's',
      ),
      base,
    );
    expect(
      homeScrollStorageKey(serverId: 'srv-b', query: 'cat', rating: 's'),
      isNot(base),
    );
    expect(
      homeScrollStorageKey(serverId: 'srv-a', query: 'dog', rating: 's'),
      isNot(base),
    );
    expect(
      homeScrollStorageKey(serverId: 'srv-a', query: 'cat', rating: 'e'),
      isNot(base),
    );

    expect(
      exploreScrollStorageKey(serverId: 'srv-a', query: 'order:score'),
      isNot(exploreScrollStorageKey(serverId: 'srv-b', query: 'order:score')),
    );
  });

  testWidgets('PageStorage 按 key 保存并在切回时恢复滚动偏移', (tester) async {
    final bucket = PageStorageBucket();
    final controller = ScrollController();
    addTearDown(controller.dispose);

    Widget listFor(String key) => PageStorage(
          bucket: bucket,
          child: Scaffold(
            body: ListView.builder(
              key: PageStorageKey<String>(key),
              controller: controller,
              itemCount: 100,
              itemBuilder: (_, i) => SizedBox(
                height: 60,
                child: Text('item $i'),
              ),
            ),
          ),
        );

    await tester.pumpWidget(
      MaterialApp(home: listFor('home|a|s|cat')),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final saved = controller.offset;
    expect(saved, greaterThan(0));

    // 换到另一份内容：不该继承上一份的偏移。
    await tester.pumpWidget(
      MaterialApp(home: listFor('home|b|s|cat')),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, 0);

    // 切回原内容：PageStorage 恢复原来的位置。
    await tester.pumpWidget(
      MaterialApp(home: listFor('home|a|s|cat')),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, moreOrLessEquals(saved, epsilon: 0.1));
  });
}
