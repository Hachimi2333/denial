import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';

/// Dedicated Notification Center + Interactive Month Calendar flyout anchored
/// at the bottom-right corner above the taskbar, tuned for both Light and Dark
/// modes without focus outline borders or dark hover flashes.
class NotificationCalendarFlyout extends ConsumerStatefulWidget {
  const NotificationCalendarFlyout({required this.onClose, super.key});

  final VoidCallback onClose;

  @override
  ConsumerState<NotificationCalendarFlyout> createState() =>
      _NotificationCalendarFlyoutState();
}

class _NotificationCalendarFlyoutState
    extends ConsumerState<NotificationCalendarFlyout> {
  late DateTime _visibleMonth;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month);
  }

  void _stepMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  void _jumpToday(DateTime now) {
    setState(() {
      _visibleMonth = DateTime(now.year, now.month);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final now = ref.watch(services.clock).value ?? DateTime.now();
    final notifState = ref.watch(desktopNotificationsProvider);
    final notifController = ref.read(desktopNotificationsProvider.notifier);
    final groups = notifState.groups;
    final hasClearable = groups.any((g) => g.clearable);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tbStrings.notifications,
                  style: theme.text.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              TaskbarFlyoutIconButton(
                icon: notifState.doNotDisturb
                    ? Icons.notifications_off_rounded
                    : Icons.notifications_none_rounded,
                semanticLabel: tbStrings.doNotDisturb,
                active: notifState.doNotDisturb,
                size: 28,
                iconSize: 15,
                onTap: notifController.toggleDoNotDisturb,
              ),
              if (hasClearable) ...[
                const SizedBox(width: 6),
                _SmallActionChip(
                  label: tbStrings.clearAll,
                  onTap: notifController.clearAll,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (groups.isEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.cardFill,
                borderRadius: theme.borderRadius(11),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      notifState.doNotDisturb
                          ? Icons.notifications_paused_rounded
                          : Icons.notifications_none_rounded,
                      size: 22,
                      color: colors.textTertiary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tbStrings.noNotifications,
                      style: theme.text.base.copyWith(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 236),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: groups.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final group = groups[index];
                  return _NotificationGroupCard(
                    group: group,
                    onActivate: (notification) {
                      if (notifController.invokeDefaultAction(
                        notification.id,
                      )) {
                        widget.onClose();
                      }
                    },
                    onAction: (notificationId, actionKey) {
                      if (notifController.invokeAction(
                        notificationId,
                        actionKey,
                      )) {
                        widget.onClose();
                      }
                    },
                    onDismiss: () {
                      notifController.dismissGroupFromHistory(group.key);
                    },
                  );
                },
              ),
            ),
          const SizedBox(height: 12),
          const TaskbarMenuDivider(),
          const SizedBox(height: 10),
          _MonthCalendarSection(
            now: now,
            visibleMonth: _visibleMonth,
            selectedDate: _selectedDate,
            onSelectDate: (date) => setState(() => _selectedDate = date),
            onPreviousMonth: () => _stepMonth(-1),
            onNextMonth: () => _stepMonth(1),
            onToday: () => _jumpToday(now),
          ),
        ],
      ),
    );
  }
}

class _NotificationGroupCard extends ConsumerStatefulWidget {
  const _NotificationGroupCard({
    required this.group,
    required this.onActivate,
    required this.onAction,
    required this.onDismiss,
  });

  final DesktopNotificationGroup group;
  final ValueChanged<DesktopNotification> onActivate;
  final void Function(int notificationId, String actionKey) onAction;
  final VoidCallback onDismiss;

  @override
  ConsumerState<_NotificationGroupCard> createState() =>
      _NotificationGroupCardState();
}

