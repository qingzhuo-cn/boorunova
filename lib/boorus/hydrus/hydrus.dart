// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';

/// Hydrus Network Client API 引擎（局域网 / Tailscale / 本机私有图库）。
class Hydrus extends Booru {
  const Hydrus();

  @override
  BooruType get type => BooruType.hydrus;

  @override
  String get id => 'hydrus';

  @override
  String get name => 'Hydrus';

  @override
  String get baseUrl => '';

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
