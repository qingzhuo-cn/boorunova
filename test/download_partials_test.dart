// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「未完成的下载文件」清理（OPT B3 存储可见性）。
///
/// `.part` 不被任何下载记录引用，「清除下载记录」也清不掉；必须有显式入口。
void main() {
  test('只删除 .part，其余文件原样保留', () async {
    final dir = Directory.systemTemp.createTempSync('boorunova_parts');
    addTearDown(() => dir.deleteSync(recursive: true));

    File('${dir.path}/a.jpg.part').writeAsStringSync('x');
    File('${dir.path}/b.part').writeAsStringSync('x');
    File('${dir.path}/c.jpg').writeAsStringSync('x');

    final removed =
        await ImageDownloader.cleanPartialFiles(downloadPath: dir.path);

    expect(removed, 2);
    expect(File('${dir.path}/c.jpg').existsSync(), isTrue,
        reason: '正常文件不能被顺手删掉');
    expect(File('${dir.path}/a.jpg.part').existsSync(), isFalse);
  });

  test('目录不存在时返回 0，不抛异常', () async {
    final removed = await ImageDownloader.cleanPartialFiles(
        downloadPath: '${Directory.systemTemp.path}/does-not-exist-xyz');
    expect(removed, 0);
  });
}
