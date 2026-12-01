# 通用图库与流媒体协议适配说明

BooruNova 采用模块化引擎注册表（`BooruRegistry`），支持按站点 URL 响应特征自动识别以下公开协议家族：

| 协议家族 | 枚举标识 | 探测特征与接口形态 |
| :--- | :--- | :--- |
| Danbooru REST | `danbooru` | `/posts.json` |
| DAPI XML / JSON | `safebooru` / `gelbooru_v2` | `/index.php?page=dapi&s=post&q=index` |
| Moebooru | `moebooru` | `/post.json` |
| e926 / e621 | `e621` | `/posts.json` |
| Philomena | `philomena` | `/api/v1/json/search/images` |
| Zerochan | `zerochan` | `/?json=1` |
| Szurubooru | `szurubooru` | `/api/posts` |
| Shimmie2 | `shimmie2` | `/post/list/1` |
| Hydrus Client API | `hydrus` | `/api_version` |
| Custom JSON | `custom_json` | 用户声明式 JSON Path 映射与自定义请求头 |
| KVS Streaming | `kvs` | 通用视频列表与流媒体详情解析 |

用户可通过「服务器 → 添加」输入兼容站点的根地址自动识别协议，或使用 `Source Spec v1` JSON / `BN1$` 分享口令批量导入与备份个人站点列表（自动剥离所有账号凭据）。
