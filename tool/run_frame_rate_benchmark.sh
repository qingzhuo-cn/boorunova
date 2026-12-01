#!/usr/bin/env bash
# 运行滚动帧率基准（OPT §2.9）。需要连接一台 Android 真机/模拟器。
#
# 用法：
#   tool/run_frame_rate_benchmark.sh [device-id]
#
# 输出：build/frame_rate_baseline.json（FrameTiming 摘要 + GC 计数）
set -euo pipefail
cd "$(dirname "$0")/.."

device="${1:-}"
if [[ -z "$device" ]]; then
  echo "usage: $0 <device-id>" >&2
  echo "hint: flutter devices" >&2
  exit 2
fi

flutter drive \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/frame_rate_test.dart \
  -d "$device"
