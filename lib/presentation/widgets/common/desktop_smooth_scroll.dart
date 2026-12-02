// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:math' as math;

import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 桌面端 120Hz 物理阻尼平滑滚轮控制器。
///
/// 通过重写 `ScrollPositionWithSingleContext.pointerScroll` 在框架原生滚轮入口
/// 直接接管离散鼠标滚轮刻度（不影响触控板手势、拖拽滚动条、触摸滑动与点击命中），
/// 以独立 [ScrollActivity] + 帧率无关指数临界阻尼（`1 - exp(-k * dt)`）连续平滑推进，
/// 快速连续滚动时动量无缝衔接，停稳后自动回到 `goIdle()` 零空转。
class SmoothScrollController extends ScrollController {
  SmoothScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    this.scrollMultiplier = 1.15,
    this.damping = 14.5,
  });

  final double scrollMultiplier;
  final double damping;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SmoothScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
      scrollMultiplier: scrollMultiplier,
      damping: damping,
    );
  }
}

class _SmoothScrollPosition extends ScrollPositionWithSingleContext {
  _SmoothScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    required this.scrollMultiplier,
    required this.damping,
  });

  final double scrollMultiplier;
  final double damping;

  @override
  void pointerScroll(double delta) {
    if (!DesktopFileActions.isDesktop || delta == 0.0) {
      super.pointerScroll(delta);
      return;
    }
    if (!hasPixels || !hasContentDimensions) {
      super.pointerScroll(delta);
      return;
    }
    final currentActivity = activity;
    if (currentActivity is _SmoothWheelScrollActivity) {
      currentActivity.addDelta(delta * scrollMultiplier);
      return;
    }
    final target = (pixels + delta * scrollMultiplier).clamp(
      minScrollExtent,
      maxScrollExtent,
    );
    if ((target - pixels).abs() < 0.1) return;
    beginActivity(
      _SmoothWheelScrollActivity(
        this,
        vsync: context.vsync,
        initialTarget: target,
        damping: damping,
      ),
    );
  }
}

class _SmoothWheelScrollActivity extends ScrollActivity {
  _SmoothWheelScrollActivity(
    this._position, {
    required TickerProvider vsync,
    required double initialTarget,
    required this.damping,
  })  : _targetPixels = initialTarget,
        super(_position) {
    _ticker = vsync.createTicker(_onTick)..start();
  }

  final _SmoothScrollPosition _position;
  final double damping;
  late final Ticker _ticker;
  double _targetPixels;
  double _velocity = 0.0;
  Duration _lastTick = Duration.zero;
  bool _disposed = false;

  void addDelta(double delta) {
    if (_disposed) return;
    _targetPixels = (_targetPixels + delta).clamp(
      _position.minScrollExtent,
      _position.maxScrollExtent,
    );
  }

  void _onTick(Duration elapsed) {
    if (_disposed || !_position.hasPixels || !_position.hasContentDimensions) {
      return;
    }
    final dt = _lastTick == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0)
            .clamp(0.001, 0.05);
    _lastTick = elapsed;

    final clampedTarget = _targetPixels.clamp(
      _position.minScrollExtent,
      _position.maxScrollExtent,
    );
    _targetPixels = clampedTarget;

    final current = _position.pixels;
    final delta = clampedTarget - current;
    if (delta.abs() < 0.4) {
      _velocity = 0.0;
      _position.setPixels(clampedTarget);
      _position.goIdle();
      return;
    }

    final alpha = 1.0 - math.exp(-damping * dt);
    final step = delta * alpha;
    _velocity = step / dt;
    final next = (current + step).clamp(
      _position.minScrollExtent,
      _position.maxScrollExtent,
    );
    _position.setPixels(next);
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _velocity;

  @override
  void dispose() {
    _disposed = true;
    _ticker.stop();
    _ticker.dispose();
    super.dispose();
  }
}
