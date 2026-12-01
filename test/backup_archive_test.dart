// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:boorunova/data/repository/backup/backup_archive.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:flutter_test/flutter_test.dart';

/// ZIP 备份（OPT B3）：JSON 数据 + 图片清单，不含图片本体。
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('boorunova_backup_zip');
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  DownloadEntry download(String postId, String path, {int? size}) =>
      DownloadEntry(
        postId: postId,
        serverId: 'srv',
        imageUrl: 'https://x.test/$postId.jpg',
        localPath: path,
        downloadedAt: DateTime(2026),
        sizeBytes: size,
      );

  BooruPost favorite(String id) => BooruPost(
        id: id,
        serverId: 'srv',
        thumbnailUrl: 'https://x.test/$id-t.jpg',
        sampleUrl: 'https://x.test/$id-s.jpg',
        originalUrl: 'https://x.test/$id-o.jpg',
        tags: const ['tag'],
        aspectRatio: 1,
        width: 100,
        height: 100,
        rating: 's',
        score: 1,
      );

  test('清单记录下载/收藏图片，并标记本地文件是否存在', () {
    final existing = File('${tempDir.path}/real.jpg')
      ..writeAsBytesSync(List.filled(10, 0));
    final manifest = buildImageManifest(
      downloads: [
        download('a', existing.path, size: 10),
        download('b', '${tempDir.path}/gone.jpg', size: 20),
      ],
      favorites: [favorite('f1')],
      timestamp: DateTime(2026, 5, 1),
    );

    expect(manifest['version'], 1);
    expect(manifest['imageCount'], 3);
    final images = (manifest['images'] as List).cast<Map>();
    expect(images.map((m) => m['type']), ['download', 'download', 'favorite']);
    expect(images[0]['exists'], isTrue);
    expect(images[1]['exists'], isFalse, reason: '文件被系统清理后必须标出来');
    expect(images[2]['originalUrl'], 'https://x.test/f1-o.jpg');
  });

  test('zip 包含 backup.json、图片清单与说明，且能从 zip 解出数据', () {
    final payload = <String, dynamic>{
      'version': 2,
      'data': {
        'settings': {'themeMode': 'dark'},
        'favorites': [
          favorite('f1').toJson(),
        ],
      },
    };
    final bytes = buildBackupArchive(
      payload: payload,
      downloads: [download('a', '${tempDir.path}/a.jpg', size: 12)],
      favorites: [favorite('f1')],
    );

    expect(looksLikeBackupZip(bytes), isTrue);
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.findFile(kBackupArchiveJsonName), isNotNull);
    expect(archive.findFile(kBackupArchiveManifestName), isNotNull);
    expect(archive.findFile(kBackupArchiveReadmeName), isNotNull);
    final readme = utf8.decode(
        archive.findFile(kBackupArchiveReadmeName)!.content as List<int>);
    expect(readme, contains('saved searches, pool progress'));
    expect(readme, contains('server_pins are intentionally excluded'));

    final manifest = jsonDecode(utf8.decode(
      archive.findFile(kBackupArchiveManifestName)!.content as List<int>,
    )) as Map<String, dynamic>;
    expect(manifest['imageCount'], 2);

    final decoded = decodeBackupPayload(bytes);
    expect(decoded['version'], 2);
    expect((decoded['data'] as Map)['settings'], {'themeMode': 'dark'});
  });

  test('导入端同时兼容旧 JSON 字节与新的 ZIP', () {
    final json = utf8.encode(jsonEncode({
      'version': 2,
      'data': {'settings': <String, dynamic>{}},
    }));
    expect(looksLikeBackupZip(json), isFalse);
    expect(decodeBackupPayload(json)['version'], 2);

    expect(
      () => decodeBackupPayload(utf8.encode('not json')),
      throwsFormatException,
    );
  });
}
