// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c)2026 BooruNova contributors

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final poolProgressRepoProvider = Provider<PoolProgressRepo>((ref) {
  return PoolProgressRepo();
});

///图集的阅读位置。
///
///身份是 `(serverId, poolId)`：pool id在不同站点会撞号，只按 poolId记会把 A站的进度套到 B站。
class PoolProgress {
  const PoolProgress({
    required this.poolId,
    required this.serverId,
    required this.postId,
    required this.index,
    required this.updatedAt,
  });

  final String poolId;
  final String serverId;

  ///最近打开的那张图（用于在已加载列表里精确回到原位）。
  final String postId;

  ///从0开始的序号（列表里的下标）。
  final int index;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'poolId': poolId,
        'serverId': serverId,
        'postId': postId,
        'index': index,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static PoolProgress? fromJson(Map<String, dynamic> json) {
    final poolId = json['poolId']?.toString() ?? '';
    if (poolId.isEmpty) return null;
    final rawIndex = json['index'];
    final index = rawIndex is num
        ? rawIndex.toInt()
        : int.tryParse(rawIndex?.toString() ?? '') ??
            (throw const FormatException('invalid pool index'));
    final at = DateTime.tryParse(json['updatedAt']?.toString() ?? '');
    return PoolProgress(
      poolId: poolId,
      serverId: json['serverId']?.toString() ?? '',
      postId: json['postId']?.toString() ?? '',
      index: index < 0 ? 0 : index,
      updatedAt: at ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class PoolProgressRepo {
  static const String _key = 'pool_progress';
  static const int maxEntries = 100;

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  static Iterable<PoolProgress> _decode(
    Iterable<Map<String, dynamic>> rows,
  ) sync* {
    for (final row in rows) {
      try {
        final entry = PoolProgress.fromJson(row);
        if (entry != null) yield entry;
      } catch (_) {
        //单条类型漂移不影响其他进度或整份备份。
      }
    }
  }

  List<PoolProgress> getAll() => _decode(_store.read()).toList();

  Future<void> replaceAll(List<PoolProgress> entries) =>
      _store.write(entries.take(maxEntries).map((e) => e.toJson()).toList());

  ///在存储队列内读取最新值并合并，避免导入覆盖排队中的新进度。
  Future<void> mergeAll(
    List<PoolProgress> Function(List<PoolProgress> current) merge,
  ) =>
      _store.update((rows) {
        final current = _decode(rows).toList();
        return merge(current).take(maxEntries).map((e) => e.toJson()).toList();
      });

  PoolProgress? find({required String poolId, required String serverId}) {
    for (final entry in _decode(_store.read())) {
      if (entry.poolId == poolId && entry.serverId == serverId) return entry;
    }
    return null;
  }

  Future<void> save(PoolProgress progress) => _store.update((items) {
        final next = items
            .where((m) => !(m['poolId']?.toString() == progress.poolId &&
                (m['serverId']?.toString() ?? '') == progress.serverId))
            .toList()
          ..insert(0, progress.toJson());
        if (next.length > maxEntries) {
          next.removeRange(maxEntries, next.length);
        }
        return next;
      });

  Future<void> remove({required String poolId, required String serverId}) =>
      _store.update((items) => items
          .where((m) => !(m['poolId']?.toString() == poolId &&
              (m['serverId']?.toString() ?? '') == serverId))
          .toList());
}
