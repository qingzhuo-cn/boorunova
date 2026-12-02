// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// 宽屏（>= 840dp）主从双栏 / 桌面按需侧滑详情容器。
///
/// 两种工作模式：
/// - 当传入 [selectionListenable] 时（桌面/大屏主浏览页）：未选中任何图片时右侧**零空位**，
///   画廊 100% 铺满整个内容区；用户点击图片后，右侧详情抽屉以真实弹簧阻尼物理曲线
///   （[SpringSimulation]）顺势滑出，不触发左侧瀑布流重排抖动；点击关闭或按 `Esc` 顺势收回。
/// - 当未传入 [selectionListenable] 时：保持传统常驻双栏布局以兼容既有测试与静态调用方。
class MasterDetailScaffold extends StatefulWidget {
  const MasterDetailScaffold({
    super.key,
    required this.master,
    required this.detailBuilder,
    required this.showDetailPane,
    this.detailWidth = 400,
    this.selectionListenable,
    this.onDismissDetail,
  });

  final Widget master;
  final WidgetBuilder detailBuilder;
  final bool showDetailPane;
  final double detailWidth;

  /// 当提供该监听源时，仅在其值非空时以弹簧动画从右侧弹出详情抽屉；为空时彻底不占空间。
  final ValueListenable<Object?>? selectionListenable;

  /// 可选：点击抽屉外的透明轻收起区或关闭手柄时的回调。
  final VoidCallback? onDismissDetail;

  @override
  State<MasterDetailScaffold> createState() => _MasterDetailScaffoldState();
}

class _MasterDetailScaffoldState extends State<MasterDetailScaffold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drawerController;
  bool _hasSelection = false;

  static const SpringDescription _openSpring = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 30.0,
  );

  static const SpringDescription _closeSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 34.0,
  );

  @override
  void initState() {
    super.initState();
    _hasSelection = widget.selectionListenable?.value != null;
    _drawerController = AnimationController(
      vsync: this,
      value: _hasSelection ? 1.0 : 0.0,
    );
    widget.selectionListenable?.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(covariant MasterDetailScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionListenable != widget.selectionListenable) {
      oldWidget.selectionListenable?.removeListener(_onSelectionChanged);
      widget.selectionListenable?.addListener(_onSelectionChanged);
      _syncSelection(animate: false);
    } else if (!widget.showDetailPane && _drawerController.value > 0) {
      _drawerController.value = 0.0;
    }
  }

  @override
  void dispose() {
    widget.selectionListenable?.removeListener(_onSelectionChanged);
    _drawerController.dispose();
    super.dispose();
  }

  void _onSelectionChanged() => _syncSelection(animate: true);

  void _syncSelection({required bool animate}) {
    final next = widget.selectionListenable?.value != null;
    if (next == _hasSelection) return;
    setState(() => _hasSelection = next);
    if (!animate) {
      _drawerController.value = next ? 1.0 : 0.0;
      return;
    }
    if (next) {
      _drawerController.animateWith(
        SpringSimulation(_openSpring, _drawerController.value, 1.0, 0.0),
      );
    } else {
      _drawerController.animateWith(
        SpringSimulation(_closeSpring, _drawerController.value, 0.0, 0.0),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showDetailPane) return widget.master;

    final totalWidth = MediaQuery.sizeOf(context).width;
    final clampedWidth = math.min(widget.detailWidth, totalWidth * 0.42);

    // 未提供 selectionListenable 时保持兼容常驻双栏形态
    if (widget.selectionListenable == null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: widget.master),
          const VerticalDivider(width: 1, thickness: 1),
          SizedBox(
            width: clampedWidth,
            child: widget.detailBuilder(context),
          ),
        ],
      );
    }

    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 左侧画廊始终 100% 铺满，右侧不留空位；滑出详情时不触发瀑布流重排卡顿。
        Positioned.fill(child: widget.master),
        AnimatedBuilder(
          animation: _drawerController,
          builder: (context, child) {
            final t = _drawerController.value.clamp(0.0, 1.0);
            if (t <= 0.001 && !_hasSelection) {
              return const SizedBox.shrink();
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                // 极轻边缘微暗层，保留点击左侧其它图片直接切换详情的顺手体验（不拦截左区交互）。
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.55, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(
                            alpha: (isDark ? 0.28 : 0.12) * t,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: clampedWidth,
                  child: FractionalTranslation(
                    translation: Offset(1.0 - t, 0.0),
                    child: Opacity(
                      opacity: (t * 1.4).clamp(0.0, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.surface,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(14),
                          ),
                          border: Border(
                            left: BorderSide(
                              color: cs.outlineVariant.withValues(alpha: 0.72),
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: (isDark ? 0.42 : 0.14) * t,
                              ),
                              blurRadius: 28 * t,
                              offset: Offset(-8 * t, 0),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(14),
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          child: widget.detailBuilder(context),
        ),
      ],
    );
  }
}
