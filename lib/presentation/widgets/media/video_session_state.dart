// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/media/ugoira_player.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// 视频播放会话实时快照：由内嵌播放器持有并广播给全屏播放页，
/// 确保全屏期间切换清晰度、设置 A-B 循环或抽帧保存时零悬挂控制器与零陈旧 UI。
@immutable
class VideoSessionSnapshot {
  const VideoSessionSnapshot({
    this.controller,
    this.activeUrl = '',
    this.initialized = false,
    this.error,
    this.abLoop = const AbLoopRange(),
    this.extractingFrame = false,
  });

  final VideoPlayerController? controller;
  final String activeUrl;
  final bool initialized;
  final Object? error;
  final AbLoopRange abLoop;
  final bool extractingFrame;
}
