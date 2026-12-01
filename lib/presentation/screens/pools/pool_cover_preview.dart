// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';

/// 图集详情首图预览地址：优先 sample，退回 thumbnail。
String poolCoverPreviewUrl(PostSummary post) =>
    post.sampleUrl.isNotEmpty ? post.sampleUrl : post.thumbnailUrl;
