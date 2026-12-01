// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/screens/post/post_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 查看器相邻页预加载与幻灯片循环的纯逻辑口径。
///
/// 真机翻页手感依赖「下一页提前在缓存里」，但预取范围和幻灯片取下一张
/// 都是纯下标计算，可以脱离网络与 PageView 单独钉死。
void main() {
  group('相邻页预加载范围', () {
    test('默认前后各一张，不含当前页', () {
      expect(viewerPreloadIndices(0, 5), [1]);
      expect(viewerPreloadIndices(2, 5), [1, 3]);
      expect(viewerPreloadIndices(4, 5), [3]);
    });

    test('多张时按前后交替、由近到远排列', () {
      expect(viewerPreloadIndices(2, 5, count: 2), [1, 3, 0, 4]);
      expect(viewerPreloadIndices(0, 5, count: 3), [1, 2, 3]);
      expect(viewerPreloadIndices(4, 5, count: 3), [3, 2, 1]);
    });

    test('关闭、单张或空画廊都不预取', () {
      expect(viewerPreloadIndices(2, 5, count: 0), isEmpty);
      expect(viewerPreloadIndices(2, 5, count: -1), isEmpty);
      expect(viewerPreloadIndices(0, 1), isEmpty);
      expect(viewerPreloadIndices(0, 0), isEmpty);
    });

    test('越界当前下标按画廊边界夹紧', () {
      expect(viewerPreloadIndices(99, 5), [3]);
      expect(viewerPreloadIndices(-5, 5), [1]);
    });
  });

  group('幻灯片循环', () {
    test('正常前进，末尾回到第一张', () {
      expect(slideshowNextIndex(0, 3), 1);
      expect(slideshowNextIndex(1, 3), 2);
      expect(slideshowNextIndex(2, 3), 0);
    });

    test('单张/空画廊保持在第一张，不越界', () {
      expect(slideshowNextIndex(0, 1), 0);
      expect(slideshowNextIndex(5, 1), 0);
      expect(slideshowNextIndex(0, 0), 0);
    });
  });

  group('预加载张数设置', () {
    test('默认 1，越界读入时夹紧到 0–3，能往返', () {
      expect(const AppSettings().viewerPreloadCount, defaultViewerPreloadCount);
      expect(
        AppSettings.fromJson(const {'viewerPreloadCount': 2})
            .viewerPreloadCount,
        2,
      );
      expect(
        AppSettings.fromJson(const {'viewerPreloadCount': 99})
            .viewerPreloadCount,
        maxViewerPreloadCount,
      );
      expect(
        AppSettings.fromJson(const {'viewerPreloadCount': -3})
            .viewerPreloadCount,
        minViewerPreloadCount,
      );

      final roundTrip = AppSettings.fromJson(
        const AppSettings().copyWith(viewerPreloadCount: 3).toJson(),
      );
      expect(roundTrip.viewerPreloadCount, 3);
    });
  });
}
