// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:boorunova/data/repository/booru/entity/post.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/util/pure_crypto.dart';

/// ZIP 备份里的固定文件名（导入时按它找数据段）。
const String kBackupArchiveJsonName = 'backup.json';
const String kBackupArchiveManifestName = 'images/manifest.json';
const String kBackupArchiveReadmeName = 'README.txt';

/// 组装图片清单（只列元数据，不把图片本身打进 zip）。
///
/// 图片本体往往几十 MB 到几百 MB，直接塞进备份会让分享/导入都变得不可用；
/// 清单的作用是告诉用户「这份备份对应哪些图、原文件还在不在」，
/// 真正的图片仍由用户自己的下载目录/相册负责。
Map<String, dynamic> buildImageManifest({
  required List<DownloadEntry> downloads,
  required List<BooruPost> favorites,
  DateTime? timestamp,
}) {
  final images = <Map<String, dynamic>>[];
  for (final download in downloads) {
    bool exists = false;
    try {
      exists = download.localPath.isNotEmpty &&
          File(download.localPath).existsSync();
    } catch (_) {}
    images.add(<String, dynamic>{
      'type': 'download',
      'postId': download.postId,
      'serverId': download.serverId,
      'url': download.imageUrl,
      'localPath': download.localPath,
      'sizeBytes': download.sizeBytes,
      'exists': exists,
    });
  }
  for (final favorite in favorites) {
    images.add(<String, dynamic>{
      'type': 'favorite',
      'postId': favorite.id,
      'serverId': favorite.serverId,
      'thumbnailUrl': favorite.thumbnailUrl,
      'sampleUrl': favorite.sampleUrl,
      'originalUrl': favorite.originalUrl,
    });
  }
  return <String, dynamic>{
    'version': 1,
    'generatedAt': (timestamp ?? DateTime.now()).toIso8601String(),
    'imageCount': images.length,
    'images': images,
  };
}

/// 把备份 JSON 与图片清单打包成 zip。
List<int> buildBackupArchive({
  required Map<String, dynamic> payload,
  required List<DownloadEntry> downloads,
  required List<BooruPost> favorites,
  DateTime? timestamp,
}) {
  final archive = Archive();
  final jsonBytes = utf8.encode(
    const JsonEncoder.withIndent('  ').convert(payload),
  );
  final manifestBytes = utf8.encode(
    const JsonEncoder.withIndent('  ').convert(
      buildImageManifest(
        downloads: downloads,
        favorites: favorites,
        timestamp: timestamp,
      ),
    ),
  );
  final readmeBytes = utf8.encode(
    'BooruNova backup\n'
    '\n'
    '- backup.json: settings, servers, blocked tags, favorites, searches, downloads, history, saved searches, pool progress\n'
    '- images/manifest.json: list of downloaded/favorite image URLs\n'
    '- server_pins are intentionally excluded\n'
    '\n'
    'This archive intentionally does not contain image binaries.\n',
  );
  archive.addFile(
      ArchiveFile(kBackupArchiveJsonName, jsonBytes.length, jsonBytes));
  archive.addFile(ArchiveFile(
      kBackupArchiveManifestName, manifestBytes.length, manifestBytes));
  archive.addFile(
      ArchiveFile(kBackupArchiveReadmeName, readmeBytes.length, readmeBytes));
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('failed to encode backup archive');
  }
  return encoded;
}

/// 是否是 zip（PK 开头）。
bool looksLikeBackupZip(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;

/// 是否是加密备份封套（`BNENC1` 魔数开头）。
bool looksLikeEncryptedBackup(List<int> bytes) =>
    PureCrypto.isEncryptedEnvelope(bytes);

/// 从 JSON 或 ZIP 备份中取出 backup JSON。
///
/// 导入端同时支持两种格式：老用户手里可能是旧的 `.json`，新导出的则是
/// `.zip`。ZIP 里固定找 `backup.json`，不按文件顺序猜。
Map<String, dynamic> decodeBackupPayload(List<int> bytes) {
  final Object? decoded;
  if (looksLikeBackupZip(bytes)) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final entry = archive.findFile(kBackupArchiveJsonName);
    if (entry == null) {
      throw const FormatException('backup.json missing from archive');
    }
    decoded = jsonDecode(utf8.decode(entry.content as List<int>));
  } else {
    decoded = jsonDecode(utf8.decode(bytes));
  }
  if (decoded is! Map) throw const FormatException('not a backup object');
  return Map<String, dynamic>.from(decoded);
}

/// 将备份 JSON 加密为 `.bnbackup` 二进制封套（Encrypt-then-MAC，口令派生走 PBKDF2-HMAC-SHA256）。
List<int> buildEncryptedBackupBytes({
  required Map<String, dynamic> payload,
  required String passphrase,
  int iterations = PureCrypto.defaultPbkdf2Iterations,
}) {
  final plaintext = utf8.encode(jsonEncode(payload));
  return PureCrypto.encryptEnvelope(
    plaintext: plaintext,
    passphrase: passphrase,
    iterations: iterations,
  );
}

/// 解密 `.bnbackup` 并解析为 backup JSON；口令错误或篡改会直接抛 FormatException。
Map<String, dynamic> decodeEncryptedBackupPayload(
  List<int> bytes, {
  required String passphrase,
}) {
  final plain = PureCrypto.decryptEnvelope(
    envelope: bytes,
    passphrase: passphrase,
  );
  return decodeBackupPayload(plain);
}
