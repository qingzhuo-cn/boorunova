// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/data/repository/downloads/user_downloads_repo.dart';
import 'package:boorunova/foundation/util/image_downloader.dart';
import 'package:boorunova/presentation/provider/download_transfers.dart';

/// 下载记录的唯一身份：与仓库去重口径一致（站点 + 帖子 id）。
String downloadEntryKey(DownloadEntry entry) =>
    '${entry.serverId}|${entry.postId}';

/// 下载记录展示文件名：本地路径优先，文件没了则退回 URL 尾段。
String downloadEntryFileName(DownloadEntry entry) {
  final path = entry.localPath;
  final raw = path.isNotEmpty ? path : entry.imageUrl;
  final clean = raw.split('?').first.split('#').first;
  final slash = clean.lastIndexOf(RegExp(r'[/\\]'));
  final name = slash >= 0 ? clean.substring(slash + 1) : clean;
  return name.isEmpty ? entry.postId : name;
}

/// 搜索下载记录：多关键词 AND，匹配文件名、URL、帖子 id 与站点 id。
List<DownloadEntry> filterDownloadEntries(
  List<DownloadEntry> entries, {
  String query = '',
}) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return entries;
  return entries.where((entry) {
    final haystack = <String>[
      downloadEntryFileName(entry),
      entry.imageUrl,
      entry.postId,
      entry.serverId,
      entry.localPath,
    ].map((v) => v.toLowerCase()).toList();
    return tokens.every((token) => haystack.any((v) => v.contains(token)));
  }).toList(growable: false);
}

/// 失败任务按原因筛选；null 表示全部。
List<TransferItem> filterFailedTransfers(
  List<TransferItem> items, {
  DownloadFailure? failure,
}) {
  if (failure == null) return items;
  return items
      .where((item) => item.state == TransferState.failed &&
          item.failure == failure)
      .toList(growable: false);
}
