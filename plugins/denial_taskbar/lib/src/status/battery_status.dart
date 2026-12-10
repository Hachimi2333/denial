import 'dart:async';

import 'package:denial_flutter_sdk/controls.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_sdk/system.dart' show BatteryStatus;
import 'package:flutter/material.dart' show CircularProgressIndicator, Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';
import '../taskbar_settings.dart';
import 'volume_status.dart' show taskbarFormatPercent;

/// Maps battery percentage `[0..100]` into 8 Material Rounded battery steps
/// (`0..7`), matching Denial's unified `Icons.*_rounded` icon language.
int taskbarBatteryBarLevel(int capacity) =>
    ((capacity.clamp(0, 100) * 7) / 100).round().clamp(0, 7);

IconData taskbarBatteryGlyph(BatteryStatus status) {
  final capacity = status.capacity;
  if (capacity == null) return Icons.power_rounded;
  if (status.charging) return Icons.battery_charging_full_rounded;
  if (status.held) return Icons.battery_saver_rounded;
  return switch (taskbarBatteryBarLevel(capacity)) {
    0 => Icons.battery_0_bar_rounded,
    1 => Icons.battery_1_bar_rounded,
    2 => Icons.battery_2_bar_rounded,
    3 => Icons.battery_3_bar_rounded,
    4 => Icons.battery_4_bar_rounded,
    5 => Icons.battery_5_bar_rounded,
    6 => Icons.battery_6_bar_rounded,
    _ => Icons.battery_full_rounded,
  };
}

/// Independent borderless Power & Battery taskbar button.
///
/// By default, only the unified `Icons.battery_*_rounded` glyph is shown on the
/// taskbar (hiding percentage text); hovering shows the exact percentage in the
/// tooltip, and clicking opens the Power flyout with Power Modes, optional
/// monitor brightness, and an optional persisted "Show battery percentage"
/// switch.
class TaskbarPowerButton extends ConsumerWidget {
  const TaskbarPowerButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final battery = ref.watch(services.battery);
    final modes = ref.watch(desktopPowerModesProvider);
    final showPercent = ref.watch(
      taskbarPreferencesProvider.select(
        (asyncPrefs) => asyncPrefs.value?.showBatteryPercentage ?? false,
      ),
    );

    final capacity = battery.capacity;
    if (capacity == null && !modes.systemAvailable) {
      return const SizedBox.shrink();
    }

    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final low = capacity != null && !battery.charging && capacity <= 15;
    final modeLabel = switch (modes.systemProfile) {
      PowerProfile.powerSave => tbStrings.powerSaver,
      PowerProfile.performance => tbStrings.performance,
      _ => tbStrings.balanced,
    };

    final String tooltip;
    if (capacity != null) {
      final batLine = strings.batteryLine(
        battery.charging ? 'charging' : 'discharging',
        capacity,
      );
      tooltip = modes.systemAvailable
          ? '$batLine · ${tbStrings.powerMode}: $modeLabel'
          : batLine;
    } else {
      tooltip = '${tbStrings.powerMode}: $modeLabel';
    }

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar power flyout',
      flyoutWidth: 320,
      maxFlyoutHeight: 440,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      onOpen: () => unawaited(
        ref.read(desktopPowerModesProvider.notifier).refreshIfStale(),
      ),
      flyoutBuilder: (context, close) => _TaskbarPowerFlyout(onClose: close),
      childBuilder: (context, open, toggle, _, _, focusNode) {
        final fg = open
            ? theme.accent
            : low
            ? colors.performanceBad
            : colors.textPrimary;
        final withLabel = showPercent && capacity != null;

        return TaskbarInteractivePill(
          focusNode: focusNode,
          semanticLabel: tooltip,
          tooltip: tooltip,
          monitorId: monitorId,
          active: open,
          expanded: open,
          minWidth: withLabel ? 56 : 36,
          height: 40,
          padding: withLabel
              ? const EdgeInsets.symmetric(horizontal: 8)
              : EdgeInsets.zero,
          baseRadius: 8,
          onTap: toggle,
          child: withLabel
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(taskbarBatteryGlyph(battery), size: 18, color: fg),
                    const SizedBox(width: 4),
                    Text(
                      '${strings.numberValue(capacity)}${strings.percentSign}',
                      maxLines: 1,
                      style: theme.text.base.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                )
              : Icon(taskbarBatteryGlyph(battery), size: 18, color: fg),
        );
      },
    );
  }
}

