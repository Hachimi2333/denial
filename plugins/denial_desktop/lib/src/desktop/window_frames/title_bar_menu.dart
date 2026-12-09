import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/motion.dart';
import 'package:denial_flutter_sdk/rendering.dart' show ShellMouseCursors;
import 'package:denial_flutter_sdk/shell_theme.dart';
import 'package:denial_flutter_sdk/state.dart' show denialBridgeProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/reference_shell_controller.dart';

/// Request to display the 3-item glass context menu on a window title bar.
@immutable
class TitleBarMenuRequest {
  const TitleBarMenuRequest({
    required this.window,
    required this.maximized,
    required this.globalPosition,
  });

  final DenialWindow window;
  final bool maximized;
  final Offset globalPosition;
}

final titleBarMenuProvider =
    NotifierProvider<TitleBarMenuController, TitleBarMenuRequest?>(
      TitleBarMenuController.new,
    );

class TitleBarMenuController extends Notifier<TitleBarMenuRequest?> {
  @override
  TitleBarMenuRequest? build() => null;

  void open(TitleBarMenuRequest request) {
    state = request;
  }

  void dismiss() {
    if (state != null) {
      state = null;
    }
  }

  void dismissForWindow(int objectId) {
    if (state?.window.objectId == objectId) {
      state = null;
    }
  }
}

/// Denial glass right-click system menu for built-in window title bars.
///
/// Shows exactly three actions matching the Windows desktop baseline:
/// Restore / Maximize, Minimize, and Close.
class TitleBarMenuOverlay extends ConsumerStatefulWidget {
  const TitleBarMenuOverlay({
    required this.viewSize,
    required this.displayLayout,
    super.key,
  });

  final Size viewSize;
  final DisplayLayout? displayLayout;

  @override
  ConsumerState<TitleBarMenuOverlay> createState() =>
      _TitleBarMenuOverlayState();
}

