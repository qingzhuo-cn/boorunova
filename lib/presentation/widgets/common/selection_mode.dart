// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter/material.dart';

/// 页面级多选状态：收藏、图集、下载、搜索历史共用同一套进入/切换/全选/退出。
///
/// 选择键统一用字符串复合键（如 `serverId/postId`），页面只负责生成键；
/// 状态变更集中在 setState 中，避免各页面各写一份边界处理。
mixin SelectionModeMixin<T extends StatefulWidget> on State<T> {
  bool selectionMode = false;
  final Set<String> selectedKeys = <String>{};

  void enterSelection(String key) {
    setState(() {
      selectionMode = true;
      selectedKeys.add(key);
    });
  }

  void toggleSelection(String key) {
    setState(() {
      if (!selectedKeys.add(key)) selectedKeys.remove(key);
      if (selectedKeys.isEmpty) selectionMode = false;
    });
  }

  void selectAllKeys(Iterable<String> keys) {
    setState(() {
      selectionMode = true;
      selectedKeys
        ..clear()
        ..addAll(keys);
    });
  }

  void exitSelection() {
    setState(() {
      selectionMode = false;
      selectedKeys.clear();
    });
  }

  bool isSelected(String key) => selectedKeys.contains(key);
}
