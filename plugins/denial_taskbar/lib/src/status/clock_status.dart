import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';
import '../taskbar_preferences.dart';
import 'notification_calendar_flyout.dart';

/// Denial-native clock & subtle notification indicator pill opening the
/// bottom-right Notification Center + Month Calendar flyout, displaying the
/// date strictly as `yyyy/MM/dd`.
class TaskbarClock extends ConsumerWidget {
  const TaskbarClock({required this.monitorId, super.key});

  final int monitorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final now = ref.watch(services.clock).value ?? DateTime.now();
    final unreadCount = ref.watch(
      desktopNotificationsProvider.select((state) => state.unreadCount),
    );
    final doNotDisturb = ref.watch(
      desktopNotificationsProvider.select((state) => state.doNotDisturb),
    );
    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final timeText = strings.time(now);
    final dateText = formatTaskbarYyyyMmDd(now);
    final fullDate = tbStrings.fullDateHeader(now);

    final switchDuration = taskbarScaledDuration(
      context,
      ref,
      Motion.cardSettle,
    );

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar notifications and calendar flyout',
      flyoutWidth: 364,
      maxFlyoutHeight: 620,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      onOpen: () {
        ref.read(desktopNotificationsProvider.notifier).markAllRead();
      },
      flyoutBuilder: (context, close) =>
          NotificationCalendarFlyout(onClose: close),
      childBuilder: (context, open, toggle, _, _, focusNode) {
        final fg = open ? theme.accent : colors.textPrimary;
        return TaskbarInteractivePill(
          focusNode: focusNode,
          semanticLabel: '$fullDate · ${tbStrings.notifications}',
          tooltip: fullDate,
          monitorId: monitorId,
          active: open,
          expanded: open,
          minWidth: 78,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          baseRadius: 8,
          onTap: toggle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AnimatedSwitcher(
                    duration: switchDuration,
                    switchInCurve: Motion.standard,
                    switchOutCurve: Motion.standard,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Text(
                      timeText,
                      key: ValueKey<String>(timeText),
                      maxLines: 1,
                      style: theme.text.base.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                  Text(
                    dateText,
                    maxLines: 1,
                    style: theme.text.base.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      height: 1.15,
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
              if (doNotDisturb || unreadCount > 0) ...[
                const SizedBox(width: 7),
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      doNotDisturb
                          ? Icons.notifications_off_rounded
                          : Icons.notifications_rounded,
                      size: 16,
                      color: unreadCount > 0
                          ? theme.accent
                          : colors.textSecondary,
                    ),
                    if (unreadCount > 0)
                      Positioned(
                        top: -1,
                        right: -1,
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
              ],
            ],
          ),
        );
      },
    );
  }
}