class _NotificationGroupCardState
    extends ConsumerState<_NotificationGroupCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);

    final newest = widget.group.newest.notification;
    final hasDefault = newest.actions.any((a) => a.key == 'default');
    final visibleActions = newest.actions
        .where((a) => a.key != 'default' && a.label.trim().isNotEmpty)
        .take(3)
        .toList(growable: false);
    final appId = newest.desktopEntry.isNotEmpty
        ? newest.desktopEntry
        : newest.appIcon;
    final appLabel = newest.appName.isNotEmpty
        ? newest.appName
        : (newest.desktopEntry.isNotEmpty
              ? newest.desktopEntry
              : tbStrings.notifications);

    return MouseRegion(
      cursor: hasDefault ? services.linkCursor : services.normalCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: hasDefault ? () => widget.onActivate(newest) : null,
        child: AnimatedContainer(
          duration: taskbarScaledDuration(context, ref, Motion.pill),
          padding: const EdgeInsets.fromLTRB(11, 9, 9, 10),
          decoration: BoxDecoration(
            color: _hovered ? palette.cardHoverFill : palette.cardFill,
            borderRadius: theme.borderRadius(11),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (appId.isNotEmpty) ...[
                    SizedBox.square(
                      dimension: 16,
                      child: services.buildApplicationIcon(context, appId),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      appLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.text.base.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  if (widget.group.stacked) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.subtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        child: Text(
                          '${widget.group.members.length}',
                          style: theme.text.base.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (widget.group.clearable)
                    TaskbarFlyoutIconButton(
                      icon: Icons.close_rounded,
                      semanticLabel: tbStrings.close,
                      size: 22,
                      iconSize: 13,
                      onTap: widget.onDismiss,
                    ),
                ],
              ),
              if (newest.summary.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  newest.summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text.base.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ],
              if (newest.body.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  newest.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text.base.copyWith(
                    fontSize: 11.5,
                    color: colors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
              if (visibleActions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final action in visibleActions)
                      _SmallActionChip(
                        label: action.label,
                        onTap: () => widget.onAction(newest.id, action.key),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthCalendarSection extends ConsumerWidget {
  const _MonthCalendarSection({
    required this.now,
    required this.visibleMonth,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onToday,
  });

  final DateTime now;
  final DateTime visibleMonth;
  final DateTime? selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onToday;

  static List<DateTime> _buildGridDays(DateTime month) {
    final first = DateTime(month.year, month.month, 1);
    final leading = first.weekday - 1;
    final start = first.subtract(Duration(days: leading));
    return List<DateTime>.generate(
      42,
      (i) => DateTime(start.year, start.month, start.day + i),
      growable: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final isCurrentMonth =
        visibleMonth.year == now.year && visibleMonth.month == now.month;
    final days = _buildGridDays(visibleMonth);
    final weekdays = tbStrings.weekdayShort;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tbStrings.fullDateHeader(now),
                style: theme.text.base.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (!isCurrentMonth)
              _SmallActionChip(label: tbStrings.today, onTap: onToday),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                tbStrings.yearMonthLabel(
                  visibleMonth.year,
                  visibleMonth.month,
                ),
                style: theme.text.base.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            TaskbarFlyoutIconButton(
              icon: Icons.keyboard_arrow_up_rounded,
              semanticLabel: tbStrings.previousMonth,
              size: 28,
              iconSize: 17,
              onTap: onPreviousMonth,
            ),
            const SizedBox(width: 4),
            TaskbarFlyoutIconButton(
              icon: Icons.keyboard_arrow_down_rounded,
              semanticLabel: tbStrings.nextMonth,
              size: 28,
              iconSize: 17,
              onTap: onNextMonth,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final label in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    style: theme.text.base.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.textTertiary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var week = 0; week < 6; week++)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _CalendarDayCell(
                      date: days[week * 7 + col],
                      inMonth: days[week * 7 + col].month == visibleMonth.month,
                      isToday:
                          days[week * 7 + col].year == now.year &&
                          days[week * 7 + col].month == now.month &&
                          days[week * 7 + col].day == now.day,
                      isSelected:
                          selectedDate != null &&
                          days[week * 7 + col].year == selectedDate!.year &&
                          days[week * 7 + col].month == selectedDate!.month &&
                          days[week * 7 + col].day == selectedDate!.day,
                      onTap: () => onSelectDate(days[week * 7 + col]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CalendarDayCell extends ConsumerStatefulWidget {
  const _CalendarDayCell({
    required this.date,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime date;
  final bool inMonth;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  ConsumerState<_CalendarDayCell> createState() => _CalendarDayCellState();
}

class _CalendarDayCellState extends ConsumerState<_CalendarDayCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final accent = theme.accentPalette;
    final palette = TaskbarPalette.of(theme);

    final Color bg;
    if (widget.isToday) {
      bg = accent.primary;
    } else if (widget.isSelected) {
      bg = palette.menuSelectedFill;
    } else if (_hovered) {
      bg = palette.menuHoverFill;
    } else {
      bg = palette.menuIdleFill;
    }

    final Color fg;
    if (widget.isToday) {
      fg = accent.onPrimary;
    } else if (widget.inMonth) {
      fg = colors.textPrimary;
    } else {
      fg = colors.textTertiary.withValues(alpha: 0.56);
    }

    return MouseRegion(
      cursor: services.linkCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Center(
          child: AnimatedContainer(
            duration: taskbarScaledDuration(context, ref, Motion.pill),
            width: 34,
            height: 32,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: theme.borderRadius(9),
            ),
            child: Center(
              child: Text(
                '${widget.date.day}',
                style: theme.text.base.copyWith(
                  fontSize: 12,
                  fontWeight: widget.isToday || widget.isSelected
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallActionChip extends ConsumerStatefulWidget {
  const _SmallActionChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  ConsumerState<_SmallActionChip> createState() => _SmallActionChipState();
}

class _SmallActionChipState extends ConsumerState<_SmallActionChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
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
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered
                ? palette.iconButtonHoverFill
                : palette.iconButtonFill,
            borderRadius: theme.borderRadius(7),
          ),
          child: Text(
            widget.label,
            style: theme.text.base.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
