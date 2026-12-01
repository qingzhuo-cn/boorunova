// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/screens/search/tag_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 搜索建议组合输入：插入标签而不是点击即提交。
void main() {
  TextSelection caret(int offset) =>
      TextSelection.collapsed(offset: offset);

  test('空输入插入标签并留出继续输入的空格', () {
    final result = insertTagAtCursor(
      text: '',
      selection: caret(0),
      tag: 'cat_ears',
    );
    expect(result.text, 'cat_ears ');
    expect(result.cursorOffset, 9);
  });

  test('光标在已有标签后插入，自动补前导空格', () {
    final result = insertTagAtCursor(
      text: 'blue_eyes',
      selection: caret('blue_eyes'.length),
      tag: 'cat_ears',
    );
    expect(result.text, 'blue_eyes cat_ears ');
    expect(result.cursorOffset, 'blue_eyes cat_ears '.length);
  });

  test('选区被替换，且前后空格不重复', () {
    final result = insertTagAtCursor(
      text: 'cat dog tail',
      selection: const TextSelection(baseOffset: 4, extentOffset: 7),
      tag: 'fox',
    );
    expect(result.text, 'cat fox tail');
    expect(result.cursorOffset, 'cat fox'.length);
  });

  test('键盘上下移动选中项，到顶回到输入框，到底不越界', () {
    expect(moveSuggestionIndex(-1, 3, down: true), 0);
    expect(moveSuggestionIndex(0, 3, down: true), 1);
    expect(moveSuggestionIndex(2, 3, down: true), 2);
    expect(moveSuggestionIndex(1, 3, down: false), 0);
    expect(moveSuggestionIndex(0, 3, down: false), -1);
    expect(moveSuggestionIndex(0, 0, down: true), -1);
  });

  test('组合查询判定至少两个标签', () {
    expect(isCombinationQuery('cat'), isFalse);
    expect(isCombinationQuery('   '), isFalse);
    expect(isCombinationQuery('cat dog'), isTrue);
    expect(isCombinationQuery('cat   dog  tail'), isTrue);
  });

  test('空标签不改变文本，非法选区按末尾处理', () {
    final empty = insertTagAtCursor(
      text: 'cat',
      selection: caret(1),
      tag: '   ',
    );
    expect(empty.text, 'cat');
    final append = insertTagAtCursor(
      text: 'cat',
      selection: const TextSelection.collapsed(offset: -1),
      tag: 'dog',
    );
    expect(append.text, 'cat dog ');
  });
}
