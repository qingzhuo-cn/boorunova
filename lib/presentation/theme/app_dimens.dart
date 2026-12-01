// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter/material.dart';

/// 设计令牌：全局统一的间距与圆角。
///
/// 各页面请优先引用这里的常量，避免魔法数字漂移
/// （此前项目中圆角有 2/4/6/8/11/12/16/20 八种取值并存）。
class AppDimens {
  AppDimens._();

  // ---- 间距 ----
  static const double spaceXS = 4;
  static const double spaceS = 8;
  static const double spaceM = 12;
  static const double spaceL = 16;
  static const double spaceXL = 20;
  static const double spaceXXL = 24;

  // ---- 字号（新代码优先引用；存量页面逐步收敛） ----
  static const double fontXS = 10;
  static const double fontS = 12;
  static const double fontM = 14;
  static const double fontL = 16;

  // ---- 圆角 ----
  /// 小元素：缩略图、内嵌图片
  static const double radiusS = 6;

  /// 中等元素：卡片、输入框、SnackBar
  static const double radiusM = 12;

  /// 大元素：底部弹层、预览浮层
  static const double radiusL = 16;

  /// 特大元素：设置卡片、侧栏菜单项
  static const double radiusXL = 18;

  static const BorderRadius brS = BorderRadius.all(Radius.circular(radiusS));
  static const BorderRadius brM = BorderRadius.all(Radius.circular(radiusM));
  static const BorderRadius brL = BorderRadius.all(Radius.circular(radiusL));
  static const BorderRadius brXL = BorderRadius.all(Radius.circular(radiusXL));

  // ---- 可访问性 ----
  /// Material 最小点按尺寸。自定义可点区域应至少达到这个值。
  static const double minTapTarget = 48;

  /// 文本缩放的安全区间：系统字号 × 应用字号。
  ///
  /// 不设上限时，极端系统字号会把设置项/标签撑出屏幕；下限则避免用户
  /// 把系统字号调到最小后文字小到不可读。
  static const double minTextScale = 0.8;
  static const double maxTextScale = 2.0;

  static double clampTextScale(double systemScale, double appScale) {
    final product = systemScale * appScale;
    if (!product.isFinite || product <= 0) return 1.0;
    return product.clamp(minTextScale, maxTextScale);
  }
}
