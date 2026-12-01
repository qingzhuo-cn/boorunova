// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// 规范化镜像站地址列表：补齐 https://、去掉末尾斜杠、去重并剔除主地址自身。
List<String> normalizeMirrorUrls(
  Iterable<String> rawUrls, {
  String? primaryBaseUrl,
}) {
  final primaryNorm = _normalizeSingleUrl(primaryBaseUrl ?? '');
  final seen = <String>{if (primaryNorm != null) primaryNorm.toLowerCase()};
  final out = <String>[];
  for (final raw in rawUrls) {
    final normalized = _normalizeSingleUrl(raw);
    if (normalized == null) continue;
    if (seen.add(normalized.toLowerCase())) {
      out.add(normalized);
    }
  }
  return out;
}

/// 解析服务器编辑页多行/逗号分隔的镜像地址输入。
List<String> parseMirrorUrlsText(
  String rawText, {
  String? primaryBaseUrl,
}) {
  final parts = rawText
      .split(RegExp(r'[\r\n,]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty);
  return normalizeMirrorUrls(parts, primaryBaseUrl: primaryBaseUrl);
}

String? _normalizeSingleUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final candidate = trimmed.contains('://') ? trimmed : 'https://$trimmed';
  final uri = Uri.tryParse(candidate);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (uri.host.isEmpty || uri.host.contains('%')) return null;
  var str = uri.toString();
  while (str.endsWith('/')) {
    str = str.substring(0, str.length - 1);
  }
  return str;
}

class _StickyMirrorEntry {
  const _StickyMirrorEntry({
    required this.baseUrl,
    required this.expiresAt,
  });

  final String baseUrl;
  final DateTime expiresAt;
}

/// 站点级健康镜像协调器：记住当前可用镜像，并在 TTL 内复用以减少反复超时。
class MirrorFailoverCoordinator {
  MirrorFailoverCoordinator({
    this.stickyTtl = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static final MirrorFailoverCoordinator shared = MirrorFailoverCoordinator();

  final Duration stickyTtl;
  final DateTime Function() _clock;
  final Map<String, _StickyMirrorEntry> _sticky =
      <String, _StickyMirrorEntry>{};

  String activeBaseUrlFor({
    required String serverId,
    required String primaryBaseUrl,
    required List<String> mirrors,
  }) {
    final normalizedPrimary = _normalizeSingleUrl(primaryBaseUrl) ?? primaryBaseUrl;
    if (serverId.isEmpty || mirrors.isEmpty) return normalizedPrimary;
    final entry = _sticky[serverId];
    if (entry == null) return normalizedPrimary;
    if (_clock().isAfter(entry.expiresAt)) {
      _sticky.remove(serverId);
      return normalizedPrimary;
    }
    final allowed = <String>{
      normalizedPrimary.toLowerCase(),
      for (final m in mirrors) m.toLowerCase(),
    };
    if (!allowed.contains(entry.baseUrl.toLowerCase())) {
      _sticky.remove(serverId);
      return normalizedPrimary;
    }
    return entry.baseUrl;
  }

  void recordSuccess(String serverId, String baseUrl) {
    if (serverId.isEmpty || baseUrl.isEmpty) return;
    final norm = _normalizeSingleUrl(baseUrl) ?? baseUrl;
    _sticky[serverId] = _StickyMirrorEntry(
      baseUrl: norm,
      expiresAt: _clock().add(stickyTtl),
    );
  }

  void recordFailure(String serverId, String baseUrl) {
    if (serverId.isEmpty) return;
    final entry = _sticky[serverId];
    if (entry != null &&
        entry.baseUrl.toLowerCase() ==
            (_normalizeSingleUrl(baseUrl) ?? baseUrl).toLowerCase()) {
      _sticky.remove(serverId);
    }
  }

  String? nextCandidate({
    required String primaryBaseUrl,
    required List<String> mirrors,
    required Set<String> triedLower,
  }) {
    final candidates = <String>[
      _normalizeSingleUrl(primaryBaseUrl) ?? primaryBaseUrl,
      ...mirrors,
    ];
    for (final c in candidates) {
      if (c.isEmpty) continue;
      if (!triedLower.contains(c.toLowerCase())) return c;
    }
    return null;
  }

  /// 返回当前所有未过期的粘性镜像映射（serverId -> activeBaseUrl）。
  Map<String, String> activeStickySnapshot() {
    final now = _clock();
    final out = <String, String>{};
    final expired = <String>[];
    for (final e in _sticky.entries) {
      if (now.isAfter(e.value.expiresAt)) {
        expired.add(e.key);
      } else {
        out[e.key] = e.value.baseUrl;
      }
    }
    for (final k in expired) {
      _sticky.remove(k);
    }
    return out;
  }

  /// 清除单个站点的粘性镜像记忆，恢复优先走主站地址。
  void clearServer(String serverId) {
    _sticky.remove(serverId);
  }

  @visibleForTesting
  void clear() => _sticky.clear();
}

/// 单个主站或备用镜像的手动只读连通性诊断结果。
class MirrorProbeResult {
  const MirrorProbeResult({
    required this.baseUrl,
    required this.isPrimary,
    required this.reachable,
    this.statusCode,
    this.latencyMs,
    this.error,
  });

  final String baseUrl;
  final bool isPrimary;
  final bool reachable;
  final int? statusCode;
  final int? latencyMs;
  final String? error;
}

/// 仅在用户主动触发诊断时对主站与备用镜像并发执行只读 HEAD（不支持时回退 GET）测速。
Future<List<MirrorProbeResult>> probeMirrors({
  required String primaryBaseUrl,
  required List<String> mirrors,
  Dio? dio,
  Duration timeout = const Duration(seconds: 4),
}) async {
  final primary = _normalizeSingleUrl(primaryBaseUrl) ?? primaryBaseUrl.trim();
  final candidates = <(String, bool)>[
    if (primary.isNotEmpty) (primary, true),
    for (final m in normalizeMirrorUrls(mirrors, primaryBaseUrl: primary))
      (m, false),
  ];
  if (candidates.isEmpty) return const [];

  final ownClient = dio == null;
  final client = dio ??
      Dio(
        BaseOptions(
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
          followRedirects: true,
          validateStatus: (code) => code != null && code < 500,
        ),
      );

  Future<MirrorProbeResult> probeOne(String url, bool isPrimary) async {
    final sw = Stopwatch()..start();
    try {
      Response<dynamic> resp;
      try {
        resp = await client.head<dynamic>(
          url,
          options: Options(
            receiveTimeout: timeout,
            sendTimeout: timeout,
            validateStatus: (code) => code != null && code < 600,
          ),
        );
        if (resp.statusCode == 405 || resp.statusCode == 501) {
          resp = await client.get<dynamic>(
            url,
            options: Options(
              receiveTimeout: timeout,
              sendTimeout: timeout,
              responseType: ResponseType.plain,
              validateStatus: (code) => code != null && code < 600,
            ),
          );
        }
      } on DioException catch (e) {
        if (e.response?.statusCode == 405 || e.response?.statusCode == 501) {
          resp = await client.get<dynamic>(
            url,
            options: Options(
              receiveTimeout: timeout,
              sendTimeout: timeout,
              responseType: ResponseType.plain,
              validateStatus: (code) => code != null && code < 600,
            ),
          );
        } else {
          rethrow;
        }
      }
      sw.stop();
      final code = resp.statusCode ?? 0;
      final ok = code >= 200 && code < 500;
      return MirrorProbeResult(
        baseUrl: url,
        isPrimary: isPrimary,
        reachable: ok,
        statusCode: code,
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      return MirrorProbeResult(
        baseUrl: url,
        isPrimary: isPrimary,
        reachable: false,
        latencyMs: sw.elapsedMilliseconds,
        error: e.toString(),
      );
    }
  }

  try {
    return await Future.wait([
      for (final (url, isPrimary) in candidates) probeOne(url, isPrimary),
    ]);
  } finally {
    if (ownClient) client.close(force: true);
  }
}

/// 幂等读请求（GET / HEAD）的多镜像故障转移拦截器。
///
/// 安全约束：
/// - 严格仅对 `GET` / `HEAD` 生效，绝不对写操作（`POST` / `PUT` / `DELETE`）重试或切镜像；
/// - 绝不对 `401` / `403`（含 Cloudflare 挑战）/ `404` / `429` 触发切换；
/// - 仅在传输级错误或上游网关 5xx（502/503/504/520..526）时按序尝试下一个未试过的镜像，
///   使用 `_mirrorTried` 集合和跳数上限杜绝死循环。
class MirrorFailoverInterceptor extends Interceptor {
  MirrorFailoverInterceptor(
    this._dio, {
    MirrorFailoverCoordinator? coordinator,
    this.maxHops = 4,
  }) : _coordinator = coordinator ?? MirrorFailoverCoordinator.shared;

  static const String extraMirrorsKey = 'mirrorUrls';
  static const String extraPrimaryBaseUrlKey = 'mirrorPrimaryBaseUrl';
  static const String extraServerIdKey = 'mirrorServerId';
  static const String _triedKey = '_boorunovaMirrorTried';
  static const String _hopCountKey = '_boorunovaMirrorHops';

  final Dio _dio;
  final MirrorFailoverCoordinator _coordinator;
  final int maxHops;

  static bool _isReadOnlyMethod(String method) {
    final upper = method.toUpperCase();
    return upper == 'GET' || upper == 'HEAD';
  }

  static bool _isEligibleFailure(DioException err) {
    if (err.requestOptions.cancelToken?.isCancelled ?? false) return false;
    switch (err.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return true;
      case DioExceptionType.badResponse:
        final status = err.response?.statusCode ?? 0;
        if (status == 401 || status == 403 || status == 404 || status == 429) {
          return false;
        }
        return status == 502 ||
            status == 503 ||
            status == 504 ||
            (status >= 520 && status <= 526);
      default:
        return false;
    }
  }

  List<String> _mirrorsOf(RequestOptions options) {
    final raw = options.extra[extraMirrorsKey] ?? _dio.options.extra[extraMirrorsKey];
    if (raw is List) {
      return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  String _primaryOf(RequestOptions options) {
    final raw = options.extra[extraPrimaryBaseUrlKey] ??
        _dio.options.extra[extraPrimaryBaseUrlKey];
    if (raw is String && raw.isNotEmpty) return raw;
    return _normalizeSingleUrl(options.baseUrl) ?? options.baseUrl;
  }

  String _serverIdOf(RequestOptions options) {
    final raw =
        options.extra[extraServerIdKey] ?? _dio.options.extra[extraServerIdKey];
    return raw?.toString() ?? '';
  }

  String _currentBaseUrlOf(RequestOptions options, String primary, List<String> mirrors) {
    if (options.baseUrl.isNotEmpty) {
      return _normalizeSingleUrl(options.baseUrl) ?? options.baseUrl;
    }
    final all = <String>[primary, ...mirrors];
    for (final candidate in all) {
      if (candidate.isNotEmpty &&
          options.path.toLowerCase().startsWith(candidate.toLowerCase())) {
        return candidate;
      }
    }
    return primary;
  }

  void _rewriteToBaseUrl(
    RequestOptions options, {
    required String fromBaseUrl,
    required String toBaseUrl,
  }) {
    if (options.path.toLowerCase().startsWith(fromBaseUrl.toLowerCase())) {
      options.path = '$toBaseUrl${options.path.substring(fromBaseUrl.length)}';
    } else {
      options.baseUrl = toBaseUrl;
    }
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final mirrors = _mirrorsOf(options);
    if (mirrors.isEmpty || !_isReadOnlyMethod(options.method)) {
      return handler.next(options);
    }
    final primary = _primaryOf(options);
    final serverId = _serverIdOf(options);
    final tried = options.extra[_triedKey];
    // 仅在首次发起请求时应用粘性健康镜像，避免覆盖故障转移中显式指定的下一跳。
    if (tried == null && serverId.isNotEmpty) {
      final active = _coordinator.activeBaseUrlFor(
        serverId: serverId,
        primaryBaseUrl: primary,
        mirrors: mirrors,
      );
      final current = _currentBaseUrlOf(options, primary, mirrors);
      if (active.isNotEmpty &&
          active.toLowerCase() != current.toLowerCase()) {
        _rewriteToBaseUrl(options, fromBaseUrl: current, toBaseUrl: active);
      }
    }
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    final options = response.requestOptions;
    final mirrors = _mirrorsOf(options);
    if (mirrors.isNotEmpty && _isReadOnlyMethod(options.method)) {
      final serverId = _serverIdOf(options);
      if (serverId.isNotEmpty) {
        final current = _currentBaseUrlOf(options, _primaryOf(options), mirrors);
        _coordinator.recordSuccess(serverId, current);
      }
    }
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final mirrors = _mirrorsOf(options);
    if (mirrors.isEmpty ||
        !_isReadOnlyMethod(options.method) ||
        !_isEligibleFailure(err)) {
      return handler.next(err);
    }

    final primary = _primaryOf(options);
    final serverId = _serverIdOf(options);
    final current = _currentBaseUrlOf(options, primary, mirrors);
    _coordinator.recordFailure(serverId, current);

    final hops = (options.extra[_hopCountKey] as int?) ?? 0;
    if (hops >= maxHops) {
      return handler.next(err);
    }

    final tried = <String>{
      ...((options.extra[_triedKey] as Set<String>?) ?? const <String>{}),
      current.toLowerCase(),
    };
    final nextBase = _coordinator.nextCandidate(
      primaryBaseUrl: primary,
      mirrors: mirrors,
      triedLower: tried,
    );
    if (nextBase == null) {
      return handler.next(err);
    }

    tried.add(nextBase.toLowerCase());
    final nextExtra = Map<String, dynamic>.from(options.extra)
      ..[_triedKey] = tried
      ..[_hopCountKey] = hops + 1
      // 新镜像重置重试计数，避免主站重试耗尽后镜像侧一次都不尝试。
      ..remove('boorunovaRetryAttempt');

    final nextOptions = options.copyWith(extra: nextExtra);
    _rewriteToBaseUrl(nextOptions, fromBaseUrl: current, toBaseUrl: nextBase);

    try {
      final response = await _dio.fetch<dynamic>(nextOptions);
      if (serverId.isNotEmpty) {
        _coordinator.recordSuccess(serverId, nextBase);
      }
      handler.resolve(response);
    } on DioException catch (e) {
      handler.next(e);
    } catch (e) {
      handler.next(DioException(requestOptions: nextOptions, error: e));
    }
  }
}
