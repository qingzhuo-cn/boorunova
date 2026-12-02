// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

class Zerochan extends Booru {
  const Zerochan();

  @override
  BooruType get type => BooruType.zerochan;

  @override
  String get id => 'zerochan';

  @override
  String get name => 'Zerochan';

  @override
  // 出厂默认域名来自 site_presets
  String get baseUrl => kZerochanBaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        ratingFilter: false,
      );

  @override
  Map<String, String> get defaultHeaders => {
        // Zerochan 明确要求公开 API 带应用标识 UA；使用浏览器 UA 会触发 nginx 503 浏览器校验页。
        'User-Agent': 'BooruNova/2.0 (Zerochan client)',
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
