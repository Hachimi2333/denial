import 'dart:io';

import 'package:denial_taskbar/src/taskbar_actions.dart';

void check(Object? actual, Object? expected, String context) {
  if (actual != expected) {
    throw StateError('$context: $actual != $expected');
  }
}

void main() {
  // Stacking mode: clicking an active, visible window minimizes it; clicking
  // an inactive or minimized window activates and restores it.
  check(
    shouldMinimizeTaskbarWindow(active: true, tiled: false, minimized: false),
    true,
    'Active stacking window should minimize on click',
  );
  check(
    shouldMinimizeTaskbarWindow(active: false, tiled: false, minimized: false),
    false,
    'Unfocused stacking window should focus on click',
  );
  check(
    shouldMinimizeTaskbarWindow(active: false, tiled: false, minimized: true),
    false,
    'Minimized stacking window should restore on click',
  );
  check(
    shouldMinimizeTaskbarWindow(
      active: true,
      tiled: false,
      minimized: false,
      desktopVisible: true,
    ),
    false,
    'Clicking during Show Desktop must reveal windows',
  );

  // Tiled mode: unfocused tiled windows must activate (NOT minimize), while
  // active tiled windows minimize cleanly.
  check(
    shouldMinimizeTaskbarWindow(active: false, tiled: true, minimized: false),
    false,
    'Unfocused tiled window must focus instead of minimizing on click',
  );
  check(
    shouldMinimizeTaskbarWindow(active: true, tiled: true, minimized: false),
    true,
    'Active tiled window should minimize on click',
  );

  List<String> tiledClicks({required bool initiallyMinimized}) {
    var minimized = initiallyMinimized;
    return List.generate(3, (_) {
      final minimize = shouldMinimizeTaskbarWindow(
        active: !minimized,
        tiled: true,
        minimized: minimized,
      );
      minimized = minimize;
      return minimize ? 'minimize' : 'activate';
    });
  }

  check(
    tiledClicks(initiallyMinimized: false).join(','),
    'minimize,activate,minimize',
    'Tiled visible repeated clicks',
  );
  check(
    tiledClicks(initiallyMinimized: true).join(','),
    'activate,minimize,activate',
    'Tiled minimized repeated clicks',
  );
  check(
    shouldMinimizeTaskbarWindow(
      active: true,
      tiled: true,
      minimized: false,
      desktopVisible: true,
    ),
    false,
    'Tiled window during Show Desktop must reveal',
  );

  stdout.writeln('Taskbar window toggle checks passed.');
}
