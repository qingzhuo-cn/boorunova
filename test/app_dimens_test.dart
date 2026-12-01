// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:flutter_test/flutter_test.dart';

/// 设计令牌与可访问性（OPT B3）：文本缩放必须有安全区间，点按尺寸达标。
void main() {
  test('文本缩放取系统字号 × 应用字号，并夹在 0.8–2.0', () {
    expect(AppDimens.clampTextScale(1.0, 1.0), 1.0);
    expect(AppDimens.clampTextScale(1.3, 1.15), closeTo(1.495, 0.0001));
    expect(
      AppDimens.clampTextScale(3.0, 1.4),
      AppDimens.maxTextScale,
      reason: '极端系统字号不能把布局撑出屏幕',
    );
    expect(
      AppDimens.clampTextScale(0.4, 1.0),
      AppDimens.minTextScale,
      reason: '字号不能被压到不可读',
    );
  });

  test('异常缩放输入回落到 1.0', () {
    expect(AppDimens.clampTextScale(double.nan, 1.0), 1.0);
    expect(AppDimens.clampTextScale(double.infinity, 1.0), 1.0);
    expect(AppDimens.clampTextScale(1.0, -1.0), 1.0);
    expect(AppDimens.clampTextScale(1.0, 0), 1.0);
  });

  test('字号、圆角与最小点按尺寸的令牌有序且一致', () {
    expect(AppDimens.fontXS, lessThan(AppDimens.fontS));
    expect(AppDimens.fontS, lessThan(AppDimens.fontM));
    expect(AppDimens.fontM, lessThan(AppDimens.fontL));
    expect(AppDimens.radiusS, lessThan(AppDimens.radiusM));
    expect(AppDimens.radiusM, lessThan(AppDimens.radiusL));
    expect(AppDimens.radiusL, lessThan(AppDimens.radiusXL));
    expect(AppDimens.minTapTarget, greaterThanOrEqualTo(48));
    expect(AppDimens.brXL.topLeft.x, AppDimens.radiusXL);
  });
}
