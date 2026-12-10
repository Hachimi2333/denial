import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'taskbar_preferences.dart';

export 'taskbar_preferences.dart';

final taskbarPreferencesProvider =
    AsyncNotifierProvider<TaskbarPreferencesController, TaskbarPreferences>(
      TaskbarPreferencesController.new,
    );

class TaskbarPreferencesController extends AsyncNotifier<TaskbarPreferences> {
  late TaskbarPreferencesStore _store;
  Future<void> _writes = Future.value();

  @override
  Future<TaskbarPreferences> build() {
    _store = TaskbarPreferencesStore(TaskbarPreferencesStore.defaultFile());
    return _store.read();
  }

  Future<void> updatePins(
    List<PinnedApplication> Function(List<PinnedApplication>) update,
  ) {
    List<PinnedApplication>? optimisticSnapshot;
    if (state.hasValue) {
      final current = state.requireValue;
      final nextPins = List<PinnedApplication>.unmodifiable(
        update(current.pinned),
      );
      optimisticSnapshot = nextPins;
      state = AsyncData(
        TaskbarPreferences(
          leftAligned: current.leftAligned,
          showBatteryPercentage: current.showBatteryPercentage,
          pinned: nextPins,
          inlineTrayKeys: current.inlineTrayKeys,
          overflowTrayKeys: current.overflowTrayKeys,
        ),
      );
    }
    final operation = _writes.then((_) async {
      if (!ref.mounted) return;
      final current = state.requireValue;
      final snapshot =
          optimisticSnapshot ??
          List<PinnedApplication>.unmodifiable(update(current.pinned));
      await _store.writePins(snapshot);
      if (!ref.mounted || optimisticSnapshot != null) return;
      final latest = state.value ?? current;
      state = AsyncData(
        TaskbarPreferences(
          leftAligned: latest.leftAligned,
          showBatteryPercentage: latest.showBatteryPercentage,
          pinned: snapshot,
          inlineTrayKeys: latest.inlineTrayKeys,
          overflowTrayKeys: latest.overflowTrayKeys,
        ),
      );
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> updateTrayLayout({
    required List<String> inlineKeys,
    required List<String> overflowKeys,
  }) {
    final nextInline = List<String>.unmodifiable(inlineKeys);
    final nextOverflow = List<String>.unmodifiable(overflowKeys);
    if (state.hasValue) {
      final current = state.requireValue;
      state = AsyncData(
        TaskbarPreferences(
          leftAligned: current.leftAligned,
          showBatteryPercentage: current.showBatteryPercentage,
          pinned: current.pinned,
          inlineTrayKeys: nextInline,
          overflowTrayKeys: nextOverflow,
        ),
      );
    }
    final operation = _writes.then((_) async {
      if (!ref.mounted) return;
      await _store.writeTrayLayout(
        inlineKeys: nextInline,
        overflowKeys: nextOverflow,
      );
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> setShowBatteryPercentage(bool show) {
    if (state.hasValue) {
      final current = state.requireValue;
      state = AsyncData(
        TaskbarPreferences(
          leftAligned: current.leftAligned,
          showBatteryPercentage: show,
          pinned: current.pinned,
          inlineTrayKeys: current.inlineTrayKeys,
          overflowTrayKeys: current.overflowTrayKeys,
        ),
      );
    }
    final operation = _writes.then((_) async {
      if (!ref.mounted) return;
      await _store.writeShowBatteryPercentage(show);
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }
}
