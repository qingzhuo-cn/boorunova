// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

/// 视口缓存实验（OPT §1.4）：取值必须落在实测区间 300–800 内。
void main() {
  test('Timeline cacheExtent 在 300–800 的实测区间内', () {
    expect(kTimelineCacheExtent, greaterThanOrEqualTo(300));
    expect(kTimelineCacheExtent, lessThanOrEqualTo(800));
    expect(kTimelineCacheExtent, greaterThan(250),
        reason: '必须高于 Flutter 默认 250 才有预构建收益');
  });
}
