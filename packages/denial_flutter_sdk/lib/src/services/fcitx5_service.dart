import 'dart:async';

import 'package:collection/collection.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import '../models/system_tray_item.dart';

/// Identifies whether a [SystemTrayItem] belongs to Fcitx5's built-in
/// StatusNotifierItem exporter so taskbar hosts can deduplicate the low-DPI
/// tray bitmap when rendering a native IME indicator.
bool isFcitx5SystemTrayItem(SystemTrayItem item) {
  final itemId = item.itemId.trim().toLowerCase();
  if (itemId == 'fcitx' || itemId == 'fcitx5') return true;
  final id = item.id.trim().toLowerCase();
  if (id.contains('org.fcitx.')) return true;
  final icon = item.iconName.trim().toLowerCase();
  if (icon == 'fcitx' ||
      icon.startsWith('fcitx-') ||
      icon.startsWith('org.fcitx.')) {
    return true;
  }
  return false;
}

@immutable
class Fcitx5InputMethod {
  const Fcitx5InputMethod({
    required this.uniqueName,
    required this.name,
    required this.nativeName,
    required this.iconName,
    required this.label,
    required this.languageCode,
    required this.addon,
  });

  final String uniqueName;
  final String name;
  final String nativeName;
  final String iconName;
  final String label;
  final String languageCode;
  final String addon;

  String get displayName => nativeName.isNotEmpty
      ? nativeName
      : name.isNotEmpty
      ? name
      : uniqueName;

  bool get isKeyboard =>
      addon == 'keyboard' || uniqueName.startsWith('keyboard-');

  bool get isChinese =>
      languageCode.toLowerCase().startsWith('zh') && !isKeyboard;

  @override
  bool operator ==(Object other) =>
      other is Fcitx5InputMethod &&
      other.uniqueName == uniqueName &&
      other.name == name &&
      other.nativeName == nativeName &&
      other.iconName == iconName &&
      other.label == label &&
      other.languageCode == languageCode &&
      other.addon == addon;

  @override
  int get hashCode => Object.hash(
    uniqueName,
    name,
    nativeName,
    iconName,
    label,
    languageCode,
    addon,
  );
}

@immutable
class Fcitx5Snapshot {
  Fcitx5Snapshot({
    required this.available,
    required this.activeState,
    required this.groupName,
    required this.current,
    required List<Fcitx5InputMethod> groupMethods,
  }) : groupMethods = List<Fcitx5InputMethod>.unmodifiable(groupMethods);

  const Fcitx5Snapshot.unavailable()
    : available = false,
      activeState = 0,
      groupName = '',
      current = null,
      groupMethods = const <Fcitx5InputMethod>[];

  final bool available;

  /// Fcitx5 Controller1 State: 0 = disabled, 1 = inactive/keyboard, 2 = active.
  final int activeState;
  final String groupName;
  final Fcitx5InputMethod? current;
  final List<Fcitx5InputMethod> groupMethods;

  bool get isChineseActive {
    final im = current;
    if (im == null) return false;
    return im.isChinese && activeState != 0;
  }

  /// Crisp Windows 11-style short badge for the taskbar indicator.
  ///
  /// Single-Chinese-IM setups display `中` / `ENG` matching Windows 11;
  /// setups with multiple Chinese IMs (e.g. Pinyin + Wubi) surface Fcitx5's
  /// distinct 1-character native glyph (`拼`, `五`, `双`) so they remain
  /// distinguishable at a glance.
  String get shortBadge {
    final im = current;
    if (im == null) return 'ENG';
    if (im.isKeyboard || im.languageCode.toLowerCase().startsWith('en')) {
      return 'ENG';
    }
    if (im.isChinese) {
      final chineseCount = groupMethods.where((m) => m.isChinese).length;
      final trimmed = im.label.trim();
      if (chineseCount > 1 &&
          trimmed.isNotEmpty &&
          trimmed.runes.length <= 2 &&
          trimmed.codeUnits.any((c) => c > 127)) {
        return trimmed;
      }
      return '中';
    }
    final trimmed = im.label.trim();
    if (trimmed.isNotEmpty && trimmed.runes.length <= 3) {
      return trimmed.toUpperCase();
    }
    final lang = im.languageCode.trim();
    if (lang.length >= 2) {
      return lang.substring(0, 2).toUpperCase();
    }
    return 'IME';
  }

  @override
  bool operator ==(Object other) =>
      other is Fcitx5Snapshot &&
      other.available == available &&
      other.activeState == activeState &&
      other.groupName == groupName &&
      other.current == current &&
      const ListEquality<Fcitx5InputMethod>().equals(
        other.groupMethods,
        groupMethods,
      );

  @override
  int get hashCode => Object.hash(
    available,
    activeState,
    groupName,
    current,
    Object.hashAll(groupMethods),
  );
}

