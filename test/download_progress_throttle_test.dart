// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/provider/download_progress.dart';
import 'package:flutter_test/flutter_test.dart';

/// 批量下载进度聚合（OPT §1.6）：100ms 窗口内的多次回调只触发一次状态更新。
void main() {
  testWidgets('100ms 内多次 update 合并成一次通知，取最后一次值', (tester) async {
    final notifier = DownloadProgressNotifier();
    addTearDown(notifier.dispose);
    notifier.start('u', 'p');

    var notifications = 0;
    final sub = notifier.stream.listen((_) => notifications++);
    addTearDown(sub.cancel);

    for (var i = 1; i <= 100; i++) {
      notifier.update('u', i / 100, postId: 'p');
    }
    expect(notifications, 0, reason: '节流窗口内不应重建 UI');
    expect(notifier.state.single.progress, 0,
        reason: '还没到 flush 时间，状态保持旧值');

    await tester.pump(const Duration(milliseconds: 99));
    expect(notifications, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(notifications, 1, reason: '一窗口只通知一次');
    expect(notifier.state.single.progress, 1.0);
  });

  testWidgets('complete 会立即落终态，并先合并掉待处理进度', (tester) async {
    final notifier = DownloadProgressNotifier();
    addTearDown(notifier.dispose);
    notifier.start('u', 'p');

    notifier.update('u', 0.4, postId: 'p');
    notifier.update('u', 0.6, postId: 'p');
    notifier.complete('u', postId: 'p');

    expect(notifier.state.single.status, DownloadStatus.completed);
    expect(notifier.state.single.progress, 1.0);
    // 终态后不应再有一个延迟 timer 把状态改回下载中
    await tester.pump(const Duration(milliseconds: 200));
    expect(notifier.state.single.status, DownloadStatus.completed);
    // 走完终态清扫 timer，避免测试结束时留下 pending timer。
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('失败终态立即可见，错误不丢', (tester) async {
    final notifier = DownloadProgressNotifier();
    addTearDown(notifier.dispose);
    notifier.start('u', 'p');
    notifier.update('u', 0.2, postId: 'p');
    notifier.fail('u', 'network down', postId: 'p');

    expect(notifier.state.single.status, DownloadStatus.failed);
    expect(notifier.state.single.error, 'network down');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('同一 URL 的不同 postId 分开更新', (tester) async {
    final notifier = DownloadProgressNotifier();
    addTearDown(notifier.dispose);
    notifier.start('u', 'a');
    notifier.start('u', 'b');

    notifier.update('u', 0.3, postId: 'a');
    notifier.update('u', 0.8, postId: 'b');
    await tester.pump(const Duration(milliseconds: 120));

    expect(notifier.state.firstWhere((d) => d.postId == 'a').progress, 0.3);
    expect(notifier.state.firstWhere((d) => d.postId == 'b').progress, 0.8);
  });

  testWidgets('未知 URL 的迟到进度也会补建条目', (tester) async {
    final notifier = DownloadProgressNotifier();
    addTearDown(notifier.dispose);

    notifier.update('late', 0.5, postId: 'late-post');
    await tester.pump(const Duration(milliseconds: 120));

    expect(notifier.state, hasLength(1));
    expect(notifier.state.single.url, 'late');
    expect(notifier.state.single.progress, 0.5);
  });
}
