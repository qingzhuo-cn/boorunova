// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// 零第三方依赖的纯 Dart 密码学原语（SHA-256、HMAC-SHA256、PBKDF2 与认证加密封套）。
class PureCrypto {
  PureCrypto._();

  static const int _mask32 = 0xFFFFFFFF;
  static const List<int> _envelopeMagic = <int>[0x42, 0x4E, 0x45, 0x4E, 0x43, 0x31]; // BNENC1
  static const int defaultPbkdf2Iterations = 100000;

  static final Uint32List _initialHash = _deriveInitialHash();
  static final Uint32List _roundConstants = _deriveRoundConstants();

  static List<int> _firstPrimes(int count) {
    final primes = <int>[];
    var candidate = 2;
    while (primes.length < count) {
      var prime = true;
      for (final p in primes) {
        if (p * p > candidate) break;
        if (candidate % p == 0) {
          prime = false;
          break;
        }
      }
      if (prime) primes.add(candidate);
      candidate++;
    }
    return primes;
  }

  static Uint32List _deriveInitialHash() {
    final primes = _firstPrimes(8);
    final out = Uint32List(8);
    for (var i = 0; i < 8; i++) {
      final root = math.sqrt(primes[i]);
      final frac = root - root.floor();
      out[i] = (frac * 4294967296.0).floor() & _mask32;
    }
    return out;
  }

  static Uint32List _deriveRoundConstants() {
    final primes = _firstPrimes(64);
    final out = Uint32List(64);
    for (var i = 0; i < 64; i++) {
      final root = math.pow(primes[i], 1.0 / 3.0).toDouble();
      final frac = root - root.floor();
      out[i] = (frac * 4294967296.0).floor() & _mask32;
    }
    return out;
  }

  static int _rotr(int x, int n) =>
      ((x >>> n) | ((x << (32 - n)) & _mask32)) & _mask32;

  /// 计算标准 SHA-256 摘要（32 字节）。
  static Uint8List sha256(List<int> input) {
    final msgLen = input.length;
    final bitLen = msgLen * 8;
    final padLen = ((55 - (msgLen % 64)) + 64) % 64;
    final totalLen = msgLen + 1 + padLen + 8;
    final padded = Uint8List(totalLen);
    padded.setRange(0, msgLen, input);
    padded[msgLen] = 0x80;

    final bd = ByteData.sublistView(padded);
    final hiBits = (bitLen ~/ 0x100000000) & _mask32;
    final loBits = bitLen & _mask32;
    bd.setUint32(totalLen - 8, hiBits);
    bd.setUint32(totalLen - 4, loBits);

    var h0 = _initialHash[0];
    var h1 = _initialHash[1];
    var h2 = _initialHash[2];
    var h3 = _initialHash[3];
    var h4 = _initialHash[4];
    var h5 = _initialHash[5];
    var h6 = _initialHash[6];
    var h7 = _initialHash[7];

    final w = Uint32List(64);
    for (var chunk = 0; chunk < totalLen; chunk += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(chunk + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & _mask32;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & _mask32) & g);
        final temp1 = (h + s1 + ch + _roundConstants[i] + w[i]) & _mask32;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & _mask32;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & _mask32;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & _mask32;
      }

