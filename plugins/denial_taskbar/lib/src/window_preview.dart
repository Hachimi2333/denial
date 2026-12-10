import 'dart:math' as math;

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'taskbar_chrome.dart';

/// Computes a responsive card size (including its 30px title header) inside
/// the available preview budget without letterboxing the live client texture.
Size taskbarPreviewCardSize(
  Size source, {
  required double maxWidth,
  required double maxHeight,
}) {
  const headerHeight = 30.0;
  const padding = 12.0; // 6px top + 6px bottom inside card
  final bodyMaxHeight = math.max(56.0, maxHeight - headerHeight - padding);
  final bodyMaxWidth = math.max(120.0, maxWidth - padding);
  final ratio = !source.isEmpty && source.isFinite
      ? source.aspectRatio.clamp(0.75, 2.2)
      : 1.55;
  final bodyHeight = math.min(bodyMaxHeight, bodyMaxWidth / ratio);
  final bodyWidth = math.max(160.0, bodyHeight * ratio);
  return Size(
    math.min(maxWidth, bodyWidth + padding),
    math.min(maxHeight, bodyHeight + headerHeight + padding),
  );
}

/// Denial glass preview card for a running window, with app icon + title
/// header, close button, middle-click-to-close, live client preview texture,
/// and borderless Light/Dark-tuned tonal elevation.
class TaskbarWindowPreviewCard extends ConsumerStatefulWidget {
  const TaskbarWindowPreviewCard({
    required this.window,
    required this.onActivate,
    required this.onClose,
    super.key,
  });

  final ApplicationWindow window;
  final VoidCallback onActivate;
  final VoidCallback onClose;

  @override
  ConsumerState<TaskbarWindowPreviewCard> createState() =>
      _TaskbarWindowPreviewCardState();
}

class _TaskbarWindowPreviewCardState
    extends ConsumerState<TaskbarWindowPreviewCard> {
  bool _hovered = false;
  bool _closeHovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final window = widget.window;
    final cardRadius = theme.borderRadius(11);
    final previewRadius = theme.borderRadius(7);
    final duration = taskbarScaledDuration(context, ref, Motion.pill);

    final Color cardFill;
    if (window.wantsAttention) {
      cardFill = colors.performanceWarning.withValues(
        alpha: _hovered ? 0.26 : 0.16,
      );
    } else if (window.active) {
      cardFill = _hovered ? palette.pillActiveHover : palette.cardActiveFill;
    } else if (_hovered) {
      cardFill = palette.cardHoverFill;
    } else {
      cardFill = palette.cardFill;
    }

    final closeBg = _closeHovered
        ? palette.destructiveHoverFill
        : _hovered
        ? palette.menuHoverFill
        : palette.menuIdleFill;

    return Semantics(
      label: window.title,
      button: true,
      selected: window.active,
      onTap: widget.onActivate,
      child: MouseRegion(
        cursor: services.linkCursor,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _closeHovered = false;
        }),
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons == kMiddleMouseButton) {
              widget.onClose();
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onActivate,
            child: AnimatedContainer(
              duration: duration,
              curve: Motion.standard,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: cardFill,
                borderRadius: cardRadius,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 26,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: 4,
                        right: 2,
                        bottom: 4,
                      ),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 16,
                            child: ExcludeSemantics(
                              child: services.buildApplicationIcon(
                                context,
                                window.appId,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              window.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.text.base.copyWith(
                                fontSize: 12,
                                fontWeight: window.active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: colors.textPrimary,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Semantics(
                            button: true,
                            label: '${strings.close} ${window.title}',
                            onTap: widget.onClose,
                            child: MouseRegion(
                              cursor: services.linkCursor,
                              onEnter: (_) =>
                                  setState(() => _closeHovered = true),
                              onExit: (_) =>
                                  setState(() => _closeHovered = false),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onClose,
                                child: AnimatedContainer(
                                  duration: duration,
                                  curve: Motion.standard,
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: closeBg,
                                    borderRadius: theme.borderRadius(6),
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: _closeHovered
                                        ? colors.performanceBad
                                        : _hovered
                                        ? colors.textPrimary
                                        : colors.textTertiary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: previewRadius,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.background.withValues(alpha: 0.68),
                          borderRadius: previewRadius,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            services.buildWindowPreview(context, window.id),
                            if (window.minimized)
                              IgnorePointer(
                                child: ColoredBox(
                                  color: colors.background.withValues(
                                    alpha: 0.18,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
