// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/app_settings.dart';

/// Timeline 视口预构建范围（OPT §1.4）。
///
/// Flutter 默认 `cacheExtent = 250`，在快速滑动时下一行瓦片经常还没建好，
/// 用户会看到一瞬空白再弹出图片。600 约等于两行瓦片的提前量，仍在
/// 300–800 的实测区间内；再往上会同时预构建太多图片，收益被内存/解码成本
/// 吃掉，所以统一封顶在这个值。
const double kTimelineCacheExtent = 600;

/// 平板 / 折叠屏展开态宽屏断点（dp）。
const double kWideLayoutBreakpoint = 680.0;

/// 平板 / 桌面端双栏主从分屏断点（dp）。
const double kMasterDetailBreakpoint = 840.0;

/// 是否启用主从双栏分屏（瀑布流 + 右侧预览检查面板）。
bool useMasterDetailLayout({
  required double width,
  required bool enabled,
}) =>
    enabled && width >= kMasterDetailBreakpoint;

/// 根据内容区宽度自适应扩展瀑布流列数：手机端严格尊重用户列数设置，
/// 平板 / 折叠屏按屏宽平滑增列（上限 [maxGridColumns]）。
int responsiveGridColumns({
  required int userColumns,
  required double contentWidth,
}) {
  final base = userColumns.clamp(minGridColumns, maxGridColumns);
  if (contentWidth < kWideLayoutBreakpoint) return base;
  final suggested = (contentWidth / 210).floor().clamp(minGridColumns, maxGridColumns);
  return suggested > base ? suggested : base;
}
