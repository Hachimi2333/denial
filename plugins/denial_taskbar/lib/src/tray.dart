import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'taskbar_chrome.dart';
import 'taskbar_settings.dart';

typedef _TrayDropTarget = ({bool toInline, int index});

/// Minimum pointer displacement (logical px) required before a primary-button
/// press transitions from a click into a tray reorder drag.
const double kTrayDragThreshold = 20.0;

/// Windows 11-style system tray: items default into the overflow flyout, and
/// users can drag any icon (>= 20px movement, zero hold delay) out onto the
/// taskbar, back into the overflow panel, or reorder freely within both zones.
class TaskbarTray extends ConsumerStatefulWidget {
  const TaskbarTray({required this.monitorId, super.key});

  final int monitorId;

  @override
  ConsumerState<TaskbarTray> createState() => _TaskbarTrayState();
}

class _TaskbarTrayState extends ConsumerState<TaskbarTray>
    with SingleTickerProviderStateMixin {
  static const double _tileSize = 34.0;
  static const double _tileGap = 4.0;
  static const int _overflowColumns = 4;

  final _flyoutPortal = OverlayPortalController();
  final _dragProxyPortal = OverlayPortalController();
  final _flyoutFocus = FocusNode(debugLabel: 'Tray overflow flyout');
  final _dismissController = TaskbarOutsideDismissController();
  final _overlayOwner = Object();

  final _chevronKey = GlobalKey(debugLabel: 'Tray chevron');
  final _inlineStripKey = GlobalKey(debugLabel: 'Tray inline strip');
  final _overflowPanelKey = GlobalKey(debugLabel: 'Tray overflow panel');
  final Map<String, GlobalKey> _inlineSlotKeys = {};
  final Map<String, GlobalKey> _overflowSlotKeys = {};

  late final AnimationController _flyoutAnim =
      AnimationController(
        vsync: this,
        duration: Motion.desktopPanelFadeOpen,
        reverseDuration: Motion.desktopPanelFadeClose,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted && !_flyoutOpen) {
          if (_flyoutPortal.isShowing) _flyoutPortal.hide();
          setState(() {});
        }
      });

  bool _flyoutOpen = false;
  TaskbarOverlayCoordinator? _coordinator;
  TrayEntry<SystemTrayItem>? _draggingEntry;
  Offset _dragOverlayPosition = Offset.zero;
  _TrayDropTarget? _dropTarget;
  Timer? _autoOpenTimer;
  Timer? _postActivateCloseTimer;

  List<TrayEntry<SystemTrayItem>> _inlineEntries = const [];
  List<TrayEntry<SystemTrayItem>> _overflowEntries = const [];

  GlobalKey _inlineKeyFor(String key) =>
      _inlineSlotKeys.putIfAbsent(key, () => GlobalKey(debugLabel: 'in:$key'));

  GlobalKey _overflowKeyFor(String key) => _overflowSlotKeys.putIfAbsent(
    key,
    () => GlobalKey(debugLabel: 'ov:$key'),
  );

  RenderBox? _overlayRenderBox() {
    final overlayContext = Overlay.maybeOf(context)?.context;
    final render = overlayContext?.findRenderObject();
    return render is RenderBox && render.hasSize ? render : null;
  }

  Offset _toOverlayPosition(Offset globalPosition) {
    final overlayBox = _overlayRenderBox();
    return overlayBox != null
        ? overlayBox.globalToLocal(globalPosition)
        : globalPosition;
  }

  Rect? _rectInOverlay(GlobalKey key) {
    final render = key.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    final overlayBox = _overlayRenderBox();
    return render.localToGlobal(Offset.zero, ancestor: overlayBox) &
        render.size;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _coordinator = TaskbarOverlayScope.maybeRead(context);
    if (!ShellSurfacePresentation.visibleOf(context) &&
        (_flyoutOpen || _flyoutPortal.isShowing || _draggingEntry != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ShellSurfacePresentation.visibleOf(context)) {
          _cancelDrag();
          _closeFlyout(immediate: true);
        }
      });
    }
  }

  void _openFlyout({bool focusFlyout = true}) {
    if (!mounted || !ShellSurfacePresentation.visibleOf(context)) return;
    if (_flyoutOpen) return;
    _postActivateCloseTimer?.cancel();
    _coordinator?.claim(_overlayOwner, _closeFlyout);
    _flyoutAnim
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
    setState(() => _flyoutOpen = true);
    if (!_flyoutPortal.isShowing) _flyoutPortal.show();
    if (_flyoutAnim.duration == Duration.zero) {
      _flyoutAnim.value = 1;
    } else {
      _flyoutAnim.forward(from: _flyoutAnim.value);
    }
    if (focusFlyout) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _flyoutOpen && _draggingEntry == null) {
          _flyoutFocus.requestFocus();
        }
      });
    }
  }

  void _closeFlyout({bool immediate = false}) {
    _autoOpenTimer?.cancel();
    _autoOpenTimer = null;
    _postActivateCloseTimer?.cancel();
    _postActivateCloseTimer = null;
    _dismissController.clear();
    if (_flyoutFocus.hasFocus) {
      _flyoutFocus.unfocus();
    }
    if (!_flyoutOpen && !_flyoutPortal.isShowing) return;
    _flyoutOpen = false;
    _coordinator?.release(_overlayOwner);
    if (!mounted) return;
    _flyoutAnim.reverseDuration = taskbarReadScaledDuration(
      context,
      ref,
      Motion.desktopPanelFadeClose,
    );
    if (immediate || _flyoutAnim.reverseDuration == Duration.zero) {
      _flyoutAnim.value = 0;
      if (_flyoutPortal.isShowing) _flyoutPortal.hide();
      setState(() {});
    } else {
      setState(() {});
      _flyoutAnim.reverse();
    }
  }

  void _toggleFlyout() {
    if (_flyoutOpen) {
      _closeFlyout();
    } else {
      _openFlyout();
    }
  }

  void _handleOverflowItemPrimaryClick(SystemTrayItem item) {
    if (item.primaryOpensMenu) return;
    _postActivateCloseTimer?.cancel();
    _postActivateCloseTimer = Timer(const Duration(milliseconds: 140), () {
      _postActivateCloseTimer = null;
      if (!mounted || !_flyoutOpen || _draggingEntry != null) return;
      final services = ShellServicesScope.of(context);
      if (!ref.read(services.trayMenuOpen)) {
        _closeFlyout();
      }
    });
  }

  void _beginDrag(TrayEntry<SystemTrayItem> entry, Offset globalPosition) {
    if (!mounted) return;
    _postActivateCloseTimer?.cancel();
    _coordinator?.setDragging(true);
    final overlayPos = _toOverlayPosition(globalPosition);
    setState(() {
      _draggingEntry = entry;
      _dragOverlayPosition = overlayPos;
      _dropTarget = _hitTestDropTarget(overlayPos);
    });
    if (!_dragProxyPortal.isShowing) {
      _dragProxyPortal.show();
    }
  }

  void _updateDrag(Offset globalPosition) {
    if (_draggingEntry == null || !mounted) return;
    final overlayPos = _toOverlayPosition(globalPosition);
    final overChevron =
        _rectInOverlay(_chevronKey)?.inflate(8).contains(overlayPos) ?? false;
    if (overChevron && !_flyoutOpen) {
      _autoOpenTimer ??= Timer(const Duration(milliseconds: 220), () {
        _autoOpenTimer = null;
        if (mounted && _draggingEntry != null && !_flyoutOpen) {
          _openFlyout(focusFlyout: false);
        }
      });
    } else if (!overChevron) {
      _autoOpenTimer?.cancel();
      _autoOpenTimer = null;
    }

    final target = _hitTestDropTarget(overlayPos);
    setState(() {
      _dragOverlayPosition = overlayPos;
      _dropTarget = target;
    });
  }

  void _finishDrag() {
    _autoOpenTimer?.cancel();
    _autoOpenTimer = null;
    final entry = _draggingEntry;
    final target = _dropTarget;
    _coordinator?.setDragging(false);
    if (_dragProxyPortal.isShowing) {
      _dragProxyPortal.hide();
    }
    setState(() {
      _draggingEntry = null;
      _dropTarget = null;
    });
    if (entry == null || target == null) return;

    final wasOnlyOverflowItem =
        target.toInline &&
        _overflowEntries.length == 1 &&
        _overflowEntries.single.key == entry.key;

    final prefs =
        ref.read(taskbarPreferencesProvider).value ??
        const TaskbarPreferences();
    final updated = TrayLayoutEngine.move(
      savedInlineKeys: prefs.inlineTrayKeys,
      savedOverflowKeys: prefs.overflowTrayKeys,
      liveInlineKeys: [for (final e in _inlineEntries) e.key],
      liveOverflowKeys: [for (final e in _overflowEntries) e.key],
      key: entry.key,
      toInline: target.toInline,
      targetIndex: target.index,
    );
    unawaited(
      ref
          .read(taskbarPreferencesProvider.notifier)
          .updateTrayLayout(
            inlineKeys: updated.inlineKeys,
            overflowKeys: updated.overflowKeys,
          ),
    );
    if (wasOnlyOverflowItem && _flyoutOpen) {
      _closeFlyout();
    }
  }

  void _cancelDrag() {
    _autoOpenTimer?.cancel();
    _autoOpenTimer = null;
    if (_draggingEntry == null) return;
    _coordinator?.setDragging(false);
    if (_dragProxyPortal.isShowing) {
      _dragProxyPortal.hide();
    }
    if (mounted) {
      setState(() {
        _draggingEntry = null;
        _dropTarget = null;
      });
    }
  }

  _TrayDropTarget? _hitTestDropTarget(Offset overlayPos) {
    final draggingKey = _draggingEntry?.key;
    final draggingFromOverflow =
        draggingKey != null &&
        _overflowEntries.any((e) => e.key == draggingKey);

    if (_flyoutOpen) {
      final panelRect = _rectInOverlay(_overflowPanelKey)?.inflate(10);
      if (panelRect != null && panelRect.contains(overlayPos)) {
        var index = _overflowEntries.length;
        for (var i = 0; i < _overflowEntries.length; i++) {
          final rect = _rectInOverlay(_overflowKeyFor(_overflowEntries[i].key));
          if (rect == null) continue;
          if (overlayPos.dy < rect.top - 4) {
            index = i;
            break;
          }
          if (overlayPos.dy <= rect.bottom + 4 &&
              overlayPos.dx < rect.center.dx) {
            index = i;
            break;
          }
        }
        return (toInline: false, index: index);
      }
    }

    final inlineRect = _rectInOverlay(
      _inlineStripKey,
    )?.inflate(draggingFromOverflow ? 24 : 14);
    if (inlineRect != null && inlineRect.contains(overlayPos)) {
      var index = _inlineEntries.length;
      for (var i = 0; i < _inlineEntries.length; i++) {
        final rect = _rectInOverlay(_inlineKeyFor(_inlineEntries[i].key));
        if (rect == null) continue;
        if (overlayPos.dx < rect.center.dx) {
          index = i;
          break;
        }
      }
      return (toInline: true, index: index);
    }

    final chevronRect = _rectInOverlay(_chevronKey)?.inflate(10);
    if (chevronRect != null && chevronRect.contains(overlayPos)) {
      if (draggingFromOverflow) {
        return (toInline: true, index: 0);
      }
      return (toInline: false, index: _overflowEntries.length);
    }

    return null;
  }

  @override
  void dispose() {
    _autoOpenTimer?.cancel();
    _postActivateCloseTimer?.cancel();
    _dismissController.clear();
    _coordinator?.setDragging(false);
    _coordinator?.release(_overlayOwner);
    _flyoutAnim.dispose();
    _flyoutFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final rawItems = ref.watch(systemTrayProvider);
    final trayMenuOpen = ref.watch(services.trayMenuOpen);
    final prefs =
        ref.watch(taskbarPreferencesProvider).value ??
        const TaskbarPreferences();
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    // Fcitx5 is rendered natively by TaskbarFcitx5 right beside the tray.
    final items = [
      for (final item in rawItems)
        if (!isFcitx5TrayCandidate(
          id: item.id,
          itemId: item.itemId,
          iconName: item.iconName,
        ))
          item,
    ];

    final liveEntries = TrayLayoutEngine.keyItems<SystemTrayItem>(
      items,
      idOf: (item) => item.id,
      itemIdOf: (item) => item.itemId,
      titleOf: (item) => item.title,
      iconNameOf: (item) => item.iconName,
    );
    final partitioned = TrayLayoutEngine.partition(
      live: liveEntries,
      savedInlineKeys: prefs.inlineTrayKeys,
      savedOverflowKeys: prefs.overflowTrayKeys,
    );
    _inlineEntries = partitioned.inline;
    _overflowEntries = partitioned.overflow;

    final activeKeys = {for (final e in liveEntries) e.key};
    _inlineSlotKeys.removeWhere((k, _) => !activeKeys.contains(k));
    _overflowSlotKeys.removeWhere((k, _) => !activeKeys.contains(k));

    if (liveEntries.isEmpty) {
      if (_flyoutOpen || _draggingEntry != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _cancelDrag();
            _closeFlyout(immediate: true);
          }
        });
      }
      return const SizedBox.shrink();
    }

    final dragging = _draggingEntry != null;
    final showChevron = _overflowEntries.isNotEmpty || _flyoutOpen || dragging;
    final overflowNeedsAttention = _overflowEntries.any(
      (e) => e.item.status == SystemTrayStatus.needsAttention,
    );
    final droppingInline = dragging && (_dropTarget?.toInline ?? false);
    final inlineDropIndex = droppingInline ? _dropTarget!.index : null;
    final duration = taskbarScaledDuration(context, ref, Motion.pill);

    return OverlayPortal(
      controller: _dragProxyPortal,
      overlayChildBuilder: _buildDragProxy,
      child: ShellInputRegion(
        debugLabel: 'Taskbar tray drag capture',
        active: dragging,
        pointerPolicy: ShellPointerPolicy.fullScene,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showChevron)
              OverlayPortal.overlayChildLayoutBuilder(
                controller: _flyoutPortal,
                overlayChildBuilder: (context, layout) =>
                    _buildOverflowFlyout(context, layout, trayMenuOpen),
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (event) {
                    if (_flyoutOpen) {
                      _dismissController.noteInsidePointerDown(event);
                    }
                  },
                  child: KeyedSubtree(
                    key: _chevronKey,
                    child: TaskbarInteractivePill(
                      semanticLabel: strings.trayOverflow,
                      tooltip: strings.trayOverflow,
                      monitorId: widget.monitorId,
                      active:
                          _flyoutOpen ||
                          (dragging &&
                              _dropTarget?.toInline == false &&
                              !_flyoutOpen),
                      expanded: _flyoutOpen,
                      minWidth: 32,
                      height: 40,
                      padding: EdgeInsets.zero,
                      baseRadius: 8,
                      onTap: _toggleFlyout,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          AnimatedRotation(
                            turns: _flyoutOpen ? 0.5 : 0.0,
                            duration: taskbarScaledDuration(
                              context,
                              ref,
                              Motion.tile,
                            ),
                            curve: Motion.standard,
                            child: Icon(
                              Icons.keyboard_arrow_up_rounded,
                              size: 18,
                              color: _flyoutOpen
                                  ? theme.accent
                                  : colors.textPrimary,
                            ),
                          ),
                          if (overflowNeedsAttention && !_flyoutOpen)
                            Positioned(
                              top: 4,
                              right: 4,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: theme.accent,
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox.square(dimension: 5.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            AnimatedSize(
              duration: duration,
              curve: Motion.standard,
              alignment: Alignment.centerLeft,
              child: (_inlineEntries.isEmpty && !dragging)
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: AnimatedContainer(
                        key: _inlineStripKey,
                        duration: duration,
                        curve: Motion.standard,
                        height: 40,
                        constraints: BoxConstraints(
                          minWidth: dragging && _inlineEntries.isEmpty ? 38 : 0,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: dragging ? 4 : 1,
                        ),
                        decoration: BoxDecoration(
                          color: droppingInline
                              ? palette.pillActive
                              : dragging
                              ? palette.pillSubtle
                              : palette.pillIdle,
                          borderRadius: theme.borderRadius(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_inlineEntries.isEmpty && dragging)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Icon(
                                  Icons.push_pin_rounded,
                                  size: 14,
                                  color: droppingInline
                                      ? theme.accent
                                      : colors.textTertiary,
                                ),
                              ),
                            for (var i = 0; i < _inlineEntries.length; i++) ...[
                              if (inlineDropIndex == i)
                                const _DropIndicatorBar(vertical: true),
                              _TrayDraggableTile(
                                key: _inlineKeyFor(_inlineEntries[i].key),
                                entry: _inlineEntries[i],
                                monitorId: widget.monitorId,
                                size: _tileSize,
                                height: 40,
                                isBeingDragged:
                                    _draggingEntry?.key ==
                                    _inlineEntries[i].key,
                                onDragStart: (pos) =>
                                    _beginDrag(_inlineEntries[i], pos),
                                onDragUpdate: _updateDrag,
                                onDragEnd: _finishDrag,
                                onDragCancel: _cancelDrag,
                              ),
                              if (i < _inlineEntries.length - 1)
                                const SizedBox(width: 2),
                            ],
                            if (inlineDropIndex == _inlineEntries.length &&
                                _inlineEntries.isNotEmpty)
                              const _DropIndicatorBar(vertical: true),
                          ],
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 2),
          ],
        ),
      ),
    );
  }

  Widget _buildOverflowFlyout(
    BuildContext context,
    OverlayChildLayoutInfo layout,
    bool trayMenuOpen,
  ) {
    final anchor = taskbarAnchorRectInOverlay(layout);
    final output = taskbarOverlayOutputRect(context, layout);
    final dpr = taskbarDevicePixelRatio(context);
    final cols = _overflowEntries.isEmpty
        ? 3
        : math.min(_overflowColumns, math.max(2, _overflowEntries.length));
    const innerPad = 10.0;
    final gridWidth = cols * _tileSize + (cols - 1) * _tileGap;
    final preferredWidth = gridWidth + innerPad * 2 + 2.0;
    final width = taskbarSnapToPixel(
      math.min(preferredWidth, math.max(0.0, output.width - 16)),
      dpr,
    );
    final maxHeight = taskbarSnapToPixel(
      math.min(260.0, math.max(0.0, anchor.top - output.top - 16)),
      dpr,
    );
    if (width <= 0 || maxHeight <= 0) return const SizedBox.shrink();

    final left = taskbarSnapToPixel(
      (anchor.center.dx - width / 2).clamp(
        output.left + 8,
        math.max(output.left + 8, output.right - 8 - width),
      ),
      dpr,
    );
    final bottom = taskbarSnapToPixel(
      layout.overlaySize.height - anchor.top + 8,
      dpr,
    );
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final dragging = _draggingEntry != null;
    final droppingOverflow = dragging && _dropTarget?.toInline == false;
    final dropIndex = droppingOverflow ? _dropTarget!.index : null;

    return Stack(
      children: [
        TaskbarOutsideDismissLayer(
          active: _flyoutOpen && !dragging,
          suspended: trayMenuOpen,
          debugLabel: 'Taskbar tray overflow flyout',
          controller: _dismissController,
          onDismiss: _closeFlyout,
        ),
        Positioned(
          left: left,
          bottom: bottom,
          width: width,
          child: ShellInputRegion(
            debugLabel: 'Taskbar tray overflow flyout',
            active: _flyoutOpen && !dragging,
            pointerPolicy: ShellPointerPolicy.childBounds,
            keyboardPolicy: _flyoutOpen && !dragging && !trayMenuOpen
                ? ShellKeyboardPolicy.capture
                : ShellKeyboardPolicy.none,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _dismissController.noteInsidePointerDown,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _closeFlyout,
                },
                child: Focus(
                  focusNode: _flyoutFocus,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: KeyedSubtree(
                      key: _overflowPanelKey,
                      child: TaskbarGlassFlyout(
                        animation: _flyoutAnim,
                        child: ColoredBox(
                          color: droppingOverflow
                              ? palette.menuSelectedFill
                              : palette.menuIdleFill,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(innerPad),
                            child: _overflowEntries.isEmpty
                                ? SizedBox(
                                    width: gridWidth,
                                    height: 44,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: droppingOverflow
                                            ? palette.cardActiveFill
                                            : palette.cardFill,
                                        borderRadius: theme.borderRadius(10),
                                      ),
                                      child: Center(
                                        child: Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 20,
                                          color: droppingOverflow
                                              ? theme.accent
                                              : colors.textTertiary,
                                        ),
                                      ),
                                    ),
                                  )
                                : SizedBox(
                                    width: gridWidth,
                                    child: Wrap(
                                      spacing: _tileGap,
                                      runSpacing: _tileGap,
                                      alignment: WrapAlignment.start,
                                      children: [
                                        for (
                                          var i = 0;
                                          i < _overflowEntries.length;
                                          i++
                                        )
                                          Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              _TrayDraggableTile(
                                                key: _overflowKeyFor(
                                                  _overflowEntries[i].key,
                                                ),
                                                entry: _overflowEntries[i],
                                                monitorId: widget.monitorId,
                                                size: _tileSize,
                                                height: _tileSize,
                                                isBeingDragged:
                                                    _draggingEntry?.key ==
                                                    _overflowEntries[i].key,
                                                onPrimaryActivated: () =>
                                                    _handleOverflowItemPrimaryClick(
                                                      _overflowEntries[i].item,
                                                    ),
                                                onDragStart: (pos) =>
                                                    _beginDrag(
                                                      _overflowEntries[i],
                                                      pos,
                                                    ),
                                                onDragUpdate: _updateDrag,
                                                onDragEnd: _finishDrag,
                                                onDragCancel: _cancelDrag,
                                              ),
                                              if (dropIndex == i)
                                                const Positioned(
                                                  left: -3,
                                                  top: 4,
                                                  bottom: 4,
                                                  child: _DropIndicatorBar(
                                                    vertical: true,
                                                  ),
                                                ),
                                              if (dropIndex ==
                                                      _overflowEntries.length &&
                                                  i ==
                                                      _overflowEntries.length -
                                                          1)
                                                const Positioned(
                                                  right: -3,
                                                  top: 4,
                                                  bottom: 4,
                                                  child: _DropIndicatorBar(
                                                    vertical: true,
                                                  ),
                                                ),
                                            ],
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
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDragProxy(BuildContext context) {
    final entry = _draggingEntry;
    if (entry == null) return const SizedBox.shrink();
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final dpr = taskbarDevicePixelRatio(context);
    final radius = theme.borderRadius(10);
    return Stack(
      children: [
        Positioned(
          left: taskbarSnapToPixel(_dragOverlayPosition.dx - 18, dpr),
          top: taskbarSnapToPixel(_dragOverlayPosition.dy - 18, dpr),
          width: 36,
          height: 36,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: colors.shadow,
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ShellBackdropBlur(
                blur: theme.effectivePanelOpacity < 1,
                blendMode: BlendMode.srcOver,
                borderRadius: radius,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.flyoutTop,
                    borderRadius: radius,
                    border: Border.all(
                      color: palette.flyoutBorder,
                      width: 1.0 / dpr,
                    ),
                  ),
                  child: Center(
                    child: services.buildSystemTray(
                      context,
                      horizontal: true,
                      itemIds: [entry.item.id],
                      foregroundColor: colors.textPrimary,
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

class _DropIndicatorBar extends StatelessWidget {
  const _DropIndicatorBar({required this.vertical});

  final bool vertical;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(horizontal: 1.5, vertical: 5)
          : const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.shellTheme.accent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: SizedBox(
          width: vertical ? 2.5 : 22,
          height: vertical ? 20 : 2.5,
        ),
      ),
    );
  }
}

/// Gesture-arena-participating primary-button drag recognizer for tray tiles.
///
/// Joins the gesture arena alongside the inner `_SystemTrayButton`'s
/// `TapGestureRecognizer` without cancelling the pointer in `GestureBinding`:
/// - Movements `< kTrayDragThreshold` (20px) never start a drag; on pointer up
///   we reject so the inner `TapGestureRecognizer` wins cleanly (and outer
///   padding taps are forwarded via [onTapWithoutDrag]).
/// - Movements `>= kTrayDragThreshold` resolve `GestureDisposition.accepted`,
///   cleanly rejecting the inner `TapGestureRecognizer` while continuing to
///   receive pointer move/up events across the screen via `pointerRouter`.
class _TrayPrimaryDragRecognizer extends OneSequenceGestureRecognizer {
  _TrayPrimaryDragRecognizer({
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.onTapWithoutDrag,
    super.debugOwner,
  }) : super(
         allowedButtonsFilter: (buttons) => buttons == kPrimaryMouseButton,
       );

  ValueChanged<Offset> onDragStart;
  ValueChanged<Offset> onDragUpdate;
  VoidCallback onDragEnd;
  VoidCallback onDragCancel;
  ValueChanged<Offset> onTapWithoutDrag;

  int? _activePointer;
  Offset? _downGlobal;
  bool _dragStarted = false;

  bool get isTracking => _activePointer != null;

  void _resetState() {
    _activePointer = null;
    _downGlobal = null;
    _dragStarted = false;
  }

  @override
  String get debugDescription => 'tray primary drag';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) {
      return;
    }
    _activePointer = event.pointer;
    _downGlobal = event.position;
    _dragStarted = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) {
      return;
    }
    if (event is PointerMoveEvent) {
      final down = _downGlobal;
      if (down == null) return;
      if (!_dragStarted) {
        if ((event.position - down).distance < kTrayDragThreshold) {
          return;
        }
        _dragStarted = true;
        resolve(GestureDisposition.accepted);
        onDragStart(event.position);
        return;
      }
      onDragUpdate(event.position);
    } else if (event is PointerUpEvent) {
      final wasDragging = _dragStarted;
      final down = _downGlobal;
      _resetState();
      if (wasDragging) {
        stopTrackingPointer(event.pointer);
        onDragEnd();
        return;
      }
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
      if (down != null &&
          (event.position - down).distance < kTrayDragThreshold) {
        onTapWithoutDrag(event.position);
      }
    } else if (event is PointerCancelEvent) {
      final wasDragging = _dragStarted;
      _resetState();
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
      if (wasDragging) {
        onDragCancel();
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    // Intentionally do not start dragging here: when pressing in the tile's
    // outer padding ring, no inner TapGestureRecognizer competes in the arena
    // so GestureArenaManager.close() eagerly accepts us at 0px displacement.
    // Dragging only starts once handleEvent sees >= kTrayDragThreshold.
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer != _activePointer) {
      return;
    }
    final wasDragging = _dragStarted;
    _resetState();
    stopTrackingPointer(pointer);
    if (wasDragging) {
      onDragCancel();
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _resetState();
  }
}

/// Wraps a single host-rendered system tray icon with 20px primary-button drag
/// recognition while preserving normal clicks anywhere inside the tile.
class _TrayDraggableTile extends ConsumerStatefulWidget {
  const _TrayDraggableTile({
    required this.entry,
    required this.monitorId,
    required this.size,
    required this.height,
    required this.isBeingDragged,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    this.onPrimaryActivated,
    super.key,
  });

  final TrayEntry<SystemTrayItem> entry;
  final int monitorId;
  final double size;
  final double height;
  final bool isBeingDragged;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onDragCancel;
  final VoidCallback? onPrimaryActivated;

  @override
  ConsumerState<_TrayDraggableTile> createState() => _TrayDraggableTileState();
}

class _TrayDraggableTileState extends ConsumerState<_TrayDraggableTile> {
  static const double _innerHitDimension = 22.0;

  late final _TrayPrimaryDragRecognizer _dragRecognizer;
  bool _hovered = false;
  bool _downInOuterPadding = false;

  @override
  void initState() {
    super.initState();
    _dragRecognizer = _TrayPrimaryDragRecognizer(
      debugOwner: this,
      onDragStart: (pos) => widget.onDragStart(pos),
      onDragUpdate: (pos) => widget.onDragUpdate(pos),
      onDragEnd: () => widget.onDragEnd(),
      onDragCancel: () => widget.onDragCancel(),
      onTapWithoutDrag: _handleTapWithoutDrag,
    );
  }

  @override
  void dispose() {
    _dragRecognizer.dispose();
    super.dispose();
  }

  bool _isOutsideInnerTrayButton(Offset localPosition) {
    final inner = Rect.fromCenter(
      center: Offset(widget.size / 2, widget.height / 2),
      width: _innerHitDimension,
      height: _innerHitDimension,
    );
    return !inner.contains(localPosition);
  }

  void _handleTapWithoutDrag(Offset globalPosition) {
    if (_downInOuterPadding) {
      final item = widget.entry.item;
      final action = item.primaryOpensMenu
          ? SystemTrayAction.contextMenu
          : SystemTrayAction.activate;
      unawaited(
        ref.read(systemTrayProvider.notifier).invoke(item, action, globalPosition),
      );
    }
    widget.onPrimaryActivated?.call();
  }

  void _handlePointerDown(PointerDownEvent event) {
    final outer = _isOutsideInnerTrayButton(event.localPosition);
    if (event.buttons == kPrimaryMouseButton) {
      if (!_dragRecognizer.isTracking) {
        _downInOuterPadding = outer;
        _dragRecognizer.addPointer(event);
      }
      return;
    }
    if (outer) {
      final item = widget.entry.item;
      if (event.buttons == kSecondaryMouseButton) {
        unawaited(
          ref
              .read(systemTrayProvider.notifier)
              .invoke(item, SystemTrayAction.contextMenu, event.position),
        );
      } else if (event.buttons == kMiddleMouseButton) {
        unawaited(
          ref
              .read(systemTrayProvider.notifier)
              .invoke(item, SystemTrayAction.secondaryActivate, event.position),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final item = widget.entry.item;
    final title = item.toolTipTitle.isNotEmpty
        ? item.toolTipTitle
        : item.title.isNotEmpty
        ? item.title
        : item.iconName;

    final mq = MediaQuery.maybeOf(context);
    Widget innerTray = services.buildSystemTray(
      context,
      horizontal: true,
      itemIds: [item.id],
      foregroundColor: colors.textPrimary,
    );
    if (mq != null) {
      innerTray = MediaQuery(
        data: mq.copyWith(
          gestureSettings: const DeviceGestureSettings(
            touchSlop: kTrayDragThreshold,
          ),
        ),
        child: innerTray,
      );
    }

    return TaskbarTooltip(
      message: title,
      monitorId: widget.monitorId,
      enabled: !widget.isBeingDragged && title.isNotEmpty,
      child: MouseRegion(
        cursor: services.linkCursor,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handlePointerDown,
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            curve: Motion.standard,
            width: widget.size,
            height: widget.height,
            decoration: BoxDecoration(
              color: _hovered && !widget.isBeingDragged
                  ? palette.pillHover
                  : palette.pillIdle,
              borderRadius: theme.borderRadius(8),
            ),
            child: AnimatedOpacity(
              duration: taskbarScaledDuration(context, ref, Motion.pill),
              opacity: widget.isBeingDragged ? 0.28 : 1.0,
              child: Center(child: innerTray),
            ),
          ),
        ),
      ),
    );
  }
}
