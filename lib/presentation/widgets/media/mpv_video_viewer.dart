// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/util/media_gallery_saver.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/player_brightness.dart';
import 'package:boorunova/presentation/widgets/media/mpv_engine_bridge.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 基于 `media_kit` (`libmpv`) 的新一代跨端硬解视频播放器。
///
/// 相比原生 `video_player`，原生通吃 Booru 常见的 VP8/VP9/AV1 WebM、10-bit HEVC、
/// MKV 与 HLS 流；内置 `player.screenshot()` 跨平台无损截帧导出 PNG；
/// 全屏与内嵌态共享同一 `Player` + `VideoController` 实例，零黑屏无缝衔接。
class MpvVideoPlayerView extends ConsumerStatefulWidget {
  const MpvVideoPlayerView({
    super.key,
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
  ConsumerState<MpvVideoPlayerView> createState() => _MpvVideoPlayerViewState();
}

class _MpvVideoPlayerViewState extends ConsumerState<MpvVideoPlayerView>
    with WidgetsBindingObserver {
  static const List<double> _speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late final Player _player;
  late final VideoController _videoController;
  late String _activeUrl;
  bool _initialized = false;
  bool _buffering = true;
  bool _playing = false;
  bool _completed = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _rate = 1.0;
  double _volume = 100.0;
  double _volumeBeforeMute = 100.0;
  String? _error;

  bool _controlsVisible = true;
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

  DateTime? _lastTapAt;
  Offset? _lastTapPos;

  AbLoopRange _abLoop = const AbLoopRange();
  bool _extractingFrame = false;
  bool _resumeAfterBackground = false;
  bool _inPipMode = false;
  bool _pipSupported = false;

  late final PlayerBrightnessPlatform _brightnessPlatform;
  late final VideoPipPlatform _pipPlatform;
  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _activeUrl = widget.url;
    _brightnessPlatform = ref.read(playerBrightnessPlatformProvider);
    _pipPlatform = ref.read(videoPipPlatformProvider);
    WidgetsBinding.instance.addObserver(this);

    _player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    _videoController = VideoController(_player);

    _subs.add(_pipPlatform.pipModeChanges.listen((inPip) {
      if (!mounted) return;
      setState(() => _inPipMode = inPip);
      if (!inPip) _scheduleHide();
    }));
    unawaited(_pipPlatform.isSupported().then((supported) {
      if (mounted && supported != _pipSupported) {
        setState(() => _pipSupported = supported);
      }
    }));

    _bindPlayerStreams();
    unawaited(_openCurrent(autoPlay: widget.autoPlay));
  }

  void _bindPlayerStreams() {
    _subs.add(_player.stream.playing.listen((playing) {
      if (!mounted) return;
      setState(() {
        _playing = playing;
        if (playing) _completed = false;
      });
      _syncAutoPip();
      if (playing && _controlsVisible) _scheduleHide();
    }));
    _subs.add(_player.stream.buffering.listen((buffering) {
      if (!mounted) return;
      setState(() => _buffering = buffering);
    }));
    _subs.add(_player.stream.completed.listen((completed) {
      if (!mounted) return;
      setState(() {
        _completed = completed;
        if (completed) _controlsVisible = true;
      });
    }));
    _subs.add(_player.stream.duration.listen((duration) {
      if (!mounted) return;
      setState(() {
        _duration = duration;
        if (duration > Duration.zero) _initialized = true;
      });
      _syncAutoPip();
    }));
    _subs.add(_player.stream.position.listen((pos) {
      if (!mounted) return;
      if (shouldLoopAbBack(pos, _abLoop)) {
        unawaited(_player.seek(_abLoop.a!));
        return;
      }
      setState(() => _position = pos);
    }));
    _subs.add(_player.stream.rate.listen((rate) {
      if (mounted) setState(() => _rate = rate);
    }));
    _subs.add(_player.stream.volume.listen((vol) {
      if (mounted) setState(() => _volume = vol);
    }));
    _subs.add(_player.stream.width.listen((w) {
      if (mounted && w != null && w > 0) {
        setState(() => _initialized = true);
        _syncAutoPip();
      }
    }));
    _subs.add(_player.stream.error.listen((err) {
      if (!mounted || err.trim().isEmpty) return;
      setState(() {
        _error = err;
        _buffering = false;
      });
    }));
  }

  Future<void> _openCurrent({
    required bool autoPlay,
    Duration seekTo = Duration.zero,
    bool? loopingOverride,
  }) async {
    if (!mounted) return;
    setState(() {
      _error = null;
      _buffering = true;
      _completed = false;
    });
    final loop = loopingOverride ?? ref.read(settingsProvider).videoLooping;
    try {
      await _player.setPlaylistMode(
        loop ? PlaylistMode.single : PlaylistMode.none,
      );
      final media = buildMpvMedia(
        url: _activeUrl,
        filePath: widget.filePath,
        headers: widget.headers,
      );
      await _player.open(media, play: autoPlay);
      if (seekTo > Duration.zero) {
        await _player.seek(seekTo);
      }
      if (mounted) {
        setState(() {
          _initialized = true;
          _buffering = false;
        });
        _scheduleHide();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _buffering = false;
        });
      }
    }
  }

  void _syncAutoPip() {
    if (!_pipSupported || !_initialized) return;
    final w = _player.state.width ?? 16;
    final h = _player.state.height ?? 9;
    unawaited(_pipPlatform.setAutoPip(
      enabled: _playing,
      width: w > 0 ? w : 16,
      height: h > 0 ? h : 9,
    ));
  }

  @override
  void didUpdateWidget(covariant MpvVideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.filePath != widget.filePath) {
      _activeUrl = widget.url;
      _abLoop = const AbLoopRange();
      unawaited(_openCurrent(autoPlay: widget.autoPlay));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_inPipMode) return;
      if (_playing) {
        _resumeAfterBackground = true;
        unawaited(_player.pause());
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_resumeAfterBackground) {
        _resumeAfterBackground = false;
        unawaited(_player.play());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    if (_pipSupported) {
      unawaited(_pipPlatform.setAutoPip(enabled: false));
    }
    if (_brightnessAdjusted) {
      unawaited(_brightnessPlatform.setBrightness(null));
    }
    unawaited(_player.dispose());
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_playing) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing) setState(() => _controlsVisible = false);
    });
  }

  void _showHud(IconData icon, String label, {double? ratio}) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudLabel = label;
      _hudRatio = ratio;
    });
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          _hudIcon = null;
          _hudLabel = null;
          _hudRatio = null;
        });
      }
    });
  }

  void _togglePlayPause() {
    if (_completed) {
      unawaited(_player.seek(Duration.zero).then((_) => _player.play()));
    } else {
      unawaited(_player.playOrPause());
    }
    _scheduleHide();
  }

  Future<void> _seekBy(Duration delta) async {
    final target = clampMpvSeekPosition(_position, _duration, delta);
    await _player.seek(target);
    _scheduleHide();
  }

  Future<void> _stepFrame({required bool forward}) async {
    if (_playing) await _player.pause();
    final step = forward
        ? const Duration(milliseconds: 33)
        : const Duration(milliseconds: -33);
    final target = clampMpvSeekPosition(_position, _duration, step);
    await _player.seek(target);
    _showHud(
      forward ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
      forward ? T.videoStepForwardFrame : T.videoStepBackFrame,
    );
  }

  void _cycleAbLoop() {
    final pos = _position;
    setState(() {
      if (_abLoop.a == null) {
        _abLoop = AbLoopRange(a: pos);
      } else if (_abLoop.b == null) {
        final a = _abLoop.a!;
        if (pos > a + const Duration(milliseconds: 250)) {
          _abLoop = AbLoopRange(a: a, b: pos);
        } else {
          _abLoop = const AbLoopRange();
        }
      } else {
        _abLoop = const AbLoopRange();
      }
    });
    final label = _abLoop.isActive
        ? '${T.videoAbLoop}: ${_fmt(_abLoop.a!)}-${_fmt(_abLoop.b!)}'
        : _abLoop.a != null
            ? '${T.videoAbLoop} A=${_fmt(_abLoop.a!)}'
            : T.videoAbLoop;
    _showHud(Icons.repeat_rounded, label);
  }

  Future<void> _exportCurrentFrame() async {
    if (_extractingFrame) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _extractingFrame = true);
    try {
      final pngBytes = await _player.screenshot(format: 'image/png');
      if (pngBytes == null || pngBytes.isEmpty) {
        messenger?.showSnackBar(SnackBar(content: Text(T.videoFrameSaveFailed)));
        return;
      }
      final granted = await MediaGallerySaver.ensureAccess();
      if (!granted) {
        messenger?.showSnackBar(SnackBar(content: Text(T.videoFrameSaveFailed)));
        return;
      }
      final tmpFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'bn_mpv_frame_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await tmpFile.writeAsBytes(pngBytes, flush: true);
      try {
        await MediaGallerySaver.saveImage(tmpFile.path);
      } finally {
        if (tmpFile.existsSync()) tmpFile.deleteSync();
      }
      if (mounted) {
        messenger?.showSnackBar(SnackBar(content: Text(T.videoFrameSaved)));
      }
    } catch (_) {
      if (mounted) {
        messenger?.showSnackBar(SnackBar(content: Text(T.videoFrameSaveFailed)));
      }
    } finally {
      if (mounted) setState(() => _extractingFrame = false);
    }
  }

  void _toggleMute() {
    if (_volume > 0.5) {
      _volumeBeforeMute = _volume;
      unawaited(_player.setVolume(0.0));
      _showHud(Icons.volume_off_rounded, '0%', ratio: 0.0);
    } else {
      final restored = _volumeBeforeMute > 5.0 ? _volumeBeforeMute : 100.0;
      unawaited(_player.setVolume(restored));
      _showHud(Icons.volume_up_rounded, '${restored.round()}%',
          ratio: restored / 100.0);
    }
  }

  void _setSpeed(double speed) {
    unawaited(_player.setRate(speed));
    _showHud(Icons.speed_rounded, '${speed}x');
  }

  void _handleTapUp(TapUpDetails details, double width) {
    final now = DateTime.now();
    final prevAt = _lastTapAt;
    final prevPos = _lastTapPos;
    final isDouble = prevAt != null &&
        prevPos != null &&
        now.difference(prevAt) <= const Duration(milliseconds: 300) &&
        (details.localPosition - prevPos).distance <= 48;

    if (isDouble) {
      _lastTapAt = null;
      _lastTapPos = null;
      final x = details.localPosition.dx;
      if (x < width * 0.32) {
        unawaited(_seekBy(const Duration(seconds: -10)));
        _showHud(Icons.replay_10_rounded, '-10s');
      } else if (x > width * 0.68) {
        unawaited(_seekBy(const Duration(seconds: 10)));
        _showHud(Icons.forward_10_rounded, '+10s');
      } else {
        _togglePlayPause();
      }
      return;
    }

    _lastTapAt = now;
    _lastTapPos = details.localPosition;
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _onVerticalDragStart(DragStartDetails details, double width) {
    if (_inPipMode) return;
    _verticalDragMode =
        details.localPosition.dx < width * 0.5 ? 'brightness' : 'volume';
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double height) {
    if (_verticalDragMode == null || height <= 0) return;
    final delta = -details.delta.dy / (height * 0.65);
    if (_verticalDragMode == 'brightness') {
      _brightnessValue = (_brightnessValue + delta).clamp(0.05, 1.0);
      _brightnessAdjusted = true;
      unawaited(_brightnessPlatform.setBrightness(_brightnessValue));
      _showHud(
        Icons.brightness_6_rounded,
        '${(_brightnessValue * 100).round()}%',
        ratio: _brightnessValue,
      );
    } else {
      final next = (_volume + delta * 100.0).clamp(0.0, 100.0);
      unawaited(_player.setVolume(next));
      _showHud(
        next <= 0.5 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        '${next.round()}%',
        ratio: next / 100.0,
      );
    }
  }

  void _onVerticalDragEnd(DragEndDetails _) => _verticalDragMode = null;

  void _startSpeedBoost() {
    if (_speedBoosted || !_playing) return;
    _speedBoosted = true;
    _speedBeforeBoost = _rate;
    unawaited(_player.setRate(2.0));
    _showHud(Icons.fast_forward_rounded, '2.0x');
  }

  void _endSpeedBoost() {
    if (!_speedBoosted) return;
    _speedBoosted = false;
    unawaited(_player.setRate(_speedBeforeBoost));
  }

  Future<void> _openFullscreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _MpvFullscreenPage(
          videoController: _videoController,
          player: _player,
          qualities: widget.qualities,
          activeUrl: _activeUrl,
          onSelectQuality: (opt) async {
            final curPos = _position;
            final wasPlaying = _playing;
            _activeUrl = opt.url;
            await _openCurrent(autoPlay: wasPlaying, seekTo: curPos);
          },
          onStepFrame: _stepFrame,
          onCycleAbLoop: _cycleAbLoop,
          onExportFrame: _exportCurrentFrame,
          abLoopGetter: () => _abLoop,
          extractingGetter: () => _extractingFrame,
        ),
      ),
    );
  }

  void _adjustVolume(double delta) {
    final next = (_volume + delta).clamp(0.0, 100.0);
    _volume = next;
    if (next > 0.5) _volumeBeforeMute = next;
    unawaited(_player.setVolume(next));
    _showHud(
      next <= 0.5 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
      '${next.round()}%',
      ratio: (next / 100.0).clamp(0.0, 1.0),
    );
  }

  void _cyclePlaybackSpeed() {
    final idx = _speeds.indexWhere((s) => (s - _rate).abs() < 0.05);
    final next = _speeds[(idx + 1) % _speeds.length];
    _rate = next;
    unawaited(_player.setRate(next));
    _showHud(Icons.speed_rounded, '${next}x');
  }

  String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 359999);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      settingsProvider.select((s) => s.videoLooping),
      (_, next) => unawaited(
        _player.setPlaylistMode(next ? PlaylistMode.single : PlaylistMode.none),
      ),
    );
    final looping = ref.watch(settingsProvider.select((s) => s.videoLooping));
    final isHls = _activeUrl.toLowerCase().contains('.m3u8');

    if (_error != null) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 36),
            const SizedBox(height: 8),
            Text(
              T.videoPlayFailed,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: () => _openCurrent(autoPlay: true),
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(T.retry),
            ),
          ],
        ),
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): _togglePlayPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          unawaited(_seekBy(const Duration(seconds: -5)));
          _showHud(Icons.replay_5_rounded, '-5s');
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          unawaited(_seekBy(const Duration(seconds: 5)));
          _showHud(Icons.forward_5_rounded, '+5s');
        },
        const SingleActivator(LogicalKeyboardKey.comma): () =>
            unawaited(_stepFrame(forward: false)),
        const SingleActivator(LogicalKeyboardKey.period): () =>
            unawaited(_stepFrame(forward: true)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _adjustVolume(10.0),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _adjustVolume(-10.0),
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        const SingleActivator(LogicalKeyboardKey.keyA): _cycleAbLoop,
        const SingleActivator(LogicalKeyboardKey.keyS): _cyclePlaybackSpeed,
        const SingleActivator(LogicalKeyboardKey.keyP): () =>
            unawaited(_exportCurrentFrame()),
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            unawaited(_openFullscreen()),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 240.0;
        final maxMs = _duration.inMilliseconds.clamp(1, 1 << 30).toDouble();
        final curMs =
            _position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

        return Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(
                controller: _videoController,
                controls: NoVideoControls,
                fit: BoxFit.contain,
              ),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: (d) => _handleTapUp(d, w),
                onLongPressStart: (_) => _startSpeedBoost(),
                onLongPressEnd: (_) => _endSpeedBoost(),
                onLongPressCancel: _endSpeedBoost,
                onVerticalDragStart: (d) => _onVerticalDragStart(d, w),
                onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, h),
                onVerticalDragEnd: _onVerticalDragEnd,
                child: const SizedBox.expand(),
              ),
              if (_buffering && !_playing)
                const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white70,
                  ),
                ),
              if (_hudLabel != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_hudIcon != null) ...[
                              Icon(_hudIcon, color: Colors.white, size: 18),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              _hudLabel!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (_hudRatio != null) ...[
                          const SizedBox(height: 6),
                          SizedBox(
                            width: 96,
                            child: LinearProgressIndicator(
                              value: _hudRatio,
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (_controlsVisible && !_inPipMode) ...[
                // 中央播放 / 暂停 / 重播按钮
                Center(
                  child: IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(52, 52),
                    ),
                    icon: Icon(
                      _completed
                          ? Icons.replay_rounded
                          : (_playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded),
                      size: 32,
                    ),
                    tooltip: _completed
                        ? T.replay
                        : (_playing ? T.pause : T.play),
                    onPressed: _togglePlayPause,
                  ),
                ),
                // 顶部引擎标识与快捷工具栏
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'MPV',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (isHls)
                        IconButton(
                          icon: const Icon(
                            Icons.open_in_new_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          tooltip: T.streamHandoffTitle,
                          onPressed: () =>
                              showStreamHandoffSheet(context, _activeUrl),
                        ),
                      if (_pipSupported)
                        IconButton(
                          icon: const Icon(
                            Icons.picture_in_picture_alt_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          tooltip: T.videoPip,
                          onPressed: () {
                            final vw = _player.state.width ?? 16;
                            final vh = _player.state.height ?? 9;
                            unawaited(_pipPlatform.enterPip(
                              width: vw > 0 ? vw : 16,
                              height: vh > 0 ? vh : 9,
                            ));
                          },
                        ),
                    ],
                  ),
                ),
                // 底部进度条与控制栏
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withOpacity(0.82),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            value: curMs,
                            max: maxMs,
                            activeColor:
                                Theme.of(context).colorScheme.primary,
                            inactiveColor: Colors.white30,
                            onChanged: (v) {
                              unawaited(
                                _player.seek(Duration(milliseconds: v.round())),
                              );
                            },
                          ),
                        ),
                        Row(
                          children: [
                            Text(
                              '${_fmt(_position)} / ${_fmt(_duration)}',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: Colors.white,
                              tooltip: T.videoStepBackFrame,
                              icon: const Icon(Icons.skip_previous_rounded),
                              onPressed: () => _stepFrame(forward: false),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: Colors.white,
                              tooltip: T.videoStepForwardFrame,
                              icon: const Icon(Icons.skip_next_rounded),
                              onPressed: () => _stepFrame(forward: true),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: _abLoop.a != null
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white,
                              tooltip: T.videoAbLoop,
                              icon: const Icon(Icons.repeat_rounded),
                              onPressed: _cycleAbLoop,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: Colors.white,
                              tooltip: T.videoSaveFrame,
                              icon: _extractingFrame
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.camera_alt_outlined),
                              onPressed: _extractingFrame
                                  ? null
                                  : _exportCurrentFrame,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: looping
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white,
                              tooltip: T.videoLoop,
                              icon: const Icon(Icons.loop_rounded),
                              onPressed: () => ref
                                  .read(settingsProvider.notifier)
                                  .setVideoLooping(!looping),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              color: Colors.white,
                              tooltip: T.mute,
                              icon: Icon(
                                _volume <= 0.5
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                              ),
                              onPressed: _toggleMute,
                            ),
                            PopupMenuButton<double>(
                              tooltip: T.playbackSpeed,
                              initialValue: _rate,
                              onSelected: _setSpeed,
                              itemBuilder: (_) => [
                                for (final s in _speeds)
                                  PopupMenuItem(
                                    value: s,
                                    child: Text('${s}x'),
                                  ),
                              ],
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '${_rate}x',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            if (widget.qualities.length > 1)
                              PopupMenuButton<VideoQualityOption>(
                                tooltip: T.videoQuality,
                                onSelected: (opt) async {
                                  if (opt.url == _activeUrl) return;
                                  final curPos = _position;
                                  final wasPlaying = _playing;
                                  _activeUrl = opt.url;
                                  await _openCurrent(
                                    autoPlay: wasPlaying,
                                    seekTo: curPos,
                                  );
                                },
                                itemBuilder: (_) => [
                                  for (final opt in widget.qualities)
                                    PopupMenuItem(
                                      value: opt,
                                      child: Row(
                                        children: [
                                          if (opt.url == _activeUrl)
                                            const Icon(Icons.check, size: 15)
                                          else
                                            const SizedBox(width: 15),
                                          const SizedBox(width: 6),
                                          Text(opt.label),
                                        ],
                                      ),
                                    ),
                                ],
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 4),
                                  child: Icon(
                                    Icons.hd_outlined,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 19,
                              color: Colors.white,
                              tooltip: T.fullscreen,
                              icon: const Icon(Icons.fullscreen_rounded),
                              onPressed: _openFullscreen,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
        ),
      ),
    );
  }
}

