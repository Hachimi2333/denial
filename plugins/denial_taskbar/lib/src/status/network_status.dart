import 'dart:async';

import 'package:denial_flutter_sdk/controls.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator, Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';

/// Independent borderless Wi-Fi / Network taskbar button opening a dedicated
/// network flyout (Ethernet detection, wireless switch, scan, network list, and
/// inline password prompt).
class TaskbarWifiButton extends ConsumerStatefulWidget {
  const TaskbarWifiButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  ConsumerState<TaskbarWifiButton> createState() => _TaskbarWifiButtonState();
}

class _TaskbarWifiButtonState extends ConsumerState<TaskbarWifiButton> {
  final _panelKey = GlobalKey<TaskbarWifiPanelState>();

  bool _handleEscape() => _panelKey.currentState?.cancelPromptIfOpen() ?? false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final netState = ref.watch(networkConnectivityProvider);
    final snapshot = netState.snapshot;
    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final wifi = snapshot.connectedNetwork;
    final wiredOnly = snapshot.wiredConnected && wifi == null;

    final String tooltip;
    if (wiredOnly) {
      tooltip = tbStrings.ethernet;
    } else if (wifi != null) {
      tooltip = '${wifi.ssid} · ${wifi.strength}%';
    } else if (snapshot.wirelessEnabled) {
      tooltip = '${strings.wifiTitle} · ${tbStrings.onLabel}';
    } else {
      tooltip = '${strings.wifiTitle} · ${tbStrings.off}';
    }

    return TaskbarFlyoutAnchor(
      monitorId: widget.monitorId,
      debugLabel: 'Taskbar Wi-Fi flyout',
      flyoutWidth: 328,
      maxFlyoutHeight: 460,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      onEscapeOverride: _handleEscape,
      onOpen: () =>
          unawaited(ref.read(networkConnectivityProvider.notifier).refresh()),
      flyoutBuilder: (context, _) => TaskbarWifiPanel(key: _panelKey),
      childBuilder: (context, open, toggle, _, _, focusNode) {
        final fg = open ? theme.accent : colors.textPrimary;
        final Widget icon;
        if (wiredOnly) {
          icon = Icon(Icons.lan_rounded, size: 18, color: fg);
        } else if (wifi != null) {
          icon = WifiStatusIcon(
            active: true,
            strength: wifi.strength,
            size: 18,
            color: fg,
          );
        } else if (snapshot.wirelessEnabled && snapshot.wifiDeviceAvailable) {
          icon = Icon(
            Icons.signal_wifi_0_bar_rounded,
            size: 18,
            color: open ? theme.accent : colors.textSecondary,
          );
        } else {
          icon = Icon(
            Icons.wifi_off_rounded,
            size: 18,
            color: open ? theme.accent : colors.textTertiary,
          );
        }

        return TaskbarInteractivePill(
          focusNode: focusNode,
          semanticLabel: tooltip,
          tooltip: tooltip,
          monitorId: widget.monitorId,
          active: open,
          expanded: open,
          minWidth: 36,
          height: 40,
          padding: EdgeInsets.zero,
          baseRadius: 8,
          onTap: toggle,
          child: icon,
        );
      },
    );
  }
}

class TaskbarWifiPanel extends ConsumerStatefulWidget {
  const TaskbarWifiPanel({super.key});

  @override
  ConsumerState<TaskbarWifiPanel> createState() => TaskbarWifiPanelState();
}

