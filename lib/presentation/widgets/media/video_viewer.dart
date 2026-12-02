// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/media_gallery_saver.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/player_brightness.dart';
import 'package:boorunova/presentation/provider/video_frame_export.dart';
import 'package:boorunova/presentation/theme/app_dimens.dart';
import 'package:boorunova/presentation/widgets/common/glass.dart';
import 'package:boorunova/presentation/widgets/media/mpv_engine_bridge.dart';
import 'package:boorunova/presentation/widgets/media/mpv_video_viewer.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:boorunova/presentation/widgets/media/video_format.dart';
import 'package:boorunova/presentation/widgets/media/video_session_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

/// 视频播放器：直链（mp4/webm）与 HLS（m3u8）都支持——Android 的 ExoPlayer
/// 与 iOS 的 AVPlayer 都原生吃 HLS。
///
/// 控制层是自己实现的（不引依赖）：点击画面显隐、中央播放/暂停、底部
/// 进度条可拖动定位、已播/总时长、倍速、静音、全屏。此前的版本只有一条
/// 极细的进度指示线，实际拖不住，也没有时间显示——用户反馈"没有拖动
/// 进度条等功能"就是它。
/// 播放 / 暂停 / 播完重播的统一实现。
///
/// 内嵌播放器与全屏页此前各写一份逐字相同的分支（播放中→暂停、已播完→回到
/// 开头再播、否则→播放）：改一处忘另一处就会出现「全屏里点播放没反应」这类
/// 只在其中一个入口复现的问题。
@visibleForTesting
void togglePlayback(VideoPlayerController controller) {
  if (controller.value.isPlaying) {
    controller.pause();
    return;
  }
  if (controller.value.isCompleted) {
    controller.seekTo(Duration.zero);
  }
  controller.play();
}

/// 相对当前位置计算目标进度并钳制到 `[Duration.zero, duration]`。
@visibleForTesting
Duration clampSeekPosition(
  Duration position,
  Duration duration,
  Duration delta,
) {
  final target = position + delta;
  if (target <= Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target >= duration) return duration;
  return target;
}

/// 相对当前位置快退/快进（-10s / +10s 按钮共用）。
@visibleForTesting
Future<void> seekRelative(VideoPlayerController controller, Duration delta) {
  final value = controller.value;
  final target = clampSeekPosition(value.position, value.duration, delta);
  return controller.seekTo(target);
}

/// 逐帧步进（默认 33ms ≈ 30fps 一帧）：先暂停播放再精确定位，适合原画/作画片段检视。
@visibleForTesting
Future<Duration> stepVideoFrame(
  VideoPlayerController controller, {
  required bool forward,
  Duration frameStep = const Duration(milliseconds: 33),
}) async {
  if (controller.value.isPlaying) {
    await controller.pause();
  }
  final value = controller.value;
  final delta = forward ? frameStep : -frameStep;
  final target = clampSeekPosition(value.position, value.duration, delta);
  await controller.seekTo(target);
  return target;
}

/// 弹出流媒体（HLS / DASH）外部处理菜单：复制地址 / 分享链接 / 外部播放器打开。
Future<void> showStreamHandoffSheet(BuildContext context, String url) async {
  if (url.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                T.streamHandoffTitle,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new_rounded),
            title: Text(T.openExternalPlayer),
            onTap: () async {
              Navigator.of(ctx).pop();
              final uri = Uri.tryParse(url);
              if (uri != null) {
                try {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } catch (_) {}
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.copy_rounded),
            title: Text(T.copyStreamUrl),
            onTap: () async {
              Navigator.of(ctx).pop();
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(T.copiedToClipboard)),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: Text(T.shareLink),
            onTap: () {
              Navigator.of(ctx).pop();
              Share.share(url);
            },
          ),
        ],
      ),
    ),
  );
}

class VideoViewer extends ConsumerWidget {
  const VideoViewer({
    super.key,
    required this.url,
    this.headers,
    this.autoPlay = true,
    this.qualities = const [],
  }) : filePath = null;

  /// 本地离线视频播放（下载记录预览等场景）。
  const VideoViewer.file({
    super.key,
    required String this.filePath,
    this.autoPlay = true,
  })  : url = '',
        headers = null,
        qualities = const [];

  final String url;
  final String? filePath;
  final Map<String, String>? headers;
  final bool autoPlay;

  /// 可选的多档清晰度列表（长度 > 1 时控制条显示画质切换按钮）。
  final List<VideoQualityOption> qualities;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(settingsProvider.select((s) => s.videoEngine));
    if (shouldUseMpvVideoEngine(engine)) {
      return MpvVideoPlayerView(
        url: url,
        filePath: filePath,
        headers: headers,
        autoPlay: autoPlay,
        qualities: qualities,
      );
    }
    return _ExoVideoViewer(
      url: url,
      filePath: filePath,
      headers: headers,
      autoPlay: autoPlay,
      qualities: qualities,
    );
  }
}

class _ExoVideoViewer extends ConsumerStatefulWidget {
  const _ExoVideoViewer({
    required this.url,
    this.filePath,
    this.headers,
    this.autoPlay = true,
    this.qualities = const [],
  });

  final String url;
  final String? filePath;
  final Map<String, String>? headers;
  final bool autoPlay;
  final List<VideoQualityOption> qualities;

  @override
  ConsumerState<_ExoVideoViewer> createState() => _ExoVideoViewerState();
}