class _MpvFullscreenPage extends StatefulWidget {
  const _MpvFullscreenPage({
    required this.videoController,
    required this.player,
    required this.qualities,
    required this.activeUrl,
    required this.onSelectQuality,
    required this.onStepFrame,
    required this.onCycleAbLoop,
    required this.onExportFrame,
    required this.abLoopGetter,
    required this.extractingGetter,
  });

  final VideoController videoController;
  final Player player;
  final List<VideoQualityOption> qualities;
  final String activeUrl;
  final Future<void> Function(VideoQualityOption) onSelectQuality;
  final Future<void> Function({required bool forward}) onStepFrame;
  final VoidCallback onCycleAbLoop;
  final Future<void> Function() onExportFrame;
  final AbLoopRange Function() abLoopGetter;
  final bool Function() extractingGetter;

  @override
  State<_MpvFullscreenPage> createState() => _MpvFullscreenPageState();
}

class _MpvFullscreenPageState extends State<_MpvFullscreenPage> {
  bool _controlsVisible = true;
  late String _activeUrl;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  bool _playing = false;
  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _activeUrl = widget.activeUrl;
    _pos = widget.player.state.position;
    _dur = widget.player.state.duration;
    _playing = widget.player.state.playing;
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    _subs.add(widget.player.stream.position.listen((p) {
      if (mounted) setState(() => _pos = p);
    }));
    _subs.add(widget.player.stream.duration.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
    _subs.add(widget.player.stream.playing.listen((p) {
      if (mounted) setState(() => _playing = p);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  String _fmt(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    return '${(s ~/ 60).toString().padLeft(2, '0')}:'
        '${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _dur.inMilliseconds.clamp(1, 1 << 30).toDouble();
    final curMs = _pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();
    final ab = widget.abLoopGetter();
    final extracting = widget.extractingGetter();

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () =>
            unawaited(widget.player.playOrPause()),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => unawaited(
              widget.player.seek(
                clampMpvSeekPosition(_pos, _dur, const Duration(seconds: -5)),
              ),
            ),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => unawaited(
              widget.player.seek(
                clampMpvSeekPosition(_pos, _dur, const Duration(seconds: 5)),
              ),
            ),
        const SingleActivator(LogicalKeyboardKey.comma): () =>
            widget.onStepFrame(forward: false),
        const SingleActivator(LogicalKeyboardKey.period): () =>
            widget.onStepFrame(forward: true),
        const SingleActivator(LogicalKeyboardKey.keyA): () {
          widget.onCycleAbLoop();
          setState(() {});
        },
        const SingleActivator(LogicalKeyboardKey.keyP): () {
          if (!extracting) widget.onExportFrame();
        },
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Video(
            controller: widget.videoController,
            controls: NoVideoControls,
            fit: BoxFit.contain,
          ),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _controlsVisible = !_controlsVisible),
            child: const SizedBox.expand(),
          ),
          if (_controlsVisible) ...[
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    tooltip: T.actionClose,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (widget.qualities.length > 1)
                    PopupMenuButton<VideoQualityOption>(
                      tooltip: T.videoQuality,
                      icon: const Icon(Icons.hd_outlined, color: Colors.white),
                      onSelected: (opt) async {
                        _activeUrl = opt.url;
                        await widget.onSelectQuality(opt);
                        if (mounted) setState(() {});
                      },
                      itemBuilder: (_) => [
                        for (final opt in widget.qualities)
                          PopupMenuItem(
                            value: opt,
                            child: Text(
                              opt.url == _activeUrl
                                  ? '✓ ${opt.label}'
                                  : opt.label,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            Center(
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(56, 56),
                ),
                icon: Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 34,
                ),
                onPressed: () => unawaited(widget.player.playOrPause()),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: MediaQuery.paddingOf(context).bottom + 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.72),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Slider(
                      value: curMs,
                      max: maxMs,
                      onChanged: (v) => unawaited(
                        widget.player.seek(Duration(milliseconds: v.round())),
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          '${_fmt(_pos)} / ${_fmt(_dur)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            color: Colors.white,
                          ),
                          tooltip: T.videoStepBackFrame,
                          onPressed: () => widget.onStepFrame(forward: false),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            color: Colors.white,
                          ),
                          tooltip: T.videoStepForwardFrame,
                          onPressed: () => widget.onStepFrame(forward: true),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.repeat_rounded,
                            color: ab.a != null
                                ? Theme.of(context).colorScheme.primary
                                : Colors.white,
                          ),
                          tooltip: T.videoAbLoop,
                          onPressed: () {
                            widget.onCycleAbLoop();
                            setState(() {});
                          },
                        ),
                        IconButton(
                          icon: extracting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_outlined,
                                  color: Colors.white,
                                ),
                          tooltip: T.videoSaveFrame,
                          onPressed: extracting ? null : widget.onExportFrame,
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.fullscreen_exit_rounded,
                            color: Colors.white,
                          ),
                          tooltip: T.exitFullscreen,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
        ),
      ),
    );
  }
}