class _TitleBarMenuOverlayState extends ConsumerState<TitleBarMenuOverlay>
    with SingleTickerProviderStateMixin {
  static const double _menuWidth = 176.0;
  static const double _estimatedHeight = 112.0;
  static const double _screenMargin = 8.0;

  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: Motion.desktopPanelFadeOpen,
    reverseDuration: Motion.desktopPanelFadeClose,
  );
  final FocusNode _focusNode = FocusNode(debugLabel: 'TitleBarMenuOverlay');
  TitleBarMenuRequest? _retained;

  @override
  void initState() {
    super.initState();
    _animation.addStatusListener(_handleStatus);
  }

  @override
  void dispose() {
    _animation.removeStatusListener(_handleStatus);
    _animation.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        ref.read(titleBarMenuProvider) == null &&
        mounted) {
      setState(() => _retained = null);
    }
  }

  void _dismiss() {
    ref.read(titleBarMenuProvider.notifier).dismiss();
  }

  Rect _boundsFor(Offset position) {
    final canvas = Offset.zero & widget.viewSize;
    final outputs = widget.displayLayout?.outputs;
    if (outputs != null) {
      for (final output in outputs) {
        if (output.logicalRect.contains(position)) {
          final rect = output.logicalRect.intersect(canvas);
          if (!rect.isEmpty) {
            return rect;
          }
        }
      }
    }
    return canvas;
  }

  Offset _clampedOrigin(Offset anchor, Rect bounds) {
    final minX = bounds.left + _screenMargin;
    final maxX = math.max(minX, bounds.right - _menuWidth - _screenMargin);
    final minY = bounds.top + _screenMargin;
    final maxY = math.max(
      minY,
      bounds.bottom - _estimatedHeight - _screenMargin,
    );
    return Offset(
      anchor.dx.clamp(minX, maxX).toDouble(),
      anchor.dy.clamp(minY, maxY).toDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeRequest = ref.watch(titleBarMenuProvider);

    ref.listen<bool>(
      referenceShellProvider.select((state) => state.lockLayerVisible),
      (_, locked) {
        if (locked) {
          _dismiss();
        }
      },
    );

    ref.listen<TitleBarMenuRequest?>(titleBarMenuProvider, (previous, next) {
      if (next != null) {
        setState(() => _retained = next);
        if (reduceMotion) {
          _animation.value = 1.0;
        } else {
          _animation.forward(from: previous == null ? 0.0 : _animation.value);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ref.read(titleBarMenuProvider) != null) {
            _focusNode.requestFocus();
          }
        });
      } else if (previous != null) {
        if (reduceMotion) {
          _animation.value = 0.0;
          setState(() => _retained = null);
        } else {
          _animation.reverse();
        }
      }
    });

    final request = activeRequest ?? _retained;
    if (request == null ||
        (_animation.status == AnimationStatus.dismissed &&
            activeRequest == null)) {
      return const SizedBox.shrink();
    }

    final isOpen = activeRequest != null;
    final origin = _clampedOrigin(
      request.globalPosition,
      _boundsFor(request.globalPosition),
    );
    final bridge = ref.read(denialBridgeProvider);
    final l10n = context.l10n;
    final theme = context.shellTheme;
    final radius = theme.outerBorderRadius(10.0);

    return ShellInputRegion(
      debugLabel: 'Title bar context menu',
      active: isOpen,
      pointerPolicy: ShellPointerPolicy.fullScene,
      keyboardPolicy: isOpen
          ? ShellKeyboardPolicy.capture
          : ShellKeyboardPolicy.none,
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _dismiss();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (isOpen)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) => _dismiss(),
                ),
              ),
            Positioned(
              left: origin.dx,
              top: origin.dy,
              width: _menuWidth,
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, child) {
                  final raw = _animation.value;
                  final curve = _animation.status == AnimationStatus.reverse
                      ? Motion.md3EmphasizedAccelerate
                      : Motion.md3EmphasizedDecelerate;
                  final t = reduceMotion
                      ? raw
                      : curve.transform(raw).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0.0, -4.0 * (1.0 - t)),
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        alignment: Alignment.topLeft,
                        child: ShellBackdropBlur(
                          blur: theme.effectivePanelOpacity < 1.0,
                          opacity: AlwaysStoppedAnimation<double>(t),
                          borderRadius: radius,
                          blendMode: BlendMode.srcOver,
                          child: child!,
                        ),
                      ),
                    ),
                  );
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        theme.panelColor(theme.colors.panelBackground),
                        theme.panelColor(theme.colors.panelBackgroundBottom),
                      ],
                    ),
                    border: Border.all(color: theme.colors.hairline),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: theme.colors.shadow,
                        blurRadius: 18.0,
                        offset: const Offset(0.0, 6.0),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _TitleBarMenuItem(
                          icon: request.maximized
                              ? Icons.filter_none_rounded
                              : Icons.crop_square_rounded,
                          label: request.maximized
                              ? l10n.windowMenuRestore
                              : l10n.windowMenuMaximize,
                          onPressed: () {
                            _dismiss();
                            unawaited(
                              bridge.placeWindow(
                                request.window,
                                request.maximized
                                    ? const DenialWindowPlace.restore()
                                    : const DenialWindowPlace.maximized(),
                              ),
                            );
                          },
                        ),
                        _TitleBarMenuItem(
                          icon: Icons.minimize_rounded,
                          label: l10n.windowMenuMinimize,
                          onPressed: () {
                            _dismiss();
                            bridge.minimizeWindow(request.window);
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.0,
                            vertical: 3.0,
                          ),
                          child: ColoredBox(
                            color: theme.colors.hairlineSoft,
                            child: const SizedBox(height: 1.0),
                          ),
                        ),
                        _TitleBarMenuItem(
                          icon: Icons.close_rounded,
                          label: l10n.windowMenuClose,
                          destructive: true,
                          onPressed: () {
                            _dismiss();
                            bridge.closeWindow(request.window);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleBarMenuItem extends StatefulWidget {
  const _TitleBarMenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  State<_TitleBarMenuItem> createState() => _TitleBarMenuItemState();
}

class _TitleBarMenuItemState extends State<_TitleBarMenuItem> {
  var _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final hoverFill = widget.destructive
        ? colors.performanceBad.withValues(alpha: 0.16)
        : accent.subtle;
    final foreground = widget.destructive
        ? colors.performanceBad
        : colors.textPrimary;
    final iconColor = widget.destructive
        ? colors.performanceBad
        : colors.textSecondary;

    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onPressed,
      child: MouseRegion(
        cursor: ShellMouseCursors.link,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: Motion.pill,
            curve: Motion.standard,
            height: 30.0,
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            decoration: BoxDecoration(
              color: _hovered ? hoverFill : Colors.transparent,
              borderRadius: theme.borderRadius(6.0),
            ),
            child: Row(
              children: <Widget>[
                Icon(widget.icon, size: 15.0, color: iconColor),
                const SizedBox(width: 9.0),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      color: foreground,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
