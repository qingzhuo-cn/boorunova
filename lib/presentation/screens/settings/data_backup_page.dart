// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:boorunova/data/repository/backup/backup_archive.dart';
import 'package:boorunova/data/repository/backup/backup_codec.dart';
import 'package:boorunova/data/repository/backup/backup_preview.dart';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/favorites/favorite_collections_repo.dart';
import 'package:boorunova/data/repository/favorites/smart_favorite_rules_repo.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/data/repository/pool_progress/pool_progress_repo.dart';
import 'package:boorunova/data/repository/search_history/search_history_repo.dart';
import 'package:boorunova/data/repository/search_saved/saved_search_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/data/repository/tags_blocker/entity/booru_tag.dart';
import 'package:boorunova/data/repository/tags_dict/tag_translation_repo.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/tags_blocker_state.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart'
    show SectionHeader;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class DataBackupPage extends ConsumerWidget {
  const DataBackupPage({super.key});

  Map<String, dynamic> _buildPayload(WidgetRef ref) => buildBackupPayload(
        settings: ref.read(settingsProvider).toJson(),
        servers: ref.read(userServerRepoProvider).getAll(),
        blockedTags: ref.read(tagsBlockerRepoProvider).getAll().values.toList(),
        favorites: ref.read(userFavoritesRepoProvider).getAll(),
        favoriteCollections:
            ref.read(favoriteCollectionsRepoProvider).getAll(),
        smartRules: ref.read(smartFavoriteRulesRepoProvider).getAll(),
        customTagDict: ref.read(tagTranslationRepoProvider).exportCustomMap(),
        searchHistory: ref
            .read(searchHistoryRepoProvider)
            .getEntries()
            .map((e) => e.toJson())
            .toList(),
        downloads: ref.read(userDownloadsRepoProvider).getAll(),
        history: ref.read(userHistoryRepoProvider).getAll(),
        savedSearches: ref.read(savedSearchRepoProvider).getAll(),
        poolProgress: ref.read(poolProgressRepoProvider).getAll(),
      );

  /// 导出：写到**临时目录**再交给系统分享面板。
  ///
  /// 此前落在 getApplicationDocumentsDirectory()（Android 上是
  /// /data/user/0/<pkg>/app_flutter），用户不接 ADB 根本拿不到那个文件——
  /// 「导出成功」对人来说等于什么都没发生。
  Future<void> _exportAndShare(WidgetRef ref) async {
    final payload = _buildPayload(ref);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/boorunova_backup_'
        '${DateTime.now().millisecondsSinceEpoch}.json');
    await file
        .writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    await Share.shareXFiles([XFile(file.path)], subject: 'BooruNova backup');
  }

  /// 导出 ZIP：备份 JSON + 图片清单（不打包图片本体）。
  Future<void> _exportZipAndShare(WidgetRef ref) async {
    final payload = _buildPayload(ref);
    final downloads = ref.read(userDownloadsRepoProvider).getAll();
    final favorites = ref.read(userFavoritesRepoProvider).getAll();
    final bytes = buildBackupArchive(
      payload: payload,
      downloads: downloads,
      favorites: favorites,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/boorunova_backup_'
        '${DateTime.now().millisecondsSinceEpoch}.zip');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path)],
        subject: 'BooruNova backup (zip)');
  }

  Future<String?> _askPassphrase(
    BuildContext context, {
    required String title,
    String? helper,
    bool requireMinLength = false,
  }) async {
    final ctrl = TextEditingController();
    String? errorText;
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (helper != null) ...[
                  Text(helper, style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: ctrl,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    isDense: true,
                    errorText: errorText,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(T.cancel),
              ),
              FilledButton(
                onPressed: () {
                  final pass = ctrl.text;
                  if (requireMinLength && pass.length < 6) {
                    setState(() => errorText = T.backupPassphraseTooShort);
                    return;
                  }
                  if (pass.isEmpty) return;
                  Navigator.of(ctx).pop(pass);
                },
                child: Text(T.confirmAction),
              ),
            ],
          ),
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  /// 导出加密备份（`.bnbackup`）：PBKDF2 在后台 Isolate 运行，避免主线程卡顿。
  Future<void> _exportEncryptedAndShare(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final passphrase = await _askPassphrase(
      context,
      title: T.backupEncryptTitle,
      helper: T.backupEncryptPassphraseHint,
      requireMinLength: true,
    );
    if (passphrase == null || !context.mounted) return;
    final payload = _buildPayload(ref);
    final bytes = await Isolate.run(
      () => buildEncryptedBackupBytes(payload: payload, passphrase: passphrase),
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/boorunova_backup_'
        '${DateTime.now().millisecondsSinceEpoch}.bnbackup');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'BooruNova encrypted backup',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(T.backupShared)),
      );
    }
  }

  Future<Set<String>?> _confirmImport(
    BuildContext context,
    BackupPreview preview, {
    String? detected,
    String? warning,
    bool selectable = false,
  }) async {
    final entries = <(String, String)>[
      if (preview.servers > 0)
        (kBackupSectionServers, '${T.servers}: ${preview.servers}'),
      if (preview.blockedTags > 0)
        (kBackupSectionBlockedTags, '${T.blacklist}: ${preview.blockedTags}'),
      if (preview.favorites > 0)
        (kBackupSectionFavorites, '${T.favorites}: ${preview.favorites}'),
      if (preview.favoriteCollections > 0)
        (
          kBackupSectionFavoriteCollections,
          '${T.backupSectionCollections}: ${preview.favoriteCollections}',
        ),
      if (preview.smartRules > 0)
        (
          kBackupSectionSmartRules,
          '${T.backupSectionSmartRules}: ${preview.smartRules}',
        ),
      if (preview.customTagDict > 0)
        (
          kBackupSectionCustomTagDict,
          '${T.backupSectionCustomTagDict}: ${preview.customTagDict}',
        ),
      if (preview.searchHistory > 0)
        (
          kBackupSectionSearchHistory,
          '${T.searchHistoryEntry}: ${preview.searchHistory}',
        ),
      if (preview.downloads > 0)
        (
          kBackupSectionDownloads,
          '${T.downloadHistory}: ${preview.downloads}',
        ),
      if (preview.history > 0)
        (kBackupSectionHistory, '${T.browsingHistory}: ${preview.history}'),
      if (preview.savedSearches > 0)
        (
          kBackupSectionSavedSearches,
          '${T.savedSearches}: ${preview.savedSearches}',
        ),
      if (preview.poolProgress > 0)
        (kBackupSectionPoolProgress, '${T.pools}: ${preview.poolProgress}'),
      if (preview.hasSettings) (kBackupSectionSettings, T.settings),
    ];
    final selected = entries.map((e) => e.$1).toSet();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(T.backupPreviewTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (preview.integrityValid ?? false) ...[
                  Row(
                    children: [
                      const Icon(Icons.verified_outlined,
                          size: 16, color: Colors.green),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          T.backupIntegrityValid,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (warning != null) ...[
                  Text(
                    warning,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                  const SizedBox(height: 8),
                ],
                if (detected != null) ...[
                  Text(detected,
                      style: TextStyle(
                          color: Theme.of(ctx).colorScheme.primary,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                ],
                Text(T.importConfirmBody),
                if (entries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (selectable) ...[
                    Text(
                      T.backupSelectSections,
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    for (final (key, label) in entries)
                      CheckboxListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: selected.contains(key),
                        title: Text(label, style: const TextStyle(fontSize: 12)),
                        onChanged: (checked) => setState(() {
                          if (checked ?? false) {
                            selected.add(key);
                          } else {
                            selected.remove(key);
                          }
                        }),
                      ),
                  ] else
                    for (final (_, label) in entries)
                      Text(label, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: selectable && selected.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: Text(T.confirmAction),
            ),
          ],
        ),
      ),
    );
    return (confirmed ?? false) ? selected : null;
  }

  Future<void> _importFavoritesOnly(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> json,
  ) async {
    final preview = previewBackupPayload(json);
    if (await _confirmImport(
          context,
          preview,
          detected: T.importFavoritesDetected,
        ) ==
        null) {
      return;
    }
    final repo = ref.read(userFavoritesRepoProvider);
    final stat = BackupMerger.favorites(
      [...repo.getAll()],
      json['posts'] as List,
    );
    await repo.saveAll(stat.items);
    ref.invalidate(userFavoritesRepoProvider);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        '${T.backupImported}：${T.favorites} ${stat.ok}/${stat.total}',
      ),
    ));
  }

  Future<void> _importBlockedTagsOnly(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> json,
  ) async {
    final preview = previewBackupPayload(json);
    if (await _confirmImport(
          context,
          preview,
          detected: T.importBlockedTagsDetected,
        ) ==
        null) {
      return;
    }
    final blocker = ref.read(tagsBlockerRepoProvider);
    final stat = BackupMerger.parse<BooruTag>(
      json['blockedTags'] as List,
      BooruTag.fromJson,
    );
    for (final tag in stat.items) {
      await blocker.push(tag);
    }
    ref.invalidate(tagsBlockerRepoProvider);
    ref.invalidate(tagsBlockerStateProvider);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        '${T.backupImported}：${T.blacklist} ${stat.ok}/${stat.total}',
      ),
    ));
  }

  /// 逐段导入。
  ///
  /// 每段独立统计成功/跳过：单条坏记录只跳过它自己，不再让整段（乃至整个
  /// 导入）中断，也不再用一句「导入失败」盖掉已经写进去的部分。
  Future<void> _importData(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.isEmpty) return;

    try {
      // 同时兼容 `.json`、`.zip` 与加密 `.bnbackup`。
      final picked = result.files.first;
      final bytes = picked.bytes ??
          (picked.path != null ? await File(picked.path!).readAsBytes() : null);
      if (bytes == null) throw const FormatException('cannot read selected file');

      final Map<String, dynamic> json;
      if (looksLikeEncryptedBackup(bytes)) {
        if (!context.mounted) return;
        final passphrase = await _askPassphrase(
          context,
          title: T.backupDecryptTitle,
        );
        if (passphrase == null || !context.mounted) return;
        try {
          json = await Isolate.run(
            () => decodeEncryptedBackupPayload(bytes, passphrase: passphrase),
          );
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(T.backupDecryptFailed)),
            );
          }
          return;
        }
      } else {
        json = decodeBackupPayload(bytes);
      }

      final kind = detectBackupImportKind(json);
      if (!context.mounted) return;
      if (kind == BackupImportKind.favorites) {
        await _importFavoritesOnly(context, ref, json);
        return;
      }
      if (kind == BackupImportKind.blockedTags) {
        await _importBlockedTagsOnly(context, ref, json);
        return;
      }
      final rawData = json['data'];
      if (rawData is! Map) throw const FormatException('missing data section');
      final data = Map<String, dynamic>.from(rawData);

      if (!isBackupVersionSupported(json['version'])) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(T.isEn
                ? 'Backup is newer than this app supports (v$kBackupSchemaVersion)'
                : T.backupVersionTooNew(kBackupSchemaVersion)),
          ));
        }
        return;
      }

      // v4 完整性校验：若携带摘要但与 data 不一致，在写入 Hive 前直接拒绝。
      if (verifyBackupIntegrity(json) == false) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(T.backupIntegrityFailed)),
          );
        }
        return;
      }

      // 导入前先展示各段数量预览与可选导入段，再确认「合并什么、覆盖什么」。
      if (!context.mounted) return;
      final preview = previewBackupPayload(json);
      if (preview.isEmpty && preview.legacyHosts == 0) {
        throw const FormatException('empty backup');
      }
      final chosen = await _confirmImport(
        context,
        preview,
        selectable: true,
        warning: preview.legacyHosts > 0
            ? T.backupLegacyHostsWarning(preview.legacyHosts)
            : null,
      );
      if (chosen == null) return;
      if (preview.isEmpty || chosen.isEmpty) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.backupNothingToImport)),
        );
        return;
      }

      final summary = <String>[];
      List<dynamic> section(String key) =>
          data[key] is List ? data[key] as List : const [];

      // ---- 服务器：按 id 合并
      if (chosen.contains(kBackupSectionServers) &&
          data[kBackupSectionServers] is List) {
        final repo = ref.read(userServerRepoProvider);
        final known = repo.getAll().map((s) => s.id).toSet();
        final stat = BackupMerger.servers(
            repo.getAll().toList(), section(kBackupSectionServers));
        for (final server in stat.items) {
          if (known.contains(server.id)) continue;
          // saveImported：备份不含凭据，导入绝不能有清空凭据的副作用
          await repo.saveImported(server);
        }
        ref.invalidate(userServerRepoProvider);
        summary.add('${T.servers} ${stat.ok}/${stat.total}');
      }

      // ---- 黑名单：合并（同名去重由仓库负责）
      if (chosen.contains(kBackupSectionBlockedTags) &&
          data[kBackupSectionBlockedTags] is List) {
        final blocker = ref.read(tagsBlockerRepoProvider);
        final stat = BackupMerger.parse<BooruTag>(
            section(kBackupSectionBlockedTags), BooruTag.fromJson);
        for (final tag in stat.items) {
          await blocker.push(tag);
        }
        ref.invalidate(tagsBlockerRepoProvider);
        ref.invalidate(tagsBlockerStateProvider);
        summary.add('${T.blacklist} ${stat.ok}/${stat.total}');
      }

      // ---- 收藏：按 serverId|id 合并
      if (chosen.contains(kBackupSectionFavorites) &&
          data[kBackupSectionFavorites] is List) {
        final repo = ref.read(userFavoritesRepoProvider);
        final stat = BackupMerger.favorites(
            [...repo.getAll()], section(kBackupSectionFavorites));
        await repo.saveAll(stat.items);
        ref.invalidate(userFavoritesRepoProvider);
        summary.add('${T.favorites} ${stat.ok}/${stat.total}');
      }

      // ---- 收藏画集：按 id / 同名合并，保留并去重全部成员键
      if (chosen.contains(kBackupSectionFavoriteCollections) &&
          data[kBackupSectionFavoriteCollections] is List) {
        final repo = ref.read(favoriteCollectionsRepoProvider);
        final stat = BackupMerger.favoriteCollections(
          [...repo.getAll()],
          section(kBackupSectionFavoriteCollections),
        );
        await repo.replaceAll(stat.items);
        ref.invalidate(favoriteCollectionsRepoProvider);
        summary.add('${T.backupSectionCollections} ${stat.ok}/${stat.total}');
      }

      // ---- 自定义智能规则：按 id / 同名合并
      if (chosen.contains(kBackupSectionSmartRules) &&
          data[kBackupSectionSmartRules] is List) {
        final repo = ref.read(smartFavoriteRulesRepoProvider);
        final stat = BackupMerger.smartRules(
          repo.getAll(),
          section(kBackupSectionSmartRules),
        );
        await repo.replaceAll(stat.items);
        ref.invalidate(smartFavoriteRulesRepoProvider);
        summary.add('${T.backupSectionSmartRules} ${stat.ok}/${stat.total}');
      }

      // ---- 自定义标签词典：合并覆盖
      if (chosen.contains(kBackupSectionCustomTagDict) &&
          data[kBackupSectionCustomTagDict] is Map) {
        final repo = ref.read(tagTranslationRepoProvider);
        final count = await repo.mergeCustomMap(
          Map<String, dynamic>.from(data[kBackupSectionCustomTagDict] as Map),
        );
        ref.invalidate(tagTranslationRepoProvider);
        summary.add('${T.backupSectionCustomTagDict} $count');
      }

      // ---- 下载记录：按 serverId|postId 合并
      if (chosen.contains(kBackupSectionDownloads) &&
          data[kBackupSectionDownloads] is List) {
        final repo = ref.read(userDownloadsRepoProvider);
        final stat = BackupMerger.downloads(
            [...repo.getAll()], section(kBackupSectionDownloads));
        await repo.saveAll(stat.items);
        ref.invalidate(userDownloadsRepoProvider);
        summary.add('${T.downloadHistory} ${stat.ok}/${stat.total}');
      }

      // ---- 浏览历史：按 serverId|postId 合并，保留较新的一条并尊重用户配置上限
      if (chosen.contains(kBackupSectionHistory) &&
          data[kBackupSectionHistory] is List) {
        final repo = ref.read(userHistoryRepoProvider);
        final stat = BackupMerger.history(
            repo.getAll().toList(), section(kBackupSectionHistory),
            max: UserHistoryRepo.configuredMaxEntries());
        await repo.replaceAll(stat.items);
        ref.invalidate(userHistoryRepoProvider);
        summary.add('${T.browsingHistory} ${stat.ok}/${stat.total}');
      }

      // ---- 搜索历史：合并（现有在前 + 导入去重追加，保留 20 条）
      if (chosen.contains(kBackupSectionSearchHistory) &&
          data[kBackupSectionSearchHistory] is List) {
        final repo = ref.read(searchHistoryRepoProvider);
        final stat = BackupMerger.searchHistory(
            repo.getEntries(), section(kBackupSectionSearchHistory));
        await repo.replaceEntries(stat.items);
        ref.invalidate(searchHistoryRepoProvider);
        summary.add('${T.searchHistoryEntry} ${stat.ok}');
      }

      // ---- 保存搜索：按 id/查询上下文合并，已有本地数据优先
      if (chosen.contains(kBackupSectionSavedSearches) &&
          data[kBackupSectionSavedSearches] is List) {
        final repo = ref.read(savedSearchRepoProvider);
        final stat = BackupMerger.savedSearches(
            repo.getAll(), section(kBackupSectionSavedSearches));
        await repo.mergeAll((current) => BackupMerger.savedSearches(
                current, section(kBackupSectionSavedSearches))
            .items);
        ref.invalidate(savedSearchRepoProvider);
        summary.add('${T.savedSearches} ${stat.ok}/${stat.total}');
      }

      // ---- 图集进度：按站点与图集合并，保留最新位置
      if (chosen.contains(kBackupSectionPoolProgress) &&
          data[kBackupSectionPoolProgress] is List) {
        final repo = ref.read(poolProgressRepoProvider);
        final stat = BackupMerger.poolProgress(
            repo.getAll(), section(kBackupSectionPoolProgress));
        await repo.mergeAll((current) => BackupMerger.poolProgress(
                current, section(kBackupSectionPoolProgress))
            .items);
        ref.invalidate(poolProgressRepoProvider);
        summary.add('${T.pools} ${stat.ok}/${stat.total}');
      }

      // ---- 设置：覆盖语义（刻意保留，确认弹窗里已写明）
      if (chosen.contains(kBackupSectionSettings) &&
          data[kBackupSectionSettings] is Map) {
        await ref.read(settingsProvider.notifier).restore(AppSettings.fromJson(
            Map<String, dynamic>.from(data[kBackupSectionSettings] as Map)));
        ref.invalidate(settingsProvider);
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(summary.isEmpty
              ? T.backupImported
              : '${T.backupImported}：${summary.join('、')}'),
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('${T.importFailed}：${T.friendlyError(e.toString())}')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(userServerRepoProvider).getAll();
    final blocked = ref.watch(tagsBlockerRepoProvider).getAll();
    final favorites = ref.watch(userFavoritesRepoProvider).getAll().length;
    final history = ref.watch(searchHistoryRepoProvider).getAll().length;
    final downloads = ref.watch(userDownloadsRepoProvider).getAll().length;
    final viewHistory = ref.watch(userHistoryRepoProvider).getAll().length;

    return Scaffold(
      appBar: AppBar(title: Text(T.backupTitle)),
      body: ListView(children: [
        SectionHeader(title: T.backupContentHeader),
        ListTile(
            title: Text(T.servers),
            trailing: Text('${servers.length}${T.serversCountUnit}')),
        ListTile(
            title: Text(T.blacklist),
            trailing: Text('${blocked.length}${T.recordsUnit}')),
        ListTile(
            title: Text(T.favorites),
            trailing: Text('$favorites${T.recordsUnit}')),
        ListTile(
            title: Text(T.browsingHistory),
            trailing: Text('$viewHistory${T.recordsUnit}')),
        ListTile(
            title: Text(T.downloadHistory),
            trailing: Text('$downloads${T.recordsUnit}')),
        ListTile(
            title: Text(T.searchHistoryEntry),
            trailing: Text('$history${T.recordsUnit}')),
        SectionHeader(title: T.backupFormats),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(T.importBackup),
          subtitle:
              Text(T.backupFormatHint, style: const TextStyle(fontSize: 11)),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.file_upload_outlined),
          title: Text(T.exportBackup),
          subtitle: Text(T.exportBackupSub),
          onTap: () async {
            try {
              await _exportAndShare(ref);
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(T.backupShared)));
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(
                        '${T.exportFailed}：${T.friendlyError(e.toString())}')));
              }
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.archive_outlined),
          title: Text(T.exportZipBackup),
          subtitle: Text(T.exportZipBackupSub),
          onTap: () async {
            try {
              await _exportZipAndShare(ref);
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(T.backupShared)));
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(
                        '${T.exportFailed}：${T.friendlyError(e.toString())}')));
              }
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.enhanced_encryption_outlined),
          title: Text(T.backupEncryptTitle),
          subtitle: Text(T.backupEncryptSub),
          onTap: () async {
            try {
              await _exportEncryptedAndShare(context, ref);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(
                        '${T.exportFailed}：${T.friendlyError(e.toString())}')));
              }
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.file_download_outlined),
          title: Text(T.importBackup),
          subtitle: Text(T.importBackupSub),
          onTap: () => _importData(context, ref),
        ),
      ]),
    );
  }
}
