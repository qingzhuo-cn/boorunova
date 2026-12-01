// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/favorites/user_favorite_repo.dart';
import 'package:boorunova/data/repository/feed_cache/feed_cache_repo.dart';
import 'package:boorunova/data/repository/history/user_history_repo.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/util/format_bytes.dart';
import 'package:boorunova/foundation/util/image_cache_manager.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/foundation/util/storage_usage.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart'
    show SectionHeader;
import 'package:boorunova/presentation/widgets/common/clear_confirm_dialog.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

class DataStoragePage extends StatefulWidget {
  const DataStoragePage({super.key});
  @override
  State<DataStoragePage> createState() => _DataStoragePageState();
}

class _DataStoragePageState extends State<DataStoragePage> {
  String _cacheSize = '';
  final FeedCacheRepo _feedCache = FeedCacheRepo();
  late FeedCacheStats _feedStats;

  /// 磁盘图片缓存的占用（字节）。独立于 [_cacheSize]：后者是「整个应用临时
  /// 目录」，前者只是 extended_image 的图片缓存那一块。
  late Future<int> _diskCacheBytes;

  /// 下载记录指向的真实文件占用。
  late Future<int> _downloadBytes;

  /// Hive 两个 box 的数据库文件占用。
  late Future<int> _databaseBytes;

  void _refreshStorageBreakdown() {
    _diskCacheBytes = ImageCacheManager.currentBytes();
    _downloadBytes = _calcDownloadBytes();
    _databaseBytes = hiveDatabaseBytes(HiveSetup.dirPath);
  }

