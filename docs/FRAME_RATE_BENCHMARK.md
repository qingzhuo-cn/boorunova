# 滚动帧率基准（OPT §2.9）

这是一个**手动触发**的回归工具，不进入日常 `flutter test`。它用与应用相同的
`AppSliverMasonryGrid` 与 `kTimelineCacheExtent` 构造确定性滚动，记录
`FrameTiming` 摘要，方便比较优化前后的掉帧情况。

## 运行

```bash
flutter devices
tool/run_frame_rate_benchmark.sh <device-id>
```

脚本会执行：

```bash
flutter drive \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/frame_rate_test.dart \
  -d <device-id>
```

## 输出

`build/frame_rate_baseline.json`，包含 `scroll_500_frames` 的
`FrameTimingSummarizer` 摘要（`average_frame_build_time_millis`、
`90th_percentile_frame_build_time_millis`、`99th_percentile_frame_build_time_millis`、
`worst_frame_build_time_millis`、`missed_frame_build_budget_count` 等）以及
新旧代 GC 计数。

## 对比口径

- 同一台设备、同一构建模式（建议 `--profile` 或 release 设备包）；
- 对比 `average / p90 / p99` 与 `missed_frame_build_budget_count`；
- 若 p99 或 missed 明显上升，先回退本次列表/解码变更再排查；
- 结果文件只保留在本地 `build/`，不提交、不上传。
