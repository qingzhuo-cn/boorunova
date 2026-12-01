// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_probe.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/android_integrations.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 纯 `dart:ui` 离线壁纸裁剪渲染：将原图按归一化区域 [normalizedCrop]（或默认居中裁切）
/// 绘制到目标尺寸 `[outputWidth, outputHeight]`，并叠加可选暗角蒙层 [dimOpacity]（0..0.45）。
Future<Uint8List> renderCroppedWallpaperPng({
  required Uint8List sourceBytes,
  required int outputWidth,
  required int outputHeight,
  Rect? normalizedCrop,
  double dimOpacity = 0.0,
}) async {
  final safeW = outputWidth.clamp(64, 4096);
  final safeH = outputHeight.clamp(64, 4096);
  final codec = await ui.instantiateImageCodec(sourceBytes);
  final frame = await codec.getNextFrame();
  final srcImage = frame.image;
  try {
    final imgW = srcImage.width.toDouble();
    final imgH = srcImage.height.toDouble();
    final Rect srcRect;
    if (normalizedCrop != null &&
        normalizedCrop.width > 0.01 &&
        normalizedCrop.height > 0.01) {
      final left = (normalizedCrop.left.clamp(0.0, 0.99)) * imgW;
      final top = (normalizedCrop.top.clamp(0.0, 0.99)) * imgH;
      final right = (normalizedCrop.right.clamp(0.01, 1.0)) * imgW;
      final bottom = (normalizedCrop.bottom.clamp(0.01, 1.0)) * imgH;
      srcRect = Rect.fromLTRB(
        left,
        top,
        right > left + 1 ? right : imgW,
        bottom > top + 1 ? bottom : imgH,
      );
    } else {
      // 默认按目标宽高比居中 Cover 裁切
      final dstRatio = safeW / safeH;
      final srcRatio = imgW / imgH;
      if (srcRatio > dstRatio) {
        final cropW = imgH * dstRatio;
        srcRect = Rect.fromLTWH((imgW - cropW) / 2, 0, cropW, imgH);
      } else {
        final cropH = imgW / dstRatio;
        srcRect = Rect.fromLTWH(0, (imgH - cropH) / 2, imgW, cropH);
      }
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final dstRect = Rect.fromLTWH(0, 0, safeW.toDouble(), safeH.toDouble());
    canvas.drawImageRect(
      srcImage,
      srcRect,
      dstRect,
      Paint()..filterQuality = FilterQuality.high,
    );
    final clampedDim = dimOpacity.clamp(0.0, 0.45);
    if (clampedDim > 0.001) {
      canvas.drawRect(
        dstRect,
        Paint()..color = Colors.black.withOpacity(clampedDim),
      );
    }
    final picture = recorder.endRecording();
    final outImage = await picture.toImage(safeW, safeH);
    try {
      final byteData =
          await outImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode cropped wallpaper PNG');
      }
      return byteData.buffer.asUint8List();
    } finally {
      outImage.dispose();
      picture.dispose();
    }
  } finally {
    srcImage.dispose();
    codec.dispose();
  }
}

typedef WallpaperRenderer = Future<Uint8List> Function({
  required Uint8List sourceBytes,
  required int outputWidth,
  required int outputHeight,
  Rect? normalizedCrop,
  double dimOpacity,
});

/// 交互式壁纸裁剪与应用页：按设备屏幕比例预览，支持双指缩放/拖拽、暗度蒙层与主屏/锁屏目标选择。
class WallpaperCropPage extends ConsumerStatefulWidget {
  const WallpaperCropPage({
    super.key,
    required this.post,
    this.initialBytes,
    this.initialImageSize,
    this.cachedFileLookup,
    this.renderer,
  });

  final PostSummary post;

  /// 测试或已有内存图字节时可直接注入，避免网络下载。
  final Uint8List? initialBytes;
  final Size? initialImageSize;
  final Future<File?> Function(String url)? cachedFileLookup;
  final WallpaperRenderer? renderer;

