// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/entitlement/entitlement_gate.dart';
import 'package:boorunova/foundation/network/download_network_policy.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/download_orchestrator.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:boorunova/presentation/provider/booru/media_repository.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/media_actions.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 从任意列表页发起一批下载：收藏页、图集详情等共用。
///
/// 统一处理 Wi-Fi 策略、每条按自己站点画质解析、批量控制中心暂停/取消、
/// 权限/挂起/限流提示，避免每个页面各写一份。
Future<void> downloadPostsBatch({
  required BuildContext context,
  required WidgetRef ref,
  required List<PostSummary> posts,
}) async {
  if (posts.isEmpty) return;
  final hasVideoOrGif = posts.any(
    (p) =>
        isVideoPost(p) ||
        const <String>{'gif', 'zip', 'mp4', 'webm'}
            .contains(p.fileExt?.toLowerCase()),
  );
  if (!await EntitlementGate.checkBatchDownload(
    context,
    itemCount: posts.length,
    hasVideoOrGif: hasVideoOrGif,
  )) {
    return;
  }
  if (!context.mounted) return;
  if (ref.read(batchDownloadControlProvider).active) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.batchDownloadRunning)),
    );
    return;
  }
  if (!await DownloadNetworkPolicy.allowsDownload()) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(T.downloadWifiOnly)),
    );
    return;
  }
  final settings = ref.read(settingsProvider);
  final serverRepo = ref.read(userServerRepoProvider);
  final batchNotifier = ref.read(batchDownloadControlProvider.notifier);
  final token = CancelToken();
  final control = BatchControl();
  batchNotifier.begin(control: control, cancelToken: token);

  final urls = <String>[];
  final requestHeaders = <Map<String, String>>[];
  final repositories = <String, BooruRepository?>{};
  BatchDownloadResult? result;
  try {
    for (final post in posts) {
      if (token.isCancelled || control.isCancelled) break;
      final repository = repositories.putIfAbsent(
        post.serverId,
        () => ref.read(mediaRepositoryProvider(post.serverId)),
      );
      urls.add(await resolveDownloadUrl(
        post,
        repository,
        preferSample: downloadQualityFor(
              settings,
              serverRepo.preferencesOf(post.serverId),
            ) ==
            'sample',
      ));
      requestHeaders.add(mediaRequestHeaders(post, repository, urls.last));
    }
    if (urls.isEmpty || token.isCancelled || control.isCancelled) return;
    final ids = [for (var i = 0; i < urls.length; i++) posts[i].id];
    final namespaces = [
      for (var i = 0; i < urls.length; i++) posts[i].serverId
    ];
    final pendingItems = [
      for (var i = 0; i < urls.length; i++)
        PendingDownload(
          url: urls[i],
          postId: ids[i],
          namespace: namespaces[i],
          addedAt: DateTime.now(),
          headers: requestHeaders[i],
          filenameTemplate: settings.downloadFilenameTemplate,
          tagSidecar: settings.downloadTagSidecar,
          templateContextJson: downloadTemplateContextFor(
            posts[i],
            siteName: serverRepo.getById(posts[i].serverId)?.name ?? '',
          ).toJson(),
        ),
    ];
    try {
      await DownloadQueueStore().add(pendingItems);
    } catch (_) {}

    result = await DownloadOrchestrator.runPendingItems(
      items: pendingItems,
      downloadPath: settings.downloadPath,
      concurrency: EntitlementGate.effectiveBatchThreads(
        settings.downloadConcurrency,
      ),
      serverRepo: serverRepo,
      defaultFilenameTemplate: settings.downloadFilenameTemplate,
      defaultTagSidecar: settings.downloadTagSidecar,
      cancelToken: token,
      control: control,
      onRetryWait: (retryIn) {
        if (context.mounted) showRateLimitNotice(context, retryIn);
      },
    );
  } finally {
    batchNotifier.clearIf(token);
  }
  if (!context.mounted) return;
  final permissionDenied = result.successCount == 0 &&
      result.items.any((i) => i.error == kGalleryPermissionDenied);
  final stalled = result.successCount == 0 &&
      result.items.any((i) => i.error == kDownloadStalled);
  final summary = permissionDenied
      ? T.galleryPermissionDenied
      : stalled
          ? T.downloadStalled
          : '${T.downloadedCount} ${result.successCount}/'
              '${result.items.length} ${T.ofImages}';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        control.isCancelled ? '${T.downloadCancelled}：$summary' : summary,
      ),
      duration: const Duration(seconds: 3),
    ),
  );
}
