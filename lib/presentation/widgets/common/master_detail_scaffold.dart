// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 宽屏（>= 840dp）主从双栏分屏容器。
///
/// 窄屏（`showDetailPane == false`）时零包装直接返回 [master]，确保手机端树结构与
/// 性能完全不变；宽屏时将 [master] 固定在左侧，右侧常驻检查面板，配合
/// `ValueListenableBuilder` 切换检查目标时不会重建左侧瀑布流。
class MasterDetailScaffold extends StatelessWidget {
  const MasterDetailScaffold({
    super.key,
    required this.master,
    required this.detailBuilder,
    required this.showDetailPane,
    this.detailWidth = 390,
  });

  final Widget master;
  final WidgetBuilder detailBuilder;
  final bool showDetailPane;
  final double detailWidth;

  @override
  Widget build(BuildContext context) {
    if (!showDetailPane) return master;
    final totalWidth = MediaQuery.sizeOf(context).width;
    final clampedWidth = math.min(detailWidth, totalWidth * 0.42);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: master),
        const VerticalDivider(width: 1, thickness: 1),
        SizedBox(
          width: clampedWidth,
          child: detailBuilder(context),
        ),
      ],
    );
  }
}
