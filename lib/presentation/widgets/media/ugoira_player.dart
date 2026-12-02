// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/media_gallery_saver.dart';
import 'package:boorunova/foundation/util/ugoira_decoder.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/widgets/media/ugoira_gif_encoder.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 视频/作画 A-B 区间循环参数。
class AbLoopRange {
  const AbLoopRange({this.a, this.b});

  final Duration? a;
  final Duration? b;

  bool get isActive => a != null && b != null && b! > a!;

  AbLoopRange copyWith({
    Duration? a,
    Duration? b,
    bool clearA = false,
    bool clearB = false,
  }) =>
      AbLoopRange(
        a: clearA ? null : (a ?? this.a),
        b: clearB ? null : (b ?? this.b),
      );
}

/// 纯函数：当播放进度超出 A-B 循环终点 `b`（或早于 `a`）时返回应跳转回的 `a`。
Duration? nextAbLoopSeekTarget(Duration position, AbLoopRange range) {
  if (!range.isActive) return null;
  if (position >= range.b!) return range.a;
  return null;
}

/// 纯函数：钳制 Ugoira 帧下标到合法范围 `[0, frameCount - 1]`（支持环形步进）。
@visibleForTesting
int clampUgoiraFrameIndex(int index, int frameCount) {
  if (frameCount <= 0) return 0;
  final mod = index % frameCount;
  return mod < 0 ? mod + frameCount : mod;
}

/// Ugoira ZIP 帧序列原生播放器：支持倍速、逐帧步进、帧级 A-B 循环与当前帧 PNG 导出。
class UgoiraPlayer extends ConsumerStatefulWidget {
  const UgoiraPlayer({
    super.key,
    required this.post,
    this.initialFrames,
  });

  final PostSummary post;

  /// 测试时可直接注入解码后的帧序列，跳过网络下载。
  final List<DecodedUgoiraFrame>? initialFrames;

  @override
  ConsumerState<UgoiraPlayer> createState() => _UgoiraPlayerState();
}

class _UgoiraPlayerState extends ConsumerState<UgoiraPlayer> {
  static const int _maxCachedArchives = 4;
  static final Map<String, List<DecodedUgoiraFrame>> _decodedCache =
      <String, List<DecodedUgoiraFrame>>{};

  List<DecodedUgoiraFrame> _frames = const [];
  bool _loading = true;
  Object? _error;
  bool _playing = true;
  int _frameIndex = 0;
  double _speed = 1.0;
  int? _loopStartFrame;
  int? _loopEndFrame;
  Timer? _frameTimer;
  bool _savingFrame = false;
  bool _exportingGif = false;
  int _loadSeq = 0;

  static const List<double> _speeds = [0.25, 0.5, 1.0, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _initForCurrentPost(scheduleLoadInCallback: true);
  }

  @override
  void didUpdateWidget(covariant UgoiraPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (postKeyOf(oldWidget.post) != postKeyOf(widget.post) ||
        !identical(oldWidget.initialFrames, widget.initialFrames)) {
      _frameTimer?.cancel();
      _frameTimer = null;
      _loadSeq++;
      _loopStartFrame = null;
      _loopEndFrame = null;
      _frameIndex = 0;
      _playing = true;
      _initForCurrentPost(scheduleLoadInCallback: false);
    }
  }

