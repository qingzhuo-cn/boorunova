// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 当前批量下载的暂停/取消句柄。
///
/// 批量下载由首页发起，但用户可能切到下载中心看进度；控件必须放在两边都
/// 能读到的地方，否则「下载中心里没有暂停按钮」会变成功能空洞。
class BatchDownloadControlState {
  const BatchDownloadControlState({
    this.control,
    this.cancelToken,
  });

  final BatchControl? control;
  final CancelToken? cancelToken;

  bool get active => control != null;
  bool get paused => control?.isPaused ?? false;
}

class BatchDownloadControlNotifier
    extends StateNotifier<BatchDownloadControlState> {
  BatchDownloadControlNotifier()
      : super(const BatchDownloadControlState());

  void begin({
    required BatchControl control,
    required CancelToken cancelToken,
  }) {
    state = BatchDownloadControlState(
      control: control,
      cancelToken: cancelToken,
    );
  }

  /// 只清理「仍是自己这一批」的状态，避免旧批次晚到的完成回调把新批次清掉。
  void clearIf(CancelToken token) {
    if (!identical(state.cancelToken, token)) return;
    state = const BatchDownloadControlState();
  }

  void togglePause() {
    final control = state.control;
    if (control == null) return;
    control.togglePause();
    // 重新赋值以通知 UI（BatchControl 本身不是不可变 state）。
    state = BatchDownloadControlState(
      control: control,
      cancelToken: state.cancelToken,
    );
  }

  void cancel() {
    state.control?.cancel();
    state.cancelToken?.cancel('user cancelled');
    if (state.active) {
      state = BatchDownloadControlState(
        control: state.control,
        cancelToken: state.cancelToken,
      );
    }
  }
}

final batchDownloadControlProvider = StateNotifierProvider<
    BatchDownloadControlNotifier, BatchDownloadControlState>((ref) {
  return BatchDownloadControlNotifier();
});
