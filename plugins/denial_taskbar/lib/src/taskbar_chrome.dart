import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/platform.dart'
    show DenialShellAction, DenialShellActionEvent;
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart' show denialBridgeProvider;
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Exposes the taskbar's resolved [ShellSurfaceEnvironment] so overlays,
/// tooltips, previews, and drag proxies resolve output bounds and physical
/// pixel alignment accurately.
class TaskbarEnvironmentScope extends InheritedWidget {
  const TaskbarEnvironmentScope({
    required this.environment,
    required super.child,
    super.key,
  });

  final ShellSurfaceEnvironment environment;

  static ShellSurfaceEnvironment of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<TaskbarEnvironmentScope>();
    if (scope == null) {
      throw StateError('TaskbarEnvironmentScope is missing.');
    }
    return scope.environment;
  }

  static ShellSurfaceEnvironment? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<TaskbarEnvironmentScope>()
        ?.environment;
  }

  @override
  bool updateShouldNotify(covariant TaskbarEnvironmentScope oldWidget) =>
      oldWidget.environment.output.monitorId != environment.output.monitorId ||
      oldWidget.environment.output.logicalRect !=
          environment.output.logicalRect ||
      oldWidget.environment.output.scale != environment.output.scale ||
      oldWidget.environment.shellScale != environment.shellScale ||
      oldWidget.environment.settings.layout.taskbarIconAlignment !=
          environment.settings.layout.taskbarIconAlignment;
}

/// Effective device-pixel ratio for snapping taskbar geometry on fractional-
/// scaled outputs (e.g. `1.25x` -> `0.8` logical pixel step).
double taskbarDevicePixelRatio(BuildContext context) {
  final envScale = TaskbarEnvironmentScope.maybeOf(context)?.output.scale;
  if (envScale != null && envScale.isFinite && envScale > 0) {
    return envScale;
  }
  final mq = MediaQuery.devicePixelRatioOf(context);
  return mq.isFinite && mq > 0 ? mq : 1.0;
}

double taskbarSnapToPixel(double value, double dpr) {
  if (!value.isFinite || !dpr.isFinite || dpr <= 0) return value;
  return (value * dpr).roundToDouble() / dpr;
}

Offset taskbarSnapOffset(Offset offset, double dpr) => Offset(
  taskbarSnapToPixel(offset.dx, dpr),
  taskbarSnapToPixel(offset.dy, dpr),
);

/// Resolves the current monitor's usable bounds inside the enclosing [Overlay].
Rect taskbarOverlayOutputRect(
  BuildContext context,
  OverlayChildLayoutInfo layout,
) {
  final overlayRect = Offset.zero & layout.overlaySize;
  final env = TaskbarEnvironmentScope.maybeOf(context);
  if (env == null) return overlayRect;
  if (env.shellScale != 1.0) {
    return overlayRect;
  }
  final intersected = env.output.logicalRect.intersect(overlayRect);
  return intersected.isEmpty ? overlayRect : intersected;
}

Rect taskbarAnchorRectInOverlay(OverlayChildLayoutInfo layout) =>
    MatrixUtils.transformRect(
      layout.childPaintTransform,
      Offset.zero & layout.childSize,
    );

/// Brightness-aware color tokens for the taskbar and its flyouts.
///
/// Resting transparent colors match the exact RGB of their hovered target with
/// `alpha: 0`, so `Color.lerp` interpolates alpha alone and never flashes
/// through dark `0x00000000` charcoal in Light Mode.
@immutable
class TaskbarPalette {
  const TaskbarPalette({
    required this.isLight,
    required this.barTop,
    required this.barBottom,
    required this.topHairline,
    required this.flyoutTop,
    required this.flyoutBottom,
    required this.flyoutBorder,
    required this.divider,
    required this.pillIdle,
    required this.pillHover,
    required this.pillPressed,
    required this.pillSubtle,
    required this.pillSubtleHover,
    required this.pillActive,
    required this.pillActiveHover,
    required this.cardFill,
    required this.cardHoverFill,
    required this.cardActiveFill,
    required this.iconButtonFill,
    required this.iconButtonHoverFill,
    required this.menuIdleFill,
    required this.menuHoverFill,
    required this.menuSelectedFill,
    required this.destructiveIdleFill,
    required this.destructiveHoverFill,
  });

