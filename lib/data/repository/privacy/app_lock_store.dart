// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 应用本地隐私锁（4–6 位数字 PIN）的安全存储仓库。
///
/// PIN 不落明文：以随机盐 + 多轮混淆哈希存入 Android Keystore（`FlutterSecureStorage`），
/// 与 `CredentialStore` 同样采用可替换接口，方便纯内存单测。
final appLockStoreProvider = Provider<AppLockStore>((ref) {
  return AppLockStore(SecureAppLockBackend());
});

abstract class AppLockBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureAppLockBackend implements AppLockBackend {
  SecureAppLockBackend([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class InMemoryAppLockBackend implements AppLockBackend {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class AppLockStore {
  AppLockStore(this._backend);

  final AppLockBackend _backend;

  static const String _hashKey = 'boorunova_app_lock_hash_v1';
  static const String _saltKey = 'boorunova_app_lock_salt_v1';

  /// 合法 PIN：4 到 6 位纯数字。
  static bool isValidPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  Future<bool> hasPin() async {
    try {
      final hash = await _backend.read(_hashKey);
      return hash != null && hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPin(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('PIN must be 4-6 digits');
    }
    final salt = _generateSalt();
    final digest = _hashPin(pin, salt);
    await _backend.write(_saltKey, salt);
    await _backend.write(_hashKey, digest);
  }

  Future<bool> verifyPin(String pin) async {
    if (!isValidPin(pin)) return false;
    try {
      final salt = await _backend.read(_saltKey);
      final expected = await _backend.read(_hashKey);
      if (salt == null || expected == null || expected.isEmpty) return false;
      final actual = _hashPin(pin, salt);
      return _constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPin() async {
    await _backend.delete(_hashKey);
    await _backend.delete(_saltKey);
  }

  static String _generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// 纯 Dart 慢速加盐哈希（4096 轮 256-bit 混合），无额外三方加密依赖。
  static String _hashPin(String pin, String salt) {
    final seed = utf8.encode('boorunova:pin:v1:$salt:$pin');
    final state = List<int>.filled(8, 0);
    const iv = <int>[
      0x6a09e667,
      0xbb67ae85,
      0x3c6ef372,
      0xa54ff53a,
      0x510e527f,
      0x9b05688c,
      0x1f83d9ab,
      0x5be0cd19,
    ];
    for (var i = 0; i < 8; i++) {
      state[i] = iv[i];
    }
    for (var round = 0; round < 4096; round++) {
      for (var i = 0; i < seed.length; i++) {
        final idx = (i + round) & 7;
        final prev = state[(idx + 7) & 7];
        var v = (state[idx] ^ ((seed[i] + round * 31 + i * 17) & 0xffffffff)) &
            0xffffffff;
        v = ((v * 0x01000193) + prev + 0x9e3779b9) & 0xffffffff;
        v = ((v << 13) | (v >>> 19)) & 0xffffffff;
        state[idx] = v;
      }
      for (var i = 0; i < 8; i++) {
        final next = state[(i + 1) & 7];
        state[i] = (state[i] ^ (((next << 7) | (next >>> 25)) & 0xffffffff)) &
            0xffffffff;
      }
    }
    return state.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
