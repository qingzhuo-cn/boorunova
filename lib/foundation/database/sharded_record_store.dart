// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';
import 'dart:convert';

import 'package:boorunova/foundation/database/json_store.dart';
import 'package:boorunova/foundation/util/json_safe.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

/// 分片记录存储：每条记录使用独立 Hive 键（`item:<key>`），另存 `__order__` 顺序索引。
///
/// 相比 `JsonListStore` 每次增删都整表 `jsonEncode` 覆盖单键：
/// - 单条收藏/历史增删只写一条记录键 + 轻量 key 列表，大幅降低大库写放大；
/// - 首次使用自动从旧 `JsonListStore(legacyBox, legacyKey)` 迁移，并在确认
///   `__migrated_v2__ = true` 落盘后再清理旧单键，防止中途断电丢数据。
class ShardedRecordStore {
  ShardedRecordStore({
    required this.shardBox,
    required this.legacyBox,
    required this.legacyKey,
    required this.keyOf,
  });

  static const String orderKey = '__order__';
  static const String migratedKey = '__migrated_v2__';
  static const String itemPrefix = 'item:';

  final Box shardBox;
  final Box legacyBox;
  final String legacyKey;
  final String Function(Map<String, dynamic> item) keyOf;

  static final Map<String, Future<void>> _tail = <String, Future<void>>{};

  String get _queueKey => '${shardBox.name}:$legacyKey';

  bool get isMigrated => shardBox.get(migratedKey) == true;

  static String itemKey(String id) => '$itemPrefix$id';

  Future<void> _enqueue(Future<void> Function() op) {
    final previous = _tail[_queueKey] ?? Future<void>.value();
    final next = previous.then((_) => op());
    _tail[_queueKey] = next.catchError((_) {});
    return next;
  }

  /// 同步读取全部记录（按顺序）。未迁移前直接兼容读取旧 `JsonListStore`，
  /// 保证启动首帧同步可用且零数据丢失。
  List<Map<String, dynamic>> readAll() {
    if (!isMigrated) {
      return JsonListStore(legacyBox, legacyKey).read();
    }
    final rawOrder = shardBox.get(orderKey);
    if (rawOrder is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final entry in rawOrder) {
      final k = entry?.toString() ?? '';
      if (k.isEmpty) continue;
      final decoded = _readItem(k);
      if (decoded != null) out.add(decoded);
    }
    return out;
  }