  factory TaskbarPalette.of(ShellThemeData theme) {
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final isLight = theme.brightness == Brightness.light;
    final isGlass = theme.transparencyMode == ShellTransparencyMode.glass;

    if (isLight) {
      final barAlpha = isGlass
          ? math.max(theme.effectivePanelOpacity, 0.64)
          : theme.effectivePanelOpacity;
      final flyoutAlpha = isGlass
          ? math.max(theme.effectivePanelOpacity, 0.78)
          : math.max(theme.effectivePanelOpacity, 0.88);
      return TaskbarPalette(
        isLight: true,
        barTop: const Color(0xfff8f8fc).withValues(alpha: barAlpha),
        barBottom: const Color(0xfff1f2f8).withValues(alpha: barAlpha),
        topHairline: const Color(0x181b1b21),
        flyoutTop: const Color(0xfffafafd).withValues(alpha: flyoutAlpha),
        flyoutBottom: const Color(0xfff2f3f9).withValues(alpha: flyoutAlpha),
        flyoutBorder: const Color(0x1e1b1b21),
        divider: const Color(0x141b1b21),
        pillIdle: const Color(0x001b1b21),
        pillHover: const Color(0x161b1b21),
        pillPressed: const Color(0x0e1b1b21),
        pillSubtle: const Color(0x0f1b1b21),
        pillSubtleHover: const Color(0x201b1b21),
        pillActive: Color.alphaBlend(
          accent.primary.withValues(alpha: 0.18),
          const Color(0xbaffffff),
        ),
        pillActiveHover: Color.alphaBlend(
          accent.primary.withValues(alpha: 0.25),
          const Color(0xccffffff),
        ),
        cardFill: const Color(0x8cffffff),
        cardHoverFill: const Color(0xc2ffffff),
        cardActiveFill: Color.alphaBlend(
          accent.primary.withValues(alpha: 0.16),
          const Color(0xdcffffff),
        ),
        iconButtonFill: const Color(0x101b1b21),
        iconButtonHoverFill: const Color(0x1f1b1b21),
        menuIdleFill: const Color(0x001b1b21),
        menuHoverFill: const Color(0x141b1b21),
        menuSelectedFill: Color.alphaBlend(
          accent.primary.withValues(alpha: 0.15),
          const Color(0xb8ffffff),
        ),
        destructiveIdleFill: colors.performanceBad.withValues(alpha: 0.0),
        destructiveHoverFill: colors.performanceBad.withValues(alpha: 0.15),
      );
    }

    return TaskbarPalette(
      isLight: false,
      barTop: theme.panelColor(colors.panelBackground),
      barBottom: theme.panelColor(colors.panelBackgroundBottom),
      topHairline: const Color(0x22ffffff),
      flyoutTop: theme.panelColor(colors.panelBackground),
      flyoutBottom: theme.panelColor(colors.panelBackgroundBottom),
      flyoutBorder: colors.hairline,
      divider: colors.hairlineSoft,
      pillIdle: const Color(0x00ffffff),
      pillHover: const Color(0x1affffff),
      pillPressed: const Color(0x10ffffff),
      pillSubtle: const Color(0x12ffffff),
      pillSubtleHover: const Color(0x24ffffff),
      pillActive: accent.mutedContainer.withValues(alpha: 0.76),
      pillActiveHover: accent.mutedContainer.withValues(alpha: 0.90),
      cardFill: colors.surfaceContainer.withValues(alpha: 0.42),
      cardHoverFill: colors.surfaceContainerHighest.withValues(alpha: 0.62),
      cardActiveFill: accent.mutedContainer.withValues(alpha: 0.74),
      iconButtonFill: const Color(0x16ffffff),
      iconButtonHoverFill: const Color(0x28ffffff),
      menuIdleFill: const Color(0x00ffffff),
      menuHoverFill: const Color(0x18ffffff),
      menuSelectedFill: accent.mutedContainer.withValues(alpha: 0.46),
      destructiveIdleFill: colors.performanceBad.withValues(alpha: 0.0),
      destructiveHoverFill: colors.performanceBad.withValues(alpha: 0.18),
    );
  }

  final bool isLight;
  final Color barTop;
  final Color barBottom;
  final Color topHairline;
  final Color flyoutTop;
  final Color flyoutBottom;
  final Color flyoutBorder;
  final Color divider;
  final Color pillIdle;
  final Color pillHover;
  final Color pillPressed;
  final Color pillSubtle;
  final Color pillSubtleHover;
  final Color pillActive;
  final Color pillActiveHover;
  final Color cardFill;
  final Color cardHoverFill;
  final Color cardActiveFill;
  final Color iconButtonFill;
  final Color iconButtonHoverFill;
  final Color menuIdleFill;
  final Color menuHoverFill;
  final Color menuSelectedFill;
  final Color destructiveIdleFill;
  final Color destructiveHoverFill;
}

/// Shared coordination for mutually exclusive taskbar popups, tooltips, and
/// seamless hover preview handoff between adjacent running application icons.
class TaskbarOverlayCoordinator extends ChangeNotifier {
  Object? _owner;
  VoidCallback? _dismiss;
  bool _previewOpen = false;
  bool _dragging = false;
  DateTime? _lastPreviewClosedAt;

  bool get hasActiveOverlay => _owner != null;
  bool get isPreviewOpen => _previewOpen;
  bool get isDragging => _dragging;

  bool get canInstantSwitchPreview {
    if (_previewOpen) return true;
    final closedAt = _lastPreviewClosedAt;
    if (closedAt == null) return false;
    return DateTime.now().difference(closedAt) <
        const Duration(milliseconds: 240);
  }

  void claim(Object owner, VoidCallback dismiss, {bool isPreview = false}) {
    final previousOwner = _owner;
    final previousDismiss = _dismiss;
    final wasPreview = _previewOpen;
    if (previousOwner != null && !identical(previousOwner, owner)) {
      _owner = owner;
      _dismiss = dismiss;
      _previewOpen = isPreview;
      if (wasPreview && !isPreview) {
        _lastPreviewClosedAt = DateTime.now();
      }
      previousDismiss?.call();
      notifyListeners();
      return;
    }
    _owner = owner;
    _dismiss = dismiss;
    _previewOpen = isPreview;
    notifyListeners();
  }

  void release(Object owner, {bool wasPreview = false}) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _dismiss = null;
    if (wasPreview || _previewOpen) {
      _lastPreviewClosedAt = DateTime.now();
    }
    _previewOpen = false;
    notifyListeners();
  }

  void dismissAll() {
    final dismiss = _dismiss;
    final wasPreview = _previewOpen;
    _owner = null;
    _dismiss = null;
    _previewOpen = false;
    if (wasPreview) {
      _lastPreviewClosedAt = DateTime.now();
    }
    dismiss?.call();
    notifyListeners();
  }

  void setDragging(bool value) {
    if (_dragging == value) return;
    _dragging = value;
    notifyListeners();
  }
}

