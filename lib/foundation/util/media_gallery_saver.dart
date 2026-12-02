// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';

/// 跨平台媒体入库封装：
/// - Android / iOS：写入系统相册（MediaStore / Photos）；
/// - Windows / Linux / macOS：桌面端无移动相册概念，临时导出文件落盘到
///   [defaultDownloadDir]（Windows 默认 `Pictures\BooruNova`），已落盘的持久文件不重复拷贝。
class MediaGallerySaver {
  MediaGallerySaver._();

  static bool get _usesMobileGallery =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// 检查并申请媒体保存权限（桌面端始终返回 `true`）。
  static Future<bool> ensureAccess() async {
    if (!_usesMobileGallery) return true;
    return await Gal.hasAccess() || await Gal.requestAccess();
  }

  /// 将图片保存到系统相册（移动端）或持久化下载目录（桌面端）。
  ///
  /// [alreadyPersistent] 为 `true` 时表示 [filePath] 已位于最终持久下载目录中，
  /// 桌面端直接返回该路径，避免在同目录或 `Pictures` 下产生重复副本。
  static Future<String> saveImage(
    String filePath, {
    String? album,
    bool alreadyPersistent = false,
  }) async {
    if (_usesMobileGallery) {
      await Gal.putImage(filePath, album: album);
      return filePath;
    }
    if (alreadyPersistent) return filePath;
    return _copyToDesktopDir(filePath);
  }

  /// 将视频保存到系统相册（移动端）或持久化下载目录（桌面端）。
  static Future<String> saveVideo(
    String filePath, {
    String? album,
    bool alreadyPersistent = false,
  }) async {
    if (_usesMobileGallery) {
      await Gal.putVideo(filePath, album: album);
      return filePath;
    }
    if (alreadyPersistent) return filePath;
    return _copyToDesktopDir(filePath);
  }

  static Future<String> _copyToDesktopDir(String sourcePath) async {
    final src = File(sourcePath);
    if (!src.existsSync()) return sourcePath;
    final dir = await defaultDownloadDir();
    final sep = Platform.pathSeparator;
    final name = sourcePath.split(RegExp(r'[/\\]')).last;
    var dest = File('${dir.path}$sep$name');
    if (dest.path.toLowerCase() == src.path.toLowerCase()) {
      return src.path;
    }
    if (dest.existsSync()) {
      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      final ts = DateTime.now().millisecondsSinceEpoch;
      dest = File('${dir.path}$sep${stem}_$ts$ext');
    }
    await src.copy(dest.path);
    return dest.path;
  }
}