class _ExoVideoViewerState extends ConsumerState<_ExoVideoViewer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  int _controllerGeneration = 0;
  bool _initialized = false;
  Object? _error;
  bool _controlsVisible = true;
  Timer? _hideTimer;
  Timer? _hudTimer;
  bool _speedBoosted = false;
  double _speedBeforeBoost = 1.0;
  late String _activeUrl;
  String? _verticalDragMode; // 'brightness' | 'volume'
  double _brightnessValue = 0.5;
  bool _brightnessAdjusted = false;
  String? _hudLabel;
  double? _hudRatio;
  IconData? _hudIcon;
  late final PlayerBrightnessPlatform _brightnessPlatform;
  late final VideoPipPlatform _pipPlatform;
  StreamSubscription<bool>? _pipSub;
  bool _pipSupported = false;
  bool _inPipMode = false;
  AbLoopRange _abLoop = const AbLoopRange();
  bool _extractingFrame = false;
  late final ValueNotifier<VideoSessionSnapshot> _sessionNotifier;

  void _publishSession() {
    _sessionNotifier.value = VideoSessionSnapshot(
      controller: _controller,
      activeUrl: _activeUrl,
      initialized: _initialized,
      error: _error,
      abLoop: _abLoop,
      extractingFrame: _extractingFrame,
    );
  }

  /// 退到后台前是否在播：回前台时只恢复「本来就在播」的视频，
  /// 不把用户手动暂停的视频偷偷播起来。
  bool _resumeAfterBackground = false;
  bool _isResumed = !const {
    AppLifecycleState.inactive,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
  }.contains(WidgetsBinding.instance.lifecycleState);

  @override
  void initState() {
    super.initState();
    _activeUrl = widget.url;
    _sessionNotifier = ValueNotifier<VideoSessionSnapshot>(
      VideoSessionSnapshot(activeUrl: _activeUrl),
    );
    _brightnessPlatform = ref.read(playerBrightnessPlatformProvider);
    _pipPlatform = ref.read(videoPipPlatformProvider);
    _pipSub = _pipPlatform.pipModeChanges.listen((inPip) {
      if (!mounted) return;
      setState(() => _inPipMode = inPip);
      if (!inPip) _scheduleHide();
    });
    unawaited(_pipPlatform.isSupported().then((supported) {
      if (mounted && supported != _pipSupported) {
        setState(() => _pipSupported = supported);
      }
    }));
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  void _syncAutoPip(VideoPlayerValue value) {
    if (!_pipSupported || !value.isInitialized) return;
    final sz = value.size;
    unawaited(_pipPlatform.setAutoPip(
      enabled: value.isPlaying,
      width: sz.width > 0 ? sz.width.round() : 16,
      height: sz.height > 0 ? sz.height.round() : 9,
    ));
  }

  Future<void> _enterPip() async {
    final c = _controller;
    if (!_pipSupported || c == null || !c.value.isInitialized) return;
    _endSpeedBoost();
    _hideTimer?.cancel();
    final sz = c.value.size;
    await _pipPlatform.enterPip(
      width: sz.width > 0 ? sz.width.round() : 16,
      height: sz.height > 0 ? sz.height.round() : 9,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isResumed = state == AppLifecycleState.resumed;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      if (!_isResumed && !_inPipMode && widget.autoPlay) {
        _resumeAfterBackground = true;
      }
      return;
    }
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // 画中画窗口活跃时不暂停播放（Android 进入 PiP 会先触发 inactive/paused）。
        if (_inPipMode) return;
        // 退后台继续播：既费电又继续出声，用户切回来还找不到进度。
        if (controller.value.isPlaying) {
          _resumeAfterBackground = true;
          controller.pause();
          _hideTimer?.cancel();
        }
      case AppLifecycleState.resumed:
        if (_resumeAfterBackground) {
          _resumeAfterBackground = false;
          controller.play();
          _scheduleHide();
        }
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _init({
    Duration? startAt,
    bool? playOverride,
    double? speedOverride,
    bool? loopingOverride,
    double? volumeOverride,
  }) async {
    final generation = ++_controllerGeneration;
    try {
      // Uri.parse 也放在 try 里：坏 URL 此前在 try 外抛异常，
      // 页面既没有错误态也没有重试，永久转圈。
      final filePath = widget.filePath;
      // 交由 _VideoViewerState.didChangeAppLifecycleState 统一管理退后台暂停与 PiP 保活：
      // 若不开启 allowBackgroundPlayback，video_player 自带的生命周期观察器会在进入 PiP 时强制 pause。
      final playerOptions = VideoPlayerOptions(allowBackgroundPlayback: true);
      final controller = filePath != null && filePath.isNotEmpty
          ? VideoPlayerController.file(
              File(filePath),
              videoPlayerOptions: playerOptions,
            )
          : VideoPlayerController.networkUrl(
              Uri.parse(_activeUrl),
              // 与图片管线共用同一个工厂默认 UA：此前视频侧写死 'BooruNova/1.0'，
              // 与图片侧（含版本号）不一致，防盗链站点上同一帖的图和视频表现不同。
              httpHeaders: widget.headers ??
                  <String, String>{'User-Agent': DioFactory.userAgent},
              videoPlayerOptions: playerOptions,
            );
      _controller = controller;
      controller.addListener(_onControllerChanged);
      await controller.initialize();
      if (generation != _controllerGeneration) return;
      if (!mounted) return;
      final wantLoop = loopingOverride ?? ref.read(settingsProvider).videoLooping;
      if (wantLoop) {
        await controller.setLooping(true);
        if (generation != _controllerGeneration || !mounted) return;
      }
      if (startAt != null && startAt > Duration.zero) {
        final target = clampSeekPosition(startAt, controller.value.duration, Duration.zero);
        await controller.seekTo(target);
        if (generation != _controllerGeneration || !mounted) return;
      }
      if (volumeOverride != null && volumeOverride != 1.0) {
        await controller.setVolume(volumeOverride);
        if (generation != _controllerGeneration || !mounted) return;
      }
      if (speedOverride != null && speedOverride != 1.0) {
        await controller.setPlaybackSpeed(speedOverride);
        if (generation != _controllerGeneration || !mounted) return;
      }
      _syncLastFromController();
      setState(() => _initialized = true);
      _publishSession();
      final shouldPlay = playOverride ?? widget.autoPlay;
      if (shouldPlay && _isResumed) {
        _resumeAfterBackground = false;
        await controller.play();
      } else if (shouldPlay) {
        _resumeAfterBackground = true;
      }
      _scheduleHide();
    } catch (e) {
      if (!mounted) return;
      if (generation != _controllerGeneration) return;
      setState(() => _error = e);
      _publishSession();
    }
  }

  Future<void> _switchQuality(VideoQualityOption option) async {
    if (option.url == _activeUrl) return;
    _endSpeedBoost();
    _hideTimer?.cancel();
    final old = _controller;
    final pos = (old?.value.isInitialized ?? false) ? old!.value.position : null;
    final wasPlaying = old?.value.isPlaying ?? widget.autoPlay;
    final speed = old?.value.playbackSpeed;
    final looping = old?.value.isLooping;
    final volume = old?.value.volume;
    old?.removeListener(_onControllerChanged);
    setState(() {
      _activeUrl = option.url;
      _controller = null;
      _initialized = false;
      _error = null;
      _lastError = false;
    });
    // 先向全屏页广播 null controller，让其解绑旧监听器与停止绘制，再释放旧控制器。
    _publishSession();
    if (old != null) unawaited(old.dispose());
    await _init(
      startAt: pos,
      playOverride: wasPlaying,
      speedOverride: speed,
      loopingOverride: looping,
      volumeOverride: volume,
    );
  }

  @override
  void didUpdateWidget(covariant _ExoVideoViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // url / filePath / headers 变了必须重建控制器：此前完全忽略，切到另一个视频时
    // 画面还停在旧控制器上（音频/进度也是旧的）。
    if (oldWidget.url != widget.url ||
        oldWidget.filePath != widget.filePath ||
        !mapEquals(oldWidget.headers, widget.headers)) {
      _hideTimer?.cancel();
      final old = _controller;
      old?.removeListener(_onControllerChanged);
      unawaited(old?.dispose());
      _activeUrl = widget.url;
      _controller = null;
      _initialized = false;
      _error = null;
      _resumeAfterBackground = false;
      _lastError = false;
      _speedBoosted = false;
      _publishSession();
      unawaited(_init());
    }
  }

  // 上一帧真正影响本页渲染的状态。video_player 每 500ms 轮询一次位置并
  // 通知，此前无条件 setState → VideoPlayer、控制层、底部控制条全部每
  // 500ms 重建一次（播放期间 CPU 常驻高负载）。位置更新交给 _ControlBar
  // 自己按秒粒度订阅，这里只重建真正改变的东西。
  bool _lastPlaying = false;
  bool _lastBuffering = false;
  bool _lastCompleted = false;
  bool _lastError = false;
  double _lastAspect = 0;

  /// 让节流用的快照与当前控制器状态对齐（初始化/重试后调用），
  /// 否则首帧的缓冲态可能被当成"没变化"而漏掉一次重建。
  void _syncLastFromController() {
    final value = _controller?.value;
    if (value == null) return;
    _lastPlaying = value.isPlaying;
    _lastBuffering = value.isBuffering;
    _lastCompleted = value.isCompleted;
    _lastError = value.hasError;
    _lastAspect = value.aspectRatio;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final value = _controller?.value;
    if (value == null) return;
    if (value.isPlaying && _abLoop.isActive) {
      final seekTarget = nextAbLoopSeekTarget(value.position, _abLoop);
      if (seekTarget != null) {
        unawaited(_controller?.seekTo(seekTarget));
      }
    }
    if (value.hasError && !_lastError) {
      _lastError = true;
      setState(() => _error = value.errorDescription ?? T.videoPlayFailed);
      return;
    }
    if (!value.hasError) _lastError = false;
    if (value.isPlaying != _lastPlaying) {
      _lastPlaying = value.isPlaying;
      _syncAutoPip(value);
      if (value.isPlaying) _scheduleHide();
      setState(() {});
      return;
    }
    if (value.isBuffering != _lastBuffering ||
        value.isCompleted != _lastCompleted ||
        value.aspectRatio != _lastAspect) {
      _lastBuffering = value.isBuffering;
      _lastCompleted = value.isCompleted;
      _lastAspect = value.aspectRatio;
      setState(() {});
    }
  }

  /// 只在播放中自动隐藏控制层：暂停时保持可见，否则用户找不到按钮。
  void _scheduleHide() {
    _hideTimer?.cancel();
    final controller = _controller;
    if (controller == null || !controller.value.isPlaying) return;
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _startSpeedBoost() {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        !controller.value.isPlaying) {
      return;
    }
    _speedBeforeBoost = controller.value.playbackSpeed;
    if (_speedBeforeBoost >= 2.0) return;
    unawaited(controller.setPlaybackSpeed(2.0));
    setState(() => _speedBoosted = true);
  }

  void _endSpeedBoost() {
    if (!_speedBoosted) return;
    final controller = _controller;
    setState(() => _speedBoosted = false);
    if (controller != null && controller.value.isInitialized) {
      unawaited(controller.setPlaybackSpeed(_speedBeforeBoost));
    }
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _togglePlay() {
    final controller = _controller;
    if (controller == null) return;
    final wasPlaying = controller.value.isPlaying;
    togglePlayback(controller);
    if (wasPlaying) {
      _endSpeedBoost();
      _resumeAfterBackground = false;
      _hideTimer?.cancel();
      if (mounted) setState(() => _controlsVisible = true);
    } else {
      _scheduleHide();
    }
  }

  /// 全屏：不新建控制器（避免重新缓冲与跳回 0 秒），把同一个控制器交给
  /// 全屏页显示，退出时再交回来。
  Future<void> _openFullscreen() async {
    final controller = _controller;
    if (controller == null) return;
    _endSpeedBoost();
    _hideTimer?.cancel();
    _publishSession();
    setState(() => _controlsVisible = true);
    await Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, __, ___) => FullscreenVideoPage(
          sessionListenable: _sessionNotifier,
          onClose: () => Navigator.of(context).maybePop(),
          onRetry: _retry,
          onEnterPip: _pipSupported ? () => unawaited(_enterPip()) : null,
          pipModeChanges: _pipPlatform.pipModeChanges,
          brightnessPlatform: _brightnessPlatform,
          onStepFrame: (fwd) => unawaited(_stepFrame(forward: fwd)),
          onCycleAbLoop: _cycleAbLoop,
          onSaveFrame: () => unawaited(_saveCurrentFrame()),
          qualities: widget.qualities,
          onSelectQuality: _switchQuality,
        ),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    if (mounted) _scheduleHide();
  }

  void _showTransientHud({
    required IconData icon,
    required String label,
    double? ratio,
  }) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudLabel = label;
      _hudRatio = ratio;
    });
    _hudTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) {
        setState(() {
          _hudIcon = null;
          _hudLabel = null;
          _hudRatio = null;
        });
      }
    });
  }

  void _onVerticalDragStart(DragStartDetails details, double width) {
    if (width <= 0) return;
    final dx = details.localPosition.dx;
    // 内嵌模式只接管左右外侧 30%，中间 40% 留给 PostViewer 下滑关闭手势
    if (dx < width * 0.30) {
      _verticalDragMode = 'brightness';
    } else if (dx > width * 0.70) {
      _verticalDragMode = 'volume';
    } else {
      _verticalDragMode = null;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double height) {
    final mode = _verticalDragMode;
    if (mode == null || height <= 0) return;
    final delta = -details.delta.dy / (height * 0.65);
    if (mode == 'brightness') {
      _brightnessValue = (_brightnessValue + delta).clamp(0.05, 1.0);
      _brightnessAdjusted = true;
      unawaited(_brightnessPlatform.setBrightness(_brightnessValue));
      _showTransientHud(
        icon: Icons.brightness_6_rounded,
        label: '${T.videoBrightness} ${(_brightnessValue * 100).round()}%',
        ratio: _brightnessValue,
      );
    } else if (mode == 'volume') {
      final c = _controller;
      if (c == null || !c.value.isInitialized) return;
      final nextVol = (c.value.volume + delta).clamp(0.0, 1.0);
      unawaited(c.setVolume(nextVol));
      _showTransientHud(
        icon: nextVol == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        label: '${T.videoVolume} ${(nextVol * 100).round()}%',
        ratio: nextVol,
      );
    }
  }

  Future<void> _stepFrame({required bool forward}) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _hideTimer?.cancel();
    final target = await stepVideoFrame(c, forward: forward);
    if (!mounted) return;
    final ms = (target.inMilliseconds % 1000).toString().padLeft(3, '0');
    _showTransientHud(
      icon: forward ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
      label: '${formatVideoDuration(target)}.$ms',
    );
  }

  void _cycleAbLoop() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final pos = c.value.position;
    setState(() {
      if (_abLoop.a == null) {
        _abLoop = AbLoopRange(a: pos);
      } else if (_abLoop.b == null) {
        if (pos > _abLoop.a!) {
          _abLoop = AbLoopRange(a: _abLoop.a, b: pos);
        } else {
          _abLoop = AbLoopRange(a: pos, b: _abLoop.a);
        }
      } else {
        _abLoop = const AbLoopRange();
      }
    });
    _publishSession();
    _scheduleHide();
  }

  Future<void> _saveCurrentFrame() async {
    final c = _controller;
    if (_extractingFrame || c == null || !c.value.isInitialized) return;
    final messenger = ScaffoldMessenger.of(context);
    final source = (widget.filePath != null && widget.filePath!.isNotEmpty)
        ? widget.filePath!
        : _activeUrl;
    if (isStreamManifest(source)) {
      messenger.showSnackBar(
        SnackBar(content: Text(T.videoFrameHlsUnsupported)),
      );
      return;
    }
    setState(() => _extractingFrame = true);
    _publishSession();
    File? extracted;
    try {
      final path = await ref.read(videoFramePlatformProvider).extractFramePng(
            url: source,
            positionMs: c.value.position.inMilliseconds,
            headers: widget.headers ??
                <String, String>{'User-Agent': DioFactory.userAgent},
          );
      if (path == null || path.isEmpty) {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(T.videoFrameSaveFailed)),
          );
        }
        return;
      }
      extracted = File(path);
      await MediaGallerySaver.saveImage(path, album: 'BooruNova');
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(T.videoFrameSaved)));
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(T.videoFrameSaveFailed)));
      }
    } finally {
      if (extracted != null && extracted.existsSync()) {
        try {
          await extracted.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _extractingFrame = false);
        _publishSession();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_pipSub?.cancel());
    if (_pipSupported) {
      unawaited(_pipPlatform.setAutoPip(enabled: false));
    }
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    if (_brightnessAdjusted) {
      unawaited(_brightnessPlatform.setBrightness(null));
    }
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    _sessionNotifier.dispose();
    super.dispose();
  }

  Future<void> _retry() async {
    final old = _controller;
    old?.removeListener(_onControllerChanged);
    if (!mounted) return;
    setState(() {
      _controller = null;
      _initialized = false;
      _error = null;
      _resumeAfterBackground = false;
      _lastError = false;
      _speedBoosted = false;
    });
    _publishSession();
    if (old != null) unawaited(old.dispose());
    await _init();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      settingsProvider.select((s) => s.videoLooping),
      (_, next) {
        final c = _controller;
        if (c != null && c.value.isInitialized) {
          unawaited(c.setLooping(next));
        }
      },
    );

    final error = _error;
    if (error != null) return _VideoError(error: error, onRetry: _retry);

    final controller = _controller;
    if (!_initialized || controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    final aspect = controller.value.aspectRatio;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleControls,
            onLongPressStart: (_) => _startSpeedBoost(),
            onLongPressEnd: (_) => _endSpeedBoost(),
            onLongPressCancel: _endSpeedBoost,
            onVerticalDragStart: (d) =>
                _onVerticalDragStart(d, constraints.maxWidth),
            onVerticalDragUpdate: (d) =>
                _onVerticalDragUpdate(d, constraints.maxHeight),
            onVerticalDragEnd: (_) => _verticalDragMode = null,
            onVerticalDragCancel: () => _verticalDragMode = null,
            child: Center(
              child: AspectRatio(
                aspectRatio: aspect > 0 ? aspect : 16 / 9,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          if (_speedBoosted && !_inPipMode) const _SpeedBoostBadge(),
          if (_hudLabel != null && _hudIcon != null && !_inPipMode)
            _PlayerHudBadge(
              icon: _hudIcon!,
              label: _hudLabel!,
              ratio: _hudRatio,
            ),
          if (controller.value.isBuffering && !_inPipMode)
            const Center(
              child: SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 3),
              ),
            ),
          if (!_inPipMode)
            AnimatedOpacity(
              opacity: _controlsVisible ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_controlsVisible,
                child: _ControlsLayer(
                  controller: controller,
                  isFullscreen: false,
                  onTogglePlay: _togglePlay,
                  onUserInteract: _scheduleHide,
                  onToggleFullscreen: _openFullscreen,
                  onEnterPip:
                      _pipSupported ? () => unawaited(_enterPip()) : null,
                  onStepFrame: (fwd) => unawaited(_stepFrame(forward: fwd)),
                  abLoop: _abLoop,
                  onCycleAbLoop: _cycleAbLoop,
                  onSaveFrame:
                      _extractingFrame ? null : () => unawaited(_saveCurrentFrame()),
                  qualities: widget.qualities,
                  activeUrl: _activeUrl,
                  onSelectQuality: _switchQuality,
                ),
              ),
            ),
          if (controller.value.isCompleted && !_inPipMode)
            Center(
              child: _RoundIconButton(
                icon: Icons.replay,
                tooltip: T.replay,
                size: 60,
                onTap: _togglePlay,
              ),
            ),
        ],
      ),
    );
  }
}