class TaskbarOverlayScope extends InheritedNotifier<TaskbarOverlayCoordinator> {
  const TaskbarOverlayScope({
    required TaskbarOverlayCoordinator coordinator,
    required super.child,
    super.key,
  }) : super(notifier: coordinator);

  static TaskbarOverlayCoordinator of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<TaskbarOverlayScope>();
    if (scope == null || scope.notifier == null) {
      throw StateError('TaskbarOverlayScope is missing.');
    }
    return scope.notifier!;
  }

  static TaskbarOverlayCoordinator? maybeRead(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<TaskbarOverlayScope>()
        ?.notifier;
  }
}

/// Tracks pointer presses inside an open taskbar flyout and its anchor button,
/// dismissing the flyout passively when the user clicks anywhere else — whether
/// on a Flutter shell surface OR inside a maximized/floating Wayland/Xwayland
/// client window (`DenialShellAction.clientPointerPressed`).
class TaskbarOutsideDismissController {
  final Set<int> _insidePointers = <int>{};

  void noteInsidePointerDown(PointerDownEvent event) {
    _insidePointers.add(event.pointer);
  }

  bool consumeInsidePointer(int pointer) => _insidePointers.remove(pointer);

  void clear() => _insidePointers.clear();
}

class TaskbarOutsideDismissLayer extends ConsumerStatefulWidget {
  const TaskbarOutsideDismissLayer({
    required this.active,
    required this.debugLabel,
    required this.controller,
    required this.onDismiss,
    this.suspended = false,
    super.key,
  });

  final bool active;
  final String debugLabel;
  final TaskbarOutsideDismissController controller;
  final VoidCallback onDismiss;
  final bool suspended;

  @override
  ConsumerState<TaskbarOutsideDismissLayer> createState() =>
      _TaskbarOutsideDismissLayerState();
}

class _TaskbarOutsideDismissLayerState
    extends ConsumerState<TaskbarOutsideDismissLayer> {
  StreamSubscription<DenialShellActionEvent>? _shellActionSubscription;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
    _shellActionSubscription = ref
        .read(denialBridgeProvider)
        .shellActions
        .listen(_handleShellAction);
  }

  void _handleShellAction(DenialShellActionEvent event) {
    if (event.action != DenialShellAction.clientPointerPressed) {
      return;
    }
    if (!mounted || !widget.active || widget.suspended) {
      return;
    }
    widget.controller.clear();
    widget.onDismiss();
  }

  void _handlePointerEvent(PointerEvent event) {
    if (!widget.active || widget.suspended || event is! PointerDownEvent) {
      return;
    }
    final pointer = event.pointer;
    scheduleMicrotask(() {
      if (!mounted || !widget.active || widget.suspended) {
        widget.controller.consumeInsidePointer(pointer);
        return;
      }
      if (widget.controller.consumeInsidePointer(pointer)) {
        return;
      }
      widget.onDismiss();
    });
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handlePointerEvent,
    );
    unawaited(_shellActionSubscription?.cancel());
    widget.controller.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShellInputRegion(
      debugLabel: '${widget.debugLabel} outside observer',
      active: widget.active && !widget.suspended,
      pointerPolicy: ShellPointerPolicy.none,
      keyboardPolicy: ShellKeyboardPolicy.none,
      observeClientPointerPresses: true,
      child: const SizedBox.shrink(),
    );
  }
}

Duration taskbarScaledDuration(
  BuildContext context,
  WidgetRef ref,
  Duration base,
) {
  if (MediaQuery.disableAnimationsOf(context)) return Duration.zero;
  final scale = ref.watch(
    shellSettingsProvider.select((s) => s.animations.durationScale),
  );
  if (scale <= 0) return Duration.zero;
  return Duration(milliseconds: (base.inMilliseconds * scale).round());
}

Duration taskbarReadScaledDuration(
  BuildContext context,
  WidgetRef ref,
  Duration base,
) {
  if (MediaQuery.disableAnimationsOf(context)) return Duration.zero;
  final scale = ref.read(
    shellSettingsProvider.select((s) => s.animations.durationScale),
  );
  if (scale <= 0) return Duration.zero;
  return Duration(milliseconds: (base.inMilliseconds * scale).round());
}

/// Shared Denial glass flyout surface using `BlendMode.srcOver` (preserving
/// anti-aliased edge coverage on single-sampled framebuffers) and dropping
/// transform layers once settled so text and glyphs render 1:1 on device pixels.
class TaskbarGlassFlyout extends StatefulWidget {
  const TaskbarGlassFlyout({
    required this.animation,
    required this.child,
    this.scaleAlignment = Alignment.bottomCenter,
    this.slideDistance = 8.0,
    this.baseRadius = 14.0,
    super.key,
  });

  final Animation<double> animation;
  final Widget child;
  final Alignment scaleAlignment;
  final double slideDistance;
  final double baseRadius;

  @override
  State<TaskbarGlassFlyout> createState() => _TaskbarGlassFlyoutState();
}

class _TaskbarGlassFlyoutState extends State<TaskbarGlassFlyout> {
  late CurvedAnimation _curved = _createCurve(widget.animation);

  static CurvedAnimation _createCurve(Animation<double> parent) =>
      CurvedAnimation(
        parent: parent,
        curve: Motion.md3EmphasizedDecelerate,
        reverseCurve: Motion.md3EmphasizedAccelerate,
      );

