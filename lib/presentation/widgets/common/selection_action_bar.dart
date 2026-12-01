// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';

/// AppBar 多选标题：统一「N 已选」口径。
class SelectionCountTitle extends StatelessWidget {
  const SelectionCountTitle({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Text('$count ${T.selected}');
}

/// 多选操作按钮：统一尺寸、图标按钮与 Tooltip 结构。
class SelectionActionButton extends StatelessWidget {
  const SelectionActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: onPressed,
      );
}

/// AppBar 多选操作栏：全选 + 页面自定义动作 + 退出。
class SelectionActionBar extends StatelessWidget {
  const SelectionActionBar({
    super.key,
    required this.onSelectAll,
    required this.onClose,
    this.actions = const [],
  });

  final VoidCallback? onSelectAll;
  final VoidCallback onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectionActionButton(
            icon: Icons.select_all,
            tooltip: T.selectAll,
            onPressed: onSelectAll,
          ),
          ...actions,
          SelectionActionButton(
            icon: Icons.close,
            tooltip: T.cancel,
            onPressed: onClose,
          ),
        ],
      );
}
