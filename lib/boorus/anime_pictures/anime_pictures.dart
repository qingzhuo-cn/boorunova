// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru.dart';
import 'package:boorunova/boorus/engine/booru_capabilities.dart';
import 'package:boorunova/boorus/engine/booru_type.dart';
import 'package:boorunova/boorus/engine/site_presets.dart';

/// Anime-Pictures API v3 引擎（高质量二次元插画站）。
class AnimePictures extends Booru {
  const AnimePictures();

  @override
  BooruType get type => BooruType.animePictures;

  @override
  String get id => 'anime_pictures';

  @override
  String get name => 'Anime-Pictures';

  @override
  String get baseUrl => kAnimePicturesBaseUrl;

  @override
  BooruCapabilities get capabilities => const BooruCapabilities(
        ratingFilter: true,
      );

  @override
  Map<String, String> get defaultHeaders => const {
        'Accept': 'application/json',
      };

  @override
  String? get loginUrl => null;
}
