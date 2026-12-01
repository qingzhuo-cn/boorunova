// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/sliver_masonry_grid.dart';
import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 滚动帧率回归基准（OPT §2.9）。
///
/// 用与应用相同的 sliver masonry 网格 + cacheExtent 做确定性滚动，报告
/// FrameTiming；不依赖真实服务器/网络，适合在 CI 设备上手动触发留档。
/// 运行方式见 `docs/FRAME_RATE_BENCHMARK.md`。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('masonry 滚动 500 帧基准', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _BenchmarkPage()));
    await tester.pumpAndSettle();

    await binding.watchPerformance(
      () async {
        final scrollable = find.byType(CustomScrollView);
        for (var i = 0; i < 25; i++) {
          await tester.fling(
            scrollable,
            const Offset(0, -700),
            3500,
          );
          await tester.pump();
          // 每次 fling 后推进 20 帧，总计约 500 帧。
          for (var frame = 0; frame < 20; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }
      },
      reportKey: 'scroll_500_frames',
    );

    expect(find.byType(AppSliverMasonryGrid), findsOneWidget);
  });
}

class _BenchmarkPage extends StatelessWidget {
  const _BenchmarkPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        cacheExtent: kTimelineCacheExtent,
        slivers: [
          AppSliverMasonryGrid(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            childCount: 600,
            itemBuilder: (context, index) => _BenchTile(index: index),
          ),
        ],
      ),
    );
  }
}

class _BenchTile extends StatelessWidget {
  const _BenchTile({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final color = Color.fromRGBO(
      40 + (index * 37) % 180,
      60 + (index * 53) % 160,
      90 + (index * 71) % 140,
      1,
    );
    return Container(
      height: 120 + (index % 5) * 20,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.all(6),
      child: Text(
        '$index',
        style: const TextStyle(color: Colors.white, fontSize: 10),
      ),
    );
  }
}