  @override
  ConsumerState<WallpaperCropPage> createState() => _WallpaperCropPageState();
}

class _WallpaperCropPageState extends ConsumerState<WallpaperCropPage> {
  final TransformationController _txController = TransformationController();
  Uint8List? _sourceBytes;
  Size? _imageSize;
  bool _loading = true;
  bool _applying = false;
  Object? _error;
  WallpaperTarget _target = WallpaperTarget.both;
  double _dimOpacity = 0.0;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadImageBytes());
    });
  }

  @override
  void dispose() {
    _txController.dispose();
    super.dispose();
  }

  Future<void> _loadImageBytes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Uint8List? bytes = widget.initialBytes;
      if (bytes == null || bytes.isEmpty) {
        final post = widget.post;
        final lookup = widget.cachedFileLookup ?? getCachedImageFile;
        final candidates = <String>{
          post.originalUrl,
          post.sampleUrl,
          post.thumbnailUrl,
        };
        for (final url in candidates) {
          if (url.isEmpty) continue;
          try {
            final cached = await lookup(url);
            if (cached != null && cached.existsSync()) {
              bytes = await cached.readAsBytes();
              break;
            }
          } catch (_) {}
        }
        if (bytes == null || bytes.isEmpty) {
          final targetUrl = previewUrlOf(post, preferOriginal: true);
          if (targetUrl.isNotEmpty) {
            final dio = DioFactory.createDownload();
            try {
              final repo = ref.read(mediaRepositoryProvider(post.serverId));
              final resp = await dio.get<List<int>>(
                targetUrl,
                options: Options(
                  responseType: ResponseType.bytes,
                  headers: mediaRequestHeaders(post, repo, targetUrl),
                ),
              );
              if (resp.data != null && resp.data!.isNotEmpty) {
                bytes = Uint8List.fromList(resp.data!);
              }
            } finally {
              dio.close(force: true);
            }
          }
        }
      }
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Image unavailable');
      }
      final size = widget.initialImageSize ?? await probeEncodedImageSize(bytes);
      if (!mounted) return;
      setState(() {
        _sourceBytes = bytes;
        _imageSize = size;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// 将 InteractiveViewer 当前平移/缩放变换换算为原图归一化裁剪矩形（0..1）。
  Rect? _computeNormalizedCrop() {
    final img = _imageSize;
    final vp = _viewportSize;
    if (img == null || vp.width <= 1 || vp.height <= 1) return null;
    // 子组件按 BoxFit.cover 铺满 viewport，先算未变换时的 cover 区域尺寸
    final coverScale = (vp.width / img.width) > (vp.height / img.height)
        ? (vp.width / img.width)
        : (vp.height / img.height);
    final fittedW = img.width * coverScale;
    final fittedH = img.height * coverScale;
    final baseOffsetX = (vp.width - fittedW) / 2;
    final baseOffsetY = (vp.height - fittedH) / 2;

    final inv = Matrix4.inverted(_txController.value);
    final topLeftVp = MatrixUtils.transformPoint(inv, Offset.zero);
    final bottomRightVp =
        MatrixUtils.transformPoint(inv, Offset(vp.width, vp.height));

    final left = ((topLeftVp.dx - baseOffsetX) / fittedW).clamp(0.0, 1.0);
    final top = ((topLeftVp.dy - baseOffsetY) / fittedH).clamp(0.0, 1.0);
    final right = ((bottomRightVp.dx - baseOffsetX) / fittedW).clamp(0.0, 1.0);
    final bottom =
        ((bottomRightVp.dy - baseOffsetY) / fittedH).clamp(0.0, 1.0);
    if (right - left < 0.02 || bottom - top < 0.02) return null;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  Future<void> _applyWallpaper() async {
    final bytes = _sourceBytes;
    if (bytes == null || _applying) return;
    setState(() => _applying = true);
    final messenger = ScaffoldMessenger.of(context);
    File? tempFile;
    try {
      final media = MediaQuery.of(context);
      final outW = (media.size.width * media.devicePixelRatio).round();
      final outH = (media.size.height * media.devicePixelRatio).round();
      final renderer = widget.renderer ?? renderCroppedWallpaperPng;
      final rendered = await renderer(
        sourceBytes: bytes,
        outputWidth: outW > 0 ? outW : 1080,
        outputHeight: outH > 0 ? outH : 1920,
        normalizedCrop: _computeNormalizedCrop(),
        dimOpacity: _dimOpacity,
      );
      tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'bn_wall_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await tempFile.writeAsBytes(rendered, flush: true);
      final ok = await ref
          .read(wallpaperPlatformProvider)
          .setWallpaper(tempFile.path, _target);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(ok ? T.wallpaperApplied : T.wallpaperApplyFailed),
        ),
      );
      if (ok) unawaited(Navigator.of(context).maybePop());
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.wallpaperApplyFailed)),
        );
      }
    } finally {
      if (tempFile != null && tempFile.existsSync()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screen = MediaQuery.sizeOf(context);
    final screenAspect =
        (screen.width > 0 && screen.height > 0) ? screen.width / screen.height : 9 / 16;

    return Scaffold(
      appBar: AppBar(
        title: Text(T.wallpaperCropTitle),
        actions: [
          IconButton(
            tooltip: T.wallpaperResetCrop,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _txController.value = Matrix4.identity(),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : _error != null || _sourceBytes == null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.broken_image_outlined, size: 44),
                            const SizedBox(height: 10),
                            Text(T.wallpaperApplyFailed),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _loadImageBytes,
                              child: Text(T.retry),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.all(16),
                          child: AspectRatio(
                            aspectRatio: screenAspect.clamp(0.42, 1.8),
                            child: LayoutBuilder(
                              builder: (ctx, constraints) {
                                _viewportSize = constraints.biggest;
                                return ClipRRect(
                                  borderRadius: BorderRadius.circular(18),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.black,
                                      border: Border.all(
                                        color: theme.colorScheme.outlineVariant,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        InteractiveViewer(
                                          transformationController:
                                              _txController,
                                          minScale: 1.0,
                                          maxScale: 4.0,
                                          child: SizedBox.expand(
                                            child: Image.memory(
                                              _sourceBytes!,
                                              fit: BoxFit.cover,
                                              cacheWidth: imageDecodeWidth(
                                                logicalWidth:
                                                    constraints.maxWidth,
                                                devicePixelRatio: MediaQuery
                                                    .devicePixelRatioOf(ctx),
                                                scale: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (_dimOpacity > 0.001)
                                          IgnorePointer(
                                            child: ColoredBox(
                                              color: Colors.black
                                                  .withOpacity(_dimOpacity),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.brightness_medium_outlined,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${T.wallpaperDimLabel} ${(_dimOpacity * 100).round()}%',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      Expanded(
                        child: Slider(
                          value: _dimOpacity,
                          min: 0.0,
                          max: 0.45,
                          onChanged: (v) => setState(() => _dimOpacity = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<WallpaperTarget>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: WallpaperTarget.home,
                          label: Text(T.wallpaperTargetHome),
                        ),
                        ButtonSegment(
                          value: WallpaperTarget.lock,
                          label: Text(T.wallpaperTargetLock),
                        ),
                        ButtonSegment(
                          value: WallpaperTarget.both,
                          label: Text(T.wallpaperTargetBoth),
                        ),
                      ],
                      selected: {_target},
                      onSelectionChanged: (sel) {
                        if (sel.isNotEmpty) {
                          setState(() => _target = sel.first);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed:
                          (_sourceBytes != null && !_applying) ? _applyWallpaper : null,
                      icon: _applying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wallpaper_rounded),
                      label: Text(T.wallpaperApplyAction),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
