import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';
import '../taskbar_preferences.dart';

/// Native Windows 11-style high-DPI vector Input Method indicator for Fcitx5.
///
/// Automatically replaces Fcitx5's blurry 16x16 tray icon with a razor-sharp
/// typographic badge (`中` / `拼` / `ENG`):
/// - Left-click toggles Chinese/English instantly without stealing window focus.
/// - Mouse wheel cycles through configured input methods in the active group.
/// - Right-click opens a Denial-glass Input Method switcher & Fcitx5 settings
///   menu.
class TaskbarFcitx5 extends ConsumerWidget {
  const TaskbarFcitx5({required this.monitorId, super.key});

  final int monitorId;

  static ({String badge, String tooltip}) _fallbackFromTray(
    SystemTrayItem item,
    TaskbarStrings strings,
  ) {
    final icon = item.iconName.toLowerCase();
    final tip = item.toolTipTitle.trim();
    final isKeyboard =
        icon.contains('keyboard') ||
        tip.toLowerCase().contains('english') ||
        tip.contains('英语');
    final badge = isKeyboard ? 'ENG' : '中';
    final label = tip.isNotEmpty
        ? tip
        : item.title.isNotEmpty
        ? item.title
        : strings.inputMethod;
    return (badge: badge, tooltip: label);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fcitxState = ref.watch(fcitx5Provider);
    final trayFallback = ref.watch(
      systemTrayProvider.select((items) {
        for (final item in items) {
          if (isFcitx5TrayCandidate(
            id: item.id,
            itemId: item.itemId,
            iconName: item.iconName,
          )) {
            return item;
          }
        }
        return null;
      }),
    );

    if (!fcitxState.available && trayFallback == null) {
      return const SizedBox.shrink();
    }

    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final snapshot = fcitxState.snapshot;

    final String badge;
    final String tooltip;
    if (snapshot.available) {
      badge = snapshot.shortBadge;
      tooltip = snapshot.current?.displayName ?? strings.inputMethod;
    } else {
      final fallback = _fallbackFromTray(trayFallback!, strings);
      badge = fallback.badge;
      tooltip = fallback.tooltip;
    }

    final isSingleCjk =
        badge.runes.length == 1 && badge.codeUnits.any((c) => c > 127);

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar Fcitx5 input method menu',
      flyoutWidth: 236,
      maxFlyoutHeight: 360,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      onOpen: () => unawaited(ref.read(fcitx5Provider.notifier).refresh()),
      flyoutBuilder: (context, close) => _Fcitx5MenuContent(onClose: close),
      childBuilder:
          (context, menuOpen, toggleMenu, openMenu, closeMenu, focusNode) {
            final fg = menuOpen ? theme.accent : colors.textPrimary;
            return TaskbarInteractivePill(
              focusNode: focusNode,
              semanticLabel: '${strings.inputMethod}: $tooltip',
              tooltip: tooltip,
              monitorId: monitorId,
              active: menuOpen,
              expanded: menuOpen,
              minWidth: 36,
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              baseRadius: 8,
              onTap: () {
                if (menuOpen) {
                  closeMenu();
                  return;
                }
                if (snapshot.available) {
                  unawaited(ref.read(fcitx5Provider.notifier).toggle());
                } else if (trayFallback != null) {
                  unawaited(
                    ref
                        .read(systemTrayProvider.notifier)
                        .invoke(
                          trayFallback,
                          SystemTrayAction.activate,
                          Offset.zero,
                        ),
                  );
                }
              },
              onSecondaryTap: toggleMenu,
              onScroll: snapshot.groupMethods.length >= 2
                  ? (dir) => unawaited(
                      ref
                          .read(fcitx5Provider.notifier)
                          .cycle(dir > 0 ? -1 : 1),
                    )
                  : null,
              child: AnimatedSwitcher(
                duration: taskbarScaledDuration(context, ref, Motion.pill),
                switchInCurve: Motion.standard,
                switchOutCurve: Motion.standard,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.90, end: 1.0).animate(
                      animation,
                    ),
                    child: child,
                  ),
                ),
                child: Text(
                  badge,
                  key: ValueKey<String>(badge),
                  maxLines: 1,
                  style: theme.text.base.copyWith(
                    fontSize: isSingleCjk ? 14.0 : 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: isSingleCjk ? 0 : 0.4,
                    height: 1.0,
                    color: fg,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            );
          },
    );
  }
}

class _Fcitx5MenuContent extends ConsumerWidget {
  const _Fcitx5MenuContent({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fcitx5Provider);
    final controller = ref.read(fcitx5Provider.notifier);
    final snapshot = state.snapshot;
    final strings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final currentUnique = snapshot.current?.uniqueName;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
            child: Row(
              children: [
                Icon(Icons.keyboard_rounded, size: 16, color: theme.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.inputMethod,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (snapshot.groupName.isNotEmpty)
                  Text(
                    snapshot.groupName,
                    style: theme.text.base.copyWith(
                      fontSize: 11,
                      color: colors.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
          if (snapshot.groupMethods.isNotEmpty) ...[
            const TaskbarMenuDivider(),
            for (final method in snapshot.groupMethods)
              TaskbarMenuItem(
                autofocus: method.uniqueName == currentUnique,
                selected: method.uniqueName == currentUnique,
                icon: method.uniqueName == currentUnique
                    ? Icons.radio_button_checked_rounded
                    : (method.isKeyboard
                          ? Icons.keyboard_alt_outlined
                          : Icons.translate_rounded),
                label: method.displayName,
                trailing: Text(
                  method.isKeyboard
                      ? 'ENG'
                      : (method.label.isNotEmpty
                            ? method.label.toUpperCase()
                            : '中'),
                  style: theme.text.base.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: method.uniqueName == currentUnique
                        ? theme.accent
                        : colors.textTertiary,
                  ),
                ),
                onPressed: () {
                  onClose();
                  unawaited(controller.selectInputMethod(method.uniqueName));
                },
              ),
          ],
          const TaskbarMenuDivider(),
          TaskbarMenuItem(
            icon: Icons.tune_rounded,
            label: strings.fcitxConfigure,
            onPressed: () {
              onClose();
              unawaited(controller.openConfiguration());
            },
          ),
          TaskbarMenuItem(
            icon: Icons.refresh_rounded,
            label: strings.fcitxRestart,
            onPressed: () {
              onClose();
              unawaited(controller.restart());
            },
          ),
        ],
      ),
    );
  }
}