/// 长按 2x 临时倍速提示胶囊。
class _SpeedBoostBadge extends StatelessWidget {
  const _SpeedBoostBadge();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 12,
      left: 0,
      right: 0,
      child: Center(
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.fast_forward_rounded,
                    color: Colors.white, size: 16),
                const SizedBox(width: 4),
                Text(
                  T.speedBoostActive,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 亮度 / 音量 / 逐帧定位瞬态浮层提示。
class _PlayerHudBadge extends StatelessWidget {
  const _PlayerHudBadge({
    required this.icon,
    required this.label,
    this.ratio,
  });

  final IconData icon;
  final String label;
  final double? ratio;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 44,
      left: 0,
      right: 0,
      child: Center(
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.68),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: Colors.white, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (ratio != null) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 110,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: ratio!.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation(Colors.white),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 控制层：上下渐变 + 中央快退/逐帧/播放/快进键 + 底部控制条。
class _ControlsLayer extends StatelessWidget {
  const _ControlsLayer({
    required this.controller,
    required this.isFullscreen,
    required this.onTogglePlay,
    this.onUserInteract,
    this.onToggleFullscreen,
    this.onEnterPip,
    this.onStepFrame,
    this.abLoop = const AbLoopRange(),
    this.onCycleAbLoop,
    this.onSaveFrame,
    this.onClose,
    this.qualities = const [],
    this.activeUrl = '',
    this.onSelectQuality,
  });

  final VideoPlayerController controller;
  final bool isFullscreen;
  final VoidCallback onTogglePlay;
  final VoidCallback? onUserInteract;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onEnterPip;
  final void Function(bool forward)? onStepFrame;
  final AbLoopRange abLoop;
  final VoidCallback? onCycleAbLoop;
  final VoidCallback? onSaveFrame;
  final VoidCallback? onClose;
  final List<VideoQualityOption> qualities;
  final String activeUrl;
  final void Function(VideoQualityOption)? onSelectQuality;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 渐变只为提升图标可读性，不挡视频也不拦截底层亮度/音量手势
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black54,
                  Colors.transparent,
                  Colors.transparent,
                  Colors.black87,
                ],
                stops: [0, 0.22, 0.55, 1],
              ),
            ),
          ),
        ),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundIconButton(
                icon: Icons.replay_10_rounded,
                tooltip: T.rewind10s,
                size: 42,
                onTap: () {
                  unawaited(
                    seekRelative(controller, const Duration(seconds: -10)),
                  );
                  onUserInteract?.call();
                },
              ),
              if (onStepFrame != null) ...[
                const SizedBox(width: 8),
                _RoundIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: T.videoStepBackFrame,
                  size: 34,
                  onTap: () => onStepFrame!(false),
                ),
              ],
              const SizedBox(width: 14),
              _RoundIconButton(
                icon: controller.value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                tooltip: controller.value.isPlaying ? T.pause : T.play,
                size: 62,
                onTap: onTogglePlay,
              ),
              const SizedBox(width: 14),
              if (onStepFrame != null) ...[
                _RoundIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: T.videoStepForwardFrame,
                  size: 34,
                  onTap: () => onStepFrame!(true),
                ),
                const SizedBox(width: 8),
              ],
              _RoundIconButton(
                icon: Icons.forward_10_rounded,
                tooltip: T.forward10s,
                size: 42,
                onTap: () {
                  unawaited(
                    seekRelative(controller, const Duration(seconds: 10)),
                  );
                  onUserInteract?.call();
                },
              ),
            ],
          ),
        ),
        if (onClose != null)
          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              child: _RoundIconButton(
                icon: Icons.close_rounded,
                tooltip: T.exitFullscreen,
                size: 40,
                onTap: onClose!,
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: _ControlBar(
              controller: controller,
              isFullscreen: isFullscreen,
              onToggleFullscreen: onToggleFullscreen,
              onEnterPip: onEnterPip,
              abLoop: abLoop,
              onCycleAbLoop: onCycleAbLoop,
              onSaveFrame: onSaveFrame,
              qualities: qualities,
              activeUrl: activeUrl,
              onSelectQuality: onSelectQuality,
            ),
          ),
        ),
      ],
    );
  }
}

