// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:flutter_test/flutter_test.dart';

/// 图片解码宽度（OPT B3 性能项）：所有固定尺寸图片入口共用一套口径。
void main() {
  test('按逻辑宽度 × DPR × scale 计算物理像素', () {
    expect(
      imageDecodeWidth(logicalWidth: 120, devicePixelRatio: 2),
      240,
    );
    expect(
      imageDecodeWidth(logicalWidth: 100, devicePixelRatio: 3, scale: 2),
      600,
    );
    expect(
      imageDecodeWidth(logicalWidth: 100.4, devicePixelRatio: 2),
      201,
    );
  });

  test('异常输入回落到 1，极端大值有上限', () {
    expect(imageDecodeWidth(logicalWidth: 0, devicePixelRatio: 2), 1);
    expect(imageDecodeWidth(logicalWidth: -10, devicePixelRatio: 2), 1);
    expect(imageDecodeWidth(logicalWidth: double.nan, devicePixelRatio: 2), 1);
    expect(
      imageDecodeWidth(logicalWidth: double.infinity, devicePixelRatio: 2),
      1,
    );
    expect(
      imageDecodeWidth(logicalWidth: 100000, devicePixelRatio: 4),
      16384,
    );
  });
}
