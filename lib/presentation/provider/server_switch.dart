// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 从「站点管理」点某个站点时的切站请求。
///
/// 活动站点与仓库缓存都在首页手里，别的页面不能直接改；这里只放一个
/// 「请求」，首页消费后立刻清空——一次性事件，不留持久状态。
final pendingServerSwitchProvider = StateProvider<String?>((ref) => null);

/// 按顺序切换到相邻站点，首尾循环。
///
/// [delta] 为 -1（上一个）或 +1（下一个）。纯函数抽出来是为了能钉住
/// 「第一个再往前是最后一个」这种边界——手势错误地越界会让用户莫名其妙
/// 被踢回列表开头。
int adjacentServerIndex({
  required int currentIndex,
  required int length,
  required int delta,
}) {
  if (length <= 0) return 0;
  final safe = currentIndex.clamp(0, length - 1).toInt();
  return (safe + delta) % length;
}