class _TaskbarPowerFlyout extends ConsumerWidget {
  const _TaskbarPowerFlyout({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final environment = TaskbarEnvironmentScope.of(context);
    final output = environment.output;
    final battery = ref.watch(services.battery);
    final modes = ref.watch(desktopPowerModesProvider);
    final brightnessLevel = ref.watch(
      displayBrightnessProvider.select((s) => s.levels[output.monitorId]),
    );
    final showPercent = ref.watch(
      taskbarPreferencesProvider.select(
        (asyncPrefs) => asyncPrefs.value?.showBatteryPercentage ?? false,
      ),
    );

    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    final capacity = battery.capacity;
    final low = capacity != null && !battery.charging && capacity <= 15;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                taskbarBatteryGlyph(battery),
                size: 20,
                color: low ? colors.performanceBad : theme.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      capacity != null
                          ? '${strings.numberValue(capacity)}${strings.percentSign}'
                          : tbStrings.powerTitle,
                      style: theme.text.cardTitle.copyWith(
                        fontSize: capacity != null ? 18 : 13.5,
                        fontWeight: FontWeight.w700,
                        color: low ? colors.performanceBad : colors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (capacity != null)
                      Text(
                        strings.batteryLine(
                          battery.charging ? 'charging' : 'discharging',
                          capacity,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.text.base.copyWith(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              TaskbarFlyoutIconButton(
                icon: Icons.settings_rounded,
                semanticLabel: tbStrings.powerSettings,
                onTap: () {
                  onClose();
                  services.openPowerSettings();
                },
              ),
            ],
          ),
          if (brightnessLevel != null) ...[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.cardFill,
                borderRadius: theme.borderRadius(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.light_mode_rounded,
                      size: 17,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: RangeBar(
                        value: brightnessLevel,
                        activeColor: theme.accent,
                        inactiveColor: colors.brightnessTrack,
                        height: 30,
                        onChanged: (v) => ref
                            .read(displayBrightnessProvider.notifier)
                            .setLevel(output, v),
                        onChangeEnd: (v) => ref
                            .read(displayBrightnessProvider.notifier)
                            .commitLevel(output, v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 36,
                      child: Text(
                        taskbarFormatPercent(strings, brightnessLevel),
                        textAlign: TextAlign.right,
                        style: theme.text.base.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (modes.systemAvailable) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tbStrings.powerMode,
                    style: theme.text.base.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                if (modes.systemChanging)
                  SizedBox.square(
                    dimension: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: theme.accent,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _PowerModeOption(
                    icon: Icons.energy_savings_leaf_rounded,
                    label: tbStrings.powerSaver,
                    selected: modes.systemProfile == PowerProfile.powerSave,
                    enabled: !modes.systemChanging,
                    onTap: () => unawaited(
                      ref
                          .read(desktopPowerModesProvider.notifier)
                          .selectSystemProfile(PowerProfile.powerSave),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _PowerModeOption(
                    icon: Icons.balance_rounded,
                    label: tbStrings.balanced,
                    selected: modes.systemProfile == PowerProfile.balanced,
                    enabled: !modes.systemChanging,
                    onTap: () => unawaited(
                      ref
                          .read(desktopPowerModesProvider.notifier)
                          .selectSystemProfile(PowerProfile.balanced),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _PowerModeOption(
                    icon: Icons.rocket_launch_rounded,
                    label: tbStrings.performance,
                    selected: modes.systemProfile == PowerProfile.performance,
                    enabled: !modes.systemChanging,
                    onTap: () => unawaited(
                      ref
                          .read(desktopPowerModesProvider.notifier)
                          .selectSystemProfile(PowerProfile.performance),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (capacity != null) ...[
            const SizedBox(height: 12),
            const TaskbarMenuDivider(),
            const SizedBox(height: 6),
            _ShowPercentageToggleRow(
              label: tbStrings.showBatteryPercentage,
              value: showPercent,
              onToggle: () => unawaited(
                ref
                    .read(taskbarPreferencesProvider.notifier)
                    .setShowBatteryPercentage(!showPercent),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PowerModeOption extends ConsumerStatefulWidget {
  const _PowerModeOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  ConsumerState<_PowerModeOption> createState() => _PowerModeOptionState();
}

class _PowerModeOptionState extends ConsumerState<_PowerModeOption> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    final bg = widget.selected
        ? palette.cardActiveFill
        : _hovered && widget.enabled
        ? palette.cardHoverFill
        : palette.cardFill;
    final fg = widget.selected ? theme.accent : colors.textPrimary;

    return MouseRegion(
      cursor: widget.enabled ? services.linkCursor : services.normalCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled && !widget.selected ? widget.onTap : null,
        child: AnimatedContainer(
          duration: taskbarScaledDuration(context, ref, Motion.pill),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: theme.borderRadius(9),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 17,
                color: widget.selected ? theme.accent : colors.textSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.text.base.copyWith(
                  fontSize: 11.5,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShowPercentageToggleRow extends ConsumerStatefulWidget {
  const _ShowPercentageToggleRow({
    required this.label,
    required this.value,
    required this.onToggle,
  });

  final String label;
  final bool value;
  final VoidCallback onToggle;

  @override
  ConsumerState<_ShowPercentageToggleRow> createState() =>
      _ShowPercentageToggleRowState();
}

class _ShowPercentageToggleRowState
    extends ConsumerState<_ShowPercentageToggleRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);
    final duration = taskbarScaledDuration(context, ref, Motion.pill);

    return MouseRegion(
      cursor: services.linkCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: AnimatedContainer(
          duration: duration,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hovered ? palette.menuHoverFill : palette.menuIdleFill,
            borderRadius: theme.borderRadius(9),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text.base.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: duration,
                width: 34,
                height: 19,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: widget.value
                      ? accent.primary
                      : palette.iconButtonHoverFill,
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: widget.value
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.value
                        ? accent.onPrimary
                        : colors.sliderThumb,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
