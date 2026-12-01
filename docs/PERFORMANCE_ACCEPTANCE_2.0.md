# BooruNova 2.0 性能与稳定性验收

> 本文件只记录验收结果与待上机项，不处理版本号。

## 自动验收

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态检查 | `flutter analyze --fatal-infos` | 0 issue |
| 全量测试 | `flutter test` | 681 passed / 39 skipped |
| Debug APK | `flutter clean && flutter pub get && flutter build apk --debug` | 构建成功，产物 `build/app/outputs/flutter-apk/app-debug.apk` |
| 大数据量回归 | `flutter test test/large_data_stress_test.dart` | 3 passed |

## 大数据量覆盖

- 聚合搜索 5000 条跨站结果去重后保持稳定排序。
- 5000 条帖子经黑名单过滤数量正确。
- 5000 个选择键按原列表顺序返回。

## 构建注意

首次直接增量构建 debug APK 时遇到 `PathExistsException` 复制静态资源；执行
`flutter clean && flutter pub get` 后重新构建成功。这是 Flutter 资源复制缓存问题，
不是代码编译错误。

## 仍需上机验收（不阻塞代码任务）

- 真机/模拟器运行 `tool/run_frame_rate_benchmark.sh`，记录滚动 500 帧的帧率与 jank。
- 真机长时间滚动瀑布流，观察内存峰值与图片缓存上限是否生效。
- 低内存设备打开超大原图，确认两段式解码仍正常。
- 断网场景验证首页快照、收藏、历史、下载记录的离线可访问提示。
