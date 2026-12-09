import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/motion.dart';
import 'package:denial_flutter_sdk/shell_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Active compositor-driven Aero Snap preview zone for a dragged window.
@immutable
class DesktopSnapPreviewState {
  const DesktopSnapPreviewState({
    required this.windowId,
    required this.monitorId,
    required this.rect,
    required this.maximized,
  });

  final int windowId;
  final int monitorId;
  final Rect rect;
  final bool maximized;

  @override
  bool operator ==(Object other) {
    return other is DesktopSnapPreviewState &&
        other.windowId == windowId &&
        other.monitorId == monitorId &&
        other.rect == rect &&
        other.maximized == maximized;
  }

  @override
  int get hashCode => Object.hash(windowId, monitorId, rect, maximized);
}

final desktopSnapPreviewProvider =
    NotifierProvider<DesktopSnapPreviewController, DesktopSnapPreviewState?>(
      DesktopSnapPreviewController.new,
    );

class DesktopSnapPreviewController extends Notifier<DesktopSnapPreviewState?> {
  @override
  DesktopSnapPreviewState? build() => null;

  void applyEvent(DenialWindowPlacementEvent event) {
    if (event.phase == DenialWindowPlacementPhase.end) {
      if (state == null || state!.windowId == event.windowId) {
        state = null;
      }
      return;
    }
    final next = DesktopSnapPreviewState(
      windowId: event.windowId,
      monitorId: event.monitorId,
      rect: event.contentRect,
      maximized: event.workspaceId != 0,
    );
    if (state != next) {
      state = next;
    }
  }

  void clearForWindow(int windowId) {
    if (state?.windowId == windowId) {
      state = null;
    }
  }

  void clear() {
    if (state != null) {
      state = null;
    }
  }
}

/// Denial-styled glass preview overlay for Aero Snap drag zones.
///
/// Animates enter (fade + gentle scale), smooth rectangle morphing across
/// adjacent snap zones (half / quarter / maximize), and exit fade-out while
/// staying strictly non-interactive behind the dragged window.
class DesktopSnapPreviewLayer extends ConsumerStatefulWidget {
  const DesktopSnapPreviewLayer({super.key});

  @override
  ConsumerState<DesktopSnapPreviewLayer> createState() =>
      _DesktopSnapPreviewLayerState();
}

class _DesktopSnapPreviewLayerState
    extends ConsumerState<DesktopSnapPreviewLayer>
    with TickerProviderStateMixin {
  static const double _inset = 6.0;

  late final AnimationController _visibilityController = AnimationController(
    vsync: this,
    duration: Motion.desktopPanelFadeOpen,
    reverseDuration: Motion.desktopPanelFadeClose,
  );
  late final AnimationController _rectController = AnimationController(
    vsync: this,
    duration: Motion.layoutTileReflow,
    value: 1.0,
  );

  Rect? _fromRect;
  Rect? _toRect;
  bool _maximized = false;

  Rect? get _currentRect {
    final target = _toRect;
    if (target == null) {
      return null;
    }
    final start = _fromRect;
    if (start == null || _rectController.value >= 1.0) {
      return target;
    }
    final curved = Motion.md3Emphasized.transform(_rectController.value);
    return Rect.lerp(start, target, curved) ?? target;
  }

  @override
  void initState() {
    super.initState();
    _visibilityController.addStatusListener(_handleVisibilityStatus);
    final initial = ref.read(desktopSnapPreviewProvider);
    if (initial != null) {
      _fromRect = initial.rect;
      _toRect = initial.rect;
      _maximized = initial.maximized;
      _visibilityController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _visibilityController.removeStatusListener(_handleVisibilityStatus);
    _visibilityController.dispose();
    _rectController.dispose();
    super.dispose();
  }

  void _handleVisibilityStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        ref.read(desktopSnapPreviewProvider) == null &&
        mounted) {
      setState(() {
        _fromRect = null;
        _toRect = null;
      });
    }
  }

  void _applyPreview(
    DesktopSnapPreviewState? next, {
    required bool reduceMotion,
  }) {
    if (next == null) {
      if (_visibilityController.status == AnimationStatus.dismissed) {
        return;
      }
      if (reduceMotion) {
        _visibilityController.value = 0.0;
        _fromRect = null;
        _toRect = null;
      } else {
        _visibilityController.reverse();
      }
      return;
    }

    final wasHidden = _visibilityController.status == AnimationStatus.dismissed;
    _maximized = next.maximized;
    if (wasHidden || _toRect == null || reduceMotion) {
      _fromRect = next.rect;
      _toRect = next.rect;
      _rectController.value = 1.0;
    } else if (_toRect != next.rect) {
      _fromRect = _currentRect ?? _toRect;
      _toRect = next.rect;
      _rectController.forward(from: 0.0);
    }

    if (reduceMotion) {
      _visibilityController.value = 1.0;
    } else {
      _visibilityController.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    ref.listen<DesktopSnapPreviewState?>(
      desktopSnapPreviewProvider,
      (previous, next) {
        if (previous == next) {
          return;
        }
        setState(() => _applyPreview(next, reduceMotion: reduceMotion));
      },
    );

    if (_toRect == null &&
        _visibilityController.status == AnimationStatus.dismissed) {
      return const SizedBox.shrink();
    }

    final theme = context.shellTheme;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[
          _visibilityController,
          _rectController,
        ]),
        builder: (context, _) {
          final rawRect = _currentRect;
          final rawVisibility = _visibilityController.value;
          if (rawRect == null || rawRect.isEmpty || rawVisibility <= 0.001) {
            return const SizedBox.shrink();
          }
          final curve =
              _visibilityController.status == AnimationStatus.reverse
              ? Motion.md3EmphasizedAccelerate
              : Motion.md3EmphasizedDecelerate;
          final t = reduceMotion
              ? rawVisibility
              : curve.transform(rawVisibility).clamp(0.0, 1.0);
          final insetRect =
              rawRect.width > _inset * 4 && rawRect.height > _inset * 4
              ? rawRect.deflate(_inset)
              : rawRect;
          final radius = _maximized
              ? theme.outerBorderRadius(10.0)
              : theme.outerBorderRadius(14.0);
          final scale = 0.95 + 0.05 * t;
          final surfaceTint = Color.lerp(
            theme.colors.panelBackground,
            theme.accent,
            theme.brightness == Brightness.dark ? 0.18 : 0.14,
          )!;
          final fillTop = theme
              .panelColor(surfaceTint)
              .withValues(alpha: (theme.effectivePanelOpacity * 0.62) * t);
          final fillBottom = theme
              .panelColor(theme.colors.panelBackgroundBottom)
              .withValues(alpha: (theme.effectivePanelOpacity * 0.48) * t);

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Positioned.fromRect(
                rect: insetRect,
                child: Transform.scale(
                  scale: scale,
                  child: ShellBackdropBlur(
                    blur: theme.effectivePanelOpacity < 1.0,
                    opacity: AlwaysStoppedAnimation<double>(t),
                    borderRadius: radius,
                    blendMode: BlendMode.srcOver,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[fillTop, fillBottom],
                        ),
                        border: Border.all(
                          color: theme.accent.withValues(alpha: 0.72 * t),
                          width: 1.5,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: theme.colors.shadow.withValues(
                              alpha: 0.24 * t,
                            ),
                            blurRadius: 22.0,
                            offset: const Offset(0.0, 6.0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