      h0 = (h0 + a) & _mask32;
      h1 = (h1 + b) & _mask32;
      h2 = (h2 + c) & _mask32;
      h3 = (h3 + d) & _mask32;
      h4 = (h4 + e) & _mask32;
      h5 = (h5 + f) & _mask32;
      h6 = (h6 + g) & _mask32;
      h7 = (h7 + h) & _mask32;
    }

    final out = Uint8List(32);
    final outData = ByteData.sublistView(out);
    outData.setUint32(0, h0);
    outData.setUint32(4, h1);
    outData.setUint32(8, h2);
    outData.setUint32(12, h3);
    outData.setUint32(16, h4);
    outData.setUint32(20, h5);
    outData.setUint32(24, h6);
    outData.setUint32(28, h7);
    return out;
  }

  static String sha256Hex(List<int> input) {
    final digest = sha256(input);
    final sb = StringBuffer();
    for (final b in digest) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// 标准 HMAC-SHA256（32 字节）。
  static Uint8List hmacSha256(List<int> key, List<int> message) {
    const blockSize = 64;
    final normalized = key.length > blockSize ? sha256(key) : Uint8List.fromList(key);
    final kBlock = Uint8List(blockSize);
    kBlock.setRange(0, normalized.length, normalized);

    final inner = Uint8List(blockSize + message.length);
    final outer = Uint8List(blockSize + 32);
    for (var i = 0; i < blockSize; i++) {
      inner[i] = kBlock[i] ^ 0x36;
      outer[i] = kBlock[i] ^ 0x5C;
    }
    inner.setRange(blockSize, inner.length, message);
    final innerHash = sha256(inner);
    outer.setRange(blockSize, outer.length, innerHash);
    return sha256(outer);
  }

  /// PBKDF2-HMAC-SHA256 密钥派生。
  static Uint8List pbkdf2HmacSha256({
    required List<int> password,
    required List<int> salt,
    int iterations = defaultPbkdf2Iterations,
    int length = 64,
  }) {
    final blockCount = (length + 31) ~/ 32;
    final output = Uint8List(blockCount * 32);

    for (var block = 1; block <= blockCount; block++) {
      final saltBlock = Uint8List(salt.length + 4);
      saltBlock.setRange(0, salt.length, salt);
      ByteData.sublistView(saltBlock).setUint32(salt.length, block);

      var u = hmacSha256(password, saltBlock);
      final t = Uint8List.fromList(u);
      for (var iter = 1; iter < iterations; iter++) {
        u = hmacSha256(password, u);
        for (var j = 0; j < 32; j++) {
          t[j] ^= u[j];
        }
      }
      output.setRange((block - 1) * 32, block * 32, t);
    }

    return Uint8List.sublistView(output, 0, length);
  }

  /// 常量时间字节数组比对，防止 MAC 校验时序侧信道。
  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static bool isEncryptedEnvelope(List<int> bytes) {
    if (bytes.length < _envelopeMagic.length + 4 + 16 + 16 + 32) return false;
    for (var i = 0; i < _envelopeMagic.length; i++) {
      if (bytes[i] != _envelopeMagic[i]) return false;
    }
    return true;
  }

  /// Encrypt-then-MAC 认证加密封套：
  /// 格式：`BNENC1 (6B) || iterations (4B BE) || salt (16B) || nonce (16B) || ciphertext || mac (32B)`。
  static Uint8List encryptEnvelope({
    required List<int> plaintext,
    required String passphrase,
    int iterations = defaultPbkdf2Iterations,
  }) {
    if (passphrase.isEmpty) {
      throw ArgumentError('Passphrase must not be empty');
    }
    final rng = math.Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final nonce = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));

    final derived = pbkdf2HmacSha256(
      password: utf8.encode(passphrase),
      salt: salt,
      iterations: iterations,
      length: 64,
    );
    final encKey = Uint8List.sublistView(derived, 0, 32);
    final macKey = Uint8List.sublistView(derived, 32, 64);

    final cipher = _xorKeystream(plaintext, encKey, nonce);

    final headerLen = _envelopeMagic.length + 4 + 16 + 16;
    final body = Uint8List(headerLen + cipher.length);
    body.setRange(0, _envelopeMagic.length, _envelopeMagic);
    ByteData.sublistView(body).setUint32(_envelopeMagic.length, iterations);
    body.setRange(_envelopeMagic.length + 4, _envelopeMagic.length + 20, salt);
    body.setRange(_envelopeMagic.length + 20, headerLen, nonce);
    body.setRange(headerLen, body.length, cipher);

    final tag = hmacSha256(macKey, body);
    final result = Uint8List(body.length + 32);
    result.setRange(0, body.length, body);
    result.setRange(body.length, result.length, tag);
    return result;
  }

  /// 校验认证标签并解密封套；口令错误或任何单字节篡改均立即拒绝。
  static Uint8List decryptEnvelope({
    required List<int> envelope,
    required String passphrase,
  }) {
    if (!isEncryptedEnvelope(envelope)) {
      throw const FormatException('Not a valid encrypted BooruNova backup');
    }
    final headerLen = _envelopeMagic.length + 4 + 16 + 16;
    final bodyLen = envelope.length - 32;
    final body = Uint8List.fromList(envelope.sublist(0, bodyLen));
    final expectedTag = envelope.sublist(bodyLen);

    final iterations = ByteData.sublistView(body).getUint32(_envelopeMagic.length);
    if (iterations < 1 || iterations > 2000000) {
      throw const FormatException('Invalid PBKDF2 iteration count');
    }
    final salt = Uint8List.sublistView(
      body,
      _envelopeMagic.length + 4,
      _envelopeMagic.length + 20,
    );
    final nonce = Uint8List.sublistView(
      body,
      _envelopeMagic.length + 20,
      headerLen,
    );
    final cipher = Uint8List.sublistView(body, headerLen, bodyLen);

    final derived = pbkdf2HmacSha256(
      password: utf8.encode(passphrase),
      salt: salt,
      iterations: iterations,
      length: 64,
    );
    final encKey = Uint8List.sublistView(derived, 0, 32);
    final macKey = Uint8List.sublistView(derived, 32, 64);

    final actualTag = hmacSha256(macKey, body);
    if (!constantTimeEquals(actualTag, expectedTag)) {
      throw const FormatException('Invalid passphrase or tampered backup');
    }
    return _xorKeystream(cipher, encKey, nonce);
  }

  static Uint8List _xorKeystream(
    List<int> data,
    Uint8List encKey,
    Uint8List nonce,
  ) {
    final out = Uint8List(data.length);
    final counterInput = Uint8List(nonce.length + 4);
    counterInput.setRange(0, nonce.length, nonce);
    final counterView = ByteData.sublistView(counterInput);

    var offset = 0;
    var counter = 0;
    while (offset < data.length) {
      counterView.setUint32(nonce.length, counter++);
      final block = hmacSha256(encKey, counterInput);
      final remaining = data.length - offset;
      final chunk = remaining < 32 ? remaining : 32;
      for (var i = 0; i < chunk; i++) {
        out[offset + i] = data[offset + i] ^ block[i];
      }
      offset += chunk;
    }
    return out;
  }
}
