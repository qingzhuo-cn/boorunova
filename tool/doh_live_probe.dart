import 'dart:convert';
import 'dart:io';

import 'package:boorunova/foundation/network/dio_factory.dart';
import 'package:boorunova/foundation/network/doh_resolver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final _results = <String, Object?>{};

void main() {
  tearDownAll(() async {
    final directory = Directory('artifacts/network');
    await directory.create(recursive: true);
    await File('${directory.path}/doh_results.json').writeAsString(
      const JsonEncoder.withIndent(' ').convert(_results),
    );
  });

  for (final preset in kDohPresets) {
    test('DoH ${preset.id} resolves example.com', () async {
      final resolver = DohResolver(
        enabled: true,
        endpoint: preset.endpoint,
        timeout: const Duration(seconds: 6),
      );
      try {
        final result = await resolver
            .lookup('example.com')
            .timeout(const Duration(seconds: 10));
        _results[preset.id] = {
          'ok': result != null,
          'endpoint': preset.endpoint,
          'address': result?.address,
        };
        debugPrint('DOH ${preset.id}: ${result?.address}');
        expect(result, isNotNull,
            reason: '${preset.label} did not return an address');
      } catch (error) {
        _results[preset.id] = {
          'ok': false,
          'endpoint': preset.endpoint,
          'error': '$error',
        };
        rethrow;
      }
    }, timeout: const Timeout(Duration(seconds: 20)));
  }

  test('invalid DoH endpoint falls back to system DNS', () async {
    final resolver = DohResolver(
      enabled: true,
      endpoint: 'https://127.0.0.1:1/dns-query',
      timeout: const Duration(milliseconds: 500),
    );
    final client = createAppHttpClient(doh: resolver);
    addTearDown(() => client.close(force: true));
    final response = await (await client
            .getUrl(Uri.parse('https://example.com/'))
            .timeout(const Duration(seconds: 15)))
        .close()
        .timeout(const Duration(seconds: 15));
    await response.drain<void>();
    _results['systemFallback'] = {
      'ok': response.statusCode == 200,
      'status': response.statusCode,
    };
    debugPrint('SYSTEM FALLBACK: ${response.statusCode}');
    expect(response.statusCode, 200);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
