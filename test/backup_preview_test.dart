// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/backup/backup_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2.0 统一导入：文件类型识别与导入前计数预览。
void main() {
  test('识别完整备份、收藏导出与黑名单导出', () {
    expect(
      detectBackupImportKind({
        'version': 2,
        'data': <String, dynamic>{},
      }),
      BackupImportKind.full,
    );
    expect(
      detectBackupImportKind({'posts': <dynamic>[]}),
      BackupImportKind.favorites,
    );
    expect(
      detectBackupImportKind({'blockedTags': <dynamic>[]}),
      BackupImportKind.blockedTags,
    );
    expect(
      () => detectBackupImportKind({'unknown': true}),
      throwsFormatException,
    );
  });

  test('完整备份按段计数，设置单独标记', () {
    final preview = previewBackupPayload({
      'version': 2,
      'data': <String, dynamic>{
        kBackupSectionSettings: <String, dynamic>{},
        kBackupSectionServers: [1, 2],
        kBackupSectionBlockedTags: [1],
        kBackupSectionFavorites: [1, 2, 3],
        kBackupSectionSearchHistory: [1],
        kBackupSectionDownloads: [1],
        kBackupSectionHistory: [1, 2],
        'hosts': [1],
      },
    });
    expect(preview.servers, 2);
    expect(preview.blockedTags, 1);
    expect(preview.favorites, 3);
    expect(preview.searchHistory, 1);
    expect(preview.downloads, 1);
    expect(preview.history, 2);
    expect(preview.legacyHosts, 1);
    expect(preview.hasSettings, isTrue);
    expect(preview.total, 11);
  });

  test('新段参与预览，旧备份缺段仍可预览', () {
    final preview = previewBackupPayload({
      'data': {
        'savedSearches': [1, 2],
        'poolProgress': [1],
      }
    });
    expect(preview.total, 3);
    expect(preview.isEmpty, isFalse);
    final legacy = previewBackupPayload({
      'version': 1,
      'data': {
        'favorites': [1],
      }
    });
    expect(legacy.total, 1);
  });

  test('仅含旧Hosts时记录警告数量但不冒充可导入数据', () {
    final preview = previewBackupPayload({
      'version': 2,
      'data': {
        kBackupSectionLegacyHosts: [1, 2],
      },
    });
    expect(preview.legacyHosts, 2);
    expect(preview.total, 0);
    expect(preview.isEmpty, isTrue);
  });

  test('收藏/黑名单专用导出只统计对应段', () {
    expect(
        previewBackupPayload({
          'posts': [1, 2]
        }).favorites,
        2);
    expect(
      previewBackupPayload({
        'blockedTags': [1, 2, 3]
      }).blockedTags,
      3,
    );
  });
}
