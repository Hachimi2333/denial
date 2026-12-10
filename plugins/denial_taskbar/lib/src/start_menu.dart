import 'dart:async';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'taskbar_chrome.dart';

/// Denial Start button rendered with the unified `Icons.*_rounded` icon
/// family: left-click toggles native Launcher, right-click opens system menu.
class TaskbarStartButton extends ConsumerWidget {
  const TaskbarStartButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final launcherOpen = ref.watch(services.launcherOpen);
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar start system menu',
      flyoutWidth: 216,
      maxFlyoutHeight: 340,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.leading,
      onOpen: () {
        final controller = ref.read(sessionPowerProvider.notifier);
        controller.cancelConfirmation();
        unawaited(controller.refresh());
      },
      onClose: () {
        ref.read(sessionPowerProvider.notifier).cancelConfirmation();
      },
      flyoutBuilder: (context, close) => _StartSystemMenu(onClose: close),
      childBuilder:
          (context, menuOpen, toggleMenu, openMenu, closeMenu, focusNode) {
            final highlighted = launcherOpen || menuOpen;
            return TaskbarInteractivePill(
              focusNode: focusNode,
              semanticLabel: strings.startLabel,
              tooltip: strings.startLabel,
              monitorId: monitorId,
              active: highlighted,
              expanded: menuOpen,
              minWidth: 40,
              height: 40,
              padding: EdgeInsets.zero,
              onTap: () {
                if (menuOpen) closeMenu();
                TaskbarOverlayScope.maybeRead(context)?.dismissAll();
                services.toggleLauncher();
              },
              onSecondaryTap: toggleMenu,
              child: Icon(
                Icons.grid_view_rounded,
                size: 20,
                color: highlighted ? theme.accent : colors.textPrimary,
              ),
            );
          },
    );
  }
}

class _StartSystemMenu extends ConsumerWidget {
  const _StartSystemMenu({required this.onClose});

  final VoidCallback onClose;

  void _triggerPower(
    WidgetRef ref,
    SessionPowerState power,
    SessionPowerAction action,
  ) {
    final controller = ref.read(sessionPowerProvider.notifier);
    if (power.confirmationAction == action) {
      onClose();
      unawaited(controller.confirm());
      return;
    }
    if (power.confirmationAction != null) {
      controller.cancelConfirmation();
    }
    if (!action.requiresConfirmation) {
      onClose();
    }
    unawaited(controller.request(action));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final power = ref.watch(sessionPowerProvider);
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final lockAvail = power.availabilityFor(SessionPowerAction.lock);
    final suspendAvail = power.availabilityFor(SessionPowerAction.suspend);
    final rebootAvail = power.availabilityFor(SessionPowerAction.reboot);
    final powerOffAvail = power.availabilityFor(SessionPowerAction.powerOff);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskbarMenuItem(
            autofocus: true,
            icon: Icons.settings_rounded,
            label: strings.openSettings,
            onPressed: () {
              onClose();
              services.openSettings();
            },
          ),
          const TaskbarMenuDivider(),
          TaskbarMenuItem(
            icon: Icons.lock_rounded,
            label: strings.lockScreen,
            enabled: !power.busy && lockAvail.enabled,
            onPressed: () =>
                _triggerPower(ref, power, SessionPowerAction.lock),
          ),
          TaskbarMenuItem(
            icon: Icons.bedtime_rounded,
            label: strings.suspend,
            enabled: !power.busy && suspendAvail.enabled,
            onPressed: () =>
                _triggerPower(ref, power, SessionPowerAction.suspend),
          ),
          const TaskbarMenuDivider(),
          TaskbarMenuItem(
            icon: Icons.restart_alt_rounded,
            label: power.confirmationAction == SessionPowerAction.reboot
                ? strings.confirmAction(strings.reboot)
                : strings.reboot,
            enabled: !power.busy && rebootAvail.enabled,
            destructive: power.confirmationAction == SessionPowerAction.reboot,
            onPressed: () =>
                _triggerPower(ref, power, SessionPowerAction.reboot),
          ),
          TaskbarMenuItem(
            icon: Icons.power_settings_new_rounded,
            label: power.confirmationAction == SessionPowerAction.powerOff
                ? strings.confirmAction(strings.powerOff)
                : strings.powerOff,
            enabled: !power.busy && powerOffAvail.enabled,
            destructive: true,
            onPressed: () =>
                _triggerPower(ref, power, SessionPowerAction.powerOff),
          ),
          if (power.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              child: Text(
                power.error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.text.base.copyWith(
                  fontSize: 11,
                  color: colors.performanceBad,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