class TaskbarWifiPanelState extends ConsumerState<TaskbarWifiPanel> {
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'Taskbar wifi password');
  WifiNetwork? _promptNetwork;
  bool _obscurePassword = true;

  bool cancelPromptIfOpen() {
    if (_promptNetwork == null) return false;
    _setPromptNetwork(null);
    return true;
  }

  void _setPromptNetwork(WifiNetwork? value) {
    setState(() {
      _promptNetwork = value;
      _obscurePassword = true;
    });
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _activate(WifiNetwork network) {
    final controller = ref.read(networkConnectivityProvider.notifier);
    if (network.connected) {
      unawaited(controller.disconnect(network));
      return;
    }
    if (!network.connectable) return;
    if (!network.saved && network.security.requiresPassword) {
      _passwordController.clear();
      _setPromptNetwork(network);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _passwordFocus.requestFocus();
      });
      return;
    }
    unawaited(controller.connect(network));
  }

  void _submitPassword() {
    final network = _promptNetwork;
    if (network == null) return;
    final secret = _passwordController.text;
    if (secret.isEmpty) return;
    _passwordController.clear();
    _setPromptNetwork(null);
    unawaited(
      ref
          .read(networkConnectivityProvider.notifier)
          .connect(network, password: secret),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final state = ref.watch(networkConnectivityProvider);
    final snapshot = state.snapshot;
    final controller = ref.read(networkConnectivityProvider.notifier);
    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    final canToggleRadio =
        !state.initializing &&
        snapshot.serviceAvailable &&
        snapshot.wifiDeviceAvailable &&
        snapshot.wirelessHardwareEnabled &&
        snapshot.radioPermission != NetworkPermission.denied;
    final canScan =
        canToggleRadio &&
        snapshot.wirelessEnabled &&
        snapshot.controlPermission != NetworkPermission.denied &&
        !state.scanning;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.wifi_rounded, size: 18, color: theme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.wifiTitle,
                  style: theme.text.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              TaskbarFlyoutIconButton(
                icon: Icons.refresh_rounded,
                semanticLabel: tbStrings.scan,
                busy: state.scanning,
                enabled: canScan,
                onTap: () => unawaited(controller.scan()),
              ),
              const SizedBox(width: 6),
              TaskbarFlyoutIconButton(
                icon: Icons.power_settings_new_rounded,
                semanticLabel: tbStrings.toggleWifi,
                active: snapshot.wirelessEnabled,
                busy: state.radioChanging,
                enabled: canToggleRadio,
                onTap: () => unawaited(controller.toggleWireless()),
              ),
            ],
          ),
          if (snapshot.wiredConnected) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.cardActiveFill,
                borderRadius: theme.borderRadius(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(Icons.lan_rounded, size: 16, color: theme.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tbStrings.ethernet,
                        style: theme.text.base.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (state.error != null) ...[
            const SizedBox(height: 8),
            Text(
              state.error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.text.base.copyWith(
                fontSize: 11.5,
                color: colors.performanceBad,
              ),
            ),
          ],
          if (_promptNetwork case final pending?) ...[
            const SizedBox(height: 10),
            _WifiPasswordPrompt(
              network: pending,
              controller: _passwordController,
              focusNode: _passwordFocus,
              obscure: _obscurePassword,
              onToggleObscure: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              onCancel: () => _setPromptNetwork(null),
              onSubmit: _submitPassword,
            ),
          ],
          const SizedBox(height: 10),
          if (!snapshot.wifiDeviceAvailable)
            _WifiEmptyMessage(text: tbStrings.unavailable)
          else if (!snapshot.wirelessEnabled)
            _WifiEmptyMessage(text: tbStrings.off)
          else if (snapshot.networks.isEmpty)
            _WifiEmptyMessage(text: tbStrings.noNetworks)
          else
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 286),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: snapshot.networks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final network = snapshot.networks[index];
                    return _WifiRow(
                      network: network,
                      busy: state.busyNetworks.contains(network.identity),
                      onTap: () => _activate(network),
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

class _WifiPasswordPrompt extends ConsumerWidget {
  const _WifiPasswordPrompt({
    required this.network,
    required this.controller,
    required this.focusNode,
    required this.obscure,
    required this.onToggleObscure,
    required this.onCancel,
    required this.onSubmit,
  });

  final WifiNetwork network;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);
    final dpr = taskbarDevicePixelRatio(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.cardFill,
        borderRadius: theme.borderRadius(11),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              network.ssid,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.text.base.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            MouseRegion(
              cursor: SystemMouseCursors.text,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: focusNode.requestFocus,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.isLight
                        ? const Color(0xe6ffffff)
                        : colors.surfaceContainerLow,
                    borderRadius: theme.borderRadius(8),
                    border: Border.all(
                      color: palette.flyoutBorder,
                      width: 1.0 / dpr,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: controller,
                                builder: (context, value, _) =>
                                    value.text.isEmpty
                                    ? IgnorePointer(
                                        child: Text(
                                          tbStrings.password,
                                          style: theme.text.base.copyWith(
                                            fontSize: 12,
                                            color: colors.textTertiary,
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              EditableText(
                                controller: controller,
                                focusNode: focusNode,
                                obscureText: obscure,
                                maxLines: 1,
                                style: theme.text.base.copyWith(
                                  fontSize: 12.5,
                                  color: colors.textPrimary,
                                ),
                                cursorColor: accent.primary,
                                backgroundCursorColor: colors.textSecondary,
                                selectionColor: accent.selection,
                                onSubmitted: (_) => onSubmit(),
                              ),
                            ],
                          ),
                        ),
                        MouseRegion(
                          cursor: services.linkCursor,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onToggleObscure,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Icon(
                                obscure
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                                size: 16,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _CompactTextAction(
                  label: tbStrings.cancel,
                  onTap: onCancel,
                ),
                const SizedBox(width: 6),
                _CompactTextAction(
                  label: tbStrings.connect,
                  primary: true,
                  onTap: onSubmit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WifiRow extends ConsumerStatefulWidget {
  const _WifiRow({
    required this.network,
    required this.busy,
    required this.onTap,
  });

  final WifiNetwork network;
  final bool busy;
  final VoidCallback onTap;

  @override
  ConsumerState<_WifiRow> createState() => _WifiRowState();
}

class _WifiRowState extends ConsumerState<_WifiRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final network = widget.network;
    final enabled = !widget.busy && (network.connected || network.connectable);

    return Semantics(
      button: true,
      enabled: enabled,
      selected: network.connected,
      label: network.ssid,
      onTap: enabled ? widget.onTap : null,
      child: MouseRegion(
        cursor: enabled ? services.linkCursor : services.normalCursor,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            curve: Motion.standard,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: network.connected
                  ? palette.cardActiveFill
                  : _hovered && enabled
                  ? palette.cardHoverFill
                  : palette.cardFill,
              borderRadius: theme.borderRadius(9),
            ),
            child: Row(
              children: [
                WifiStatusIcon(
                  active: network.available || network.connected,
                  strength: network.strength,
                  size: 17,
                  color: network.connected ? theme.accent : colors.textPrimary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    network.ssid,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      fontSize: 12.5,
                      fontWeight: network.connected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: enabled ? colors.textPrimary : colors.textTertiary,
                    ),
                  ),
                ),
                if (network.security.requiresPassword) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.lock_rounded,
                    size: 13,
                    color: colors.textTertiary,
                  ),
                ],
                const SizedBox(width: 6),
                if (widget.busy)
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: theme.accent,
                    ),
                  )
                else if (network.connected)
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

class _CompactTextAction extends ConsumerStatefulWidget {
  const _CompactTextAction({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  ConsumerState<_CompactTextAction> createState() => _CompactTextActionState();
}

class _CompactTextActionState extends ConsumerState<_CompactTextAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);

    return MouseRegion(
      cursor: services.linkCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: taskbarScaledDuration(context, ref, Motion.pill),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: widget.primary
                ? accent.primary
                : _hovered
                ? palette.iconButtonHoverFill
                : palette.iconButtonFill,
            borderRadius: theme.borderRadius(8),
          ),
          child: Text(
            widget.label,
            style: theme.text.base.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: widget.primary ? accent.onPrimary : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _WifiEmptyMessage extends StatelessWidget {
  const _WifiEmptyMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: context.shellTheme.text.base.copyWith(
          fontSize: 12,
          color: context.shellColors.textSecondary,
        ),
      ),
    );
  }
}
