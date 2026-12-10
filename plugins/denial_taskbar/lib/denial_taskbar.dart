@Plugin()
library;

import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/composition.dart';
import 'package:flutter/widgets.dart';

import 'src/taskbar.dart';

@Provides(ShellSurface)
final class TaskbarPlugin implements ShellSurface {
  const TaskbarPlugin();
  static const thickness = 48.0;

  @override
  String get id => 'denial_taskbar.panel';

  /// Painted above normal application windows and panel edge triggers so
  /// floating windows slide underneath the taskbar while true fullscreen apps
  /// hide it cleanly via [place].
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;

  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) {
    final layout = environment.settings.layout;
    if (!environment.outputSelected(layout.systemBarOutputNames)) {
      return null;
    }
    return ShellSurfacePlacement(
      fade: ShellSurfaceFade.custom,
      bounds: ShellSurfacePlacement.edgeBounds(
        environment.output.logicalRect,
        PanelEdge.bottom,
        thickness,
      ),
      visible:
          !environment.locked &&
          !environment.wallpaperSelectorVisible &&
          (!environment.fullscreen ||
              environment.overview ||
              environment.desktopVisible),
    );
  }

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) {
    return WindowsTaskbar(
      environment: surface.environment,
      services: surface.services,
    );
  }
}

@Provides(ShellWorkArea)
final class TaskbarWorkArea implements ShellWorkArea {
  const TaskbarWorkArea();

  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      ShellWorkAreaReservation(
        edge: PanelEdge.bottom,
        thickness: TaskbarPlugin.thickness + settings.maximizePadding,
        outputNames: settings.systemBarOutputNames,
      );
}
