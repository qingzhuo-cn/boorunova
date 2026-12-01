// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';

/// 按 host 维度的礼貌速率限制 + 单域名并发上限保护器（防把源站打崩或触发 429/WAF 封杀）。
///
/// - `e621 / e926` 遵循官方 ≤ 2 req/s（550ms 间隔）；
/// - 其余外网主机默认礼貌最小间隔 120ms 且同域名并发连接上限为 2（跨多站点仍可满速并发）；
/// - 本地回环地址（127.0.0.1 / localhost / ::1）一律 0 延迟且不限并发，确保单测零耗时。
class HostRateLimiter {
  HostRateLimiter({
    Map<String, Duration>? hostIntervals,
    Duration? defaultExternalInterval,
    this.maxConcurrentPerHost = 2,
    DateTime Function()? now,
  })  : _hostIntervals = hostIntervals ?? kDefaultHostIntervals,
        _defaultExternalInterval =
            defaultExternalInterval ?? const Duration(milliseconds: 120),
        _now = now ?? DateTime.now;

  static final HostRateLimiter shared = HostRateLimiter();

  static const Map<String, Duration> kDefaultHostIntervals = <String, Duration>{
    'e621.net': Duration(milliseconds: 550),
    'e926.net': Duration(milliseconds: 550),
    'chan.sankakucomplex.com': Duration(milliseconds: 350),
    'capi-v2.sankakucomplex.com': Duration(milliseconds: 350),
  };

  final Map<String, Duration> _hostIntervals;
  final Duration _defaultExternalInterval;
  final int maxConcurrentPerHost;
  final DateTime Function() _now;
  final Map<String, DateTime> _nextSlot = <String, DateTime>{};
  final Map<String, int> _activeCount = <String, int>{};
  final Map<String, Queue<Completer<void>>> _waiters =
      <String, Queue<Completer<void>>>{};

  static bool _isLoopback(String normalized) =>
      normalized.isEmpty ||
      normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '::1' ||
      normalized == '[::1]';

  /// 查询某 host 的最小请求间隔；本地回环返回 [Duration.zero]。
  Duration intervalFor(String host) {
    final normalized = host.trim().toLowerCase();
    if (_isLoopback(normalized)) return Duration.zero;
    final direct = _hostIntervals[normalized];
    if (direct != null) return direct;
    for (final entry in _hostIntervals.entries) {
      if (normalized.endsWith('.${entry.key}')) return entry.value;
    }
    return _defaultExternalInterval;
  }

  /// 为 [host] 预约一个发包窗口；若等待期间 [cancelToken] 被取消则立即中止。
  Future<void> acquire(String host, {CancelToken? cancelToken}) async {
    final key = host.trim().toLowerCase();
    if (_isLoopback(key)) return;

    // 1. 同域名并发槽位控制（避免单站并发风暴惹怒源站防火墙）
    if (maxConcurrentPerHost > 0) {
      final active = _activeCount[key] ?? 0;
      if (active >= maxConcurrentPerHost) {
        final gate = Completer<void>();
        final queue = _waiters.putIfAbsent(key, Queue<Completer<void>>.new);
        queue.addLast(gate);
        if (cancelToken != null) {
          if (cancelToken.isCancelled) {
            queue.remove(gate);
            throw cancelToken.cancelError ??
                DioException.requestCancelled(
                  requestOptions: RequestOptions(),
                  reason: 'cancelled',
                );
          }
          unawaited(cancelToken.whenCancel.then((err) {
            if (!gate.isCompleted) {
              queue.remove(gate);
              gate.completeError(err);
            }
          }));
        }
        await gate.future;
      } else {
        _activeCount[key] = active + 1;
      }
    }

    // 2. 最小间隔排期
    final interval = intervalFor(key);
    if (interval <= Duration.zero) return;

    final current = _now();
    final scheduled = _nextSlot[key];
    final start =
        (scheduled != null && scheduled.isAfter(current)) ? scheduled : current;
    _nextSlot[key] = start.add(interval);

    final wait = start.difference(current);
    if (wait <= Duration.zero) return;
    try {
      await _delayCancellable(wait, cancelToken);
    } catch (_) {
      release(key);
      rethrow;
    }
  }

  /// 释放一个同域名并发槽位。
  void release(String host) {
    final key = host.trim().toLowerCase();
    if (_isLoopback(key) || maxConcurrentPerHost <= 0) return;
    final queue = _waiters[key];
    while (queue != null && queue.isNotEmpty) {
      final next = queue.removeFirst();
      if (!next.isCompleted) {
        // 槽位直接移交给下一个等待者，activeCount 保持不变
        next.complete();
        return;
      }
    }
    final active = _activeCount[key] ?? 0;
    if (active <= 1) {
      _activeCount.remove(key);
      _waiters.remove(key);
    } else {
      _activeCount[key] = active - 1;
    }
  }

  void reset() {
    _nextSlot.clear();
    _activeCount.clear();
    for (final q in _waiters.values) {
      while (q.isNotEmpty) {
        final c = q.removeFirst();
        if (!c.isCompleted) c.complete();
      }
    }
    _waiters.clear();
  }
}

/// 在等待 [delay] 期间监听 [cancelToken]，取消时立刻抛出 [DioException]。
Future<void> _delayCancellable(Duration delay, CancelToken? cancelToken) async {
  if (cancelToken == null) {
    await Future<void>.delayed(delay);
    return;
  }
  if (cancelToken.isCancelled) {
    throw cancelToken.cancelError ??
        DioException.requestCancelled(
          requestOptions: RequestOptions(),
          reason: 'cancelled',
        );
  }
  final completer = Completer<void>();
  final timer = Timer(delay, () {
    if (!completer.isCompleted) completer.complete();
  });
  unawaited(cancelToken.whenCancel.then((err) {
    timer.cancel();
    if (!completer.isCompleted) completer.completeError(err);
  }));
  await completer.future;
}

class RateLimitInterceptor extends Interceptor {
  RateLimitInterceptor(this._limiter);

  final HostRateLimiter _limiter;
  static const String _slotHostKey = '_boorunovaRateLimitHost';

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final host = options.uri.host;
    if (host.isEmpty) {
      handler.next(options);
      return;
    }
    try {
      await _limiter.acquire(host, cancelToken: options.cancelToken);
      options.extra[_slotHostKey] = host;
      if (options.cancelToken?.isCancelled ?? false) {
        _releaseIfHeld(options);
        handler.reject(
          options.cancelToken!.cancelError ??
              DioException.requestCancelled(
                requestOptions: options,
                reason: 'cancelled',
              ),
        );
        return;
      }
      handler.next(options);
    } on DioException catch (e) {
      handler.reject(e);
    } catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    }
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _releaseIfHeld(response.requestOptions);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _releaseIfHeld(err.requestOptions);
    handler.next(err);
  }

  void _releaseIfHeld(RequestOptions options) {
    final host = options.extra.remove(_slotHostKey) as String?;
    if (host != null && host.isNotEmpty) {
      _limiter.release(host);
    }
  }
}
