// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:dio/dio.dart';

/// 统一下载编排器：
/// 让首页批量下载、重启队列续跑与下载页失败重试全部走同一套口径，
/// 完整保留自定义文件名模板（`filenameTemplate`）、标签侧车（`tagSidecar`）、
/// 模板上下文（`DownloadTemplateContext`）与站点子目录。
class DownloadOrchestrator {
  DownloadOrchestrator._();

  /// 单条重试/下载：优先使用条目自带的模板与侧车，缺省时回退全局设置。
  static Future<DownloadResult> downloadItem({
    required String url,
    required String postId,
    required String serverId,
    Map<String, String> headers = const {},
    String downloadPath = '',
    String downloadSubdir = '',
    String filenameTemplate = '',
    String tagSidecar = 'none',
    DownloadTemplateContext? templateContext,
    CancelToken? cancelToken,
    Dio? dio,
    void Function(Duration retryIn)? onRetryWait,
  }) {
    return ImageDownloader.downloadImage(
      url,
      postId: postId.isEmpty ? null : postId,
      namespace: serverId,
      headers: {...headers, ...?cloudflareHeadersForUrl(url)},
      downloadPath: downloadPath,
      downloadSubdir: downloadSubdir,
      filenameTemplate: filenameTemplate,
      tagSidecar: tagSidecar,
      templateContext: templateContext,
      cancelToken: cancelToken,
      dio: dio,
      onRetryWait: onRetryWait,
    );
  }

  /// 批量运行一组 [PendingDownload]（用于首页批下、收藏/历史/探索批下与队列续跑）。
  ///
  /// 成功的条目会自动从 [DownloadQueueStore] 出队；失败或取消的留在队列中供后续续跑。
  static Future<BatchDownloadResult> runPendingItems({
    required List<PendingDownload> items,
    required String downloadPath,
    required int concurrency,
    required UserServerRepo serverRepo,
    String defaultFilenameTemplate = '',
    String defaultTagSidecar = 'none',
    CancelToken? cancelToken,
    BatchControl? control,
    void Function(int done, int total)? onItemProgress,
    void Function(Duration retryIn)? onRetryWait,
    DownloadQueueStore? queueStore,
  }) async {
    if (items.isEmpty) {
      return const BatchDownloadResult(
        items: [],
        successCount: 0,
        failCount: 0,
      );
    }
    final urls = [for (final i in items) i.url];
    final ids = [for (final i in items) i.postId];
    final namespaces = [for (final i in items) i.namespace];

    final result = await BatchOps.downloadAll(
      urls,
      ids,
      namespaces: namespaces,
      headersFor: (index) => {
        ...items[index].headers,
        ...?cloudflareHeadersForUrl(urls[index]),
      },
      downloadPath: downloadPath,
      concurrency: concurrency,
      subdirFor: (serverId) => serverRepo.preferencesOf(serverId).downloadSubdir,
      filenameTemplate: defaultFilenameTemplate,
      tagSidecar: defaultTagSidecar,
      filenameTemplateFor: (index) {
        final tpl = items[index].filenameTemplate;
        return tpl.isNotEmpty ? tpl : defaultFilenameTemplate;
      },
      tagSidecarFor: (index) {
        final sidecar = items[index].tagSidecar;
        return sidecar != 'none' ? sidecar : defaultTagSidecar;
      },
      templateContextFor: (index) => items[index].templateContext,
      cancelToken: cancelToken,
      control: control,
      onItemProgress: onItemProgress,
      onRetryWait: onRetryWait,
    );

    final store = queueStore ?? DownloadQueueStore();
    try {
      final completed = [
        for (final item in result.items.where((i) => i.success))
          PendingDownload(
            url: item.url,
            postId: item.postId ?? '',
            namespace: '',
            addedAt: DateTime.fromMillisecondsSinceEpoch(0),
          ),
      ];
      if (completed.isNotEmpty) {
        await store.removeAll(completed);
      }
    } catch (_) {}

    return result;
  }

  /// 分块异步扫描本地下载文件，找出文件已被外部删除的记录（每块主动让出事件循环，不阻塞渲染）。
  static Future<List<DownloadEntry>> findMissingLocalEntries(
    List<DownloadEntry> entries, {
    int chunkSize = 32,
  }) async {
    final missing = <DownloadEntry>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      var exists = false;
      if (entry.localPath.isNotEmpty) {
        try {
          // ignore: avoid_slow_async_io
          exists = await File(entry.localPath).exists();
        } catch (_) {
          exists = false;
        }
      }
      if (!exists) missing.add(entry);
      if ((i + 1) % chunkSize == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    return missing;
  }
}
