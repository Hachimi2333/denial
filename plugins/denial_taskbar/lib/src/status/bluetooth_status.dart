import 'dart:async';

import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator, Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';

/// Independent borderless Bluetooth taskbar button opening a dedicated
/// Bluetooth flyout (automatically hidden on workstations with no Bluetooth
/// adapter).
class TaskbarBluetoothButton extends ConsumerWidget {
  const TaskbarBluetoothButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bluetooth = ref.watch(bluetoothProvider);
    if (!bluetooth.available && !bluetooth.initializing) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final connected = bluetooth.devices.where((d) => d.connected).toList();
    final hasConnected = bluetooth.powered && connected.isNotEmpty;

    final String subtitle;
    if (!bluetooth.powered) {
      subtitle = tbStrings.off;
    } else if (hasConnected) {
      final first = connected.first;
      subtitle = first.name.isNotEmpty ? first.name : first.address;
    } else {
      subtitle = tbStrings.onLabel;
    }
    final tooltip = '${l10n.commonBluetooth} · $subtitle';

    final IconData glyph;
    if (!bluetooth.powered) {
      glyph = Icons.bluetooth_disabled_rounded;
    } else if (hasConnected) {
      glyph = Icons.bluetooth_connected_rounded;
    } else {
      glyph = Icons.bluetooth_rounded;
    }

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar Bluetooth flyout',
      flyoutWidth: 318,
      maxFlyoutHeight: 440,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      flyoutBuilder: (context, _) => const TaskbarBluetoothPanel(),
      childBuilder: (context, open, toggle, _, _, focusNode) {
        final fg = open
            ? theme.accent
            : !bluetooth.powered
            ? colors.textTertiary
            : colors.textPrimary;
        return TaskbarInteractivePill(
          focusNode: focusNode,
          semanticLabel: tooltip,
          tooltip: tooltip,
          monitorId: monitorId,
          active: open,
          expanded: open,
          minWidth: 36,
          height: 40,
          padding: EdgeInsets.zero,
          baseRadius: 8,
          onTap: toggle,
          child: Icon(glyph, size: 18, color: fg),
        );
      },
    );
  }
}

class TaskbarBluetoothPanel extends ConsumerWidget {
  const TaskbarBluetoothPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bluetooth = ref.watch(bluetoothProvider);
    final controller = ref.read(bluetoothProvider.notifier);
    final l10n = context.l10n;
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final sortedDevices = List<BluetoothDeviceInfo>.of(bluetooth.devices)
      ..sort((a, b) {
        if (a.connected != b.connected) return a.connected ? -1 : 1;
        if (a.paired != b.paired) return a.paired ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.bluetooth_rounded, size: 18, color: theme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.commonBluetooth,
                  style: theme.text.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              TaskbarFlyoutIconButton(
                icon: Icons.bluetooth_searching_rounded,
                semanticLabel: l10n.desktopScanBluetooth,
                active: bluetooth.scanning || bluetooth.discovering,
                busy: bluetooth.scanning,
                enabled: bluetooth.powered,
                onTap: () => unawaited(controller.scan()),
              ),
              const SizedBox(width: 6),
              TaskbarFlyoutIconButton(
                icon: Icons.refresh_rounded,
                semanticLabel: l10n.desktopRefreshBluetooth,
                busy: bluetooth.refreshing,
                onTap: () => unawaited(controller.refresh()),
              ),
              const SizedBox(width: 6),
              TaskbarFlyoutIconButton(
                icon: Icons.power_settings_new_rounded,
                semanticLabel: bluetooth.powered
                    ? l10n.desktopTurnBluetoothOff
                    : l10n.desktopTurnBluetoothOn,
                active: bluetooth.powered,
                busy: bluetooth.powerChanging,
                onTap: () => unawaited(controller.togglePower()),
              ),
            ],
          ),
          if (bluetooth.error != null) ...[
            const SizedBox(height: 8),
            Text(
              bluetooth.error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.text.base.copyWith(
                fontSize: 11.5,
                color: colors.performanceBad,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (!bluetooth.powered)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                tbStrings.off,
                textAlign: TextAlign.center,
                style: theme.text.base.copyWith(
                  fontSize: 12,
                  color: colors.textSecondary,
                ),
              ),
            )
          else if (sortedDevices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                tbStrings.noDevices,
                textAlign: TextAlign.center,
                style: theme.text.base.copyWith(
                  fontSize: 12,
                  color: colors.textSecondary,
                ),
              ),
            )
          else
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 286),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: sortedDevices.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final device = sortedDevices[index];
                    return _BluetoothDeviceRow(
                      device: device,
                      busy: bluetooth.busyDevices.contains(device.objectPath),
                      onTap: () =>
                          unawaited(controller.toggleConnection(device)),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BluetoothDeviceRow extends ConsumerStatefulWidget {
  const _BluetoothDeviceRow({
    required this.device,
    required this.busy,
    required this.onTap,
  });

  final BluetoothDeviceInfo device;
  final bool busy;
  final VoidCallback onTap;

  @override
  ConsumerState<_BluetoothDeviceRow> createState() =>
      _BluetoothDeviceRowState();
}

class _BluetoothDeviceRowState extends ConsumerState<_BluetoothDeviceRow> {
  bool _hovered = false;

  static IconData _deviceIcon(String iconName) {
    final lower = iconName.toLowerCase();
    if (lower.contains('headset') || lower.contains('headphone')) {
      return Icons.headphones_rounded;
    }
    if (lower.contains('audio') || lower.contains('speaker')) {
      return Icons.speaker_rounded;
    }
    if (lower.contains('keyboard')) return Icons.keyboard_rounded;
    if (lower.contains('mouse')) return Icons.mouse_rounded;
    if (lower.contains('phone')) return Icons.smartphone_rounded;
    if (lower.contains('gaming') || lower.contains('joystick')) {
      return Icons.sports_esports_rounded;
    }
    return Icons.bluetooth_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final device = widget.device;
    final label = device.name.isNotEmpty ? device.name : device.address;

    return Semantics(
      button: true,
      enabled: !widget.busy,
      selected: device.connected,
      label: label,
      onTap: widget.busy ? null : widget.onTap,
      child: MouseRegion(
        cursor: widget.busy ? services.normalCursor : services.linkCursor,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.busy ? null : widget.onTap,
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            curve: Motion.standard,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: device.connected
                  ? palette.cardActiveFill
                  : _hovered
                  ? palette.cardHoverFill
                  : palette.cardFill,
              borderRadius: theme.borderRadius(9),
            ),
            child: Row(
              children: [
                Icon(
                  _deviceIcon(device.icon),
                  size: 17,
                  color: device.connected ? theme.accent : colors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      fontSize: 12.5,
                      fontWeight: device.connected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (widget.busy)
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: theme.accent,
                    ),
                  )
                else if (device.connected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: theme.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
