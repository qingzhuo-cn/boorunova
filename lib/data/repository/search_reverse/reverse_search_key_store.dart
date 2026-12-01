// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 以图搜图 API Key（如 SauceNAO）加密存储抽象；绝不写入 Hive 或备份 JSON。
abstract class ReverseSearchKeyStore {
  Future<String?> readSauceNaoKey();
  Future<void> writeSauceNaoKey(String? key);
}

class SecureReverseSearchKeyStore implements ReverseSearchKeyStore {
  SecureReverseSearchKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _sauceNaoKey = 'reverse_search_saucenao_api_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readSauceNaoKey() async {
    try {
      final v = await _storage.read(key: _sauceNaoKey);
      return (v != null && v.trim().isNotEmpty) ? v.trim() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSauceNaoKey(String? key) async {
    try {
      final trimmed = key?.trim() ?? '';
      if (trimmed.isEmpty) {
        await _storage.delete(key: _sauceNaoKey);
      } else {
        await _storage.write(key: _sauceNaoKey, value: trimmed);
      }
    } catch (_) {}
  }
}

class InMemoryReverseSearchKeyStore implements ReverseSearchKeyStore {
  String? _key;

  @override
  Future<String?> readSauceNaoKey() async => _key;

  @override
  Future<void> writeSauceNaoKey(String? key) async {
    final trimmed = key?.trim() ?? '';
    _key = trimmed.isEmpty ? null : trimmed;
  }
}

final reverseSearchKeyStoreProvider = Provider<ReverseSearchKeyStore>((ref) {
  return SecureReverseSearchKeyStore();
});
