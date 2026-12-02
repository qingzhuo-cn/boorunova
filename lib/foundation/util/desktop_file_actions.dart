// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/server/source_pack_codec.dart';
import 'package:flutter/foundation.dart';

/// 桌面端文件管理器与命令行协议深链工具（Windows Explorer / macOS Finder / Linux）。
class DesktopFileActions {
  DesktopFileActions._();

  static bool get isDesktop =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// 在系统文件管理器中定位并高亮指定文件（Windows: `explorer /select,<path>`）。
  static Future<bool> revealInFileManager(String filePath) async {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty) return false;
    final file = File(trimmed);
    if (!file.existsSync()) {
      return openDirectory(file.parent.path);
    }
    try {
      if (Platform.isWindows) {
        final winPath = file.absolute.path.replaceAll('/', '\\');
        await Process.start('explorer.exe', ['/select,$winPath']);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', ['-R', file.absolute.path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [file.parent.absolute.path]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// 在系统文件管理器中打开指定文件夹。
  static Future<bool> openDirectory(String dirPath) async {
    final trimmed = dirPath.trim();
    if (trimmed.isEmpty) return false;
    final dir = Directory(trimmed);
    try {
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      if (Platform.isWindows) {
        final winPath = dir.absolute.path.replaceAll('/', '\\');
        await Process.start('explorer.exe', [winPath]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [dir.absolute.path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [dir.absolute.path]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// 从桌面命令行参数中提取自定义协议深链（如 `boorunova://import?code=...`）或直接传入的 `BN1$` 分享口令。
  static String? extractInitialDeepLinkFromArgs(List<String> args) {
    for (final raw in args) {
      var trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.length >= 2 &&
          ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
              (trimmed.startsWith("'") && trimmed.endsWith("'")))) {
        trimmed = trimmed.substring(1, trimmed.length - 1).trim();
      }
      if (trimmed.toLowerCase().startsWith('boorunova://')) {
        return trimmed;
      }
      final shareCode = SourcePackCodec.extractShareCode(trimmed);
      if (shareCode != null) {
        return shareCode;
      }
    }
    return null;
  }
}
