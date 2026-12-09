import 'dart:async';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'desktop_system_bar_components.dart';
part 'desktop_system_bar_media.dart';

/// The top monitor bar. Its strip is reserved from the window work area when
/// enabled, so windows maximize beside it while true fullscreen covers it.
///
/// Modules duplicated by the bottom taskbar (tray, workspaces, battery, clock)
/// are intentionally omitted here; only media playback and GPU/CPU telemetry
/// float as borderless glass pill cards over the top edge.
const systemBarBatteryButtonKey = ValueKey<String>('system-bar-battery-button');
const systemBarClockButtonKey = ValueKey<String>('system-bar-clock-button');

class _DesktopSystemBarContent extends ConsumerWidget {
  const _DesktopSystemBarContent({
    required this.side,
  });

  static const double _edgePadding = 8.0;
  static const double _cardMargin = 5.0;
  static const double _cardGap = 8.0;

  final PanelEdge side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = WallpaperAccent(
      ref.watch(context.presentationServices.accent),
    );
    final cpuVisible = ref.watch(
      context.telemetryServices.cpu.select((cpu) => cpu.current != null),
    );
    final gpuCount = ref.watch(
      context.telemetryServices.gpus.select((gpus) => gpus.length),
    );
    final mediaVisible = ref.watch(
      context.mediaServices.media.select(
        (media) => media.value?.available ?? false,
      ),
    );
    if (!mediaVisible && gpuCount == 0 && !cpuVisible) {
      return const SizedBox.shrink();
    }
    final horizontal = side.isHorizontal;
    final hasTelemetry = gpuCount > 0 || cpuVisible;
    final modules = Flex(
      direction: horizontal ? Axis.horizontal : Axis.vertical,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (mediaVisible)
          _SystemBarEntrance(
            key: const ValueKey('system-bar-media'),
            index: (cpuVisible ? 1 : 0) + gpuCount,
            horizontal: horizontal,
            child: Padding(
              padding: hasTelemetry
                  ? (horizontal
                        ? const EdgeInsets.only(right: _cardGap)
                        : const EdgeInsets.only(bottom: _cardGap))
                  : EdgeInsets.zero,
              child: _SystemBarCard(
                accent: accent,
                child: _MediaStatusProviderModule(accent: accent, side: side),
              ),
            ),
          ),
        if (gpuCount > 0)
          _GpuStatusCards(
            accent: accent,
            horizontal: horizontal,
            cpuVisible: cpuVisible,
          ),
        if (cpuVisible) _CpuStatusCard(accent: accent, horizontal: horizontal),
      ],
    );
    return Padding(
      padding: horizontal
          ? const EdgeInsets.symmetric(
              horizontal: _edgePadding,
              vertical: _cardMargin,
            )
          : const EdgeInsets.symmetric(
              horizontal: _cardMargin,
              vertical: _edgePadding,
            ),
      child: modules,
    );
  }
}

/// Shrink-wraps a centered pill along the bar's main axis.
class DesktopSystemBarIndicatorSlot extends StatelessWidget {
  const DesktopSystemBarIndicatorSlot({
    required this.horizontal,
    required this.child,
    super.key,
  });

  final bool horizontal;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Flex(
      direction: horizontal ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[child],
    );
  }
}

/// Default bar presentation, supplied entirely by the plugin package.
class DesktopSystemBar extends StatelessWidget {
  const DesktopSystemBar({
    required this.monitorId,
    required this.side,
    required this.services,
    super.key,
  });
  final int monitorId;
  final PanelEdge side;
  final ShellServices services;

  @override
  Widget build(BuildContext context) => ShellServicesScope(
    services: services,
    child: _DesktopSystemBarContent(side: side),
  );
}

extension _PluginContext on BuildContext {
  ShellTelemetryServices get telemetryServices => ShellServicesScope.of(this);
  ShellMediaServices get mediaServices => ShellServicesScope.of(this);
  ShellPresentationServices get presentationServices =>
      ShellServicesScope.of(this);
  ShellStrings get pluginStrings => presentationServices.strings(this);
}
