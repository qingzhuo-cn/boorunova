// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// `media_kit` (`libmpv`) 视频引擎全局生命周期桥接。
///
/// 在生产启动路径（`main()`）调用 [ensureInitialized] 激活原生 `libmpv` 引擎；
/// 若运行在未初始化 `MediaKit` 的纯 Dart / `video_player_platform_interface` 测试环境
/// 或不支持的 ABI 上，则安全回退到系统播放器，永不阻断应用启动或测试回归。
class MpvEngineBridge {
  MpvEngineBridge._();

  static bool _ready = false;

  static bool get isReady => _ready;

  /// 在 `main()` 启动期静默初始化 `libmpv`；重复调用幂等，失败时降级回退。
  static void ensureInitialized() {
    if (_ready) return;
    try {
      MediaKit.ensureInitialized();
      _ready = true;
    } catch (e) {
      debugPrint('MpvEngineBridge: fallback to system player ($e)');
      _ready = false;
    }
  }

  /// 仅测试用：覆盖就绪状态以验证引擎路由分支。
  @visibleForTesting
  static void setReadyForTest(bool value) => _ready = value;
}

/// 判断当前会话是否启用 `libmpv` 引擎。
/// 桌面端（Windows / Linux / macOS）无系统 `video_player` 实现，就绪时始终走 `libmpv`。
bool shouldUseMpvVideoEngine(String videoEngineSetting) {
  if (!MpvEngineBridge.isReady) return false;
  if (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    return true;
  }
  return videoEngineSetting == 'mpv';
}

/// 构造 `media_kit` 媒体源（支持本地离线文件路径与带自定义 HTTP 头部的网络流）。
Media buildMpvMedia({
  required String url,
  String? filePath,
  Map<String, String>? headers,
}) {
  final local = filePath?.trim() ?? '';
  if (local.isNotEmpty) {
    return Media(local);
  }
  return Media(
    url,
    httpHeaders: headers != null && headers.isNotEmpty ? headers : null,
  );
}

/// 将 0.0–1.0 的 UI 音量映射到 `libmpv` 使用的 0.0–100.0 标度。
double uiVolumeToMpv(double normalized) =>
    (normalized.clamp(0.0, 1.0) * 100.0);

/// 判断当前位置是否越过 A-B 循环终点，需要跳回起点。
bool shouldLoopAbBack(Duration position, AbLoopRange range) {
  if (!range.isActive) return false;
  final b = range.b!;
  return position >= b;
}

/// 相对当前位置计算目标进度并钳制到 `[Duration.zero, duration]`。
Duration clampMpvSeekPosition(
  Duration position,
  Duration duration,
  Duration delta,
) {
  final target = position + delta;
  if (target <= Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target >= duration) return duration;
  return target;
}

/// 合法的视频引擎设置值归一化。
String normalizeVideoEngine(String? raw) =>
    raw == 'system' ? 'system' : 'mpv';
