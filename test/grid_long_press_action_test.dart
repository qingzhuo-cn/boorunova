// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

/// 网格长按动作配置（OPT B3）：菜单 / 速览 / 无。
void main() {
  test('menu 优先快捷菜单，没有菜单时回落速览', () {
    var menu = 0;
    var peek = 0;
    final handler = resolveGridLongPressAction(
      action: 'menu',
      selectionMode: false,
      menu: () => menu++,
      peek: () => peek++,
    );
    handler!();
    expect(menu, 1);
    expect(peek, 0);

    final fallback = resolveGridLongPressAction(
      action: 'menu',
      selectionMode: false,
      peek: () => peek++,
    );
    fallback!();
    expect(peek, 1);
  });

  test('peek 强制速览，none 完全不响应，多选模式一律无动作', () {
    var menu = 0;
    var peek = 0;
    final peekHandler = resolveGridLongPressAction(
      action: 'peek',
      selectionMode: false,
      menu: () => menu++,
      peek: () => peek++,
    );
    peekHandler!();
    expect(peek, 1);
    expect(menu, 0);

    expect(
      resolveGridLongPressAction(
        action: 'none',
        selectionMode: false,
        menu: () => menu++,
        peek: () => peek++,
      ),
      isNull,
    );
    expect(
      resolveGridLongPressAction(
        action: 'menu',
        selectionMode: true,
        menu: () => menu++,
        peek: () => peek++,
      ),
      isNull,
    );
  });

  test('设置默认 menu，未知值回落 menu，可往返', () {
    expect(const AppSettings().gridLongPressAction, 'menu');
    expect(
      AppSettings.fromJson(const {'gridLongPressAction': 'peek'})
          .gridLongPressAction,
      'peek',
    );
    expect(
      AppSettings.fromJson(const {'gridLongPressAction': 'bogus'})
          .gridLongPressAction,
      'menu',
    );
    final roundTrip = AppSettings.fromJson(
      const AppSettings().copyWith(gridLongPressAction: 'none').toJson(),
    );
    expect(roundTrip.gridLongPressAction, 'none');
  });
}
