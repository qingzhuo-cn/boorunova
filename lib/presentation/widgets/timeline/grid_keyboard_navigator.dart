// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 检查当前主焦点是否落在文本输入框内，防止输入标签时误触单键快捷键。
bool isTextEditingFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// 网格键盘空间导航纯函数：给定当前焦点下标、方向、列数与总条目数，计算下一焦点下标。
/// 返回 null 表示网格为空或无需移动。
int? nextGridIndex({
  required int? current,
  required TraversalDirection direction,
  required int crossAxisCount,
  required int itemCount,
  int pageJump = 12,
}) {
  if (itemCount <= 0) return null;
  final cols = crossAxisCount < 1 ? 1 : crossAxisCount;
  if (current == null || current < 0 || current >= itemCount) return 0;

  final next = switch (direction) {
    TraversalDirection.left => current - 1,
    TraversalDirection.right => current + 1,
    TraversalDirection.up => current - cols,
    TraversalDirection.down => current + cols,
  };
  return next.clamp(0, itemCount - 1);
}

/// 桌面 / 外接键盘网格快捷键容器。
///
/// 通过回调更新 `ValueNotifier<int?>` 焦点与侧栏检查目标，全程不触发父级网格 `setState`；
/// 当输入框持有焦点或当前路由被弹窗遮盖时自动让出所有按键。
class GridKeyboardNavigator extends StatelessWidget {
  const GridKeyboardNavigator({
    super.key,
    required this.child,
    required this.itemCount,
    required this.crossAxisCount,
    required this.focusedIndexListenable,
    required this.onFocusChanged,
    this.onActivate,
    this.onFavorite,
    this.onDownload,
    this.onCollect,
    this.onToggleSelect,
    this.onSelectAll,
    this.onFocusSearch,
    this.onRefresh,
    this.onEscape,
  });

  final Widget child;
  final int itemCount;
  final int crossAxisCount;
  final ValueNotifier<int?> focusedIndexListenable;
  final ValueChanged<int?> onFocusChanged;
  final ValueChanged<int>? onActivate;
  final ValueChanged<int>? onFavorite;
  final ValueChanged<int>? onDownload;
  final ValueChanged<int>? onCollect;
  final ValueChanged<int>? onToggleSelect;
  final VoidCallback? onSelectAll;
  final VoidCallback? onFocusSearch;
  final VoidCallback? onRefresh;
  final VoidCallback? onEscape;

  KeyEventResult _handleKey(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    if (isTextEditingFocused()) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;

    if (ctrl && key == LogicalKeyboardKey.keyA && onSelectAll != null) {
      onSelectAll!();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.slash ||
            (ctrl && key == LogicalKeyboardKey.keyF)) &&
        onFocusSearch != null) {
      onFocusSearch!();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.f5 ||
            (ctrl && key == LogicalKeyboardKey.keyR)) &&
        onRefresh != null) {
      onRefresh!();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (focusedIndexListenable.value != null) {
        onFocusChanged(null);
      }
      onEscape?.call();
      return KeyEventResult.handled;
    }

    if (itemCount <= 0) return KeyEventResult.ignored;
    final current = focusedIndexListenable.value;

    TraversalDirection? dir;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.keyA ||
        key == LogicalKeyboardKey.keyH) {
      dir = TraversalDirection.left;
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD ||
        key == LogicalKeyboardKey.keyL) {
      if (key == LogicalKeyboardKey.keyD && current != null && onDownload != null) {
        onDownload!(current);
        return KeyEventResult.handled;
      }
      dir = TraversalDirection.right;
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.keyW ||
        key == LogicalKeyboardKey.keyK) {
      dir = TraversalDirection.up;
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.keyS ||
        key == LogicalKeyboardKey.keyJ) {
      dir = TraversalDirection.down;
    }

    if (dir != null) {
      final next = nextGridIndex(
        current: current,
        direction: dir,
        crossAxisCount: crossAxisCount,
        itemCount: itemCount,
      );
      if (next != null) {
        onFocusChanged(next);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.home) {
      onFocusChanged(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      onFocusChanged(itemCount - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      final cur = current ?? 0;
      onFocusChanged((cur - crossAxisCount * 3).clamp(0, itemCount - 1));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      final cur = current ?? 0;
      onFocusChanged((cur + crossAxisCount * 3).clamp(0, itemCount - 1));
      return KeyEventResult.handled;
    }

    if (current != null && current >= 0 && current < itemCount) {
      if ((key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.space) &&
          onActivate != null) {
        onActivate!(current);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyF && onFavorite != null) {
        onFavorite!(current);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC && onCollect != null) {
        onCollect!(current);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX && onToggleSelect != null) {
        onToggleSelect!(current);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) => _handleKey(context, event),
      child: child,
    );
  }
}
