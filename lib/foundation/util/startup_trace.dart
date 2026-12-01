// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

/// 启动阶段耗时埋点（OPT B3）。
///
/// 只在内存里记录几个毫秒数，不涉及任何上传；由 `main` 在首帧后打印，
/// 用于回答「冷启动到底慢在 Hive、凭据还是首帧」这类问题。纯数据工具，
/// 不依赖 Flutter，测试可以直接重置并断言。
class StartupTrace {
  StartupTrace._();

  static Stopwatch _watch = Stopwatch()..start();
  static final Map<String, int> _marks = <String, int>{};

  static void mark(String name) {
    _marks[name] = _watch.elapsedMicroseconds;
  }

  static Map<String, int> get marks => Map.unmodifiable(_marks);

  /// 单行摘要，单位毫秒；同一阶段重复 mark 以最后一次为准。
  static String summary() {
    if (_marks.isEmpty) return 'startup: no marks';
    final parts = _marks.entries
        .map((e) => '${e.key}=${(e.value / 1000).toStringAsFixed(1)}ms')
        .toList(growable: false);
    return 'startup: ${parts.join(' · ')}';
  }

  /// 仅供测试：清空数据并重新计时。
  static void resetForTest() {
    _watch = Stopwatch()..start();
    _marks.clear();
  }
}
