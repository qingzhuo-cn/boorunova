// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// 帧率基准的 host 侧驱动：把 watchPerformance 的 FrameTiming 摘要写到
/// `build/frame_rate_baseline.json`，便于跨版本对比。
Future<void> main() => integrationDriver(
      responseDataCallback: (data) async {
        if (data == null) return;
        final file = File('build/frame_rate_baseline.json');
        await file.parent.create(recursive: true);
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(data),
        );
      },
    );
