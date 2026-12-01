// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/backup/backup_codec.dart';

/// 导入文件类型：完整备份、收藏导出、黑名单导出。
enum BackupImportKind { full, favorites, blockedTags }

/// 自动识别导入文件，避免用户必须记住每个页面的专用导入入口。
BackupImportKind detectBackupImportKind(Map<String, dynamic> json) {
  if (json['data'] is Map) return BackupImportKind.full;
  if (json['blockedTags'] is List) return BackupImportKind.blockedTags;
  if (json['posts'] is List) return BackupImportKind.favorites;
  throw const FormatException('unknown backup format');
}

/// 导入前的计数预览：只统计可识别的段，坏条目留给实际导入时逐条跳过。
class BackupPreview {
  const BackupPreview({
    this.servers = 0,
    this.blockedTags = 0,
    this.favorites = 0,
    this.favoriteCollections = 0,
    this.smartRules = 0,
    this.customTagDict = 0,
    this.searchHistory = 0,
    this.downloads = 0,
    this.history = 0,
    this.savedSearches = 0,
    this.poolProgress = 0,
    this.legacyHosts = 0,
    this.hasSettings = false,
    this.integrityValid,
  });

  final int servers;
  final int blockedTags;
  final int favorites;
  final int favoriteCollections;
  final int smartRules;
  final int customTagDict;
  final int searchHistory;
  final int downloads;
  final int history;
  final int savedSearches;
  final int poolProgress;
  final int legacyHosts;
  final bool hasSettings;
  final bool? integrityValid;

  int get total =>
      servers +
      blockedTags +
      favorites +
      favoriteCollections +
      smartRules +
      customTagDict +
      searchHistory +
      downloads +
      history +
      savedSearches +
      poolProgress +
      (hasSettings ? 1 : 0);

  bool get isEmpty => total == 0;
}

BackupPreview previewBackupPayload(Map<String, dynamic> json) {
  final kind = detectBackupImportKind(json);
  if (kind == BackupImportKind.favorites) {
    return BackupPreview(favorites: (json['posts'] as List).length);
  }
  if (kind == BackupImportKind.blockedTags) {
    return BackupPreview(
      blockedTags: (json['blockedTags'] as List).length,
    );
  }
  final rawData = json['data'];
  final data = rawData is Map ? Map<String, dynamic>.from(rawData) : const {};
  int count(String key) => data[key] is List ? (data[key] as List).length : 0;
  int mapCount(String key) => data[key] is Map ? (data[key] as Map).length : 0;
  return BackupPreview(
    servers: count(kBackupSectionServers),
    blockedTags: count(kBackupSectionBlockedTags),
    favorites: count(kBackupSectionFavorites),
    favoriteCollections: count(kBackupSectionFavoriteCollections),
    smartRules: count(kBackupSectionSmartRules),
    customTagDict: mapCount(kBackupSectionCustomTagDict),
    searchHistory: count(kBackupSectionSearchHistory),
    downloads: count(kBackupSectionDownloads),
    history: count(kBackupSectionHistory),
    savedSearches: count(kBackupSectionSavedSearches),
    poolProgress: count(kBackupSectionPoolProgress),
    legacyHosts: count(kBackupSectionLegacyHosts),
    hasSettings: data[kBackupSectionSettings] is Map,
    integrityValid: verifyBackupIntegrity(json),
  );
}
