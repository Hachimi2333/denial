import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart'
    show Icons, ReorderableDragStartListener, ReorderableListView;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preview_emphasis.dart';
import 'taskbar_actions.dart';
import 'taskbar_chrome.dart';
import 'taskbar_settings.dart';
import 'window_groups.dart';
import 'window_preview.dart';

String _keyFor(String id) => 'app:${normalizeApplicationId(id)}';

/// Start button + reorderable application tiles strip.
class WindowButtons extends ConsumerStatefulWidget {
  const WindowButtons({
    required this.monitorId,
    required this.launcher,
    super.key,
  });

  final int monitorId;
  final Widget launcher;

  @override
  ConsumerState<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends ConsumerState<WindowButtons> {
  static const double _itemExtent = 44.0;
  static const double _launcherWidth = 40.0;

  late final _groups = WindowGroups<ApplicationWindow>(
    idOf: (window) => window.id,
    appOf: (window) => _groupIdentity(window.appId),
  );
  final _order = TaskbarOrder();
  List<LaunchableApplication> _catalog = [];
  List<PinnedApplication> _pinnedApps = [];
  List<String> _keys = [];
  bool _dragging = false;
  String? _error;

  LaunchableApplication? _applicationFor(String appId) {
    final id = normalizeApplicationId(appId);
    for (final app in _catalog) {
      if (normalizeApplicationId(app.appId) == id) return app;
    }
    final matches = _catalog.where(
      (app) =>
          app.windowAppIds.any((alias) => normalizeApplicationId(alias) == id),
    );
    return matches.length == 1 ? matches.single : null;
  }

  String _groupIdentity(String appId) {
    final app = _applicationFor(appId);
    if (app != null) return app.id;
    for (final pin in _pinnedApps) {
      if (normalizeApplicationId(pin.appId) == normalizeApplicationId(appId)) {
        return pin.id;
      }
    }
    return appId;
  }

  Future<void> _savePins(
    List<PinnedApplication> Function(List<PinnedApplication>) update,
  ) async {
    if (_error != null) {
      setState(() => _error = null);
    }
    try {
      await ref.read(taskbarPreferencesProvider.notifier).updatePins(update);
    } catch (_) {
      if (mounted) {
        setState(() => _error = TaskbarStrings.of(context).saveError);
      }
    }
  }

  void _reorder(int from, int to) {
    final prefs = ref.read(taskbarPreferencesProvider).value;
    setState(() => _keys = _order.reorder(from, to));
    if (prefs == null) return;
    final byKey = {for (final pin in prefs.pinned) _keyFor(pin.id): pin};
    final pins = [for (final key in _keys) ?byKey[key]];
    if (pins.map((p) => p.id).join('\n') !=
        prefs.pinned.map((p) => p.id).join('\n')) {
      final order = List<String>.of(_keys);
      unawaited(_savePins((current) => _sortPins(current, order)));
    }
  }

  List<PinnedApplication> _sortPins(
    List<PinnedApplication> pins,
    List<String> order,
  ) {
    int rank(PinnedApplication pin) {
      final index = order.indexOf(_keyFor(pin.id));
      return index < 0 ? order.length + pins.indexOf(pin) : index;
    }

    return List<PinnedApplication>.of(pins)
      ..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Future<void> _togglePin(
    LaunchableApplication? app,
    PinnedApplication? pin,
  ) async {
    if (!ref.read(taskbarPreferencesProvider).hasValue ||
        (pin == null && app == null)) {
      return;
    }
    final order = List<String>.of(_keys);
    await _savePins((current) {
      final pins = List<PinnedApplication>.of(current);
      if (pin != null) {
        pins.removeWhere((p) => p.id == pin.id);
      } else if (app != null && !pins.any((p) => p.id == app.id)) {
        pins.add(
          PinnedApplication(id: app.id, appId: app.appId, name: app.name),
        );
      }
      return _sortPins(pins, order);
    });
  }

  void _setDragging(bool dragging) {
    if (_dragging == dragging) return;
    setState(() => _dragging = dragging);
    TaskbarOverlayScope.maybeRead(context)?.setDragging(dragging);
  }

  void _endDrag() {
    if (_dragging) _setDragging(false);
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final coordinator = TaskbarOverlayScope.of(context);
    final environment = TaskbarEnvironmentScope.of(context);
    final strings = TaskbarStrings.of(context);
    _catalog = ref.watch(services.applications);
    final desktopVisible = ref.watch(services.desktopVisible);
    final prefsState = ref.watch(taskbarPreferencesProvider);
    final prefs = prefsState.value ?? const TaskbarPreferences();
    _pinnedApps = prefs.pinned;
    final groups = _groups.update(
      ref.watch(services.windows(widget.monitorId)),
    );
    final pins = {for (final pin in prefs.pinned) _keyFor(pin.id): pin};
    _keys = _order.update(groups.keys, pins.keys);
    final error = _error ?? (prefsState.hasError ? strings.readError : null);

    final buttons = MediaQuery(
      data: MediaQuery.of(context).copyWith(
        gestureSettings: const DeviceGestureSettings(touchSlop: 14.0),
      ),
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemExtent: _itemExtent,
        itemCount: _keys.length,
        buildDefaultDragHandles: false,
        onReorderItem: _reorder,
        onReorderStart: (_) {
          coordinator.dismissAll();
          _setDragging(true);
        },
        onReorderEnd: (_) => _setDragging(false),
        proxyDecorator: (child, _, animation) {
          final theme = context.shellTheme;
          return ShellServicesScope(
            services: services,
            child: TaskbarEnvironmentScope(
              environment: environment,
              child: ShellTheme(
                data: theme,
                child: TaskbarOverlayScope(
                  coordinator: coordinator,
                  child: IgnorePointer(
                    child: ExcludeFocus(
                      child: AnimatedBuilder(
                        animation: animation,
                        builder: (context, builtChild) {
                          final t = Curves.easeOut.transform(animation.value);
                          return Transform.scale(
                            scale: 1.0 + 0.05 * t,
                            child: builtChild,
                          );
                        },
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        itemBuilder: (context, index) {
          final key = _keys[index];
          final windows = groups[key] ?? const <ApplicationWindow>[];
          final pin = pins[key];
          final app = _catalog
              .where((app) => _keyFor(app.id) == key)
              .firstOrNull;
          final appId = app?.appId ?? pin?.appId ?? windows.first.appId;
          return _PrimaryAppDragStartListener(
            key: ValueKey(key),
            index: index,
            child: Center(
              child: _WindowButton(
                appId: appId,
                name: app?.name ?? pin?.name ?? windows.first.title,
                launchId: app?.id ?? pin?.id,
                monitorId: widget.monitorId,
                windows: windows,
                desktopVisible: desktopVisible,
                pinned: pin != null,
                dragging: _dragging,
                canPin: prefsState.hasValue && (app != null || pin != null),
                onTogglePin: () => _togglePin(app, pin),
              ),
            ),
          );
        },
      ),
    );

    return Listener(
      onPointerUp: (_) => _endDrag(),
      onPointerCancel: (_) => _endDrag(),
      child: ShellInputRegion(
        debugLabel: 'Taskbar application reorder capture',
        active: _dragging,
        pointerPolicy: ShellPointerPolicy.fullScene,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final errorWidth = error == null ? 0.0 : 26.0;
            final appWidth = _keys.length * _itemExtent;
            final contentWidth =
                _launcherWidth +
                errorWidth +
                (_keys.isEmpty ? 0 : 4 + appWidth);
            final width = math.min(contentWidth, constraints.maxWidth);
            return SizedBox(
              width: width,
              height: constraints.maxHeight,
              child: Row(
                children: [
                  SizedBox(width: _launcherWidth, child: widget.launcher),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: TaskbarTooltip(
                        message: error,
                        monitorId: widget.monitorId,
                        child: Icon(
                          Icons.error_outline_rounded,
                          semanticLabel: error,
                          color: context.shellColors.performanceBad,
                          size: 18,
                        ),
                      ),
                    ),
                  if (_keys.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Expanded(child: buttons),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Restricts drag-reordering to the primary mouse button with a 14px desktop
/// drag threshold (supplied via MediaQuery) so normal clicks never misfire.
class _PrimaryAppDragStartListener extends ReorderableDragStartListener {
  const _PrimaryAppDragStartListener({
    required super.child,
    required super.index,
    super.key,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() {
    return ImmediateMultiDragGestureRecognizer(
      allowedButtonsFilter: (buttons) => buttons == kPrimaryMouseButton,
    );
  }
}

class _WindowButton extends ConsumerStatefulWidget {
  const _WindowButton({
    required this.appId,
    required this.name,
    required this.launchId,
    required this.monitorId,
    required this.windows,
    required this.desktopVisible,
    required this.pinned,
    required this.dragging,
    required this.canPin,
    required this.onTogglePin,
  });

  final String appId;
  final String name;
  final String? launchId;
  final int monitorId;
  final List<ApplicationWindow> windows;
  final bool desktopVisible;
  final bool pinned;
  final bool dragging;
  final bool canPin;
  final Future<void> Function() onTogglePin;

  @override
  ConsumerState<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends ConsumerState<_WindowButton>
    with TickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _menuFocus = FocusNode(debugLabel: 'Taskbar application menu');
  final _dismissController = TaskbarOutsideDismissController();
  final _overlayOwner = Object();

  late final AnimationController _overlayAnim =
      AnimationController(
        vsync: this,
        duration: Motion.desktopPanelFadeOpen,
        reverseDuration: Motion.desktopPanelFadeClose,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed &&
            mounted &&
            !_previewShowing &&
            !_menuShowing) {
          if (_portal.isShowing) _portal.hide();
          setState(() {});
        }
      });

  late final AnimationController _attentionPulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  late final _emphasis = PreviewEmphasis(
    request: (id) {
      if (!mounted ||
          widget.dragging ||
          _menuShowing ||
          !_previewShowing ||
          !widget.windows.any((window) => window.id == id)) {
        return () {};
      }
      return ShellServicesScope.of(
        context,
      ).emphasizeWindow(id, monitorId: widget.monitorId);
    },
  );

  Timer? _hoverTimer;
  TaskbarOverlayCoordinator? _coordinator;
  bool _hovered = false;
  bool _pressed = false;
  bool _previewShowing = false;
  bool _menuShowing = false;
  bool _launching = false;
  String? _launchError;

  bool get _hasAttention =>
      widget.windows.any((window) => window.wantsAttention && !window.active);

  @override
  void initState() {
    super.initState();
    _syncAttentionPulse();
  }

  void _syncAttentionPulse() {
    if (_hasAttention) {
      if (!_attentionPulse.isAnimating) {
        _attentionPulse.repeat(reverse: true);
      }
    } else if (_attentionPulse.isAnimating) {
      _attentionPulse.stop();
      _attentionPulse.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _coordinator = TaskbarOverlayScope.maybeRead(context);
    if (!ShellSurfacePresentation.visibleOf(context) &&
        (_previewShowing || _menuShowing || _portal.isShowing)) {
      _hoverTimer?.cancel();
      _emphasis.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ShellSurfacePresentation.visibleOf(context)) {
          _hideImmediately();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant _WindowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAttentionPulse();
    if (widget.dragging && _pressed) {
      _pressed = false;
    }
    if (_emphasis.windowId != null &&
        !widget.windows.any((window) => window.id == _emphasis.windowId)) {
      _emphasis.clear();
    }
    if (widget.dragging || (!_menuShowing && widget.windows.isEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            (widget.dragging || (!_menuShowing && widget.windows.isEmpty))) {
          _hideImmediately();
        }
      });
    }
  }

  void _openPreviews() {
    if (!mounted ||
        widget.dragging ||
        widget.windows.isEmpty ||
        _menuShowing ||
        !ShellSurfacePresentation.visibleOf(context)) {
      return;
    }
    _coordinator?.claim(
      _overlayOwner,
      _hideImmediately,
      isPreview: true,
    );
    _overlayAnim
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
    setState(() {
      _previewShowing = true;
      _menuShowing = false;
    });
    if (!_portal.isShowing) _portal.show();
    if (_overlayAnim.duration == Duration.zero) {
      _overlayAnim.value = 1;
    } else {
      _overlayAnim.forward(from: _overlayAnim.value);
    }
  }

  void _enterButton() {
    setState(() => _hovered = true);
    _hoverTimer?.cancel();
    if (widget.dragging || _menuShowing || widget.windows.isEmpty) return;
    if (_previewShowing) {
      _openPreviews();
      return;
    }
    if (_coordinator != null && _coordinator!.canInstantSwitchPreview) {
      _openPreviews();
      return;
    }
    _hoverTimer = Timer(const Duration(milliseconds: 180), _openPreviews);
  }

  void _leaveButton() {
    setState(() {
      _hovered = false;
      _pressed = false;
    });
    _scheduleHidePreview();
  }

  void _enterPreview() {
    _hoverTimer?.cancel();
  }

  void _leavePreview() {
    _scheduleHidePreview();
  }

  void _scheduleHidePreview() {
    _hoverTimer?.cancel();
    if (!_menuShowing && _previewShowing) {
      _hoverTimer = Timer(const Duration(milliseconds: 160), _hideAnimated);
    }
  }

  void _hideAnimated() {
    _emphasis.clear();
    _hoverTimer?.cancel();
    _dismissController.clear();
    if (_menuFocus.hasFocus) {
      _menuFocus.unfocus();
    }
    if (!mounted) return;
    final wasPreview = _previewShowing;
    _previewShowing = false;
    _menuShowing = false;
    _coordinator?.release(_overlayOwner, wasPreview: wasPreview);
    _overlayAnim.reverseDuration = taskbarReadScaledDuration(
      context,
      ref,
      Motion.desktopPanelFadeClose,
    );
    if (_overlayAnim.reverseDuration == Duration.zero) {
      _overlayAnim.value = 0;
      if (_portal.isShowing) _portal.hide();
      setState(() {});
    } else {
      setState(() {});
      _overlayAnim.reverse();
    }
  }

  void _hideImmediately() {
    _emphasis.clear();
    _hoverTimer?.cancel();
    _dismissController.clear();
    if (_menuFocus.hasFocus) {
      _menuFocus.unfocus();
    }
    final wasPreview = _previewShowing;
    _previewShowing = false;
    _menuShowing = false;
    _coordinator?.release(_overlayOwner, wasPreview: wasPreview);
    if (!mounted) return;
    _overlayAnim.value = 0;
    if (_portal.isShowing) _portal.hide();
    setState(() {});
  }

  void _openMenu() {
    if (widget.dragging || !ShellSurfacePresentation.visibleOf(context)) return;
    _emphasis.clear();
    _hoverTimer?.cancel();
    _coordinator?.claim(_overlayOwner, _closeMenu);
    _overlayAnim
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
    setState(() {
      _menuShowing = true;
      _previewShowing = false;
    });
    if (!_portal.isShowing) _portal.show();
    if (_overlayAnim.duration == Duration.zero) {
      _overlayAnim.value = 1;
    } else {
      _overlayAnim.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _menuShowing) _menuFocus.requestFocus();
    });
  }

  void _closeMenu() {
    if (!_menuShowing && !_portal.isShowing) return;
    _hideAnimated();
  }

  Future<void> _launchNewInstance() async {
    final id = widget.launchId;
    if (id == null || _launching) return;
    final services = ShellServicesScope.of(context);
    setState(() {
      _launching = true;
      _launchError = null;
    });
    var started = false;
    try {
      started = await services.launchApplication(
        id,
        monitorId: widget.monitorId,
      );
    } catch (_) {
      /* Reported in menu. */
    }
    if (!mounted) return;
    setState(() {
      _launching = false;
      if (!started) {
        _launchError = TaskbarStrings.of(context).launchFailed;
      }
    });
    if (!started) _openMenu();
  }

  Future<void> _activate() async {
    if (widget.dragging || _launching) return;
    if (widget.windows.isEmpty) {
      _hideImmediately();
      await _launchNewInstance();
      return;
    }
    if (widget.windows.length == 1) {
      _hideImmediately();
      _activateSingleWindow(widget.windows.single);
      return;
    }
    if (_previewShowing) {
      _hideAnimated();
    } else {
      _openPreviews();
    }
  }

  void _activateSingleWindow(ApplicationWindow window) {
    final services = ShellServicesScope.of(context);
    final minimize = shouldMinimizeTaskbarWindow(
      active: window.active,
      tiled: window.tiled,
      minimized: window.minimized,
      desktopVisible: widget.desktopVisible,
    );
    if (minimize) {
      if (!window.minimized) services.minimizeWindow(window.id);
    } else {
      services.activateWindow(window.id);
    }
  }

  @override
  void dispose() {
    _coordinator?.release(_overlayOwner, wasPreview: _previewShowing);
    _dismissController.clear();
    _emphasis.dispose();
    _hoverTimer?.cancel();
    _overlayAnim.dispose();
    _attentionPulse.dispose();
    _menuFocus.dispose();
    super.dispose();
  }

  ({Rect anchor, Rect output}) _geometry(
    BuildContext context,
    OverlayChildLayoutInfo layout,
  ) => (
    anchor: taskbarAnchorRectInOverlay(layout),
    output: taskbarOverlayOutputRect(context, layout),
  );

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final active = widget.windows.any((window) => window.active);
    final runningCount = widget.windows.length;
    final attention = _hasAttention;
    final duration = taskbarScaledDuration(context, ref, Motion.pill);
    final tileRadius = theme.borderRadius(8);

    Widget button = OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, layout) => _menuShowing
          ? _buildMenu(context, layout)
          : _buildPreviews(context, layout),
      child: MouseRegion(
        cursor: services.linkCursor,
        onEnter: (_) => _enterButton(),
        onExit: (_) => _leaveButton(),
        child: Listener(
          onPointerDown: (event) {
            if (_menuShowing || _previewShowing) {
              _dismissController.noteInsidePointerDown(event);
            }
            if (event.buttons == kPrimaryMouseButton) {
              setState(() => _pressed = true);
            } else if (event.buttons == kMiddleMouseButton &&
                widget.launchId != null &&
                !widget.dragging) {
              _hideImmediately();
              unawaited(_launchNewInstance());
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
            onTap: () => unawaited(_activate()),
            onSecondaryTap: _openMenu,
            child: Semantics(
              label: widget.name,
              value: '$runningCount',
              selected: active,
              button: true,
              child: SizedBox.square(
                dimension: 40,
                child: AnimatedBuilder(
                  animation: _attentionPulse,
                  builder: (context, iconChild) {
                    final Color surfaceColor;
                    if (active || _menuShowing) {
                      surfaceColor = _hovered
                          ? palette.pillActiveHover
                          : palette.pillActive;
                    } else if (attention) {
                      final alpha =
                          0.16 +
                          0.14 * _attentionPulse.value +
                          (_hovered ? 0.08 : 0.0);
                      surfaceColor = colors.performanceWarning.withValues(
                        alpha: alpha.clamp(0.0, 1.0),
                      );
                    } else if (runningCount > 0) {
                      surfaceColor = _hovered || _previewShowing
                          ? palette.pillSubtleHover
                          : palette.pillSubtle;
                    } else if (_pressed || _launching) {
                      surfaceColor = palette.pillPressed;
                    } else if (_hovered) {
                      surfaceColor = palette.pillHover;
                    } else {
                      surfaceColor = palette.pillIdle;
                    }

                    return AnimatedContainer(
                      duration: duration,
                      curve: Motion.standard,
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: tileRadius,
                      ),
                      child: iconChild,
                    );
                  },
                  // 24x24 centered inside 40x40 (`padding: 8`) lands on exact
                  // integer physical pixels on 100%, 125% (30px @ 10px),
                  // 150% (36px @ 12px), 175% (42px @ 14px), and 200% (48px).
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: ExcludeSemantics(
                      child: services.buildApplicationIcon(
                        context,
                        widget.appId,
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

    if (runningCount == 0) {
      button = TaskbarTooltip(
        message: widget.name,
        monitorId: widget.monitorId,
        enabled: !_menuShowing && !widget.dragging,
        child: button,
      );
    }
    return button;
  }

  Widget _buildMenu(BuildContext context, OverlayChildLayoutInfo layout) {
    final geometry = _geometry(context, layout);
    final dpr = taskbarDevicePixelRatio(context);
    final width = taskbarSnapToPixel(
      math.min(236.0, math.max(0.0, geometry.output.width - 16)),
      dpr,
    );
    final maxHeight = taskbarSnapToPixel(
      math.max(0.0, geometry.anchor.top - geometry.output.top - 16),
      dpr,
    );
    if (width <= 0 || maxHeight <= 0) return const SizedBox.shrink();
    final left = taskbarSnapToPixel(
      (geometry.anchor.center.dx - width / 2).clamp(
        geometry.output.left + 8,
        math.max(geometry.output.left + 8, geometry.output.right - width - 8),
      ),
      dpr,
    );
    final bottom = taskbarSnapToPixel(
      layout.overlaySize.height - geometry.anchor.top + 8,
      dpr,
    );
    final services = ShellServicesScope.of(context);
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final windows = widget.windows;
    final singleWindow = windows.length == 1 ? windows.single : null;

    return Stack(
      children: [
        TaskbarOutsideDismissLayer(
          active: _menuShowing,
          debugLabel: 'Taskbar application menu',
          controller: _dismissController,
          onDismiss: _closeMenu,
        ),
        Positioned(
          left: left,
          bottom: bottom,
          width: width,
          child: ShellInputRegion(
            debugLabel: 'Taskbar application menu',
            active: _menuShowing,
            pointerPolicy: ShellPointerPolicy.childBounds,
            keyboardPolicy: _menuShowing
                ? ShellKeyboardPolicy.capture
                : ShellKeyboardPolicy.none,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _dismissController.noteInsidePointerDown,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): _closeMenu,
                },
                child: Focus(
                  focusNode: _menuFocus,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: TaskbarGlassFlyout(
                      animation: _overlayAnim,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
                              child: Row(
                                children: [
                                  SizedBox.square(
                                    dimension: 20,
                                    child: ExcludeSemantics(
                                      child: services.buildApplicationIcon(
                                        context,
                                        widget.appId,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.text.base.copyWith(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (windows.length > 1) ...[
                                    const SizedBox(width: 6),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: theme.accentPalette.subtle,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        child: Text(
                                          '${windows.length}',
                                          style: theme.text.base.copyWith(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: theme.accent,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const TaskbarMenuDivider(),
                            if (widget.launchId != null)
                              TaskbarMenuItem(
                                autofocus: true,
                                icon: windows.isEmpty
                                    ? Icons.open_in_new_rounded
                                    : Icons.add_box_rounded,
                                label: windows.isEmpty
                                    ? strings.openApp
                                    : strings.newWindow,
                                onPressed: () {
                                  _closeMenu();
                                  unawaited(_launchNewInstance());
                                },
                              ),
                            if (singleWindow != null) ...[
                              TaskbarMenuItem(
                                icon: singleWindow.maximized
                                    ? Icons.filter_none_rounded
                                    : Icons.crop_square_rounded,
                                label: singleWindow.maximized
                                    ? strings.restore
                                    : strings.maximize,
                                onPressed: () {
                                  _closeMenu();
                                  services.toggleMaximizeWindow(
                                    singleWindow.id,
                                  );
                                },
                              ),
                              TaskbarMenuItem(
                                icon: Icons.minimize_rounded,
                                label: strings.minimize,
                                enabled: !singleWindow.minimized,
                                onPressed: () {
                                  _closeMenu();
                                  services.minimizeWindow(singleWindow.id);
                                },
                              ),
                            ] else if (windows.length > 1) ...[
                              TaskbarMenuItem(
                                icon: Icons.minimize_rounded,
                                label: strings.minimizeAll,
                                enabled: windows.any((w) => !w.minimized),
                                onPressed: () {
                                  _closeMenu();
                                  for (final w in windows) {
                                    if (!w.minimized) {
                                      services.minimizeWindow(w.id);
                                    }
                                  }
                                },
                              ),
                            ],
                            if (widget.canPin)
                              TaskbarMenuItem(
                                autofocus: widget.launchId == null,
                                icon: widget.pinned
                                    ? Icons.push_pin_outlined
                                    : Icons.push_pin_rounded,
                                label: widget.pinned
                                    ? strings.unpinFromTaskbar
                                    : strings.pinToTaskbar,
                                onPressed: () {
                                  _closeMenu();
                                  unawaited(widget.onTogglePin());
                                },
                              ),
                            if (windows.isNotEmpty) ...[
                              const TaskbarMenuDivider(),
                              TaskbarMenuItem(
                                icon: Icons.close_rounded,
                                label: windows.length == 1
                                    ? strings.close
                                    : strings.closeAll,
                                destructive: true,
                                onPressed: () {
                                  _closeMenu();
                                  for (final w in windows) {
                                    services.closeWindow(w.id);
                                  }
                                },
                              ),
                            ],
                            if (_launchError != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  6,
                                  10,
                                  4,
                                ),
                                child: Text(
                                  _launchError!,
                                  style: theme.text.base.copyWith(
                                    fontSize: 11.5,
                                    color: colors.performanceBad,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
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

  Widget _buildPreviews(BuildContext context, OverlayChildLayoutInfo layout) {
    if (widget.windows.isEmpty || widget.dragging) {
      _emphasis.clear();
      return const SizedBox.shrink();
    }
    final geometry = _geometry(context, layout);
    final dpr = taskbarDevicePixelRatio(context);
    const outerPad = 8.0;
    const cardGap = 8.0;
    final available = math.max(0.0, geometry.output.width - 16);
    final maxHeight = math.min(
      224.0,
      math.max(0.0, geometry.anchor.top - geometry.output.top - 16),
    );
    if (available <= 32 || maxHeight <= 80) {
      _emphasis.clear();
      return const SizedBox.shrink();
    }

    final innerMaxWidth = math.min(288.0, available - outerPad * 2);
    final innerMaxHeight = maxHeight - outerPad * 2;
    final sizes = [
      for (final window in widget.windows)
        taskbarPreviewCardSize(
          window.previewSize,
          maxWidth: innerMaxWidth,
          maxHeight: innerMaxHeight,
        ),
    ];
    final contentHeight = sizes.map((s) => s.height).reduce(math.max);
    final contentWidth =
        sizes.fold(0.0, (sum, s) => sum + s.width) +
        (sizes.length - 1) * cardGap;
    final width = taskbarSnapToPixel(
      math.min(available, contentWidth + outerPad * 2),
      dpr,
    );
    final height = taskbarSnapToPixel(contentHeight + outerPad * 2, dpr);
    final left = taskbarSnapToPixel(
      (geometry.anchor.center.dx - width / 2).clamp(
        geometry.output.left + 8,
        math.max(geometry.output.left + 8, geometry.output.right - 8 - width),
      ),
      dpr,
    );
    final top = taskbarSnapToPixel(geometry.anchor.top - height - 8, dpr);
    final services = ShellServicesScope.of(context);

    return Stack(
      children: [
        TaskbarOutsideDismissLayer(
          active: _previewShowing,
          debugLabel: 'Taskbar window previews',
          controller: _dismissController,
          onDismiss: _hideImmediately,
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height + 8,
          child: ShellInputRegion(
            debugLabel: 'Taskbar window previews',
            active: _previewShowing,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _dismissController.noteInsidePointerDown,
              child: MouseRegion(
                onEnter: (_) => _enterPreview(),
                onExit: (_) => _leavePreview(),
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape):
                        _hideAnimated,
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TaskbarGlassFlyout(
                      animation: _overlayAnim,
                      baseRadius: 15,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(outerPad),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final (i, window)
                                in widget.windows.indexed) ...[
                              if (i > 0) const SizedBox(width: cardGap),
                              SizedBox(
                                key: ValueKey(window.id),
                                width: sizes[i].width,
                                height: sizes[i].height,
                                child: MouseRegion(
                                  onEnter: (_) => _emphasis.enter(window.id),
                                  onExit: (_) => _emphasis.leave(window.id),
                                  child: TaskbarWindowPreviewCard(
                                    window: window,
                                    onActivate: () {
                                      _hideImmediately();
                                      _activateSingleWindow(window);
                                    },
                                    onClose: () {
                                      _emphasis.leave(window.id);
                                      services.closeWindow(window.id);
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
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
