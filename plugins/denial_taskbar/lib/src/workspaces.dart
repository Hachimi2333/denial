import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'taskbar_chrome.dart';

/// Single Task View / Workspaces button pinned at the far-left corner of the
/// taskbar, rendered with Denial's unified `Icons.*_rounded` icon language.
class TaskbarTaskViewButton extends ConsumerWidget {
  const TaskbarTaskViewButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final overviewOpen = ref.watch(services.overviewOpen);
    final workspacesEnabled = ref.watch(services.workspacesEnabled);
    final workspace = workspacesEnabled
        ? ref.watch(services.workspace(monitorId))
        : null;
    final tbStrings = TaskbarStrings.of(context);
    final shellStrings = services.strings(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    final tooltip = workspace != null && workspace.count > 1
        ? '${tbStrings.taskViewLabel} · ${shellStrings.workspaceLabel(workspace.active)}'
        : tbStrings.taskViewLabel;

    void stepWorkspace(double dir) {
      final ws = workspace;
      if (ws == null || ws.count <= 1) return;
      final delta = dir > 0 ? -1 : 1;
      final next = (ws.active + delta).clamp(1, ws.count);
      if (next != ws.active) {
        services.switchWorkspace(monitorId: monitorId, workspaceId: next);
      }
    }

    return TaskbarFlyoutAnchor(
      monitorId: monitorId,
      debugLabel: 'Taskbar workspace switcher menu',
      flyoutWidth: 196,
      maxFlyoutHeight: 320,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.leading,
      flyoutBuilder: (context, close) => _WorkspaceQuickMenu(
        monitorId: monitorId,
        onClose: close,
      ),
      childBuilder:
          (context, menuOpen, toggleMenu, openMenu, closeMenu, focusNode) {
            final highlighted = overviewOpen || menuOpen;
            return TaskbarInteractivePill(
              focusNode: focusNode,
              semanticLabel: tooltip,
              tooltip: tooltip,
              monitorId: monitorId,
              active: highlighted,
              expanded: menuOpen,
              minWidth: 40,
              height: 40,
              padding: EdgeInsets.zero,
              onScroll: workspace != null && workspace.count > 1
                  ? stepWorkspace
                  : null,
              onSecondaryTap: workspace != null && workspace.count > 1
                  ? toggleMenu
                  : null,
              onTap: () {
                if (menuOpen) {
                  closeMenu();
                  return;
                }
                final wasOpen = ref.read(services.overviewOpen);
                TaskbarOverlayScope.maybeRead(context)?.dismissAll();
                services.toggleOverview(monitorId: monitorId);
                if (!wasOpen &&
                    !ref.read(services.overviewOpen) &&
                    workspace != null &&
                    workspace.count > 1) {
                  openMenu();
                }
              },
              child: Icon(
                Icons.space_dashboard_rounded,
                size: 20,
                color: highlighted ? theme.accent : colors.textPrimary,
              ),
            );
          },
    );
  }
}

class _WorkspaceQuickMenu extends ConsumerWidget {
  const _WorkspaceQuickMenu({
    required this.monitorId,
    required this.onClose,
  });

  final int monitorId;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final workspace = ref.watch(services.workspace(monitorId));
    final strings = services.strings(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var id = 1; id <= workspace.count; id++)
            TaskbarMenuItem(
              autofocus: id == workspace.active,
              selected: id == workspace.active,
              icon: id == workspace.active
                  ? Icons.radio_button_checked_rounded
                  : Icons.crop_landscape_rounded,
              label: strings.workspaceLabel(id),
              trailing: workspace.occupied.contains(id)
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: id == workspace.active
                            ? theme.accent
                            : colors.textTertiary.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 6),
                    )
                  : null,
              onPressed: () {
                onClose();
                if (id != workspace.active) {
                  services.switchWorkspace(
                    monitorId: monitorId,
                    workspaceId: id,
                  );
                }
              },
            ),
        ],
      ),
    );
  }
}
