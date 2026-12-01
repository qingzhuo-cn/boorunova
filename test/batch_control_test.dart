// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 批量下载暂停/继续/取消（OPT B3）。
void main() {
  test('暂停只阻塞新任务，继续后放行', () async {
    final control = BatchControl()..pause();
    var resumed = false;
    final wait = control.waitIfPaused().then((_) => resumed = true);

    await Future<void>.delayed(Duration.zero);
    expect(resumed, isFalse, reason: '暂停中 waitIfPaused 不能完成');

    control.resume();
    await wait;
    expect(resumed, isTrue);
    expect(control.isPaused, isFalse);
  });

  test('取消会唤醒暂停中的等待并标记 cancelled', () async {
    final control = BatchControl()..pause();
    final wait = control.waitIfPaused();

    control.cancel();
    await wait;
    expect(control.isCancelled, isTrue);
    expect(control.isPaused, isFalse);
  });

  test('下载中心能读到当前批量任务并暂停/继续/取消', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(batchDownloadControlProvider.notifier);
    final token = CancelToken();
    final control = BatchControl();

    notifier.begin(control: control, cancelToken: token);
    expect(container.read(batchDownloadControlProvider).active, isTrue);

    notifier.togglePause();
    expect(container.read(batchDownloadControlProvider).paused, isTrue);
    notifier.togglePause();
    expect(container.read(batchDownloadControlProvider).paused, isFalse);

    notifier.cancel();
    expect(token.isCancelled, isTrue);
    expect(control.isCancelled, isTrue);

    notifier.clearIf(token);
    expect(container.read(batchDownloadControlProvider).active, isFalse);
  });

  test('旧批次晚到的 clearIf 不会清掉新批次', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(batchDownloadControlProvider.notifier);
    final first = CancelToken();
    final second = CancelToken();

    notifier.begin(control: BatchControl(), cancelToken: first);
    notifier.begin(control: BatchControl(), cancelToken: second);
    notifier.clearIf(first);

    expect(container.read(batchDownloadControlProvider).active, isTrue);
    notifier.clearIf(second);
    expect(container.read(batchDownloadControlProvider).active, isFalse);
  });
}
