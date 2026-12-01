// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/util/storage_usage.dart';
import 'package:flutter_test/flutter_test.dart';

/// 数据占用明细（OPT B3）：缓存 / 下载 / 数据库三项必须各自可解释。
///
/// 这些数字直接决定用户「删什么能腾空间」，统计口径错了比不显示更糟。
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('boorunova_storage_usage');
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('目录占用递归统计文件，跳过目录本身', () async {
    File('${tempDir.path}/a.bin').writeAsBytesSync(List.filled(10, 0));
    final sub = Directory('${tempDir.path}/sub')..createSync();
    File('${sub.path}/b.bin').writeAsBytesSync(List.filled(25, 0));

    expect(await directoryBytes(tempDir), 35);
    expect(await directoryBytes(Directory('${tempDir.path}/missing')), 0);
  });

  test('下载占用优先取真实文件大小，缺失时退回记录值', () async {
    final real = File('${tempDir.path}/real.jpg')
      ..writeAsBytesSync(List.filled(30, 0));

    DownloadEntry entry(String path, {int? size}) => DownloadEntry(
          postId: 'p',
          imageUrl: 'https://x.test/a.jpg',
          localPath: path,
          downloadedAt: DateTime(2026),
          sizeBytes: size,
        );

    final bytes = await downloadBytes([
      entry(real.path, size: 999),
      // 同一路径重复记录只算一次
      entry(real.path, size: 999),
      // 文件已被系统清理：用记录里的历史体积兜底
      entry('${tempDir.path}/gone.jpg', size: 12),
      // 既没有文件也没有记录体积
      entry('${tempDir.path}/gone2.jpg'),
      entry('', size: 100),
    ]);

    expect(bytes, 30 + 12);
  });

  test('数据库只统计 .hive/.hivec，不混入锁与隔离文件', () async {
    File('${tempDir.path}/settings.hive').writeAsBytesSync(List.filled(40, 0));
    File('${tempDir.path}/servers.hive').writeAsBytesSync(List.filled(10, 0));
    File('${tempDir.path}/settings.hivec').writeAsBytesSync(List.filled(5, 0));
    File('${tempDir.path}/settings.lock').writeAsBytesSync(List.filled(99, 0));
    File('${tempDir.path}/settings.hive.corrupt.1')
        .writeAsBytesSync(List.filled(77, 0));

    expect(await hiveDatabaseBytes(tempDir.path), 55);
    expect(await hiveDatabaseBytes(''), 0);
    expect(await hiveDatabaseBytes('${tempDir.path}/missing'), 0);
  });
}
