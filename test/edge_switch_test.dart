// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/server_switch.dart';
import 'package:flutter_test/flutter_test.dart';

/// 边缘横滑切站（OPT B3）的边界与设置持久化。
void main() {
  test('左右切换在首尾循环，越界下标先夹紧', () {
    expect(adjacentServerIndex(currentIndex: 1, length: 3, delta: 1), 2);
    expect(adjacentServerIndex(currentIndex: 2, length: 3, delta: 1), 0);
    expect(adjacentServerIndex(currentIndex: 0, length: 3, delta: -1), 2);
    expect(adjacentServerIndex(currentIndex: 0, length: 1, delta: 1), 0);
    expect(adjacentServerIndex(currentIndex: 99, length: 3, delta: 1), 0);
    expect(adjacentServerIndex(currentIndex: -5, length: 3, delta: -1), 2);
  });

  test('edgeSwipeSwitchServer 默认关闭、可读写、能往返', () {
    expect(const AppSettings().edgeSwipeSwitchServer, isFalse);
    final enabled = AppSettings.fromJson(const {
      'edgeSwipeSwitchServer': true,
    });
    expect(enabled.edgeSwipeSwitchServer, isTrue);
    expect(
      AppSettings.fromJson(enabled.toJson()).edgeSwipeSwitchServer,
      isTrue,
    );
    expect(
      const AppSettings().copyWith(edgeSwipeSwitchServer: true)
          .edgeSwipeSwitchServer,
      isTrue,
    );
  });
}
