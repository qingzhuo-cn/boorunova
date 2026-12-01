// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/boorus/engine/booru_repository.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:flutter/material.dart';

/// 查看器图内翻译注释叠加层（Danbooru / Moebooru Notes）。
///
/// 按 `BoxFit.contain` / `BoxFit.cover` 精确计算图片在当前容器中的渲染矩形，
/// 把原图像素坐标映射到屏幕位置；点击气泡弹出清晰易读的译文卡片。
class PostNotesOverlay extends StatelessWidget {
  const PostNotesOverlay({
    super.key,
    required this.notes,
    required this.imageWidth,
    required this.imageHeight,
    this.fit = BoxFit.contain,
  });

  final List<PostNote> notes;
  final int imageWidth;
  final int imageHeight;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty || imageWidth <= 0 || imageHeight <= 0) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxW = constraints.maxWidth;
        final boxH = constraints.maxHeight;
        if (boxW <= 0 || boxH <= 0) return const SizedBox.shrink();

        final fitted = applyBoxFit(
          fit,
          Size(imageWidth.toDouble(), imageHeight.toDouble()),
          Size(boxW, boxH),
        );
        final destSize = fitted.destination;
        final offsetX = (boxW - destSize.width) / 2;
        final offsetY = (boxH - destSize.height) / 2;
        final scaleX = destSize.width / imageWidth;
        final scaleY = destSize.height / imageHeight;

        return Stack(
          children: [
            for (final note in notes)
              Positioned(
                left: offsetX + note.x * scaleX,
                top: offsetY + note.y * scaleY,
                width: (note.width * scaleX).clamp(24.0, boxW),
                height: (note.height * scaleY).clamp(20.0, boxH),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showNoteBody(context, note),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xCCFFF8DC),
                      border: Border.all(
                        color: const Color(0xFFE6A23C),
                        width: 1.2,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: Center(
                      child: Text(
                        note.plainText,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF1F1B16),
                          fontSize: 10,
                          height: 1.15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _showNoteBody(BuildContext context, PostNote note) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(T.viewerNotes),
        content: SingleChildScrollView(
          child: SelectableText(
            note.plainText,
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(T.done),
          ),
        ],
      ),
    );
  }
}
