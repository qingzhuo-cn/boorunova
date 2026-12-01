// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';

/// 数据占用明细的统计口径（OPT B3）。
///
/// 页面上的三个数字必须能对得上用户认知：图片缓存是 extended_image 的磁盘
/// 缓存、下载文件是下载记录指向的真实文件、数据库是 Hive 的两个 box 文件。
/// 这些计算抽成纯函数，避免设置页里再出现「各算各的」的第四套口径。
Future<int> directoryBytes(Directory dir) async {
  if (!dir.existsSync()) return 0;
  var total = 0;
  await for (final entity in dir.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    try {
      total += await entity.length();
    } catch (_) {
      // 单个文件读不到（权限/被删除）不能让整项统计失败
    }
  }
  return total;
}

/// 下载记录指向的文件占用。
///
/// 优先取文件真实大小（记录里的 sizeBytes 是下载当时的值，文件可能已被
/// 系统清理）；文件不存在时退回记录值，至少让用户知道它曾经多大。
/// 同一路径只算一次：迁移/重复记录不应把占用翻倍。
Future<int> downloadBytes(Iterable<DownloadEntry> entries) async {
  var total = 0;
  final seen = <String>{};
  for (final entry in entries) {
    final path = entry.localPath;
    if (path.isEmpty || !seen.add(path)) continue;
    try {
      final file = File(path);
      if (file.existsSync()) {
        total += await file.length();
        continue;
      }
    } catch (_) {
      // 落到记录值兜底
    }
    total += entry.sizeBytes ?? 0;
  }
  return total;
}

/// Hive 数据库文件占用（`.hive` 与 compact 中间文件 `.hivec`）。
///
/// 不统计 `.lock`：它是进程锁，不是数据；也不统计 `.corrupt.*` 隔离文件，
/// 那些是用户手动找回数据的证据，不该混进「当前数据库占用」里。
Future<int> hiveDatabaseBytes(String dirPath) async {
  if (dirPath.isEmpty) return 0;
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return 0;
  var total = 0;
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.path.toLowerCase();
    if (!name.endsWith('.hive') && !name.endsWith('.hivec')) continue;
    try {
      total += await entity.length();
    } catch (_) {}
  }
  return total;
}