  void _initForCurrentPost({required bool scheduleLoadInCallback}) {
    if (widget.initialFrames != null) {
      _frames = widget.initialFrames!;
      _loading = false;
      _error = null;
      _scheduleNextFrame();
      return;
    }
    final cacheKey = postKeyOf(widget.post);
    final cached = _decodedCache.remove(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      _decodedCache[cacheKey] = cached;
      _frames = cached;
      _loading = false;
      _error = null;
      _scheduleNextFrame();
      return;
    }
    _frames = const [];
    _loading = true;
    _error = null;
    if (scheduleLoadInCallback) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadUgoira());
      });
    } else {
      unawaited(_loadUgoira());
    }
  }

  @override
  void dispose() {
    _loadSeq++;
    _frameTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadUgoira() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final post = widget.post;
      final repo = ref.read(mediaRepositoryProvider(post.serverId));
      UgoiraMetadata? meta;
      if (repo != null &&
          repo is UgoiraRepository &&
          (post.serverId.isEmpty || repo.serverId == post.serverId)) {
        meta = await (repo as UgoiraRepository).fetchUgoiraMetadata(
          post.id,
          fallbackZipUrl: post.originalUrl,
        );
      }
      if (!mounted || seq != _loadSeq) return;
      final zipUrl = (meta != null && meta.zipUrl.isNotEmpty)
          ? meta.zipUrl
          : post.originalUrl;
      if (zipUrl.isEmpty) {
        throw StateError('Missing Ugoira archive URL');
      }
      final dio = DioFactory.createDownload();
      Uint8List zipBytes;
      try {
        final resp = await dio.get<List<int>>(
          zipUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: mediaRequestHeaders(post, repo, zipUrl),
          ),
        );
        final data = resp.data;
        if (data == null || data.isEmpty) {
          throw StateError('Empty Ugoira archive');
        }
        zipBytes = Uint8List.fromList(data);
      } finally {
        dio.close(force: true);
      }
      if (!mounted || seq != _loadSeq) return;
      final decoded = await decodeUgoiraArchive(
        zipBytes,
        meta?.frames ?? const [],
      );
      if (decoded.isEmpty) {
        throw StateError('No frames found in Ugoira archive');
      }
      if (!mounted || seq != _loadSeq) return;
      final cacheKey = postKeyOf(post);
      _decodedCache.remove(cacheKey);
      while (_decodedCache.length >= _maxCachedArchives) {
        _decodedCache.remove(_decodedCache.keys.first);
      }
      _decodedCache[cacheKey] = decoded;
      setState(() {
        _frames = decoded;
        _frameIndex = 0;
        _loading = false;
      });
      _scheduleNextFrame();
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _scheduleNextFrame() {
    _frameTimer?.cancel();
    if (!_playing || _frames.isEmpty) return;
    final delayMs = (_frames[_frameIndex].delayMs / _speed).round().clamp(16, 4000);
    _frameTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || !_playing || _frames.isEmpty) return;
      var next = _frameIndex + 1;
      if (_loopStartFrame != null &&
          _loopEndFrame != null &&
          _loopEndFrame! > _loopStartFrame!) {
        if (next > _loopEndFrame! || next < _loopStartFrame!) {
          next = _loopStartFrame!;
        }
      }
      setState(() {
        _frameIndex = clampUgoiraFrameIndex(next, _frames.length);
      });
      _scheduleNextFrame();
    });
  }

  void _togglePlay() {
    setState(() => _playing = !_playing);
    if (_playing) {
      _scheduleNextFrame();
    } else {
      _frameTimer?.cancel();
    }
  }

  void _stepFrame(int delta) {
    if (_frames.isEmpty) return;
    _frameTimer?.cancel();
    setState(() {
      _playing = false;
      _frameIndex = clampUgoiraFrameIndex(_frameIndex + delta, _frames.length);
    });
  }

  void _toggleAbPoint() {
    if (_frames.isEmpty) return;
    setState(() {
      if (_loopStartFrame == null) {
        _loopStartFrame = _frameIndex;
        _loopEndFrame = null;
      } else if (_loopEndFrame == null) {
        if (_frameIndex > _loopStartFrame!) {
          _loopEndFrame = _frameIndex;
        } else {
          _loopEndFrame = _loopStartFrame;
          _loopStartFrame = _frameIndex;
        }
      } else {
        _loopStartFrame = null;
        _loopEndFrame = null;
      }
    });
  }

  Future<void> _saveCurrentFramePng() async {
    if (_frames.isEmpty || _savingFrame) return;
    setState(() => _savingFrame = true);
    final messenger = ScaffoldMessenger.of(context);
    File? tmp;
    try {
      final raw = _frames[_frameIndex].bytes;
      final codec = await ui.instantiateImageCodec(raw);
      final frame = await codec.getNextFrame();
      final pngData =
          await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (pngData == null) throw StateError('PNG encode failed');
      tmp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'ugoira_${widget.post.id}_f${_frameIndex + 1}.png',
      );
      await tmp.writeAsBytes(pngData.buffer.asUint8List(), flush: true);
      await MediaGallerySaver.saveImage(tmp.path, album: 'BooruNova');
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.videoFrameSaved)),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.videoFrameSaveFailed)),
        );
      }
    } finally {
      if (tmp != null && tmp.existsSync()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _savingFrame = false);
    }
  }

  Future<void> _exportAnimatedGif() async {
    if (_frames.isEmpty || _exportingGif) return;
    if (!await EntitlementGate.checkVideoOrGifDownload(context)) return;
    if (!mounted) return;
    setState(() => _exportingGif = true);
    final messenger = ScaffoldMessenger.of(context);
    File? tmp;
    try {
      final start = (_loopStartFrame != null && _loopEndFrame != null)
          ? _loopStartFrame!.clamp(0, _frames.length - 1)
          : 0;
      final end = (_loopStartFrame != null && _loopEndFrame != null)
          ? _loopEndFrame!.clamp(start, _frames.length - 1)
          : _frames.length - 1;
      final slice = _frames.sublist(start, end + 1);
      final gifBytes = await encodeUgoiraGifBytes(
        frames: [for (final f in slice) f.bytes],
        delaysMs: [
          for (final f in slice) (f.delayMs / _speed).round().clamp(20, 6000),
        ],
      );
      if (gifBytes == null || gifBytes.isEmpty) {
        throw StateError('GIF encode failed');
      }
      final granted = await MediaGallerySaver.ensureAccess();
      if (!granted) throw StateError('Gallery permission denied');
      tmp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'ugoira_${widget.post.id}_${DateTime.now().millisecondsSinceEpoch}.gif',
      );
      await tmp.writeAsBytes(gifBytes, flush: true);
      await MediaGallerySaver.saveImage(tmp.path, album: 'BooruNova');
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.ugoiraGifSaved)),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.ugoiraGifFailed)),
        );
      }
    } finally {
      if (tmp != null && tmp.existsSync()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _exportingGif = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 10),
            Text(
              T.ugoiraLoading,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      );
    }
    if (_error != null || _frames.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined,
                color: Colors.white54, size: 42),
            const SizedBox(height: 8),
            Text(
              T.ugoiraLoadFailed,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _loadUgoira,
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(T.retry),
            ),
          ],
        ),
      );
    }

    final abLabel = _loopStartFrame == null
        ? 'A-B'
        : (_loopEndFrame == null
            ? 'A:${_loopStartFrame! + 1}'
            : '${_loopStartFrame! + 1}-${_loopEndFrame! + 1}');

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePlay,
          child: Center(
            child: Image.memory(
              _frames[_frameIndex].bytes,
              gaplessPlayback: true,
              fit: BoxFit.contain,
            ),
          ),
        ),
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.66),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_frames.length > 1)
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                      ),
                      child: Slider(
                        value: _frameIndex.toDouble(),
                        min: 0,
                        max: (_frames.length - 1).toDouble(),
                        onChanged: (v) {
                          _frameTimer?.cancel();
                          setState(() {
                            _playing = false;
                            _frameIndex = v.round();
                          });
                        },
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: Icon(
                          _playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        tooltip: _playing ? T.pause : T.play,
                        onPressed: _togglePlay,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.skip_previous_rounded,
                            color: Colors.white, size: 18),
                        tooltip: T.videoStepBackFrame,
                        onPressed: () => _stepFrame(-1),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.skip_next_rounded,
                            color: Colors.white, size: 18),
                        tooltip: T.videoStepForwardFrame,
                        onPressed: () => _stepFrame(1),
                      ),
                      Text(
                        '${_frameIndex + 1}/${_frames.length}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          foregroundColor: _loopStartFrame != null
                              ? Colors.amberAccent
                              : Colors.white70,
                        ),
                        onPressed: _toggleAbPoint,
                        child: Text(abLabel, style: const TextStyle(fontSize: 11)),
                      ),
                      PopupMenuButton<double>(
                        tooltip: T.playbackSpeed,
                        initialValue: _speed,
                        onSelected: (v) {
                          setState(() => _speed = v);
                          _scheduleNextFrame();
                        },
                        itemBuilder: (_) => [
                          for (final s in _speeds)
                            PopupMenuItem(
                              value: s,
                              child: Text(
                                '${s == s.roundToDouble() ? s.toInt() : s}x',
                              ),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '${_speed == _speed.roundToDouble() ? _speed.toInt() : _speed}x',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: _savingFrame
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.camera_alt_outlined,
                                color: Colors.white, size: 18),
                        tooltip: T.videoSaveFrame,
                        onPressed: _savingFrame ? null : _saveCurrentFramePng,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: _exportingGif
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.gif_box_outlined,
                                color: Colors.white, size: 18),
                        tooltip: T.ugoiraExportGif,
                        onPressed: _exportingGif ? null : _exportAnimatedGif,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
