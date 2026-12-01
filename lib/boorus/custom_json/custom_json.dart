// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';

/// 声明式自定义 JSON 站点引擎：用户可通过导入/编写 JSON 映射接入任意 JSON API 图站。
class CustomJsonBooru extends Booru {
  const CustomJsonBooru();

  @override
  BooruType get type => BooruType.customJson;

  @override
  String get id => 'custom_json';

  @override
  String get name => 'Custom JSON';

  @override
  String get baseUrl => '';

  /// 默认引擎能力保守声明 `ratingFilter: false`；当具体服务器的 [CustomSiteSpec]
  /// 配置了 `ratingMap` 时，由 `effectiveCapabilitiesFor(server, registry)` 放行。
  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        pools: false,
        auth: true,
        ratingFilter: false,
      );

  @override
  Map<String, String> get defaultHeaders => const {
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
