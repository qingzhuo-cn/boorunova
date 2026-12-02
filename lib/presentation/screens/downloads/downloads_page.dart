// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';
import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/data/repository/server/user_server_repo.dart';
import 'package:boorunova/foundation/network/cloudflare.dart';
import 'package:boorunova/foundation/network/download_network_policy.dart';
import 'package:boorunova/foundation/util/batch_ops.dart';
import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:boorunova/foundation/util/download_orchestrator.dart';
import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:boorunova/foundation/util/download_queue.dart';
import 'package:boorunova/foundation/util/format_bytes.dart';
import 'package:boorunova/foundation/util/image_decode.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:boorunova/presentation/provider/batch_download_control.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';
import 'package:boorunova/presentation/screens/downloads/download_filters.dart';
import 'package:boorunova/presentation/widgets/common/app_placeholders.dart';
import 'package:boorunova/presentation/widgets/common/cached_booru_image.dart';
import 'package:boorunova/presentation/widgets/common/clear_confirm_dialog.dart';
import 'package:boorunova/presentation/widgets/common/download_feedback.dart';
import 'package:boorunova/presentation/widgets/common/relative_time.dart';
import 'package:boorunova/presentation/widgets/common/selection_action_bar.dart';
import 'package:boorunova/presentation/widgets/common/selection_mode.dart';
import 'package:boorunova/presentation/widgets/media/video_viewer.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage>
    with SelectionModeMixin<DownloadsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  DownloadFailure? _failureFilter;
  List<PendingDownload> _pendingQueue = const [];
  bool _verifyingFiles = false;

  @override
  void initState() {
    super.initState();
    _loadPendingQueue();
  }

  Future<void> _loadPendingQueue() async {
    try {
      final list = await DownloadQueueStore().pending();
      if (mounted) setState(() => _pendingQueue = list);
    } catch (_) {}
  }

  Future<void> _resumePendingQueue(
    BuildContext context,
    WidgetRef ref,
    List<PendingDownload> items,
  ) async {
    if (items.isEmpty) return;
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
    BatchDownloadResult? result;
    try {
      result = await DownloadOrchestrator.runPendingItems(
        items: items,
        downloadPath: settings.downloadPath,
        concurrency: settings.downloadConcurrency,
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
      await _loadPendingQueue();
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userDownloadsRepoProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${T.downloadedCount} ${result.successCount}/${result.items.length} ${T.ofImages}',
        ),
      ),
    );
  }

  Future<void> _verifyLocalFiles(
    BuildContext context,
    WidgetRef ref,
    UserDownloadsRepo repo,
    List<DownloadEntry> entries,
  ) async {
    if (_verifyingFiles || entries.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _verifyingFiles = true);
    try {
      final missing =
          await DownloadOrchestrator.findMissingLocalEntries(entries);
      if (!mounted || !context.mounted) return;
      if (missing.isEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text(T.verifyLocalFilesAllOk)),
        );
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(T.verifyLocalFilesConfirmTitle),
          content: Text(T.verifyLocalFilesConfirmBody(missing.length)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(T.verifyLocalFilesPruneAction),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      for (final entry in missing) {
        await repo.remove(entry.postId, serverId: entry.serverId);
      }
      if (!mounted) return;
      ref.invalidate(userDownloadsRepoProvider);
      messenger.showSnackBar(
        SnackBar(content: Text(T.verifyLocalFilesClean(missing.length))),
      );
    } finally {
      if (mounted) setState(() => _verifyingFiles = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<TransferItem>>(downloadTransfersProvider, (prev, next) {
      final prevNonRunning = (prev ?? const <TransferItem>[])
          .where((t) => t.state != TransferState.running)
          .length;
      final nextNonRunning =
          next.where((t) => t.state != TransferState.running).length;
      if (prevNonRunning != nextNonRunning ||
          (prev?.length ?? 0) != next.length) {
        _loadPendingQueue();
      }
    });
    final repo = ref.watch(userDownloadsRepoProvider);
    final entries = repo.getAll();
    final transfers = ref.watch(downloadTransfersProvider);
    final running =
        transfers.where((t) => t.state == TransferState.running).toList();
    final failed =
        transfers.where((t) => t.state == TransferState.failed).toList();

    final page = DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(T.downloads),
          bottom: TabBar(
            tabs: [
              Tab(text: _tabLabel(T.transfersRunning, running.length)),
              Tab(text: _tabLabel(T.transfersDone, entries.length)),
              Tab(text: _tabLabel(T.transfersFailed, failed.length)),
            ],
          ),
          actions: [
            if (DesktopFileActions.isDesktop)
              IconButton(
                icon: const Icon(Icons.folder_open_outlined),
                tooltip: T.openDownloadFolder,
                onPressed: () async {
                  final dir = await resolveDownloadDir(
                    ref.read(settingsProvider).downloadPath,
                  );
                  await DesktopFileActions.openDirectory(dir.path);
                },
              ),
            if (transfers.any((t) => t.state != TransferState.running))
              IconButton(
                icon: const Icon(Icons.cleaning_services_outlined),
                tooltip: T.clearFinished,
                onPressed: () => ref
                    .read(downloadTransfersProvider.notifier)
                    .clearFinished(),
              ),
            if (entries.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_sweep),
                tooltip: T.clearDownloadHistory,
                onPressed: () async {
                  final confirmation = await _confirmDelete(
                    context,
                    title: T.clearDownloadHistoryTitle,
                    confirmLabel: T.clear,
                  );
                  if (!confirmation.confirmed) return;
                  await repo.clear(
                      deleteLocalFiles: confirmation.deleteLocalFiles);
                  if (!mounted) return;
                  ref.invalidate(userDownloadsRepoProvider);
                },
              ),
          ],
        ),
        body: TabBarView(children: [
          _runningBody(context, ref, running),
          _historyBody(context, ref, repo, entries),
          _failedBody(context, ref, failed),
        ]),
      ),
    );
    return PopScope(
      canPop: !selectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selectionMode) exitSelection();
      },
      child: page,
    );
  }

  /// 标签只在有内容时带数字，空标签不显示「0」。

  String _tabLabel(String base, int count) => count > 0 ? '$base $count' : base;

  /// 进行中：下载中心的核心——切到别的页面也能在这里看到实时进度、速度与持久化待续跑队列。
  Widget _runningBody(
    BuildContext context,
    WidgetRef ref,
    List<TransferItem> items,
  ) {
    final batch = ref.watch(batchDownloadControlProvider);
    final runningKeys = items.map((e) => e.key).toSet();
    final queuedOnly = _pendingQueue
        .where((p) => !runningKeys.contains(p.key))
        .toList(growable: false);
    if (items.isEmpty && !batch.active && queuedOnly.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.downloading_outlined,
          title: T.noRunningDownloads,
          hint: T.downloadsHint,
        ),
      );
    }
    final notifier = ref.read(batchDownloadControlProvider.notifier);
    final center = ref.read(downloadTransfersProvider.notifier);
    return Column(
      children: [
        if (batch.active)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
            child: Row(
              children: [
                Icon(
                  batch.paused ? Icons.pause_circle_outline : Icons.downloading,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    batch.paused
                        ? T.batchDownloadPaused
                        : T.batchDownloadRunning,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                IconButton(
                  icon: Icon(batch.paused ? Icons.play_arrow : Icons.pause),
                  tooltip: batch.paused ? T.resumeAction : T.pause,
                  onPressed: notifier.togglePause,
                ),
                IconButton(
                  icon: const Icon(Icons.cancel_outlined),
                  tooltip: T.cancel,
                  onPressed: notifier.cancel,
                ),
              ],
            ),
          ),
        if (batch.active) const Divider(height: 1),
        if (queuedOnly.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${T.pendingQueueSection} (${queuedOnly.length})',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.play_arrow, size: 16),
                  label: Text(T.resumeQueueAction,
                      style: const TextStyle(fontSize: 12)),
                  onPressed: batch.active
                      ? null
                      : () => _resumePendingQueue(context, ref, queuedOnly),
                ),
                TextButton(
                  onPressed: () async {
                    await DownloadQueueStore().clearAll();
                    await _loadPendingQueue();
                  },
                  child: Text(T.clearQueueAction,
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
        Expanded(
          child: items.isEmpty && queuedOnly.isEmpty
              ? Center(
                  child: EmptyState(
                    icon: Icons.downloading_outlined,
                    title: T.noRunningDownloads,
                    hint: T.downloadsHint,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: items.length + queuedOnly.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index < items.length) {
                      final item = items[index];
                      final percent = (item.progress * 100).round();
                      final speedText = item.bytesPerSecond >= 1024
                          ? '${formatBytes(item.bytesPerSecond.round())}/s'
                          : null;
                      final bytesText = item.receivedBytes > 0
                          ? item.totalBytes != null && item.totalBytes! > 0
                              ? '${formatBytes(item.receivedBytes)} / ${formatBytes(item.totalBytes!)}'
                              : formatBytes(item.receivedBytes)
                          : null;
                      final meta = [
                        if (bytesText != null) bytesText,
                        if (speedText != null) speedText,
                      ].join(' · ');
                      return ListTile(
                        dense: true,
                        leading: SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: Text('$percent%',
                                style: const TextStyle(fontSize: 11)),
                          ),
                        ),
                        title: Text(
                          _fileNameOfUrl(item.url),
                          style: const TextStyle(fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LinearProgressIndicator(
                                value: item.progress > 0 ? item.progress : null,
                              ),
                              if (meta.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(meta,
                                    style: const TextStyle(fontSize: 10)),
                              ],
                            ],
                          ),
                        ),
                        trailing: center.canCancel(item.key)
                            ? IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                tooltip: T.cancelItemTooltip,
                                onPressed: () => center.cancelItem(item.key),
                              )
                            : null,
                      );
                    }
                    final pending = queuedOnly[index - items.length];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.schedule_outlined, size: 20),
                      title: Text(
                        _fileNameOfUrl(pending.url),
                        style: const TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        formatRelativeTime(pending.addedAt),
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: T.deleteAction,
                        onPressed: () async {
                          await DownloadQueueStore().removeKey(pending.key);
                          await _loadPendingQueue();
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 失败：给原因 + 单条重试 + 全部重试。
  Widget _failedBody(
    BuildContext context,
    WidgetRef ref,
    List<TransferItem> items,
  ) {
    if (items.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.task_alt,
          title: T.noFailedDownloads,
          hint: T.noFailedDownloadsHint,
        ),
      );
    }
    final failures = items
        .map((item) => item.failure)
        .whereType<DownloadFailure>()
        .toSet()
        .toList(growable: false);
    final shown = filterFailedTransfers(items, failure: _failureFilter);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  T.noFailedDownloadsHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(T.retryAll),
                onPressed:
                    shown.isEmpty ? null : () => _retryAll(context, ref, shown),
              ),
            ],
          ),
        ),
        if (failures.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(T.all, style: const TextStyle(fontSize: 12)),
                    selected: _failureFilter == null,
                    onSelected: (_) => setState(() => _failureFilter = null),
                  ),
                ),
                for (final failure in failures)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        downloadResultMessage(
                          DownloadResult(success: false, failure: failure),
                        ),
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _failureFilter == failure,
                      onSelected: (_) =>
                          setState(() => _failureFilter = failure),
                    ),
                  ),
              ],
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: EmptyState(
                    icon: Icons.filter_alt_off_outlined,
                    title: T.noDownloadForFilter,
                    action: TextButton(
                      onPressed: () => setState(() => _failureFilter = null),
                      child: Text(T.clearFilters),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = shown[index];
                    final reason = downloadResultMessage(
                      DownloadResult(success: false, failure: item.failure),
                    );
                    return ListTile(
                      dense: true,
                      onTap: () => _showFailureDetail(context, ref, item),
                      leading: Icon(Icons.error_outline,
                          size: 20, color: Theme.of(context).colorScheme.error),
                      title: Text(
                        _fileNameOfUrl(item.url),
                        style: const TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle:
                          Text(reason, style: const TextStyle(fontSize: 11)),
                      trailing: IconButton(
                        icon: const Icon(Icons.refresh, size: 18),
                        tooltip: T.retry,
                        onPressed: () => _retry(context, ref, item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 失败条目的快速诊断：查看原始 URL 与原因，可复制/直接重试。
  Future<void> _showFailureDetail(
    BuildContext context,
    WidgetRef ref,
    TransferItem item,
  ) async {
    final reason = downloadResultMessage(
      DownloadResult(success: false, failure: item.failure),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_fileNameOfUrl(item.url),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(reason),
              const SizedBox(height: 10),
              SelectableText(item.url, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: item.url));
              Navigator.of(ctx).pop();
            },
            child: Text(T.copyAction),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _retry(context, ref, item);
            },
            child: Text(T.retry),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(T.actionClose),
          ),
        ],
      ),
    );
  }

  /// 已完成：下载历史，支持搜索与多选删除。
  Widget _historyBody(
    BuildContext context,
    WidgetRef ref,
    UserDownloadsRepo repo,
    List<DownloadEntry> entries,
  ) {
    if (entries.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.download_outlined,
          title: T.noDownloadsYet,
          hint: T.downloadsHint,
        ),
      );
    }
    final shown = filterDownloadEntries(entries, query: _query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: T.searchDownloadRecords,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: InputBorder.none,
                  ),
                  onChanged: (value) => setState(() {
                    _query = value;
                    final next = filterDownloadEntries(entries, query: value);
                    selectedKeys.removeWhere(
                      (key) => !next.any((e) => downloadEntryKey(e) == key),
                    );
                  }),
                ),
              ),
              IconButton(
                icon: _verifyingFiles
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined),
                tooltip: T.verifyLocalFiles,
                onPressed: _verifyingFiles
                    ? null
                    : () => _verifyLocalFiles(context, ref, repo, entries),
              ),
              IconButton(
                icon: Icon(selectionMode ? Icons.close : Icons.checklist),
                tooltip: selectionMode ? T.cancel : T.actionSelect,
                onPressed: selectionMode
                    ? exitSelection
                    : () => setState(() => selectionMode = true),
              ),
            ],
          ),
        ),
        if (selectionMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                SelectionCountTitle(count: selectedKeys.length),
                const Spacer(),
                SelectionActionBar(
                  onSelectAll: () => selectAllKeys(shown.map(downloadEntryKey)),
                  onClose: exitSelection,
                  actions: [
                    SelectionActionButton(
                      icon: Icons.delete_outline,
                      tooltip: T.deleteSelected,
                      onPressed: selectedKeys.isEmpty
                          ? null
                          : () => _deleteSelected(context, ref, repo, shown),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: T.noDownloadMatch,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = shown[index];
                    final selected =
                        selectedKeys.contains(downloadEntryKey(entry));
                    return ListTile(
                      selected: selected,
                      selectedTileColor:
                          Theme.of(context).colorScheme.secondaryContainer,
                      // 单击预览；多选模式下单击切换勾选。长按直接进入多选。
                      onTap: selectionMode
                          ? () => toggleSelection(downloadEntryKey(entry))
                          : () => _preview(context, entry),
                      onLongPress: () =>
                          enterSelection(downloadEntryKey(entry)),
                      leading: selectionMode
                          ? Checkbox(
                              value: selected,
                              onChanged: (_) =>
                                  toggleSelection(downloadEntryKey(entry)),
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: _entryThumbnail(context, entry),
                            ),
                      title: Text(
                        _fileNameOf(entry),
                        style: const TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        entry.sizeBytes == null
                            ? formatRelativeTime(entry.downloadedAt)
                            : '${formatRelativeTime(entry.downloadedAt)} · '
                                '${formatBytes(entry.sizeBytes!)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: selectionMode
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (DesktopFileActions.isDesktop)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.folder_outlined,
                                      size: 18,
                                    ),
                                    tooltip: T.revealInFolder,
                                    onPressed: () =>
                                        DesktopFileActions.revealInFileManager(
                                      entry.localPath,
                                    ),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.open_in_new, size: 18),
                                  tooltip: T.openFile,
                                  onPressed: () =>
                                      _openExternally(context, entry),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.share_outlined,
                                      size: 18),
                                  tooltip: T.share,
                                  onPressed: () => _share(context, entry),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
                                  tooltip: T.deleteAction,
                                  onPressed: () =>
                                      _remove(context, ref, repo, entry),
                                ),
                              ],
                            ),
                      dense: true,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _deleteSelected(
    BuildContext context,
    WidgetRef ref,
    UserDownloadsRepo repo,
    List<DownloadEntry> shown,
  ) async {
    final selected = shown
        .where((e) => selectedKeys.contains(downloadEntryKey(e)))
        .toList(growable: false);
    if (selected.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final confirmation = await _confirmDelete(
      context,
      title: T.deleteSelected,
      confirmLabel: T.deleteAction,
    );
    if (!confirmation.confirmed) return;
    for (final entry in selected) {
      await repo.remove(
        entry.postId,
        serverId: entry.serverId,
        deleteLocalFile: confirmation.deleteLocalFiles,
      );
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userDownloadsRepoProvider);
    exitSelection();
    messenger.showSnackBar(
      SnackBar(content: Text(T.removedFromDownloads)),
    );
  }

  /// 重试一条失败任务。失败条目里存的 URL 就是当初解析后的媒体地址，
  /// 直接走统一下载编排器重下并完整保留模板与侧车设置。
  Future<DownloadResult> _retryOne(WidgetRef ref, TransferItem item) async {
    final settings = ref.read(settingsProvider);
    final prefs = ref.read(userServerRepoProvider).preferencesOf(item.serverId);
    final result = await DownloadOrchestrator.downloadItem(
      url: item.url,
      postId: item.postId,
      serverId: item.serverId,
      headers: item.headers,
      downloadPath: settings.downloadPath,
      downloadSubdir: prefs.downloadSubdir,
      filenameTemplate: item.filenameTemplate.isNotEmpty
          ? item.filenameTemplate
          : settings.downloadFilenameTemplate,
      tagSidecar: item.tagSidecar != 'none'
          ? item.tagSidecar
          : settings.downloadTagSidecar,
      templateContext: item.templateContext,
    );
    if (result.success) {
      try {
        await DownloadQueueStore().remove(url: item.url, postId: item.postId);
        await _loadPendingQueue();
      } catch (_) {}
    }
    return result;
  }

  Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    TransferItem item,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await _retryOne(ref, item);
    if (!mounted || !context.mounted) return;
    ref.invalidate(userDownloadsRepoProvider);
    messenger.showSnackBar(
      SnackBar(content: Text(downloadResultMessage(result))),
    );
  }

  /// 全部重试：串行执行并汇总一条提示，避免 N 条 SnackBar 排队。
  Future<void> _retryAll(
    BuildContext context,
    WidgetRef ref,
    List<TransferItem> items,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var ok = 0;
    for (final item in items) {
      final result = await _retryOne(ref, item);
      if (result.success) ok++;
    }
    if (!mounted || !context.mounted) return;
    ref.invalidate(userDownloadsRepoProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('${T.downloadedCount} $ok/${items.length}')),
    );
  }

  /// 失败条目只存了 URL：文件名取 URL 尾段给用户辨认。
  String _fileNameOfUrl(String url) {
    final clean = url.split('?').first;
    final slash = clean.lastIndexOf('/');
    return slash >= 0 ? clean.substring(slash + 1) : clean;
  }

  /// 删除下载记录前的确认，顺带让用户决定是否清理本机文件。
  ///
  /// 删除确认：走全应用统一的 [confirmClearDialog]（带「同时删除本机文件」
  /// 勾选项）。
  ///
  /// 修复前 remove/clear 只删记录：记录指向的本机文件（下载目录里那一份）
  /// 永远留在磁盘上成为孤儿文件，而 UI 连一个清理入口都没给。这里删的只是
  /// app 下载目录里的文件；Gal 写进系统相册的那份没有被、也没有能力在这里
  /// 删除——文案里已写明「相册里的文件不会被删除」。
  Future<ClearConfirmation> _confirmDelete(
    BuildContext context, {
    required String title,
    required String confirmLabel,
  }) =>
      confirmClearDialog(
        context,
        title: title,
        content: T.clearDownloadHistoryContent,
        confirmLabel: confirmLabel,
        withFileOption: true,
      );

  /// 优先展示落盘后的真实文件名；文件已被系统清理时退回 URL 尾段。
  String _fileNameOf(DownloadEntry entry) => downloadEntryFileName(entry);

  /// 预览下载记录。落盘文件优先；文件已被系统清理时退回远端图，
  /// 而不是弹一个坏掉的空框。
  ///
  /// 文件探测放在 showDialog 之前，弹窗本身不再跨 async 边界使用 context。
  Future<void> _preview(BuildContext context, DownloadEntry entry) async {
    var useLocal = false;
    final path = entry.localPath;
    if (path.isNotEmpty) {
      // ignore: avoid_slow_async_io
      useLocal = await File(path).exists();
    }
    if (!context.mounted) return;
    final isVideo = isVideoFile(path) || isVideoFile(entry.imageUrl);
    if (isVideo) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: MediaQuery.sizeOf(ctx).width,
            height: MediaQuery.sizeOf(ctx).height * 0.65,
            child: Stack(
              children: [
                useLocal
                    ? VideoViewer.file(filePath: path)
                    : VideoViewer(
                        url: entry.imageUrl,
                        headers: cloudflareHeadersForUrl(entry.imageUrl),
                      ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close),
                    tooltip: T.actionClose,
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    // 原图动辄 6000×5000——不设 cacheWidth 就按原始像素解码（ARGB 约 120MB），
    // 低内存设备点开预览直接 OOM。预览按屏幕宽度 2 倍解码足够看清，再放大
    // 交给 InteractiveViewer。瀑布流早已这么做（timeline 的 decodeWidth），
    // 这里此前漏了。
    final decodeWidth = imageDecodeWidth(
      logicalWidth: MediaQuery.sizeOf(context).width,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      scale: 2,
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: InteractiveViewer(
          maxScale: 4,
          child: useLocal
              ? Image.file(
                  File(path),
                  cacheWidth: decodeWidth,
                  errorBuilder: (_, __, ___) => const _PreviewFallback(),
                )
              : CachedBooruImage(
                  url: entry.imageUrl,
                  cacheWidth: decodeWidth,
                  fit: BoxFit.contain,
                  errorBuilder: (_) => const _PreviewFallback(),
                ),
        ),
      ),
    );
  }

  void _share(BuildContext context, DownloadEntry entry) {
    final file = File(entry.localPath);
    if (entry.localPath.isNotEmpty && file.existsSync()) {
      Share.shareXFiles(
        [XFile(entry.localPath)],
        text: entry.imageUrl,
      );
      return;
    }
    Share.share(entry.imageUrl);
  }

  /// 优先用本地落盘文件绘制缩略图（离线可用、不重复耗流量）；视频项显示视频图标。
  Widget _entryThumbnail(BuildContext context, DownloadEntry entry) {
    final fallback = Container(
      width: 48,
      height: 48,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.broken_image, size: 24),
    );
    if (isVideoFile(entry.localPath) || isVideoFile(entry.imageUrl)) {
      return Container(
        width: 48,
        height: 48,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.videocam_outlined, size: 24),
      );
    }
    final decodeWidth = imageDecodeWidth(
      logicalWidth: 48,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    final path = entry.localPath;
    if (path.isNotEmpty) {
      return Image.file(
        File(path),
        width: 48,
        height: 48,
        cacheWidth: decodeWidth,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => CachedBooruImage(
          url: entry.imageUrl,
          width: 48,
          height: 48,
          cacheWidth: decodeWidth,
          fit: BoxFit.cover,
          errorBuilder: (_) => fallback,
        ),
      );
    }
    return CachedBooruImage(
      url: entry.imageUrl,
      width: 48,
      height: 48,
      cacheWidth: decodeWidth,
      fit: BoxFit.cover,
      errorBuilder: (_) => fallback,
    );
  }

  /// 用系统其他应用打开本地文件。走 share 而不是 url_launcher：
  /// Android 上 file: URI 需要 FileProvider 授权才能被第三方应用接收，
  /// 直接 launch 会静默失败；分享面板有系统兜底，成功率更高。
  void _openExternally(BuildContext context, DownloadEntry entry) {
    final path = entry.localPath;
    if (path.isNotEmpty && File(path).existsSync()) {
      Share.shareXFiles([XFile(path)], text: entry.imageUrl);
      return;
    }
    Share.share(entry.imageUrl);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref,
      UserDownloadsRepo repo, DownloadEntry entry) async {
    // messenger 在任何 await 之前取好，后面不再碰 context。
    final messenger = ScaffoldMessenger.of(context);
    final confirmation = await _confirmDelete(
      context,
      title: T.deleteAction,
      confirmLabel: T.deleteAction,
    );
    if (!confirmation.confirmed) return;
    await repo.remove(entry.postId,
        serverId: entry.serverId,
        deleteLocalFile: confirmation.deleteLocalFiles);
    if (!mounted) return;
    ref.invalidate(userDownloadsRepoProvider);
    messenger.showSnackBar(
      SnackBar(content: Text(T.removedFromDownloads)),
    );
  }
}

/// 预览失败占位：本地文件和远端图都可能已经不可用。
class _PreviewFallback extends StatelessWidget {
  const _PreviewFallback();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, size: 48),
          const SizedBox(height: 12),
          Text(
            T.fileUnavailable,
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
