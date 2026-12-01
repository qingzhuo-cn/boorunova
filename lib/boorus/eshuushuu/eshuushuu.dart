// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

/// E-Shuushuu 引擎（SFW 高质量动漫插画站，HTML 列表解析）。
class Eshuushuu extends Booru {
  const Eshuushuu();

  @override
  BooruType get type => BooruType.eshuushuu;

  @override
  String get id => 'eshuushuu';

  @override
  String get name => 'E-Shuushuu';

  @override
  String get baseUrl => kEshuushuuBaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        ratingFilter: false,
      );

  @override
  Map<String, String> get defaultHeaders => const {
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      };

  @override
  String? get loginUrl => null;
}
