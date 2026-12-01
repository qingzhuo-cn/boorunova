import 'dart:io';

import 'package:boorunova/foundation/util/download_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('首次并发检查目录不互删探针或残留文件', () async {
    final dir = Directory.systemTemp.createTempSync('download_probe');
    try {
      final results = await Future.wait([
        for (var i = 0; i < 32; i++) isWritableDirectory(dir.path),
      ]);
      expect(results.every((ok) => ok), isTrue);
      expect(dir.listSync(), isEmpty);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