/// 底部控制条：进度拖动 + 时间 + 倍速 + 静音 + 全屏。
///
/// 拖动状态（`_dragMs`）放在这里：拖动期间以手指位置为准，不被播放进度
/// 拉回去；松手才真正 seek。此前直接绑控制器进度，滑块一碰就弹回原处。
class _ControlBar extends StatefulWidget {
  const _ControlBar({
    required this.controller,
    required this.isFullscreen,
    this.onToggleFullscreen,
    this.onEnterPip,
    this.abLoop = const AbLoopRange(),
    this.onCycleAbLoop,
    this.onSaveFrame,
    this.qualities = const [],
    this.activeUrl = '',
    this.onSelectQuality,
  });

  final VideoPlayerController controller;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onEnterPip;
  final AbLoopRange abLoop;
  final VoidCallback? onCycleAbLoop;
  final VoidCallback? onSaveFrame;
  final List<VideoQualityOption> qualities;
  final String activeUrl;
  final void Function(VideoQualityOption)? onSelectQuality;

  @override
  State<_ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends State<_ControlBar> {
  /// 拖动中的目标毫秒；非空表示正在拖。
  double? _dragMs;

  static const List<double> _speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  // 自己订阅控制器：位置/时间只在这里重建（秒粒度节流），
  // 不再靠父级每 500ms 整页 setState。
  int? _shownSecond;
  Duration? _shownDuration;
  bool? _shownPlaying;
  double? _shownSpeed;
  double? _shownVolume;
  bool? _shownLooping;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerTick);
    _capture();
  }

  @override
  void didUpdateWidget(covariant _ControlBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerTick);
      widget.controller.addListener(_onControllerTick);
      _capture();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerTick);
    super.dispose();
  }

  void _capture() {
    final value = widget.controller.value;
    _shownSecond = value.position.inSeconds;
    _shownDuration = value.duration;
    _shownPlaying = value.isPlaying;
    _shownSpeed = value.playbackSpeed;
    _shownVolume = value.volume;
    _shownLooping = value.isLooping;
  }

  void _onControllerTick() {
    if (!mounted) return;
    // 拖动中以手指为准，进度回调不参与重建
    if (_dragMs != null) return;
    final value = widget.controller.value;
    // 节流到秒粒度：视频播放期间每 500ms 一次回调，逐次 setState
    // 会让 Slider / 倍速菜单 / 静音按钮每 500ms 重建一次。
    if (value.position.inSeconds == _shownSecond &&
        value.duration == _shownDuration &&
        value.isPlaying == _shownPlaying &&
        value.playbackSpeed == _shownSpeed &&
        value.volume == _shownVolume &&
        value.isLooping == _shownLooping) {
      return;
    }
    setState(_capture);
  }

  void _seekTo(double ms) {
    widget.controller.seekTo(Duration(milliseconds: ms.round()));
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.controller.value;
    final totalMs = value.duration.inMilliseconds;
    final maxMs = totalMs > 0 ? totalMs.toDouble() : 1.0;
    final shownMs =
        (_dragMs ?? value.position.inMilliseconds.toDouble()).clamp(0.0, maxMs);
    final muted = value.volume == 0;
    final speed = value.playbackSpeed;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppDimens.radiusM),
      ),
      child: GlassContainer(
        borderRadius: BorderRadius.zero,
        tint: Colors.black,
        fillOpacity: 0.42,
        // 给控制条一点液态玻璃的底子，与全局观感统一。
        // 复用全局唯一那份滤镜：每次 build 新建 ImageFilter 会让合成层
        // 每次都重新分配一个引擎侧对象。

        child: Container(
          // Flutter 3.24 上还没有 Color.withValues（3.27+ 才引入），
          // 与项目其余 40 处保持一致用 withOpacity。
          // ignore: deprecated_member_use
          color: Colors.transparent,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white30,
                  thumbColor: Colors.white,
                  overlayColor: Colors.white24,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                ),
                child: Slider(
                  value: shownMs,
                  max: maxMs,
                  // 拖动中即时跟手；松手才 seek
                  onChanged: (v) => setState(() => _dragMs = v),
                  onChangeEnd: (v) {
                    _seekTo(v);
                    setState(() {
                      _dragMs = null;
                      // 松手后以控制器为准，节流快照跟着更新，
                      // 否则紧接着的一次 tick 会被当成"没变化"。
                      _capture();
                    });
                  },
                ),
              ),
              Row(
                children: [
                  const SizedBox(width: 6),
                  Text(
                    '${_fmt(Duration(milliseconds: shownMs.round()))}'
                    ' / ${_fmt(value.duration)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                  if (isStreamManifest(widget.activeUrl))
                    IconButton(
                      tooltip: T.openExternalPlayer,
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: Colors.amberAccent,
                      ),
                      onPressed: () =>
                          showStreamHandoffSheet(context, widget.activeUrl),
                    ),
                  if (widget.qualities.length > 1 &&
                      widget.onSelectQuality != null)
                    PopupMenuButton<VideoQualityOption>(
                      tooltip: T.videoQuality,
                      onSelected: widget.onSelectQuality,
                      itemBuilder: (_) => [
                        for (final q in widget.qualities)
                          PopupMenuItem(
                            value: q,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(q.label),
                                if (q.url == widget.activeUrl) ...[
                                  const SizedBox(width: 6),
                                  const Icon(Icons.check, size: 16),
                                ],
                              ],
                            ),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Text(
                          widget.qualities
                                  .where((q) => q.url == widget.activeUrl)
                                  .firstOrNull
                                  ?.label ??
                              widget.qualities.first.label,
                          style: const TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  // 倍速
                  PopupMenuButton<double>(
                    tooltip: T.playbackSpeed,
                    initialValue: speed,
                    onSelected: (v) => widget.controller.setPlaybackSpeed(v),
                    itemBuilder: (_) => [
                      for (final s in _speeds)
                        PopupMenuItem(
                          value: s,
                          child: Text(
                              '${s == s.roundToDouble() ? s.toInt() : s}x'),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 8),
                      child: Text(
                        '${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: T.videoLoop,
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints(minWidth: 36, minHeight: 36),
                    icon: Icon(
                      value.isLooping
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      size: 20,
                      color:
                          value.isLooping ? Colors.amberAccent : Colors.white70,
                    ),
                    onPressed: () =>
                        widget.controller.setLooping(!value.isLooping),
                  ),
                  IconButton(
                    tooltip: muted ? T.unmute : T.mute,
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints(minWidth: 36, minHeight: 36),
                    icon: Icon(
                      muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                    onPressed: () => widget.controller.setVolume(muted ? 1 : 0),
                  ),
                  if (widget.onCycleAbLoop != null)
                    InkWell(
                      onTap: widget.onCycleAbLoop,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 6),
                        child: Text(
                          widget.abLoop.isActive
                              ? 'A-B*'
                              : (widget.abLoop.a != null ? 'A-' : 'A-B'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: widget.abLoop.a != null
                                ? Colors.amberAccent
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  if (widget.onSaveFrame != null)
                    IconButton(
                      tooltip: T.videoSaveFrame,
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(
                        Icons.camera_alt_outlined,
                        size: 18,
                        color: Colors.white70,
                      ),
                      onPressed: widget.onSaveFrame,
                    ),
                  if (widget.onEnterPip != null)
                    IconButton(
                      tooltip: T.videoPip,
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      icon: const Icon(
                        Icons.picture_in_picture_alt_rounded,
                        size: 19,
                        color: Colors.white,
                      ),
                      onPressed: widget.onEnterPip,
                    ),
                  if (widget.onToggleFullscreen != null)
                    IconButton(
                      tooltip:
                          widget.isFullscreen ? T.exitFullscreen : T.fullscreen,
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      icon: Icon(
                        widget.isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                      onPressed: widget.onToggleFullscreen,
                    ),
                  const SizedBox(width: 2),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// `mm:ss`，超过一小时给 `h:mm:ss`。
  static String _fmt(Duration d) => formatVideoDuration(d);
}

/// 全屏播放页：订阅实时 [VideoSessionSnapshot]，支持全屏无缝切换画质、
/// 实时 A-B 区间标签、左右双击 ±10s 快进退、边缘滑动调亮度/音量以及播完重播。
class FullscreenVideoPage extends StatefulWidget {
  const FullscreenVideoPage({
    super.key,
    required this.sessionListenable,
    required this.onClose,
    required this.onRetry,
    this.onEnterPip,
    this.pipModeChanges,
    this.brightnessPlatform,
    this.onStepFrame,
    this.onCycleAbLoop,
    this.onSaveFrame,
    this.qualities = const [],
    this.onSelectQuality,
  });

  final ValueListenable<VideoSessionSnapshot> sessionListenable;
  final VoidCallback onClose;
  final Future<void> Function() onRetry;
  final VoidCallback? onEnterPip;
  final Stream<bool>? pipModeChanges;
  final PlayerBrightnessPlatform? brightnessPlatform;
  final void Function(bool forward)? onStepFrame;
  final VoidCallback? onCycleAbLoop;
  final VoidCallback? onSaveFrame;
  final List<VideoQualityOption> qualities;
  final ValueChanged<VideoQualityOption>? onSelectQuality;

  @override
  State<FullscreenVideoPage> createState() => _FullscreenVideoPageState();
}

class _FullscreenVideoPageState extends State<FullscreenVideoPage> {
  bool _visible = true;
  bool _inPipMode = false;
  StreamSubscription<bool>? _pipSub;
  VideoPlayerController? _boundController;
  bool _lastBuffering = false;
  bool _lastPlaying = false;
  bool _lastCompleted = false;
  double _lastAspect = 0;
  Timer? _hideTimer;
  Timer? _hudTimer;
  bool _speedBoosted = false;
  double _speedBeforeBoost = 1.0;
  String? _verticalDragMode;
  double _brightnessValue = 0.5;
  bool _brightnessAdjusted = false;
  String? _hudLabel;
  double? _hudRatio;
  IconData? _hudIcon;
  int _lastTapAtMs = 0;
  Offset? _lastTapPos;

  VideoSessionSnapshot get _session => widget.sessionListenable.value;

  void _bindController(VideoPlayerController? next) {
    if (identical(_boundController, next)) return;
    _boundController?.removeListener(_onChanged);
    _boundController = next;
    if (next != null) {
      next.addListener(_onChanged);
      final v = next.value;
      _lastPlaying = v.isPlaying;
      _lastBuffering = v.isBuffering;
      _lastCompleted = v.isCompleted;
      _lastAspect = v.aspectRatio;
    } else {
      _lastPlaying = false;
      _lastBuffering = false;
      _lastCompleted = false;
      _lastAspect = 0;
    }
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _bindController(_session.controller);
    if (_session.controller == null) {
      _speedBoosted = false;
      _hideTimer?.cancel();
      _visible = true;
    }
    setState(() {});
  }

  void _showTransientHud({
    required IconData icon,
    required String label,
    double? ratio,
  }) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudLabel = label;
      _hudRatio = ratio;
    });
    _hudTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) {
        setState(() {
          _hudLabel = null;
          _hudRatio = null;
          _hudIcon = null;
        });
      }
    });
  }

  void _startSpeedBoost() {
    final controller = _boundController;
    if (controller == null ||
        !controller.value.isInitialized ||
        !controller.value.isPlaying) {
      return;
    }
    _speedBeforeBoost = controller.value.playbackSpeed;
    if (_speedBeforeBoost >= 2.0) return;
    unawaited(controller.setPlaybackSpeed(2.0));
    setState(() => _speedBoosted = true);
  }

  void _endSpeedBoost({bool notifyState = true}) {
    if (!_speedBoosted) return;
    _speedBoosted = false;
    final controller = _boundController;
    if (notifyState && mounted) setState(() {});
    if (controller != null && controller.value.isInitialized) {
      unawaited(controller.setPlaybackSpeed(_speedBeforeBoost));
    }
  }

  void _handleTapUp(TapUpDetails details, double viewportWidth) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final pos = details.localPosition;
    final prevPos = _lastTapPos;
    final isDouble = prevPos != null &&
        (nowMs - _lastTapAtMs) <= 280 &&
        (pos - prevPos).distance <= 64;
    if (isDouble) {
      _lastTapAtMs = 0;
      _lastTapPos = null;
      final controller = _boundController;
      if (controller == null || !controller.value.isInitialized) return;
      final fraction = viewportWidth > 0 ? pos.dx / viewportWidth : 0.5;
      if (fraction < 0.35) {
        final target = clampSeekPosition(
          controller.value.position,
          controller.value.duration,
          const Duration(seconds: -10),
        );
        unawaited(controller.seekTo(target));
        _showTransientHud(icon: Icons.replay_10, label: '-10s');
        return;
      }
      if (fraction > 0.65) {
        final target = clampSeekPosition(
          controller.value.position,
          controller.value.duration,
          const Duration(seconds: 10),
        );
        unawaited(controller.seekTo(target));
        _showTransientHud(icon: Icons.forward_10, label: '+10s');
        return;
      }
      _endSpeedBoost();
      togglePlayback(controller);
      _scheduleHide();
      return;
    }
    _lastTapAtMs = nowMs;
    _lastTapPos = pos;
    _toggleControls();
  }

  void _onVerticalDragStart(DragStartDetails details, double viewportWidth) {
    final controller = _boundController;
    if (controller == null || !controller.value.isInitialized) return;
    final dx = details.localPosition.dx;
    if (dx <= viewportWidth * 0.35) {
      _verticalDragMode = 'brightness';
    } else if (dx >= viewportWidth * 0.65) {
      _verticalDragMode = 'volume';
    } else {
      _verticalDragMode = null;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double viewportHeight) {
    final mode = _verticalDragMode;
    final controller = _boundController;
    if (mode == null || controller == null || viewportHeight <= 0) return;
    final delta = -details.delta.dy / (viewportHeight * 0.65);
    if (mode == 'brightness') {
      _brightnessValue = (_brightnessValue + delta).clamp(0.05, 1.0);
      _brightnessAdjusted = true;
      final platform = widget.brightnessPlatform;
      if (platform != null) {
        unawaited(platform.setBrightness(_brightnessValue));
      }
      _showTransientHud(
        icon: Icons.brightness_6_outlined,
        label: '${T.videoBrightness} ${(_brightnessValue * 100).round()}%',
        ratio: _brightnessValue,
      );
    } else if (mode == 'volume') {
      final nextVol = (controller.value.volume + delta).clamp(0.0, 1.0);
      unawaited(controller.setVolume(nextVol));
      _showTransientHud(
        icon: nextVol <= 0.01 ? Icons.volume_off : Icons.volume_up,
        label: '${T.videoVolume} ${(nextVol * 100).round()}%',
        ratio: nextVol,
      );
    }
  }

  /// 与内嵌播放器同一个时长口径。
  static const Duration _hideDelay = Duration(milliseconds: 3200);

  @override
  void initState() {
    super.initState();
    unawaited(SystemChrome.setPreferredOrientations(
      const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    ));
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    widget.sessionListenable.addListener(_onSessionChanged);
    _bindController(_session.controller);
    _pipSub = widget.pipModeChanges?.listen((inPip) {
      if (mounted) setState(() => _inPipMode = inPip);
    });
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    final controller = _boundController;
    if (controller == null || !controller.value.isPlaying) return;
    _hideTimer = Timer(_hideDelay, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _toggleControls() {
    setState(() => _visible = !_visible);
    if (_visible) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final controller = _boundController;
    if (controller == null) return;
    final value = controller.value;

    if (value.isPlaying != _lastPlaying) {
      _lastPlaying = value.isPlaying;
      if (value.isPlaying) {
        if (_visible) _scheduleHide();
        setState(() {
          _lastBuffering = value.isBuffering;
          _lastCompleted = value.isCompleted;
          _lastAspect = value.aspectRatio;
        });
      } else {
        _hideTimer?.cancel();
        setState(() {
          _visible = true;
          _lastBuffering = value.isBuffering;
          _lastCompleted = value.isCompleted;
          _lastAspect = value.aspectRatio;
        });
      }
      return;
    }

    if (value.isBuffering == _lastBuffering &&
        value.isCompleted == _lastCompleted &&
        value.aspectRatio == _lastAspect) {
      return;
    }
    setState(() {
      _lastBuffering = value.isBuffering;
      _lastCompleted = value.isCompleted;
      _lastAspect = value.aspectRatio;
    });
  }

  @override
  void dispose() {
    _endSpeedBoost(notifyState: false);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    if (_brightnessAdjusted) {
      final platform = widget.brightnessPlatform;
      if (platform != null) unawaited(platform.setBrightness(null));
    }
    unawaited(_pipSub?.cancel());
    widget.sessionListenable.removeListener(_onSessionChanged);
    _boundController?.removeListener(_onChanged);
    _boundController = null;
    unawaited(SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final controller = session.controller;
    final ready = controller != null && session.initialized;
    final aspect = ready ? controller.value.aspectRatio : 16 / 9;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (!ready) return;
          _endSpeedBoost();
          togglePlayback(controller);
          _scheduleHide();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (!ready) return;
          final target = clampSeekPosition(
            controller.value.position,
            controller.value.duration,
            const Duration(seconds: -5),
          );
          unawaited(controller.seekTo(target));
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (!ready) return;
          final target = clampSeekPosition(
            controller.value.position,
            controller.value.duration,
            const Duration(seconds: 5),
          );
          unawaited(controller.seekTo(target));
        },
        const SingleActivator(LogicalKeyboardKey.comma): () =>
            widget.onStepFrame?.call(false),
        const SingleActivator(LogicalKeyboardKey.period): () =>
            widget.onStepFrame?.call(true),
        const SingleActivator(LogicalKeyboardKey.keyA): () =>
            widget.onCycleAbLoop?.call(),
        const SingleActivator(LogicalKeyboardKey.keyL): () {
          if (!ready) return;
          unawaited(controller.setLooping(!controller.value.isLooping));
        },
        const SingleActivator(LogicalKeyboardKey.keyM): () {
          if (!ready) return;
          unawaited(
            controller.setVolume(controller.value.volume == 0 ? 1 : 0),
          );
        },
        const SingleActivator(LogicalKeyboardKey.keyS): () {
          if (!session.extractingFrame) widget.onSaveFrame?.call();
        },
        const SingleActivator(LogicalKeyboardKey.keyF): widget.onClose,
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: LayoutBuilder(
            builder: (context, constraints) => Stack(
              fit: StackFit.expand,
              children: [
                if (session.error != null)
                  _VideoError(error: session.error!, onRetry: widget.onRetry)
                else if (!ready)
                  const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                else
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _handleTapUp(d, constraints.maxWidth),
                    onLongPressStart: (_) => _startSpeedBoost(),
                    onLongPressEnd: (_) => _endSpeedBoost(),
                    onLongPressCancel: _endSpeedBoost,
                    onVerticalDragStart: (d) =>
                        _onVerticalDragStart(d, constraints.maxWidth),
                    onVerticalDragUpdate: (d) =>
                        _onVerticalDragUpdate(d, constraints.maxHeight),
                    onVerticalDragEnd: (_) => _verticalDragMode = null,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: aspect > 0 ? aspect : 16 / 9,
                        child: VideoPlayer(controller),
                      ),
                    ),
                  ),
                if (_speedBoosted && !_inPipMode) const _SpeedBoostBadge(),
                if (_hudLabel != null && !_inPipMode)
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_hudIcon != null)
                              Icon(_hudIcon, color: Colors.white, size: 22),
                            const SizedBox(height: 4),
                            Text(
                              _hudLabel!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_hudRatio != null) ...[
                              const SizedBox(height: 6),
                              SizedBox(
                                width: 110,
                                child: LinearProgressIndicator(
                                  value: _hudRatio,
                                  minHeight: 3,
                                  color: Colors.white,
                                  backgroundColor: Colors.white24,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                if (ready && controller.value.isBuffering && !_inPipMode)
                  const Center(
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 3,
                      ),
                    ),
                  ),
                if (ready &&
                    controller.value.isCompleted &&
                    !controller.value.isPlaying &&
                    !_inPipMode)
                  Center(
                    child: _RoundIconButton(
                      icon: Icons.replay,
                      tooltip: T.replay,
                      size: 56,
                      onTap: () {
                        unawaited(controller.seekTo(Duration.zero));
                        unawaited(controller.play());
                        _scheduleHide();
                      },
                    ),
                  ),
                if (ready && !_inPipMode)
                  AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: IgnorePointer(
                      ignoring: !_visible,
                      child: _ControlsLayer(
                        controller: controller,
                        isFullscreen: true,
                        onTogglePlay: () {
                          _endSpeedBoost();
                          togglePlayback(controller);
                          _scheduleHide();
                        },
                        onUserInteract: _scheduleHide,
                        onToggleFullscreen: widget.onClose,
                        onEnterPip: widget.onEnterPip,
                        onClose: widget.onClose,
                        onStepFrame: widget.onStepFrame,
                        abLoop: session.abLoop,
                        onCycleAbLoop: widget.onCycleAbLoop,
                        onSaveFrame: session.extractingFrame
                            ? null
                            : widget.onSaveFrame,
                        qualities: widget.qualities,
                        activeUrl: session.activeUrl,
                        onSelectQuality: widget.onSelectQuality,
                      ),
                    ),
                  ),
                if (!ready && !_inPipMode)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 8,
                    left: 8,
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      tooltip: T.actionClose,
                      onPressed: widget.onClose,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形半透明按钮：控制层里统一的手感与命中区。
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 48,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black38,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: Colors.white, size: size * 0.6),
          ),
        ),
      ),
    );
  }
}

/// 播放失败时的可恢复界面：坏链、编码不支持、防盗链都落在这里。
///
/// 关键是把「转圈到底」换成「告诉你失败 + 给一次重试」——视频站的外链
/// 常常需要 token，失败是常态而不是异常。
class _VideoError extends StatelessWidget {
  const _VideoError({required this.error, required this.onRetry});

  final Object error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppDimens.spaceXXL),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_outlined,
                size: 48, color: Colors.white54),
            const SizedBox(height: AppDimens.spaceM),
            Text(
              T.videoPlayFailed,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: AppDimens.spaceXS),
            Text(
              '$error',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
            const SizedBox(height: AppDimens.spaceM),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(T.retry),
            ),
          ],
        ),
      ),
    );
  }
}
