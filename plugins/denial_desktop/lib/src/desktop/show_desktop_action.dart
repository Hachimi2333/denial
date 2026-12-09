import 'dart:async';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:flutter/widgets.dart';

/// Toggles showing the bare desktop (two-state Show Desktop, `Super+D`),
/// sharing the same state as the taskbar's Show Desktop strip.
final class ShowDesktopAction implements ShellAction {
  const ShowDesktopAction(this._toggle);

  /// deniald's name for it, `SHOW_DESKTOP_ACTION`.
  static const String actionId = 'denial_desktop.showDesktop';

  final VoidCallback _toggle;

  @override
  String get id => actionId;

  @override
  String get provider => 'Desktop';

  @override
  String label(BuildContext context) => context.l10n.showDesktopAction;

  @override
  String description(BuildContext context) => '';

  @override
  FutureOr<void> invoke(ShellActionContext context) {
    _toggle();
  }
}