final fcitx5ServiceProvider = Provider<Fcitx5Service>((ref) {
  final service = Fcitx5Service();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Session D-Bus client for `org.fcitx.Fcitx5` (`/controller`).
class Fcitx5Service {
  Fcitx5Service({DBusClient? client})
    : _client = client ?? DBusClient.session(),
      _ownsClient = client == null;

  static const String busName = 'org.fcitx.Fcitx5';
  static const String controllerPath = '/controller';
  static const String controllerInterface = 'org.fcitx.Fcitx.Controller1';
  static const Duration _timeout = Duration(seconds: 2);

  final DBusClient _client;
  final bool _ownsClient;
  bool _disposed = false;

  DBusRemoteObject get _controller => DBusRemoteObject(
    _client,
    name: busName,
    path: DBusObjectPath(controllerPath),
  );

  Stream<void> get changes {
    final ownerStream = _client.nameOwnerChanged
        .where((event) => event.name == busName)
        .map<void>((_) {});
    final groupStream = DBusSignalStream(
      _client,
      sender: busName,
      path: DBusObjectPath(controllerPath),
      interface: controllerInterface,
      name: 'InputMethodGroupsChanged',
    ).map<void>((_) {});
    return _mergeStreams(<Stream<void>>[ownerStream, groupStream]);
  }

  Future<Fcitx5Snapshot> readSnapshot() async {
    if (_disposed) return const Fcitx5Snapshot.unavailable();
    try {
      final owner = await _client.getNameOwner(busName).timeout(_timeout);
      if (owner == null || owner.isEmpty) {
        return const Fcitx5Snapshot.unavailable();
      }
      final controller = _controller;
      final results = await Future.wait<DBusMethodSuccessResponse>(<
        Future<DBusMethodSuccessResponse>
      >[
        controller
            .callMethod(
              controllerInterface,
              'CurrentInputMethodInfo',
              const <DBusValue>[],
              replySignature: DBusSignature('sssssssbsa{sv}'),
            )
            .timeout(_timeout),
        controller
            .callMethod(
              controllerInterface,
              'State',
              const <DBusValue>[],
              replySignature: DBusSignature('i'),
            )
            .timeout(_timeout),
        controller
            .callMethod(
              controllerInterface,
              'FullInputMethodGroupInfo',
              const <DBusValue>[DBusString('')],
              replySignature: DBusSignature('sssa{sv}a(sssssssbsa{sv})'),
            )
            .timeout(_timeout),
      ]);

      final current = _parseImTuple(results[0].returnValues);
      final activeState = results[1].returnValues.first.asInt32();
      final groupReturn = results[2].returnValues;
      final groupName = groupReturn.isNotEmpty
          ? groupReturn[0].asString().trim()
          : '';
      final groupMethods = <Fcitx5InputMethod>[];
      if (groupReturn.length >= 5) {
        for (final entry in groupReturn[4].asArray().take(32)) {
          final parsed = _parseImTuple(entry.asStruct());
          if (parsed != null) {
            groupMethods.add(parsed);
          }
        }
      }
      if (current != null &&
          !groupMethods.any((m) => m.uniqueName == current.uniqueName)) {
        groupMethods.insert(0, current);
      }
      return Fcitx5Snapshot(
        available: true,
        activeState: activeState,
        groupName: groupName,
        current: current,
        groupMethods: groupMethods,
      );
    } on Object {
      return const Fcitx5Snapshot.unavailable();
    }
  }

  Future<bool> toggle() => _callVoid('Toggle', const <DBusValue>[]);

  Future<bool> setCurrentInputMethod(String uniqueName) {
    if (uniqueName.trim().isEmpty) return Future<bool>.value(false);
    return _callVoid('SetCurrentIM', <DBusValue>[DBusString(uniqueName)]);
  }

  Future<bool> openConfiguration() =>
      _callVoid('Configure', const <DBusValue>[]);

  Future<bool> restart() => _callVoid('Restart', const <DBusValue>[]);

  Future<bool> _callVoid(String method, List<DBusValue> args) async {
    if (_disposed) return false;
    try {
      await _controller
          .callMethod(
            controllerInterface,
            method,
            args,
            replySignature: DBusSignature(''),
          )
          .timeout(_timeout);
      return true;
    } on Object {
      return false;
    }
  }

  static Fcitx5InputMethod? _parseImTuple(List<DBusValue> values) {
    if (values.length < 7) return null;
    try {
      final uniqueName = values[0].asString().trim();
      if (uniqueName.isEmpty) return null;
      return Fcitx5InputMethod(
        uniqueName: uniqueName,
        name: values[1].asString().trim(),
        nativeName: values[2].asString().trim(),
        iconName: values[3].asString().trim(),
        label: values[4].asString().trim(),
        languageCode: values[5].asString().trim(),
        addon: values[6].asString().trim(),
      );
    } on Object {
      return null;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_ownsClient) {
      await _client.close();
    }
  }
}

Stream<T> _mergeStreams<T>(List<Stream<T>> streams) {
  late final StreamController<T> controller;
  final subscriptions = <StreamSubscription<T>>[];
  controller = StreamController<T>.broadcast(
    onListen: () {
      for (final stream in streams) {
        subscriptions.add(
          stream.listen(controller.add, onError: controller.addError),
        );
      }
    },
    onCancel: () async {
      for (final sub in subscriptions) {
        await sub.cancel();
      }
      subscriptions.clear();
    },
  );
  return controller.stream;
}