  Future<int> _calcDownloadBytes() async {
    try {
      return await downloadBytes(UserDownloadsRepo().getAll());
    } catch (_) {
      // 记录读不出来时按 0 显示，不让整页统计失败
      return 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _feedStats = _feedCache.statistics();
    _cacheSize = T.calculating;
    _refreshStorageBreakdown();
    _calcCache();
  }

  Future<Directory?> _appTempDir() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return null;
    }
  }

  Future<void> _calcCache() async {
    try {
      final temp = await _appTempDir();
      int size = 0;
      if (temp != null && temp.existsSync()) {
        await for (final e in temp.list()) {
          if (e is File) size += await e.length();
        }
      }
      if (!mounted) return;
      setState(() => _cacheSize = '${(size / 1048576).toStringAsFixed(1)} MB');
    } catch (_) {
      if (!mounted) return;
      setState(() => _cacheSize = T.unknown);
    }
  }

  /// 下载记录引用的文件路径集合。
  ///
  /// 清理缓存必须跳过它们：默认下载目录一旦是缓存目录（历史行为），
  /// 点一次「清除缓存」就会把用户下载的文件删光，而下载记录还指着它们，
  /// 界面显示"文件仍在"、点开却什么都没有。
  Set<String> _referencedFiles() {
    try {
      return UserDownloadsRepo()
          .getAll()
          .map((e) => e.localPath)
          .where((p) => p.isNotEmpty)
          .toSet();
    } catch (_) {
      // 读不到记录时宁可不删：删错文件不可逆，留一点缓存还有救
      return const {};
    }
  }

  Future<void> _clearCache() async {
    try {
      final temp = await _appTempDir();
      final protected = _referencedFiles();
      int count = 0;
      int skipped = 0;
      if (temp != null && temp.existsSync()) {
        await for (final e in temp.list()) {
          if (e is! File) continue;
          if (protected.contains(e.path)) {
            skipped++;
            continue;
          }
          await e.delete();
          count++;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${T.clearedCacheFiles}$count${T.tempFiles}'
              '${skipped > 0 ? '（$skipped ${T.downloadHistory}）' : ''}',
            ),
          ),
        );
        await _calcCache();
      }
    } catch (_) {}
  }

  /// 清空前的确认对话框（全应用统一实现，见 [confirmClearDialog]）。
  ///
  /// 清除浏览历史与下载记录都不可撤销，而这里此前点一下就直接清空，和别处
  /// 的口径不一致；下载记录现在还会问「是否连带删除本机文件」——与下载页
  /// 的同一个动作保持同一破坏力。
  Future<ClearConfirmation> _confirmClear({
    required String title,
    required String content,
    bool withFileOption = false,
  }) =>
      confirmClearDialog(
        context,
        title: title,
        content: content,
        withFileOption: withFileOption,
      );

  /// 磁盘图片缓存：主值用占用明细的统一格式，副标题保留自动清理上限。
  Widget _diskCacheTile() {
    return Consumer(
      builder: (context, ref, _) {
        final capMb = ref.watch(
          settingsProvider.select((s) => s.diskCacheMaxMb),
        );
        return FutureBuilder<int>(
          future: _diskCacheBytes,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (snapshot.hasError) {
              return ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(T.diskImageCache),
                trailing: Text(T.unknown),
              );
            }
            if (bytes == null) {
              return ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(T.diskImageCache),
                trailing: Text(T.calculating),
              );
            }
            final diskMb = (bytes / 1048576).toStringAsFixed(1);
            return ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(T.diskImageCache),
              subtitle: Text(
                T.diskCacheUsage(diskMb, capMb),
                style: const TextStyle(fontSize: 11),
              ),
              trailing: Text(formatBytes(bytes)),
            );
          },
        );
      },
    );
  }

  /// 通用占用行：失败显示「未知」，未完成显示「计算中」。
  Widget _usageTile({
    required IconData icon,
    required String title,
    required Future<int> bytes,
  }) {
    return FutureBuilder<int>(
      future: bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListTile(
            leading: Icon(icon),
            title: Text(title),
            trailing: Text(T.unknown),
          );
        }
        final value = snapshot.data;
        return ListTile(
          leading: Icon(icon),
          title: Text(title),
          trailing: Text(value == null ? T.calculating : formatBytes(value)),
        );
      },
    );
  }

  Future<void> _clearOfflineFeedCache() async {
    final confirmation = await _confirmClear(
      title: T.clearOfflineCacheTitle,
      content: T.clearOfflineCacheContent,
    );
    if (!confirmation.confirmed) return;
    await _feedCache.clear();
    if (!mounted) return;
    setState(() => _feedStats = _feedCache.statistics());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.offlineCacheCleared)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(T.dataAndStorage)),
      body: ListView(children: [
        SectionHeader(title: T.sectionCache),
        ListTile(
          leading: const Icon(Icons.storage),
          title: Text(T.cache),
          subtitle: _cacheSize == T.calculating
              ? Row(children: [
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(T.calculating,
                      style: Theme.of(context).textTheme.bodySmall),
                ])
              : Text(_cacheSize),
          trailing:
              TextButton(onPressed: _clearCache, child: Text(T.clearAction)),
        ),
        Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(settingsProvider);
            return ListTile(
              leading: const Icon(Icons.file_present_outlined),
              title: Text(T.cleanupPartials),
              subtitle: Text(T.cleanupPartialsSub),
              trailing: TextButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final removed = await ImageDownloader.cleanPartialFiles(
                    downloadPath: settings.downloadPath,
                  );
                  messenger.showSnackBar(
                    SnackBar(content: Text(T.cleanedPartials(removed))),
                  );
                },
                child: Text(T.clearAction),
              ),
            );
          },
        ),
        Consumer(
          builder: (context, ref, _) {
            final cache = PaintingBinding.instance.imageCache;
            final imgBytes = cache.currentSizeBytes;
            final mb = (imgBytes / 1048576).toStringAsFixed(1);
            return ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(T.imageCache),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(T.memoryCacheUsage(
                    mb,
                    ImageCacheManager.memoryCacheMaxImages,
                    (ImageCacheManager.memoryCacheMaxBytes / 1048576).round(),
                  )),
                  // 磁盘缓存占用移到下方「占用明细」：三项占用放在一起，
                  // 用户才能横向比较缓存 / 下载 / 数据库各占多少。
                ],
              ),
              trailing: TextButton(
                onPressed: () async {
                  cache.clear();
                  cache.clearLiveImages();
                  await clearDiskCachedImages();
                  if (!mounted) return;
                  setState(_refreshStorageBreakdown);
                },
                child: Text(T.clearAction),
              ),
            );
          },
        ),
        SectionHeader(title: T.storageBreakdown),
        _diskCacheTile(),
        Consumer(
          builder: (context, ref, _) {
            final quotaMb = ref.watch(
              settingsProvider.select((s) => s.diskCacheMaxMb),
            );
            final pinFavs = ref.watch(
              settingsProvider.select((s) => s.pinFavoriteThumbnails),
            );
            return Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: Text(T.diskCacheQuotaTitle),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final mb in kDiskCacheQuotaOptionsMb)
                          ChoiceChip(
                            label: Text(
                              mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB',
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: quotaMb == mb,
                            onSelected: (_) async {
                              await ref
                                  .read(settingsProvider.notifier)
                                  .setDiskCacheMaxMb(mb);
                              final pinned = pinFavs
                                  ? ImageCacheManager.pinnedFileNamesForUrls(
                                      ref
                                          .read(userFavoritesRepoProvider)
                                          .getAll()
                                          .map((p) => p.thumbnailUrl),
                                    )
                                  : const <String>{};
                              await ImageCacheManager.enforceLimit(
                                maxBytes: mb * 1024 * 1024,
                                pinnedFileNames: pinned,
                              );
                              if (mounted) {
                                setState(_refreshStorageBreakdown);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.push_pin_outlined),
                  title: Text(T.pinFavoriteThumbnailsTitle),
                  subtitle: Text(
                    T.pinFavoriteThumbnailsSub,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: pinFavs,
                  onChanged: (v) => ref
                      .read(settingsProvider.notifier)
                      .setPinFavoriteThumbnails(v),
                ),
              ],
            );
          },
        ),
        _usageTile(
          icon: Icons.download_outlined,
          title: T.downloadFiles,
          bytes: _downloadBytes,
        ),
        _usageTile(
          icon: Icons.storage_outlined,
          title: T.databaseSize,
          bytes: _databaseBytes,
        ),
        SectionHeader(title: T.offlineCache),
        ListTile(
          leading: const Icon(Icons.cloud_off_outlined),
          title: Text(T.offlineFeedCache),
          subtitle: Text(
            _feedStats.isEmpty
                ? T.offlineFeedCacheSub
                : '${T.offlineFeedSummary(_feedStats.feedCount, _feedStats.postCount)}\n'
                    '${T.offlineFeedCacheSub}',
            style: const TextStyle(fontSize: 11),
          ),
          isThreeLine: !_feedStats.isEmpty,
          trailing: TextButton(
            onPressed: _feedStats.isEmpty ? null : _clearOfflineFeedCache,
            child: Text(T.clearAction),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.favorite_border),
          title: Text(T.offlineFavoritesHint),
          titleTextStyle: Theme.of(context).textTheme.bodySmall,
        ),
        SectionHeader(title: T.sectionRecords),
        Consumer(
          builder: (context, ref, _) {
            final historyCount = ref.watch(userHistoryRepoProvider).count;
            final historyCap = ref.watch(
              settingsProvider.select((s) => s.historyMaxEntries),
            );
            return Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(T.browsingHistory),
                  subtitle: Text('$historyCount / $historyCap ${T.recordsUnit}'),
                  trailing: TextButton(
                    onPressed: () async {
                      final confirmation = await _confirmClear(
                        title: T.clearHistoryTitle,
                        content: T.clearHistoryContent,
                      );
                      if (!confirmation.confirmed) return;
                      if (!mounted) return;
                      await ref.read(userHistoryRepoProvider).clear();
                      if (!mounted) return;
                      ref.invalidate(userHistoryRepoProvider);
                    },
                    child: Text(T.clearAction),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.format_list_numbered_rounded),
                  title: Text(T.historyRetentionTitle),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final cap in kHistoryMaxEntriesOptions)
                          ChoiceChip(
                            label: Text(
                              '$cap',
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: historyCap == cap,
                            onSelected: (_) async {
                              await ref
                                  .read(settingsProvider.notifier)
                                  .setHistoryMaxEntries(cap);
                              await ref.read(userHistoryRepoProvider).trimTo(cap);
                              if (!mounted) return;
                              ref.invalidate(userHistoryRepoProvider);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        Consumer(
          builder: (context, ref, _) {
            final downloadCount = ref.watch(userDownloadsRepoProvider).count;
            return ListTile(
              leading: const Icon(Icons.download_outlined),
              title: Text(T.downloadHistory),
              subtitle: Text('$downloadCount ${T.recordsUnit}'),
              trailing: TextButton(
                onPressed: () async {
                  final confirmation = await _confirmClear(
                    title: T.clearDownloadHistoryTitle,
                    content: T.clearDownloadHistoryContent,
                    withFileOption: true,
                  );
                  if (!confirmation.confirmed) return;
                  if (!mounted) return;
                  await ref
                      .read(userDownloadsRepoProvider)
                      .clear(deleteLocalFiles: confirmation.deleteLocalFiles);
                  if (!mounted) return;
                  ref.invalidate(userDownloadsRepoProvider);
                  setState(_refreshStorageBreakdown);
                },
                child: Text(T.clearAction),
              ),
            );
          },
        ),
      ]),
    );
  }
}
