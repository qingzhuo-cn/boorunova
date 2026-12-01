// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/custom_json/custom_site_spec.dart';
import 'package:boorunova/foundation/database/hive_setup.dart';
import 'package:boorunova/foundation/database/json_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final customSiteRulesRepoProvider = Provider<CustomSiteRulesRepo>((ref) {
  return CustomSiteRulesRepo();
});

/// 用户已保存的自定义 JSON 站点规则模板库（不含任何凭据）。
class CustomSiteRulesRepo {
  static const String _key = 'custom_site_rules';
  static const int maxRules = 50;

  static JsonListStore get _store => JsonListStore(HiveSetup.settingsBox, _key);

  List<CustomSiteSpec> getAll() {
    return _store
        .read()
        .map((m) {
          try {
            return CustomSiteSpec.fromJson(m);
          } catch (_) {
            return null;
          }
        })
        .whereType<CustomSiteSpec>()
        .toList(growable: false);
  }

  Future<CustomSiteSpec> save(CustomSiteSpec spec) async {
    final normalized = spec.id.isEmpty
        ? spec.copyWith(id: const Uuid().v4())
        : spec;
    await _store.update((items) {
      final filtered = items
          .where((m) => m['id']?.toString() != normalized.id)
          .toList();
      filtered.insert(0, normalized.toJson());
      if (filtered.length > maxRules) {
        filtered.removeRange(maxRules, filtered.length);
      }
      return filtered;
    });
    return normalized;
  }

  Future<void> remove(String id) => _store.update(
        (items) => items.where((m) => m['id']?.toString() != id).toList(),
      );

  Future<void> clear() => _store.clear();
}
