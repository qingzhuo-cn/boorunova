// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/screens/search/search_query.dart';
import 'package:flutter_test/flutter_test.dart';

/// 热门标签组合搜索草稿（新功能迭代）。
void main() {
  test('空查询直接使用标签，已有查询追加到末尾', () {
    expect(composeSearchQuery('', 'cat_ears'), 'cat_ears');
    expect(composeSearchQuery('  ', 'cat_ears'), 'cat_ears');
    expect(composeSearchQuery('blue_eyes', 'cat_ears'),
        'blue_eyes cat_ears');
  });

  test('已包含标签时不重复追加，大小写不敏感', () {
    expect(composeSearchQuery('cat_ears blue_eyes', 'cat_ears'),
        'cat_ears blue_eyes');
    expect(composeSearchQuery('Cat_Ears', 'cat_ears'), 'Cat_Ears');
    expect(composeSearchQuery('cat_ears', '   '), 'cat_ears');
  });
}
