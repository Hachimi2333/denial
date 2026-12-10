import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import '../models/system_tray_item.dart';
import '../services/fcitx5_service.dart';
import 'notifier_lifecycle.dart';
import 'system_tray.dart';

export '../services/fcitx5_service.dart'
    show Fcitx5InputMethod, Fcitx5Snapshot, isFcitx5SystemTrayItem;

@immutable
class Fcitx5State {
  const Fcitx5State({
    this.snapshot = const Fcitx5Snapshot.unavailable(),
    this.switching = false,
  });

  final Fcitx5Snapshot snapshot;
  final bool switching;

  bool get available => snapshot.available;

  Fcitx5State copyWith({Fcitx5Snapshot? snapshot, bool? switching}) {
    return Fcitx5State(
      snapshot: snapshot ?? this.snapshot,
      switching: switching ?? this.switching,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Fcitx5State &&
      other.snapshot == snapshot &&
      other.switching == switching;

  @override
  int get hashCode => Object.hash(snapshot, switching);
}

final fcitx5Provider = NotifierProvider<Fcitx5Controller, Fcitx5State>(
  Fcitx5Controller.new,
);

class Fcitx5Controller extends Notifier<Fcitx5State>
    with NotifierLifecycle<Fcitx5State> {
  late Fcitx5Service _service;
  late int _generation;
  Timer? _coalesce;

  @override
  Fcitx5State build() {
    _service = ref.watch(fcitx5ServiceProvider);
    _generation = beginBuildGeneration();
    final generation = _generation;

    final sub = _service.changes.listen(
      (_) => _scheduleRefresh(generation),
      onError: (_) {},
    );
    cancelOnDispose(sub);

    // React immediately whenever Fcitx5's StatusNotifierItem emits NewIcon or
    // NewToolTip on input-method or window-focus transitions (zero polling).
    ref.listen<({String id, String icon, String tip, SystemTrayStatus status})?>(
      systemTrayProvider.select((items) {
        for (final item in items) {
          if (isFcitx5SystemTrayItem(item)) {
            return (
              id: item.id,
              icon: item.iconName,
              tip: item.toolTipTitle,
              status: item.status,
            );
          }
        }
        return null;
      }),
      (previous, next) {
        if (previous != next) {
          _scheduleRefresh(generation, immediate: true);
        }
      },
    );

    ref.onDispose(() {
      _coalesce?.cancel();
      _coalesce = null;
    });

    scheduleMicrotask(() => _refresh(generation));
    return const Fcitx5State();
  }

  void _scheduleRefresh(int generation, {bool immediate = false}) {
    if (!isBuildGenerationActive(generation)) return;
    _coalesce?.cancel();
    if (immediate) {
      _coalesce = null;
      unawaited(_refresh(generation));
      return;
    }
    _coalesce = Timer(const Duration(milliseconds: 35), () {
      _coalesce = null;
      unawaited(_refresh(generation));
    });
  }

  Future<void> _refresh(int generation) async {
    if (!isBuildGenerationActive(generation)) return;
    final snapshot = await _service.readSnapshot();
    if (!isBuildGenerationActive(generation)) return;
    if (state.snapshot != snapshot) {
      state = state.copyWith(snapshot: snapshot);
    }
  }

  Future<void> refresh() => _refresh(_generation);

  /// Toggles between Chinese and English (or the primary two IMs in the group)
  /// without stealing input context from the last focused client window.
  Future<void> toggle() async {
    final generation = _generation;
    if (!isBuildGenerationActive(generation) || state.switching) return;
    final before = state.snapshot;
    if (!before.available) return;

    state = state.copyWith(switching: true);
    try {
      SystemTrayItem? trayItem;
      for (final item in ref.read(systemTrayProvider)) {
        if (isFcitx5SystemTrayItem(item)) {
          trayItem = item;
          break;
        }
      }
      var invoked = false;
      if (trayItem != null) {
        invoked = await ref
            .read(systemTrayProvider.notifier)
            .invoke(trayItem, SystemTrayAction.activate, Offset.zero);
      }
      if (!invoked) {
        await _service.toggle();
      }
      var after = await _service.readSnapshot();
      // When no client text field holds an active InputContext yet, Fcitx5's
      // Toggle() can be a no-op; explicitly cycle to the next group IM so
      // taskbar clicks always respond deterministically.
      if (after.available &&
          after.current?.uniqueName == before.current?.uniqueName &&
          after.activeState == before.activeState &&
          after.groupMethods.length >= 2) {
        final methods = after.groupMethods;
        final currentIndex = methods.indexWhere(
          (m) => m.uniqueName == after.current?.uniqueName,
        );
        final nextIndex = currentIndex < 0
            ? 0
            : (currentIndex + 1) % methods.length;
        await _service.setCurrentInputMethod(methods[nextIndex].uniqueName);
        after = await _service.readSnapshot();
      }
      if (isBuildGenerationActive(generation)) {
        state = state.copyWith(snapshot: after, switching: false);
      }
    } finally {
      if (isBuildGenerationActive(generation) && state.switching) {
        state = state.copyWith(switching: false);
      }
    }
  }

  Future<void> cycle(int step) async {
    final methods = state.snapshot.groupMethods;
    if (!state.available || methods.length < 2 || step == 0) return;
    final currentName = state.snapshot.current?.uniqueName;
    final index = methods.indexWhere((m) => m.uniqueName == currentName);
    final base = index < 0 ? 0 : index;
    final nextIndex = (base + (step > 0 ? 1 : -1)) % methods.length;
    final wrapped = nextIndex < 0 ? nextIndex + methods.length : nextIndex;
    await selectInputMethod(methods[wrapped].uniqueName);
  }

  Future<void> selectInputMethod(String uniqueName) async {
    final generation = _generation;
    if (!isBuildGenerationActive(generation)) return;
    await _service.setCurrentInputMethod(uniqueName);
    await _refresh(generation);
  }

  Future<void> openConfiguration() => _service.openConfiguration();

  Future<void> restart() async {
    final generation = _generation;
    await _service.restart();
    if (!isBuildGenerationActive(generation)) return;
    _scheduleRefresh(generation);
  }
}
