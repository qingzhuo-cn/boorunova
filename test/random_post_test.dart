// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math';

import 'package:boorunova/presentation/widgets/common/random_post.dart';
import 'package:flutter_test/flutter_test.dart';

/// 随机一图的查询/回退策略（OPT B2-2）。
///
/// 「随机」的不可测部分只在网络与导航；这里锁住可测的三件事：
/// 查询串拼法、第一次失败后翻哪一页、下标取值范围。
void main() {
  group('查询串', () {
    test('没有标签时只用排序元标签', () {
      expect(RandomPostPlan.queryFor(''), 'order:random');
      expect(RandomPostPlan.queryFor('   '), 'order:random');
    });

    test('带标签时拼在排序前，并去掉首尾空格', () {
      expect(RandomPostPlan.queryFor(' cat '), 'cat order:random');
      expect(RandomPostPlan.queryFor('cat dog'), 'cat dog order:random');
    });
  });

  group('回退页号', () {
    test('第一次永远是第 1 页', () {
      expect(RandomPostPlan.pageFor(0, 40, Random(1)), 1);
      expect(RandomPostPlan.pageFor(-1, 40, Random(1)), 1);
    });

    test('回退时落在 1..maxPage 内', () {
      final random = Random(7);
      for (var i = 0; i < 200; i++) {
        final page = RandomPostPlan.pageFor(1, 40, random);
        expect(page, inInclusiveRange(1, 40));
      }
    });
  });

  group('下标', () {
    test('空列表返回 0（调用方在此之前会先拦空）', () {
      expect(RandomPostPlan.indexFor(0, Random(1)), 0);
    });

    test('下标在 0..length-1 内', () {
      final random = Random(3);
      for (var i = 0; i < 200; i++) {
        final index = RandomPostPlan.indexFor(5, random);
        expect(index, inInclusiveRange(0, 4));
      }
    });

    test('同一随机种子结果可复现', () {
      final a = RandomPostPlan.indexFor(10, Random(42));
      final b = RandomPostPlan.indexFor(10, Random(42));
      expect(a, b);
    });
  });
}
