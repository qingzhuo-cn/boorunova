// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:io';

/// 绕过全局 [HttpOverrides] 创建一个「真正的」[HttpClient]。
///
/// `HttpClient()` 工厂会优先取 `HttpOverrides.current`；如果我们的图片链路
/// 已经安装了全局 override，再在 override 内部调用 `HttpClient()` 会递归。
/// 子类直接调用 `super.createHttpClient`：SDK 内部走私有 `_HttpClient` 构造，
/// 不经过工厂，因此得到裸客户端。
class _RawHttpOverrides extends HttpOverrides {}

HttpClient newRawHttpClient([SecurityContext? context]) =>
    _RawHttpOverrides().createHttpClient(context);
