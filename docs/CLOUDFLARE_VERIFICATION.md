# Cloudflare 验证弹窗

## 触发条件

`CloudflareChallengeDetector` 只在响应同时满足以下条件时判定为挑战：

- HTTP 403 / 503 / 429；
- 响应头出现 `cf-mitigated: challenge`，或响应体出现
  `Just a moment`、`cf-chl`、`challenge-platform`、`cf-turnstile`、
  `Attention Required` 等特征。

普通 403（登录失败、权限不足）不会弹出验证框。

## 用户流程

1. 站点 API 返回 Cloudflare 挑战；
2. `CloudflareInterceptor` 通过 `CloudflareChallengeBus` 通知根组件；
3. 根组件弹出 `CloudflareVerificationDialog`；
4. WebView 加载站点根路径（不是 API URL），用户完成人机验证；
5. 用户点「完成验证」，应用读取 Cookie，要求存在 `cf_clearance`；
6. Cookie 保存到本地 `cloudflare_cookies`，按域名作用域复用；
7. 弹窗提示「验证完成，请重试刚才的操作」。

## 关键实现细节

- **UA 必须一致**：WebView 的 User-Agent 显式设为 `DioFactory.userAgent`。
  `cf_clearance` 与 UA 绑定，UA 不一致会导致验证通过但 API 仍 403。
- **Cookie 作用域**：按 host 保存，子域可以命中父域；不按站点 id 存，
  因为 Cloudflare 只认域名。
- **自动附加**：`CloudflareInterceptor` 在 Dio 请求上自动补 `Cookie` 头，
  API 与下载请求共用。
- **图片链路**：`cloudflareHeadersForUrl()` 给 `Image.network` /
  `ExtendedImage.network` / 预取 provider 附加同一 Cookie 和验证页 User-Agent；覆盖首页瀑布流、
  查看器、图集封面、探索、收藏预览、下载缩略图与站点图标。
- **并发去重**：同一 URL 3 秒内的多个挑战事件只弹一次。
- **不删除数据**：验证失败/取消只关闭弹窗，不影响收藏、历史或队列。

## 已知限制

- 图片链路已注入 Cookie，但第三方 WebView/系统分享等外部组件不共享该 Cookie。
- `cf_clearance` 会过期，过期后再次请求会重新触发弹窗。
- 部分站点使用 Turnstile/托管挑战，WebView 内需用户自行完成。
- 如果系统 WebView 被禁用或版本过旧，验证页可能无法加载。

## 测试

- `test/cloudflare_challenge_test.dart`：
  - CF 特征识别；
  - 普通 403 不误判；
  - Cookie 按域名保存与父子域命中。
