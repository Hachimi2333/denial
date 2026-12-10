/// Shared click policy for single-window app buttons and preview cards.
///
/// Clicking an already active, visible window minimizes it in both stacking and
/// tiled layouts. Clicking an unfocused or minimized window (or any window
/// while Show Desktop is active) activates and restores it.
bool shouldMinimizeTaskbarWindow({
  required bool active,
  required bool tiled,
  required bool minimized,
  bool desktopVisible = false,
}) => !minimized && !desktopVisible && active;