  Map<String, dynamic>? _readItem(String id) {
    final raw = asStringOrNull(shardBox.get(itemKey(id)));
    if (raw == null || raw.isEmpty) return null;
    try {
      return asStringMap(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  List<String> _readOrder() {
    final raw = shardBox.get(orderKey);
    if (raw is! List) return <String>[];
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  /// 幂等迁移：把旧 `JsonListStore` 的全量条目原子写入分片 box，再置哨兵位。
  Future<void> migrateIfNeeded() => _enqueue(_migrateLocked);

  Future<void> _migrateLocked() async {
    if (isMigrated) return;
    final legacyStore = JsonListStore(legacyBox, legacyKey);
    final legacyItems = legacyStore.read();
    await _writeAllLocked(legacyItems);
    // 只有分片与 __migrated_v2__ 都成功落盘后才删除旧大键，避免写一半断电丢数据。
    if (!legacyStore.corrupted && legacyBox.containsKey(legacyKey)) {
      await legacyBox.delete(legacyKey);
    }
  }

  Future<void> _writeAllLocked(List<Map<String, dynamic>> items) async {
    final seen = <String>{};
    final order = <String>[];
    final batch = <String, dynamic>{};

    for (final item in items) {
      final k = keyOf(item);
      if (k.isEmpty || !seen.add(k)) continue;
      order.add(k);
      batch[itemKey(k)] = jsonEncode(item);
    }

    // 删除不再存在的旧分片键，避免残留孤儿记录膨胀磁盘。
    final staleKeys = <dynamic>[];
    for (final existing in shardBox.keys) {
      final s = existing.toString();
      if (s.startsWith(itemPrefix)) {
        final id = s.substring(itemPrefix.length);
        if (!seen.contains(id)) staleKeys.add(existing);
      }
    }
    if (staleKeys.isNotEmpty) {
      await shardBox.deleteAll(staleKeys);
    }
    if (batch.isNotEmpty) {
      await shardBox.putAll(batch);
    }
    await shardBox.put(orderKey, order);
    await shardBox.put(migratedKey, true);
  }

  /// 头插或置顶单条记录，并按可选 [maxEntries] 裁剪尾部旧记录。
  Future<List<Map<String, dynamic>>> upsertFront(
    Map<String, dynamic> item, {
    int? maxEntries,
  }) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _migrateLocked();
      final k = keyOf(item);
      if (k.isEmpty) {
        result = readAll();
        return;
      }
      final order = _readOrder()..remove(k);
      order.insert(0, k);

      final removedKeys = <String>[];
      if (maxEntries != null && maxEntries > 0 && order.length > maxEntries) {
        for (var i = maxEntries; i < order.length; i++) {
          removedKeys.add(itemKey(order[i]));
        }
        order.removeRange(maxEntries, order.length);
      }

      await shardBox.put(itemKey(k), jsonEncode(item));
      if (removedKeys.isNotEmpty) {
        await shardBox.deleteAll(removedKeys);
      }
      await shardBox.put(orderKey, order);
      result = readAll();
    }).then((_) => result);
  }

  /// 若 [item] 已存在则移除，否则头插；返回最新完整列表。
  Future<List<Map<String, dynamic>>> toggleFront(Map<String, dynamic> item) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _migrateLocked();
      final k = keyOf(item);
      if (k.isEmpty) {
        result = readAll();
        return;
      }
      final order = _readOrder();
      if (order.contains(k)) {
        order.remove(k);
        await shardBox.delete(itemKey(k));
      } else {
        order.insert(0, k);
        await shardBox.put(itemKey(k), jsonEncode(item));
      }
      await shardBox.put(orderKey, order);
      result = readAll();
    }).then((_) => result);
  }

  /// 批量删除指定键。
  Future<List<Map<String, dynamic>>> removeKeys(Set<String> keys) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _migrateLocked();
      if (keys.isEmpty) {
        result = readAll();
        return;
      }
      final order = _readOrder()..removeWhere(keys.contains);
      await shardBox.deleteAll(keys.map(itemKey));
      await shardBox.put(orderKey, order);
      result = readAll();
    }).then((_) => result);
  }

  /// 按条件删除（例如历史记录不传 serverId 时删掉所有站点的同 postId）。
  Future<List<Map<String, dynamic>>> removeWhere(
    bool Function(Map<String, dynamic> item) predicate,
  ) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _migrateLocked();
      final current = readAll();
      final toDelete = <String>{};
      final kept = <Map<String, dynamic>>[];
      for (final item in current) {
        if (predicate(item)) {
          toDelete.add(keyOf(item));
        } else {
          kept.add(item);
        }
      }
      if (toDelete.isNotEmpty) {
        final order = _readOrder()..removeWhere(toDelete.contains);
        await shardBox.deleteAll(toDelete.map(itemKey));
        await shardBox.put(orderKey, order);
      }
      result = kept;
    }).then((_) => result);
  }

  /// 全量覆盖（导入 / 恢复备份用）。
  Future<List<Map<String, dynamic>>> replaceAll(
    List<Map<String, dynamic>> items,
  ) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _writeAllLocked(items);
      if (legacyBox.containsKey(legacyKey)) {
        await legacyBox.delete(legacyKey);
      }
      result = readAll();
    }).then((_) => result);
  }

  /// 裁剪到 [maxEntries] 条，供用户调低历史上限时调用。
  Future<List<Map<String, dynamic>>> trimTo(int maxEntries) {
    late List<Map<String, dynamic>> result;
    return _enqueue(() async {
      await _migrateLocked();
      final order = _readOrder();
      if (maxEntries >= 0 && order.length > maxEntries) {
        final removed = order.sublist(maxEntries).map(itemKey).toList();
        order.removeRange(maxEntries, order.length);
        await shardBox.deleteAll(removed);
        await shardBox.put(orderKey, order);
      }
      result = readAll();
    }).then((_) => result);
  }

  /// 清空全部分片与旧键。
  Future<void> clear() => _enqueue(() async {
        await shardBox.clear();
        await shardBox.put(orderKey, const <String>[]);
        await shardBox.put(migratedKey, true);
        await JsonListStore(legacyBox, legacyKey).clear();
      });

  @visibleForTesting
  static void resetForTest() {
    _tail.clear();
  }
}
