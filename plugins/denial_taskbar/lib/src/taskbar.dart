import 'dart:math' as math;

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'start_menu.dart';
import 'system_status.dart';
import 'taskbar_chrome.dart';
import 'tray.dart';
import 'window_buttons.dart';
import 'workspaces.dart';

enum _TaskbarZone { left, apps, right }

/// Full-width 48px Denial native borderless glass taskbar.
class WindowsTaskbar extends StatefulWidget {
  const WindowsTaskbar({
    required this.environment,
    required this.services,
    super.key,
  });

  final ShellSurfaceEnvironment environment;
  final ShellServices services;

  @override
  State<WindowsTaskbar> createState() => _WindowsTaskbarState();
}

class _WindowsTaskbarState extends State<WindowsTaskbar> {
  final _coordinator = TaskbarOverlayCoordinator();

  @override
  void dispose() {
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final monitorId = widget.environment.output.monitorId;
    final leftAligned =
        widget.environment.settings.layout.taskbarIconAlignment ==
        TaskbarIconAlignment.left;

    return ShellServicesScope(
      services: widget.services,
      child: TaskbarEnvironmentScope(
        environment: widget.environment,
        child: TaskbarOverlayScope(
          coordinator: _coordinator,
          child: ShellDefaultTextStyle(
            // Mouse drag belongs to app & tray reordering rather than
            // horizontal scroll-drag on the outer bar strip.
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: ScrollConfiguration.of(context).dragDevices
                    .where((device) => device != PointerDeviceKind.mouse)
                    .toSet(),
              ),
              child: _TaskbarSurface(
                monitorId: monitorId,
                leftAligned: leftAligned,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TaskbarSurface extends StatelessWidget {
  const _TaskbarSurface({
    required this.monitorId,
    required this.leftAligned,
  });

  final int monitorId;
  final bool leftAligned;

  @override
  Widget build(BuildContext context) {
    final theme = context.shellTheme;
    final palette = TaskbarPalette.of(theme);
    final dpr = taskbarDevicePixelRatio(context);

    return ShellInputRegion(
      debugLabel: 'Taskbar',
      child: _TaskbarBackdrop(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [palette.barTop, palette.barBottom],
            ),
            border: Border(
              top: BorderSide(color: palette.topHairline, width: 1.0 / dpr),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final body = CustomMultiChildLayout(
                delegate: _TaskbarThreeZoneDelegate(
                  leftAligned: leftAligned,
                  dpr: dpr,
                ),
                children: [
                  LayoutId(
                    id: _TaskbarZone.left,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Center(
                        widthFactor: 1,
                        child: TaskbarTaskViewButton(monitorId: monitorId),
                      ),
                    ),
                  ),
                  LayoutId(
                    id: _TaskbarZone.apps,
                    child: WindowButtons(
                      monitorId: monitorId,
                      launcher: TaskbarStartButton(monitorId: monitorId),
                    ),
                  ),
                  LayoutId(
                    id: _TaskbarZone.right,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        TaskbarTray(monitorId: monitorId),
                        TaskbarFcitx5(monitorId: monitorId),
                        TaskbarWifiButton(monitorId: monitorId),
                        TaskbarBluetoothButton(monitorId: monitorId),
                        TaskbarVolumeButton(monitorId: monitorId),
                        TaskbarPowerButton(monitorId: monitorId),
                        const SizedBox(width: 2),
                        TaskbarClock(monitorId: monitorId),
                        SizedBox(
                          width: 10,
                          height: constraints.maxHeight,
                          child: _ShowDesktopCorner(monitorId: monitorId),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              if (constraints.maxWidth >= 560) {
                return body;
              }
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 560,
                  height: constraints.maxHeight,
                  child: body,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Measures the left Task View zone and right System/Status zone first, then
/// positions the Start + Application icons at exact screen center snapped to
/// the physical device-pixel grid so icons and glyphs never blur across half
/// pixels on fractional-scale monitors.
class _TaskbarThreeZoneDelegate extends MultiChildLayoutDelegate {
  _TaskbarThreeZoneDelegate({
    required this.leftAligned,
    required this.dpr,
  });

  final bool leftAligned;
  final double dpr;

  static const double _zoneGap = 8.0;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints(
      minWidth: 0,
      maxWidth: size.width,
      minHeight: 0,
      maxHeight: size.height,
    );

    var leftWidth = 0.0;
    if (hasChild(_TaskbarZone.left)) {
      final leftSize = layoutChild(_TaskbarZone.left, loose);
      leftWidth = leftSize.width;
      positionChild(
        _TaskbarZone.left,
        taskbarSnapOffset(Offset(0, (size.height - leftSize.height) / 2), dpr),
      );
    }

    var rightWidth = 0.0;
    if (hasChild(_TaskbarZone.right)) {
      final rightSize = layoutChild(_TaskbarZone.right, loose);
      rightWidth = rightSize.width;
      // Keep the far-right Show Desktop strip pinned flush to `size.width`
      // without rounding inward away from the screen corner.
      positionChild(
        _TaskbarZone.right,
        Offset(
          math.max(0.0, size.width - rightWidth),
          taskbarSnapToPixel((size.height - rightSize.height) / 2, dpr),
        ),
      );
    }

    if (hasChild(_TaskbarZone.apps)) {
      final minX = leftWidth > 0 ? leftWidth + _zoneGap : _zoneGap;
      final maxRight = math.max(minX, size.width - rightWidth - _zoneGap);
      final available = math.max(0.0, maxRight - minX);
      final appsSize = layoutChild(
        _TaskbarZone.apps,
        BoxConstraints(
          minWidth: 0,
          maxWidth: available,
          minHeight: size.height,
          maxHeight: size.height,
        ),
      );
      final double dx;
      if (leftAligned) {
        dx = minX;
      } else {
        final idealCenterLeft = (size.width - appsSize.width) / 2.0;
        dx = idealCenterLeft.clamp(
          minX,
          math.max(minX, maxRight - appsSize.width),
        );
      }
      positionChild(
        _TaskbarZone.apps,
        taskbarSnapOffset(
          Offset(dx, (size.height - appsSize.height) / 2),
          dpr,
        ),
      );
    }
  }

  @override
  bool shouldRelayout(covariant _TaskbarThreeZoneDelegate oldDelegate) =>
      oldDelegate.leftAligned != leftAligned || oldDelegate.dpr != dpr;
}

/// Uniform flat Gaussian frost backdrop for the full-width bottom bar.
///
/// Uses `ShellTransparencyMode.blur` (`ImageFilterConfig.blur`) instead of the
/// 3D rounded-window lens shader (`ImageFilterConfig.glass`), preventing its
/// `rimWidth` specular highlight band from creating a glowing seam where
/// maximized windows meet the top edge of the taskbar.
class _TaskbarBackdrop extends StatelessWidget {
  const _TaskbarBackdrop({required this.child});

  static final _flatBarThemes = Expando<ShellThemeData>('Taskbar flat frost');
  final Widget child;

  static ShellThemeData _flatBlurTheme(ShellThemeData theme) {
    if (theme.transparencyMode != ShellTransparencyMode.glass) {
      return theme;
    }
    return _flatBarThemes[theme] ??= theme.copyWith(
      transparencyMode: ShellTransparencyMode.blur,
      backdropBlurLevel: ShellBackdropBlurLevel.best,
      panelOpacity: theme.effectivePanelOpacity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final originalTheme = context.shellTheme;
    final flatTheme = _flatBlurTheme(originalTheme);
    return ShellTheme(
      data: flatTheme,
      child: ShellBackdropBlur(
        opacity: ShellSurfacePresentation.opacityOf(context),
        blur: originalTheme.effectivePanelOpacity < 1,
        blendMode: BlendMode.srcOver,
        child: ShellTheme(data: originalTheme, child: child),
      ),
    );
  }
}

/// Flush Fitts's-Law Show Desktop corner target pinned to `(maxX, maxY)`.
class _ShowDesktopCorner extends ConsumerStatefulWidget {
  const _ShowDesktopCorner({required this.monitorId});

  final int monitorId;

  @override
  ConsumerState<_ShowDesktopCorner> createState() => _ShowDesktopCornerState();
}

class _ShowDesktopCornerState extends ConsumerState<_ShowDesktopCorner> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final showing = ref.watch(services.desktopVisible);
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final label = showing ? strings.restoreWindows : strings.showDesktop;
    final duration = taskbarScaledDuration(context, ref, Motion.pill);

    return TaskbarTooltip(
      message: label,
      monitorId: widget.monitorId,
      child: Semantics(
        button: true,
        toggled: showing,
        label: label,
        onTap: services.toggleDesktop,
        child: MouseRegion(
          cursor: services.linkCursor,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              TaskbarOverlayScope.maybeRead(context)?.dismissAll();
              services.toggleDesktop();
            },
            child: AnimatedContainer(
              duration: duration,
              curve: Motion.standard,
              color: showing
                  ? palette.pillActive
                  : _hovered
                  ? palette.pillHover
                  : palette.pillIdle,
              child: Center(
                child: AnimatedContainer(
                  duration: duration,
                  curve: Motion.standard,
                  width: 2.0,
                  height: showing ? 20 : (_hovered ? 16 : 0),
                  decoration: BoxDecoration(
                    color: showing
                        ? theme.accent
                        : colors.textSecondary.withValues(
                            alpha: _hovered ? 0.85 : 0.0,
                          ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
