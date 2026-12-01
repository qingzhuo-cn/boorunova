// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter/services.dart';

/// 把一条标签建议插入到当前光标/选区位置，返回新文本与光标位置。
///
/// 搜索建议此前点一下就直接提交并退出搜索页，用户想组合多个标签只能手打。
/// 现在改成「插入」，因此需要一套可测试的文本编辑规则：
/// - 选区非空时替换选区；
/// - 与前后文之间自动补一个空格；
/// - 插入后光标落在标签后的空格之后，方便继续输入/再点建议。
class TagInsertionResult {
  const TagInsertionResult({required this.text, required this.cursorOffset});

  final String text;
  final int cursorOffset;
}

TagInsertionResult insertTagAtCursor({
  required String text,
  required TextSelection selection,
  required String tag,
}) {
  final value = tag.trim();
  if (value.isEmpty) {
    return TagInsertionResult(
      text: text,
      cursorOffset: selection.isValid
          ? selection.extentOffset.clamp(0, text.length)
          : text.length,
    );
  }

  final start = selection.isValid
      ? selection.start.clamp(0, text.length)
      : text.length;
  final end = selection.isValid
      ? selection.end.clamp(start, text.length)
      : text.length;
  final before = text.substring(0, start);
  final after = text.substring(end);
  final needsLeadingSpace = before.isNotEmpty && !before.endsWith(' ');
  final needsTrailingSpace = !after.startsWith(' ');
  final insertion =
      '${needsLeadingSpace ? ' ' : ''}$value${needsTrailingSpace ? ' ' : ''}';
  final next = '$before$insertion$after';
  return TagInsertionResult(
    text: next,
    cursorOffset: before.length + insertion.length,
  );
}

/// 键盘上下移动建议选中项：-1 表示「没有选中，输入框接管」。
int moveSuggestionIndex(
  int current,
  int length, {
  required bool down,
}) {
  if (length <= 0) return -1;
  if (down) {
    if (current < 0) return 0;
    return (current + 1).clamp(0, length - 1);
  }
  if (current <= 0) return -1;
  return current - 1;
}

/// 是否是一条「组合查询」（至少两个空白分隔的标签）。
bool isCombinationQuery(String query) =>
    query.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).length > 1;