  @override
  void didUpdateWidget(covariant TaskbarGlassFlyout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curved.dispose();
      _curved = _createCurve(widget.animation);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final dpr = taskbarDevicePixelRatio(context);
    final radius = theme.outerBorderRadius(widget.baseRadius);

    return AnimatedBuilder(
      animation: _curved,
      builder: (context, builtChild) {
        final t = _curved.value.clamp(0.0, 1.0);
        if (t >= 0.999) {
          return builtChild!;
        }
        return Transform.translate(
          offset: Offset(
            0,
            taskbarSnapToPixel(widget.slideDistance * (1 - t), dpr),
          ),
          child: Transform.scale(
            scale: 0.96 + 0.04 * t,
            alignment: widget.scaleAlignment,
            child: builtChild,
          ),
        );
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: colors.shadow,
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ShellBackdropBlur(
          blur: theme.effectivePanelOpacity < 1,
          blendMode: BlendMode.srcOver,
          opacity: _curved,
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [palette.flyoutTop, palette.flyoutBottom],
              ),
              border: Border.all(
                color: palette.flyoutBorder,
                width: 1.0 / dpr,
              ),
            ),
            child: ShellDefaultTextStyle(child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// Anchored glass flyout controller handling animation, keyboard focus,
/// passive outside-press & Escape dismissal, monitor clamping, and mutual
/// exclusion without freezing native client windows or leaving focus rings.
enum TaskbarFlyoutHorizontalAnchor { center, trailing, leading }

class TaskbarFlyoutAnchor extends ConsumerStatefulWidget {
  const TaskbarFlyoutAnchor({
    required this.monitorId,
    required this.debugLabel,
    required this.flyoutWidth,
    required this.maxFlyoutHeight,
    required this.flyoutBuilder,
    required this.childBuilder,
    this.horizontalAnchor = TaskbarFlyoutHorizontalAnchor.center,
    this.onOpen,
    this.onClose,
    this.onEscapeOverride,
    this.extraShortcuts,
    super.key,
  });

  final int monitorId;
  final String debugLabel;
  final double flyoutWidth;
  final double maxFlyoutHeight;
  final TaskbarFlyoutHorizontalAnchor horizontalAnchor;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  /// Optional Escape interceptor; returning `true` consumes Escape (e.g. closing
  /// an inline sub-prompt) without dismissing the flyout itself.
  final bool Function()? onEscapeOverride;
  final Map<ShortcutActivator, VoidCallback>? extraShortcuts;
  final Widget Function(BuildContext context, VoidCallback close) flyoutBuilder;
  final Widget Function(
    BuildContext context,
    bool open,
    VoidCallback toggle,
    VoidCallback openFlyout,
    VoidCallback closeFlyout,
    FocusNode buttonFocus,
  )
  childBuilder;

  @override
  ConsumerState<TaskbarFlyoutAnchor> createState() =>
      _TaskbarFlyoutAnchorState();
}

class _TaskbarFlyoutAnchorState extends ConsumerState<TaskbarFlyoutAnchor>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _buttonFocus = FocusNode(
    debugLabel: 'Taskbar flyout anchor',
    canRequestFocus: false,
  );
  final _flyoutFocus = FocusNode(debugLabel: 'Taskbar flyout surface');
  final _dismissController = TaskbarOutsideDismissController();
  final _owner = Object();
  late final AnimationController _animation =
      AnimationController(
        vsync: this,
        duration: Motion.desktopPanelFadeOpen,
        reverseDuration: Motion.desktopPanelFadeClose,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted && !_open) {
          if (_portal.isShowing) {
            _portal.hide();
          }
          setState(() {});
        }
      });

  bool _open = false;
  TaskbarOverlayCoordinator? _coordinator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _coordinator = TaskbarOverlayScope.maybeRead(context);
    if (!ShellSurfacePresentation.visibleOf(context) &&
        (_open || _portal.isShowing)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ShellSurfacePresentation.visibleOf(context)) {
          _close(immediate: true);
        }
      });
    }
  }

  void _openFlyout() {
    if (!mounted || !ShellSurfacePresentation.visibleOf(context)) return;
    if (_open) return;
    _coordinator?.claim(_owner, _close);
    _animation
      ..duration = taskbarReadScaledDuration(
        context,
        ref,
        Motion.desktopPanelFadeOpen,
      )
      ..reverseDuration = taskbarReadScaledDuration(
        context,
        ref,
        Motion.desktopPanelFadeClose,
      );
    setState(() => _open = true);
    if (!_portal.isShowing) {
      _portal.show();
    }
    if (_animation.duration == Duration.zero) {
      _animation.value = 1;
    } else {
      _animation.forward(from: _animation.value);
    }
    widget.onOpen?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open) {
        _flyoutFocus.requestFocus();
      }
    });
  }

  void _close({bool immediate = false}) {
    if (!_open && !_portal.isShowing) return;
    final wasOpen = _open;
    _open = false;
    _dismissController.clear();
    _coordinator?.release(_owner);
    if (_flyoutFocus.hasFocus) {
      _flyoutFocus.unfocus();
    }
    if (wasOpen) {
      widget.onClose?.call();
    }
    if (!mounted) return;
    _animation.reverseDuration = taskbarReadScaledDuration(
      context,
      ref,
      Motion.desktopPanelFadeClose,
    );
    if (immediate || _animation.reverseDuration == Duration.zero) {
      _animation.value = 0;
      if (_portal.isShowing) _portal.hide();
      setState(() {});
    } else {
      setState(() {});
      _animation.reverse();
    }
  }

  void _toggle() {
    if (_open) {
      _close();
    } else {
      _openFlyout();
    }
  }

  void _handleEscape() {
    if (widget.onEscapeOverride?.call() ?? false) {
      return;
    }
    _close();
  }

  @override
  void dispose() {
    _coordinator?.release(_owner);
    _dismissController.clear();
    _animation.dispose();
    _buttonFocus.dispose();
    _flyoutFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (_open) {
            _dismissController.noteInsidePointerDown(event);
          }
        },
        child: widget.childBuilder(
          context,
          _open,
          _toggle,
          _openFlyout,
          _close,
          _buttonFocus,
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context, OverlayChildLayoutInfo layout) {
    final anchor = taskbarAnchorRectInOverlay(layout);
    final output = taskbarOverlayOutputRect(context, layout);
    final dpr = taskbarDevicePixelRatio(context);
    final width = taskbarSnapToPixel(
      math.min(widget.flyoutWidth, math.max(0.0, output.width - 16)),
      dpr,
    );
    final maxHeight = taskbarSnapToPixel(
      math.min(
        widget.maxFlyoutHeight,
        math.max(0.0, anchor.top - output.top - 16),
      ),
      dpr,
    );
    if (width <= 0 || maxHeight <= 0) return const SizedBox.shrink();

    final preferredLeft = switch (widget.horizontalAnchor) {
      TaskbarFlyoutHorizontalAnchor.center => anchor.center.dx - width / 2,
      TaskbarFlyoutHorizontalAnchor.trailing => anchor.right - width,
      TaskbarFlyoutHorizontalAnchor.leading => anchor.left,
    };
    final left = taskbarSnapToPixel(
      preferredLeft.clamp(
        output.left + 8,
        math.max(output.left + 8, output.right - 8 - width),
      ),
      dpr,
    );
    final bottom = taskbarSnapToPixel(
      layout.overlaySize.height - anchor.top + 8,
      dpr,
    );
    final scaleAlignment = switch (widget.horizontalAnchor) {
      TaskbarFlyoutHorizontalAnchor.center => Alignment.bottomCenter,
      TaskbarFlyoutHorizontalAnchor.trailing => Alignment.bottomRight,
      TaskbarFlyoutHorizontalAnchor.leading => Alignment.bottomLeft,
    };

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      ...?widget.extraShortcuts,
    };

    return Stack(
      children: [
        TaskbarOutsideDismissLayer(
          active: _open,
          debugLabel: widget.debugLabel,
          controller: _dismissController,
          onDismiss: _close,
        ),
        Positioned(
          left: left,
          bottom: bottom,
          width: width,
          child: ShellInputRegion(
            debugLabel: widget.debugLabel,
            active: _open,
            pointerPolicy: ShellPointerPolicy.childBounds,
            keyboardPolicy: _open
                ? ShellKeyboardPolicy.capture
                : ShellKeyboardPolicy.none,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _dismissController.noteInsidePointerDown,
              child: CallbackShortcuts(
                bindings: bindings,
                child: Focus(
                  focusNode: _flyoutFocus,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: TaskbarGlassFlyout(
                      animation: _animation,
                      scaleAlignment: scaleAlignment,
                      child: widget.flyoutBuilder(context, _close),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Crisp Denial-glass hover tooltip measured at its true intrinsic width and
/// snapped to physical pixels.
class TaskbarTooltip extends ConsumerStatefulWidget {
  const TaskbarTooltip({
    required this.message,
    required this.monitorId,
    required this.child,
    this.enabled = true,
    super.key,
  });

  final String message;
  final int monitorId;
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<TaskbarTooltip> createState() => _TaskbarTooltipState();
}

class _TaskbarTooltipState extends ConsumerState<TaskbarTooltip>
    with SingleTickerProviderStateMixin {
  static const _hoverDelay = Duration(milliseconds: 400);

  final _portal = OverlayPortalController();
  late final AnimationController _animation =
      AnimationController(
        vsync: this,
        duration: Motion.pill,
        reverseDuration: Motion.pill,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted && !_showing) {
          if (_portal.isShowing) _portal.hide();
        }
      });

  Timer? _timer;
  bool _hovered = false;
  bool _showing = false;
  TaskbarOverlayCoordinator? _coordinator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TaskbarOverlayScope.maybeRead(context);
    if (!identical(_coordinator, next)) {
      _coordinator?.removeListener(_handleCoordinatorChange);
      _coordinator = next;
      _coordinator?.addListener(_handleCoordinatorChange);
    }
    if (!ShellSurfacePresentation.visibleOf(context)) {
      _hide(immediate: true);
    }
  }

  void _handleCoordinatorChange() {
    final coordinator = _coordinator;
    if (coordinator != null &&
        (coordinator.hasActiveOverlay || coordinator.isDragging)) {
      _hide(immediate: true);
    }
  }

  @override
  void didUpdateWidget(covariant TaskbarTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.message.isEmpty) {
      _hide(immediate: true);
    }
  }

  void _enter() {
    _hovered = true;
    if (!widget.enabled || widget.message.isEmpty) return;
    final coordinator = _coordinator;
    if (coordinator != null &&
        (coordinator.hasActiveOverlay || coordinator.isDragging)) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(_hoverDelay, _show);
  }

  void _leave() {
    _hovered = false;
    _hide();
  }

  void _show() {
    if (!mounted || !_hovered || !widget.enabled || widget.message.isEmpty) {
      return;
    }
    if (!ShellSurfacePresentation.visibleOf(context)) return;
    final coordinator = _coordinator;
    if (coordinator != null &&
        (coordinator.hasActiveOverlay || coordinator.isDragging)) {
      return;
    }
    _showing = true;
    final duration = taskbarReadScaledDuration(context, ref, Motion.pill);
    _animation
      ..duration = duration
      ..reverseDuration = duration;
    if (!_portal.isShowing) _portal.show();
    if (duration == Duration.zero) {
      _animation.value = 1;
    } else {
      _animation.forward(from: _animation.value);
    }
  }

  void _hide({bool immediate = false}) {
    _timer?.cancel();
    _timer = null;
    if (!_showing && !_portal.isShowing) return;
    _showing = false;
    if (!mounted) return;
    if (immediate || MediaQuery.disableAnimationsOf(context)) {
      _animation.value = 0;
      if (_portal.isShowing) _portal.hide();
    } else {
      _animation.reverse();
    }
  }

  @override
  void dispose() {
    _coordinator?.removeListener(_handleCoordinatorChange);
    _timer?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, layout) {
        final anchor = taskbarAnchorRectInOverlay(layout);
        final output = taskbarOverlayOutputRect(context, layout);
        final dpr = taskbarDevicePixelRatio(context);
        final maxWidth = math.min(260.0, math.max(0.0, output.width - 16));
        if (maxWidth <= 0) return const SizedBox.shrink();
        final theme = context.shellTheme;
        final colors = theme.colors;
        final palette = TaskbarPalette.of(theme);
        final radius = theme.outerBorderRadius(8);
        return Positioned.fill(
          child: IgnorePointer(
            child: CustomSingleChildLayout(
              delegate: _TooltipLayoutDelegate(
                anchor: anchor,
                output: output,
                maxWidth: maxWidth,
                dpr: dpr,
              ),
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, child) {
                  final t = Motion.standard.transform(
                    _animation.value.clamp(0.0, 1.0),
                  );
                  if (t >= 0.999) return child!;
                  return Transform.translate(
                    offset: Offset(0, taskbarSnapToPixel(4 * (1 - t), dpr)),
                    child: child,
                  );
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadowSoft,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ShellBackdropBlur(
                    blur: theme.effectivePanelOpacity < 1,
                    blendMode: BlendMode.srcOver,
                    opacity: _animation,
                    borderRadius: radius,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [palette.flyoutTop, palette.flyoutBottom],
                        ),
                        borderRadius: radius,
                        border: Border.all(
                          color: palette.flyoutBorder,
                          width: 1.0 / dpr,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.text.base.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.textPrimary,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Listener(
        onPointerDown: (_) => _hide(immediate: true),
        child: MouseRegion(
          onEnter: (_) => _enter(),
          onExit: (_) => _leave(),
          child: widget.child,
        ),
      ),
    );
  }
}

class _TooltipLayoutDelegate extends SingleChildLayoutDelegate {
  const _TooltipLayoutDelegate({
    required this.anchor,
    required this.output,
    required this.maxWidth,
    required this.dpr,
  });

  final Rect anchor;
  final Rect output;
  final double maxWidth;
  final double dpr;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = output.left + 8.0;
    final maxX = math.max(minX, output.right - 8.0 - childSize.width);
    final dx = (anchor.center.dx - childSize.width / 2.0).clamp(minX, maxX);
    final minY = output.top + 8.0;
    final dy = math.max(minY, anchor.top - childSize.height - 8.0);
    return taskbarSnapOffset(Offset(dx, dy), dpr);
  }

  @override
  bool shouldRelayout(covariant _TooltipLayoutDelegate oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.output != output ||
      oldDelegate.maxWidth != maxWidth ||
      oldDelegate.dpr != dpr;
}

/// Borderless Denial-styled taskbar button with unified 40px rhythm, pure
/// alpha-interpolated background fills (never focus outline borders), and
/// optional secondary/middle click & scroll wheel handlers.
class TaskbarInteractivePill extends ConsumerStatefulWidget {
  const TaskbarInteractivePill({
    required this.child,
    required this.semanticLabel,
    this.onTap,
    this.onSecondaryTap,
    this.onMiddleTap,
    this.onScroll,
    this.active = false,
    this.subtleActive = false,
    this.enabled = true,
    this.expanded = false,
    this.focusNode,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.minWidth = 40,
    this.height = 40,
    this.baseRadius = 8,
    this.tooltip,
    this.monitorId,
    super.key,
  });

  final Widget child;
  final String semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;
  final VoidCallback? onMiddleTap;
  final ValueChanged<double>? onScroll;
  final bool active;
  final bool subtleActive;
  final bool enabled;
  final bool expanded;
  final FocusNode? focusNode;
  final EdgeInsetsGeometry padding;
  final double minWidth;
  final double height;
  final double baseRadius;
  final String? tooltip;
  final int? monitorId;

  @override
  ConsumerState<TaskbarInteractivePill> createState() =>
      _TaskbarInteractivePillState();
}

class _TaskbarInteractivePillState
    extends ConsumerState<TaskbarInteractivePill> {
  bool _hovered = false;
  bool _pressed = false;

  void _handleSignal(PointerSignalEvent event) {
    final onScroll = widget.onScroll;
    if (onScroll == null || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    final dx = event.scrollDelta.dx;
    final axis = dy.abs() >= dx.abs() ? -dy : dx;
    if (axis == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      onScroll(axis.sign);
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final palette = TaskbarPalette.of(theme);
    final duration = taskbarScaledDuration(context, ref, Motion.pill);
    final radius = theme.borderRadius(widget.baseRadius);
    final interactive =
        widget.enabled &&
        (widget.onTap != null ||
            widget.onSecondaryTap != null ||
            widget.onMiddleTap != null);

    final Color background;
    if (widget.active) {
      background = _hovered ? palette.pillActiveHover : palette.pillActive;
    } else if (widget.subtleActive) {
      background = _hovered ? palette.pillSubtleHover : palette.pillSubtle;
    } else if (_pressed) {
      background = palette.pillPressed;
    } else if (_hovered) {
      background = palette.pillHover;
    } else {
      background = palette.pillIdle;
    }

    Widget content = Semantics(
      button: true,
      enabled: widget.enabled,
      selected: widget.active,
      expanded: widget.expanded ? true : null,
      label: widget.semanticLabel,
      onTap: widget.enabled ? widget.onTap : null,
      child: MouseRegion(
        cursor: interactive ? services.linkCursor : services.normalCursor,
        onEnter: (_) {
          if (interactive) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered || _pressed) {
            setState(() {
              _hovered = false;
              _pressed = false;
            });
          }
        },
        child: Listener(
          onPointerSignal: _handleSignal,
          onPointerDown: (event) {
            if (!widget.enabled) return;
            if (event.buttons == kPrimaryMouseButton && widget.onTap != null) {
              setState(() => _pressed = true);
            } else if (event.buttons == kMiddleMouseButton) {
              widget.onMiddleTap?.call();
            }
          },
          onPointerUp: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          onPointerCancel: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onTap : null,
            onSecondaryTap: widget.enabled ? widget.onSecondaryTap : null,
            child: AnimatedContainer(
              duration: duration,
              curve: Motion.standard,
              constraints: BoxConstraints(
                minWidth: widget.minWidth,
                minHeight: widget.height,
                maxHeight: widget.height,
              ),
              padding: widget.padding,
              decoration: BoxDecoration(
                color: background,
                borderRadius: radius,
              ),
              child: Center(widthFactor: 1, child: widget.child),
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null &&
        widget.tooltip!.isNotEmpty &&
        widget.monitorId != null) {
      content = TaskbarTooltip(
        message: widget.tooltip!,
        monitorId: widget.monitorId!,
        enabled: !widget.expanded,
        child: content,
      );
    }
    return content;
  }
}

/// Denial-glass menu item without focus outline borders.
class TaskbarMenuItem extends ConsumerStatefulWidget {
  const TaskbarMenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.trailing,
    this.selected = false,
    this.destructive = false,
    this.enabled = true,
    this.autofocus = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Widget? trailing;
  final bool selected;
  final bool destructive;
  final bool enabled;
  final bool autofocus;

  @override
  ConsumerState<TaskbarMenuItem> createState() => _TaskbarMenuItemState();
}

class _TaskbarMenuItemState extends ConsumerState<TaskbarMenuItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final active = widget.enabled && widget.onPressed != null;

    final Color bg;
    if (active && _hovered) {
      bg = widget.destructive
          ? palette.destructiveHoverFill
          : palette.menuHoverFill;
    } else if (widget.selected) {
      bg = palette.menuSelectedFill;
    } else {
      bg = widget.destructive
          ? palette.destructiveIdleFill
          : palette.menuIdleFill;
    }

    final foreground = !active
        ? colors.textTertiary
        : widget.destructive
        ? colors.performanceBad
        : widget.selected
        ? theme.accent
        : colors.textPrimary;
    final iconColor = !active
        ? colors.glyphInactive
        : widget.destructive
        ? colors.performanceBad
        : widget.selected
        ? theme.accent
        : colors.textSecondary;

    return Semantics(
      button: true,
      enabled: active,
      selected: widget.selected,
      label: widget.label,
      onTap: active ? widget.onPressed : null,
      child: MouseRegion(
        cursor: active ? services.linkCursor : services.normalCursor,
        onEnter: (_) {
          if (active) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: active ? widget.onPressed : null,
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            curve: Motion.standard,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: theme.borderRadius(8),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 16, color: iconColor),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      color: foreground,
                      fontSize: 12.5,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 8),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TaskbarMenuDivider extends StatelessWidget {
  const TaskbarMenuDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = TaskbarPalette.of(context.shellTheme);
    final dpr = taskbarDevicePixelRatio(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ColoredBox(
        color: palette.divider,
        child: SizedBox(height: 1.0 / dpr),
      ),
    );
  }
}

/// Compact borderless Denial-styled icon button for flyout headers & controls,
/// without focus outline rings.
class TaskbarFlyoutIconButton extends ConsumerStatefulWidget {
  const TaskbarFlyoutIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.active = false,
    this.busy = false,
    this.enabled = true,
    this.destructive = false,
    this.size = 30,
    this.iconSize = 16,
    super.key,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;
  final bool active;
  final bool busy;
  final bool enabled;
  final bool destructive;
  final double size;
  final double iconSize;

  @override
  ConsumerState<TaskbarFlyoutIconButton> createState() =>
      _TaskbarFlyoutIconButtonState();
}

class _TaskbarFlyoutIconButtonState
    extends ConsumerState<TaskbarFlyoutIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);
    final interactive = widget.enabled && !widget.busy;

    final Color bg;
    if (widget.destructive && _hovered) {
      bg = palette.destructiveHoverFill;
    } else if (widget.active) {
      bg = accent.container;
    } else if (_hovered) {
      bg = palette.iconButtonHoverFill;
    } else {
      bg = palette.iconButtonFill;
    }

    final Color fg;
    if (!widget.enabled) {
      fg = colors.glyphInactive;
    } else if (widget.destructive && _hovered) {
      fg = colors.performanceBad;
    } else if (widget.active) {
      fg = accent.onContainer;
    } else {
      fg = colors.textPrimary;
    }

    return Semantics(
      button: true,
      enabled: widget.enabled,
      selected: widget.active,
      label: widget.semanticLabel,
      onTap: interactive ? widget.onTap : null,
      child: MouseRegion(
        cursor: interactive ? services.linkCursor : services.normalCursor,
        onEnter: (_) {
          if (interactive) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: interactive ? widget.onTap : null,
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            curve: Motion.standard,
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: theme.borderRadius(widget.size * 0.32),
            ),
            child: widget.busy
                ? Padding(
                    padding: EdgeInsets.all(widget.size * 0.26),
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: accent.primary,
                    ),
                  )
                : Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Concise bilingual labels for taskbar controls.
class TaskbarStrings {
  const TaskbarStrings._(this.zh);

  factory TaskbarStrings.of(BuildContext context) =>
      TaskbarStrings._(Localizations.localeOf(context).languageCode == 'zh');

  final bool zh;

  String get startLabel => zh ? '开始' : 'Start';
  String get taskViewLabel => zh ? '任务视图' : 'Task View';
  String get openSettings => zh ? '设置' : 'Settings';
  String get lockScreen => zh ? '锁屏' : 'Lock';
  String get suspend => zh ? '睡眠' : 'Suspend';
  String get reboot => zh ? '重启' : 'Restart';
  String get powerOff => zh ? '关机' : 'Shut down';
  String confirmAction(String action) => zh ? '确认$action' : 'Confirm $action';

  String get newWindow => zh ? '新建窗口' : 'New window';
  String get openApp => zh ? '打开' : 'Open';
  String get restore => zh ? '还原' : 'Restore';
  String get maximize => zh ? '最大化' : 'Maximize';
  String get minimize => zh ? '最小化' : 'Minimize';
  String get minimizeAll => zh ? '全部最小化' : 'Minimize all';
  String get close => zh ? '关闭' : 'Close';
  String get closeAll => zh ? '关闭全部' : 'Close all';
  String get pinToTaskbar => zh ? '固定到任务栏' : 'Pin to taskbar';
  String get unpinFromTaskbar => zh ? '从任务栏取消固定' : 'Unpin from taskbar';
  String get launchFailed => zh ? '打开失败' : 'Failed to open';
  String get saveError => zh ? '保存失败' : 'Save failed';
  String get readError => zh ? '配置读取失败' : 'Load failed';

  String get showDesktop => zh ? '显示桌面' : 'Show desktop';
  String get restoreWindows => zh ? '还原窗口' : 'Restore windows';

  String get trayOverflow => zh ? '显示隐藏的图标' : 'Show hidden icons';

  String get inputMethod => zh ? '输入法' : 'Input method';
  String get fcitxConfigure => zh ? 'Fcitx5 配置' : 'Fcitx5 Settings';
  String get fcitxRestart => zh ? '重启输入法' : 'Restart Fcitx5';

  String get quickSettings => zh ? '快捷设置' : 'Quick settings';
  String get back => zh ? '返回' : 'Back';
  String get brightness => zh ? '亮度' : 'Brightness';
  String get appMixer => zh ? '应用混音器' : 'Volume mixer';
  String get outputDevice => zh ? '输出设备' : 'Output device';

  String get ethernet => zh ? '以太网已连接' : 'Ethernet connected';
  String get connected => zh ? '已连接' : 'Connected';
  String get off => zh ? '已关闭' : 'Off';
  String get onLabel => zh ? '已开启' : 'On';
  String get unavailable => zh ? '不可用' : 'Unavailable';
  String get noNetworks => zh ? '未发现网络' : 'No networks';
  String get password => zh ? '输入网络安全密钥' : 'Enter network password';
  String get connect => zh ? '连接' : 'Connect';
  String get disconnect => zh ? '断开' : 'Disconnect';
  String get cancel => zh ? '取消' : 'Cancel';
  String get scan => zh ? '扫描' : 'Scan';
  String get toggleWifi => 'Wi-Fi';

  String get noDevices => zh ? '暂无设备' : 'No devices';

  String get mute => zh ? '静音' : 'Mute';
  String get unmute => zh ? '取消静音' : 'Unmute';
  String get muted => zh ? '已静音' : 'Muted';

  String get powerTitle => zh ? '电源与电池' : 'Power & Battery';
  String get powerMode => zh ? '电源模式' : 'Power mode';
  String get powerSettings => zh ? '电源设置' : 'Power settings';
  String get powerSaver => zh ? '省电' : 'Power saver';
  String get balanced => zh ? '均衡' : 'Balanced';
  String get performance => zh ? '最佳性能' : 'Performance';
  String get showBatteryPercentage =>
      zh ? '在任务栏显示电量百分比' : 'Show battery percentage';

  String get notifications => zh ? '通知' : 'Notifications';
  String get noNotifications => zh ? '暂无新通知' : 'No notifications';
  String get clearAll => zh ? '全部清除' : 'Clear all';
  String get doNotDisturb => zh ? '免打扰' : 'Do not disturb';
  String get today => zh ? '今天' : 'Today';
  String get previousMonth => zh ? '上个月' : 'Previous month';
  String get nextMonth => zh ? '下个月' : 'Next month';
  List<String> get weekdayShort => zh
      ? const ['一', '二', '三', '四', '五', '六', '日']
      : const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  String yearMonthLabel(int year, int month) {
    if (zh) return '$year年$month月';
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[(month - 1).clamp(0, 11)]} $year';
  }

  String fullDateHeader(DateTime date) {
    final wd = (date.weekday - 1).clamp(0, 6);
    if (zh) {
      const names = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
      return '${date.month}月${date.day}日 ${names[wd]}';
    }
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${days[wd]}, ${months[(date.month - 1).clamp(0, 11)]} ${date.day}';
  }
}
