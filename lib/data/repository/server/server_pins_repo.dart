// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final serverPinsRepoProvider = Provider<ServerPinsRepo>((ref) {
  return ServerPinsRepo();
});

/// 置顶的站点 id 集合。
///
/// 单独存一份而不是写进 BooruServer：置顶是**本机展示偏好**，不该跟着
/// 备份/同步走；也避免改站点实体导致所有 fromJson/toJson 都要动。
class ServerPinsRepo {
  static const String _key = 'server_pins';

  static JsonListStore get _store =>
      JsonListStore(HiveSetup.settingsBox, _key);

  Set<String> get ids => _store
      .read()
      .map((m) => m['id']?.toString() ?? '')
      .where((id) => id.isNotEmpty)
      .toSet();

  bool isPinned(String id) => ids.contains(id);

  Future<void> toggle(String id) => _store.update((items) {
        final existing =
            items.map((m) => m['id']?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
        if (existing.contains(id)) {
          return items
              .where((m) => m['id']?.toString() != id)
              .toList();
        }
        return [
          ...items,
          {'id': id},
        ];
      });

  Future<void> clear() => _store.clear();
}
