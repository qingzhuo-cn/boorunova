// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 一次下载任务在界面上的状态。
enum TransferState { running, done, failed }

/// 下载中心的一条任务。
///
/// 身份是 `postId|url`：同一媒体被两个帖子下载时不能互相顶掉（与下载队列、
/// 进度通知同一口径）。
class TransferItem {
  const TransferItem({
    required this.url,
    required this.postId,
    this.serverId = '',
    this.headers = const {},
    this.filenameTemplate = '',
    this.tagSidecar = 'none',
    this.templateContext,
    this.state = TransferState.running,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes,
    this.bytesPerSecond = 0,
    this.failure,
    required this.updatedAt,
  });

  final String url;
  final String postId;
  final String serverId;
  final Map<String, String> headers;
  final String filenameTemplate;
  final String tagSidecar;
  final DownloadTemplateContext? templateContext;
  final TransferState state;
  final double progress;
  final int receivedBytes;
  final int? totalBytes;
  final double bytesPerSecond;

  /// 失败原因（成功/进行中为 null）。
  final DownloadFailure? failure;

  final DateTime updatedAt;

  String get key => '$postId|$url';

  TransferItem copyWith({
    TransferState? state,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    double? bytesPerSecond,
    DownloadFailure? failure,
    DateTime? updatedAt,
  }) =>
      TransferItem(
        url: url,
        postId: postId,
        serverId: serverId,
        headers: headers,
        filenameTemplate: filenameTemplate,
        tagSidecar: tagSidecar,
        templateContext: templateContext,
        state: state ?? this.state,
        progress: progress ?? this.progress,
        receivedBytes: receivedBytes ?? this.receivedBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
        failure: failure ?? this.failure,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

/// 下载中心的状态容器（内存态）。
///
/// 为什么不是持久化：失败任务要能重试，但**重试本身就是重新发起一次下载**，
/// 数据（URL/帖子/站点）都在内存里就够用；持久化留给「重启后还要能续跑」的
/// 下载队列（`download_queue.dart`）。两者职责分开，避免又长出第二份真相。
class TransferCenter extends StateNotifier<List<TransferItem>>
    implements TransferSink {
  TransferCenter({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        super(const []);

  final DateTime Function() _clock;
  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};
  final Map<String, ({DateTime at, int bytes})> _speedSamples =
      <String, ({DateTime at, int bytes})>{};

  /// 上限：超过就丢掉最早结束的那些（长时间批量下载不会无界增长）。
  static const int maxEntries = 100;

  @override
  void start({
    required String url,
    required String postId,
    String serverId = '',
    Map<String, String> headers = const {},
    CancelToken? cancelToken,
    String filenameTemplate = '',
    String tagSidecar = 'none',
    DownloadTemplateContext? templateContext,
  }) {
    final key = '$postId|$url';
    final now = _clock();
    if (cancelToken != null) {
      _cancelTokens[key] = cancelToken;
    } else {
      _cancelTokens.remove(key);
    }
    _speedSamples[key] = (at: now, bytes: 0);
    _upsert(
      TransferItem(
        url: url,
        postId: postId,
        serverId: serverId,
        headers: Map.unmodifiable(headers),
        filenameTemplate: filenameTemplate,
        tagSidecar: tagSidecar,
        templateContext: templateContext,
        updatedAt: now,
      ),
    );
  }

  /// 取消单条进行中的任务（绝不影响同批其它传输任务）。
  bool cancelItem(String key) {
    final token = _cancelTokens.remove(key);
    if (token == null || token.isCancelled) return false;
    token.cancel('cancelled_by_user');
    return true;
  }

  /// 该条进行中任务是否支持单条取消。
  bool canCancel(String key) {
    final token = _cancelTokens[key];
    return token != null && !token.isCancelled;
  }

  @override
  void progress(
    String url,
    double value, {
    String postId = '',
    int? receivedBytes,
    int? totalBytes,
  }) {
    final now = _clock();
    final key = '$postId|$url';
    final clamped = value.clamp(0.0, 1.0);
    final index = _indexOf(url, postId);
    if (index < 0) {
      // 迟到的进度事件也补建条目，否则下载中心会少一条
      _speedSamples[key] = (at: now, bytes: receivedBytes ?? 0);
      _upsert(TransferItem(
        url: url,
        postId: postId,
        progress: clamped,
        receivedBytes: receivedBytes ?? 0,
        totalBytes: totalBytes,
        updatedAt: now,
      ));
      return;
    }

    final prev = state[index];
    final sample = _speedSamples[key];
    final elapsedMs = sample == null ? 999 : now.difference(sample.at).inMilliseconds;
    // 字节级高频进度按 >= 125ms 节流（完成帧 1.0 或纯比率进度立即放行）
    if (receivedBytes != null &&
        clamped < 1.0 &&
        prev.receivedBytes > 0 &&
        elapsedMs >= 0 &&
        elapsedMs < 125) {
      return;
    }

    var speed = prev.bytesPerSecond;
    if (receivedBytes != null && sample != null && elapsedMs > 0) {
      final deltaBytes = receivedBytes - sample.bytes;
      if (deltaBytes >= 0) {
        final instant = deltaBytes * 1000.0 / elapsedMs;
        speed = speed <= 0 ? instant : (speed * 0.65 + instant * 0.35);
      }
      _speedSamples[key] = (at: now, bytes: receivedBytes);
    }

    final next = [...state];
    next[index] = prev.copyWith(
      progress: clamped,
      receivedBytes: receivedBytes ?? prev.receivedBytes,
      totalBytes: totalBytes ?? prev.totalBytes,
      bytesPerSecond: speed,
      updatedAt: now,
    );
    state = next;
  }

  @override
  void finish({required String url, required String postId}) {
    final key = '$postId|$url';
    _cancelTokens.remove(key);
    _speedSamples.remove(key);
    _finishWith(url, postId, TransferState.done);
  }

  @override
  void fail({
    required String url,
    required String postId,
    required DownloadFailure failure,
  }) {
    final key = '$postId|$url';
    _cancelTokens.remove(key);
    _speedSamples.remove(key);
    final index = _indexOf(url, postId);
    if (index < 0) {
      _upsert(TransferItem(
        url: url,
        postId: postId,
        state: TransferState.failed,
        failure: failure,
        updatedAt: _clock(),
      ));
      return;
    }
    final next = [...state];
    next[index] = next[index].copyWith(
      state: TransferState.failed,
      bytesPerSecond: 0,
      failure: failure,
      updatedAt: _clock(),
    );
    state = next;
  }

  void remove({required String url, required String postId}) {
    final key = '$postId|$url';
    _cancelTokens.remove(key);
    _speedSamples.remove(key);
    state = state.where((t) => t.key != key).toList();
  }

  /// 清掉已经结束（成功/失败）的条目，保留进行中的。
  void clearFinished() {
    state = state.where((t) => t.state == TransferState.running).toList();
  }

  List<TransferItem> get running => state
      .where((t) => t.state == TransferState.running)
      .toList(growable: false);

  List<TransferItem> get failed => state
      .where((t) => t.state == TransferState.failed)
      .toList(growable: false);

  void _finishWith(String url, String postId, TransferState target) {
    final index = _indexOf(url, postId);
    if (index < 0) return;
    final next = [...state];
    next[index] = next[index].copyWith(
      state: target,
      progress: target == TransferState.done ? 1 : next[index].progress,
      updatedAt: _clock(),
    );
    state = next;
  }

  int _indexOf(String url, String postId) {
    final key = '$postId|$url';
    return state.indexWhere((t) => t.key == key);
  }

  void _upsert(TransferItem item) {
    final existing = state.indexWhere((t) => t.key == item.key);
    var next = [...state];
    if (existing >= 0) {
      next[existing] = item;
    } else {
      next.add(item);
    }
    if (next.length > maxEntries) {
      // 先丢最早的已结束条目；全都进行中就丢最早的那条。
      next.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      final removable = next.where((t) => t.state != TransferState.running);
      if (removable.isNotEmpty) {
        next.remove(removable.first);
      } else {
        next.removeAt(0);
      }
      // 保持插入顺序稳定：按更新时间升序即可（列表本身就是时间轴）
      next = next..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    }
    state = next;
  }
}

final downloadTransfersProvider =
    StateNotifierProvider<TransferCenter, List<TransferItem>>(
  (ref) => TransferCenter(),
);
