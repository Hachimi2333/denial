import 'dart:convert';
import 'dart:io';

String normalizeApplicationId(String id) =>
    id.trim().toLowerCase().replaceFirst(RegExp(r'\.desktop$'), '');

/// Pure check for Fcitx5's StatusNotifier tray item so tray filtering and unit
/// tests remain independent of D-Bus isolate services.
bool isFcitx5TrayCandidate({
  required String id,
  String itemId = '',
  required String iconName,
}) {
  final normItemId = itemId.trim().toLowerCase();
  if (normItemId == 'fcitx' || normItemId == 'fcitx5') return true;
  final normId = id.trim().toLowerCase();
  if (normId.contains('org.fcitx.')) return true;
  final normIcon = iconName.trim().toLowerCase();
  if (normIcon == 'fcitx' ||
      normIcon.startsWith('fcitx-') ||
      normIcon.startsWith('org.fcitx.')) {
    return true;
  }
  return false;
}

/// Derives a cross-session stable persistence key for a system tray item.
///
/// Well-known StatusNotifier D-Bus services use their bus name and object path
/// directly. Ephemeral unique bus names (`:1.84`) prefer the SNI `Id` property
/// ([itemId]) when provided, falling back to normalized title or icon name so
/// tray pin/order preferences survive application restarts and dynamic titles.
String trayPreferenceBaseKey({
  required String id,
  String itemId = '',
  required String title,
  required String iconName,
}) {
  const sniPrefix = 'status-notifier:';
  if (id.startsWith(sniPrefix)) {
    final rest = id.substring(sniPrefix.length);
    if (!rest.startsWith(':')) {
      final sep = rest.indexOf(':');
      if (sep > 0) {
        final busName = rest.substring(0, sep).trim().toLowerCase();
        final path = rest.substring(sep + 1).trim();
        if (busName.isNotEmpty) {
          return 'sni:$busName:$path';
        }
      }
    }
  }
  final normItemId = itemId.trim().toLowerCase();
  if (normItemId.isNotEmpty &&
      !normItemId.startsWith(':') &&
      int.tryParse(normItemId) == null) {
    return 'sni-id:$normItemId';
  }
  final normTitle = title.trim().toLowerCase();
  if (normTitle.isNotEmpty &&
      !normTitle.startsWith(':') &&
      int.tryParse(normTitle) == null) {
    return 'title:$normTitle';
  }
  final normIcon = iconName.trim().toLowerCase();
  if (normIcon.isNotEmpty) {
    return 'icon:$normIcon';
  }
  return 'id:${id.trim().toLowerCase()}';
}

/// Pure representation of a live system tray item paired with its stable key.
class TrayEntry<T> {
  const TrayEntry({required this.key, required this.item});

  final String key;
  final T item;
}

/// Partitioning, reordering, and cross-zone persistence logic for Windows-style
/// inline + overflow system tray management.
abstract final class TrayLayoutEngine {
  /// Assigns deterministic unique keys to a live snapshot of tray items.
  static List<TrayEntry<T>> keyItems<T>(
    Iterable<T> items, {
    required String Function(T) idOf,
    String Function(T)? itemIdOf,
    required String Function(T) titleOf,
    required String Function(T) iconNameOf,
  }) {
    final seen = <String, int>{};
    final result = <TrayEntry<T>>[];
    for (final item in items) {
      final base = trayPreferenceBaseKey(
        id: idOf(item),
        itemId: itemIdOf?.call(item) ?? '',
        title: titleOf(item),
        iconName: iconNameOf(item),
      );
      final count = (seen[base] ?? 0) + 1;
      seen[base] = count;
      final key = count == 1 ? base : '$base#$count';
      result.add(TrayEntry<T>(key: key, item: item));
    }
    return result;
  }

  /// Splits live tray items into ordered `inline` (pinned onto the taskbar)
  /// and `overflow` (hidden inside the chevron flyout). Unknown / newly seen
  /// items default to `overflow` at the end, matching Windows 11 behavior.
  static ({List<TrayEntry<T>> inline, List<TrayEntry<T>> overflow})
  partition<T>({
    required List<TrayEntry<T>> live,
    required List<String> savedInlineKeys,
    required List<String> savedOverflowKeys,
  }) {
    final inlineRank = <String, int>{
      for (var i = 0; i < savedInlineKeys.length; i++) savedInlineKeys[i]: i,
    };
    final overflowRank = <String, int>{
      for (var i = 0; i < savedOverflowKeys.length; i++)
        savedOverflowKeys[i]: i,
    };

    final inlineEntries = <(int, TrayEntry<T>)>[];
    final overflowEntries = <(int, int, TrayEntry<T>)>[];

    for (var i = 0; i < live.length; i++) {
      final entry = live[i];
      final rank = inlineRank[entry.key];
      if (rank != null) {
        inlineEntries.add((rank, entry));
      } else {
        final oRank = overflowRank[entry.key];
        overflowEntries.add((oRank ?? savedOverflowKeys.length + i, i, entry));
      }
    }

    inlineEntries.sort((a, b) => a.$1.compareTo(b.$1));
    overflowEntries.sort((a, b) {
      final cmp = a.$1.compareTo(b.$1);
      return cmp != 0 ? cmp : a.$2.compareTo(b.$2);
    });

    return (
      inline: List.unmodifiable([for (final e in inlineEntries) e.$2]),
      overflow: List.unmodifiable([for (final e in overflowEntries) e.$3]),
    );
  }

  /// Moves [key] to [targetIndex] within either the inline strip ([toInline]
  /// true) or the overflow panel ([toInline] false), while preserving saved
  /// keys of offline apps in their existing zones.
  static ({List<String> inlineKeys, List<String> overflowKeys}) move({
    required List<String> savedInlineKeys,
    required List<String> savedOverflowKeys,
    required List<String> liveInlineKeys,
    required List<String> liveOverflowKeys,
    required String key,
    required bool toInline,
    required int targetIndex,
  }) {
    final nextLiveInline = List<String>.of(liveInlineKeys);
    final nextLiveOverflow = List<String>.of(liveOverflowKeys);

    final oldInlineIndex = nextLiveInline.indexOf(key);
    final oldOverflowIndex = nextLiveOverflow.indexOf(key);
    var adjustedIndex = targetIndex;

    if (oldInlineIndex >= 0) {
      nextLiveInline.removeAt(oldInlineIndex);
      if (toInline && oldInlineIndex < adjustedIndex) {
        adjustedIndex -= 1;
      }
    }
    if (oldOverflowIndex >= 0) {
      nextLiveOverflow.removeAt(oldOverflowIndex);
      if (!toInline && oldOverflowIndex < adjustedIndex) {
        adjustedIndex -= 1;
      }
    }

    if (toInline) {
      final clamped = adjustedIndex.clamp(0, nextLiveInline.length);
      nextLiveInline.insert(clamped, key);
    } else {
      final clamped = adjustedIndex.clamp(0, nextLiveOverflow.length);
      nextLiveOverflow.insert(clamped, key);
    }

    final mergedInline = _mergeZone(
      saved: savedInlineKeys,
      liveInZone: nextLiveInline,
      liveInOtherZone: nextLiveOverflow.toSet(),
    );
    final mergedOverflow = _mergeZone(
      saved: savedOverflowKeys,
      liveInZone: nextLiveOverflow,
      liveInOtherZone: nextLiveInline.toSet(),
    );
    return (
      inlineKeys: List<String>.unmodifiable(mergedInline),
      overflowKeys: List<String>.unmodifiable(mergedOverflow),
    );
  }

  static List<String> _mergeZone({
    required List<String> saved,
    required List<String> liveInZone,
    required Set<String> liveInOtherZone,
  }) {
    final liveSet = liveInZone.toSet();
    final offline = <String>[
      for (final key in saved)
        if (!liveSet.contains(key) && !liveInOtherZone.contains(key)) key,
    ];
    return <String>[...liveInZone, ...offline];
  }
}

/// Formats a [DateTime] strictly as `yyyy/MM/dd` (e.g. `2026/12/10`).
String formatTaskbarYyyyMmDd(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y/$m/$d';
}

class PinnedApplication {
  const PinnedApplication({
    required this.id,
    required this.appId,
    required this.name,
  });
  final String id;
  final String appId;
  final String name;
  Map<String, String> toJson() => {'id': id, 'appId': appId, 'name': name};
}

class TaskbarPreferences {
  const TaskbarPreferences({
    this.leftAligned = false,
    this.showBatteryPercentage = false,
    this.pinned = const [],
    this.inlineTrayKeys = const [],
    this.overflowTrayKeys = const [],
  });
  final bool leftAligned;
  final bool showBatteryPercentage;
  final List<PinnedApplication> pinned;
  final List<String> inlineTrayKeys;
  final List<String> overflowTrayKeys;

  factory TaskbarPreferences.fromJson(Map<String, dynamic> json) {
    final seen = <String>{};
    final pins = <PinnedApplication>[];
    if (json['pinnedApplications'] case final List entries) {
      for (final entry in entries) {
        if (entry is! Map) continue;
        final id = entry['id'];
        final appId = entry['appId'];
        final name = entry['name'];
        if (id is! String ||
            id.isEmpty ||
            appId is! String ||
            appId.isEmpty ||
            name is! String ||
            !seen.add(id)) {
          continue;
        }
        pins.add(PinnedApplication(id: id, appId: appId, name: name));
      }
    }
    List<String> parseKeys(Object? raw, Set<String> exclude) {
      if (raw is! List) return const [];
      final keys = <String>[];
      final localSeen = <String>{};
      for (final entry in raw) {
        if (entry is String &&
            entry.isNotEmpty &&
            !exclude.contains(entry) &&
            localSeen.add(entry)) {
          keys.add(entry);
        }
      }
      return List<String>.unmodifiable(keys);
    }

    final inlineKeys = parseKeys(json['inlineTrayKeys'], const {});
    final overflowKeys = parseKeys(json['overflowTrayKeys'], inlineKeys.toSet());
    return TaskbarPreferences(
      leftAligned: json['iconAlignment'] == 'left',
      showBatteryPercentage: json['showBatteryPercentage'] == true,
      pinned: List.unmodifiable(pins),
      inlineTrayKeys: inlineKeys,
      overflowTrayKeys: overflowKeys,
    );
  }
}

/// Atomic, plugin-owned preferences. Preserve alignment, tray layout, pins, and
/// unknown keys across updates; never replace a malformed user file silently.
class TaskbarPreferencesStore {
  TaskbarPreferencesStore(this.file);
  final File file;
  int _sequence = 0;

  static File defaultFile() {
    final env = Platform.environment;
    final configured = env['XDG_CONFIG_HOME'];
    final home = env['HOME'];
    final root = configured != null && configured.startsWith('/')
        ? configured
        : home != null && home.startsWith('/')
        ? '$home/.config'
        : null;
    if (root == null) {
      throw const FileSystemException('No configuration directory');
    }
    return File('$root/denial/plugins/denial_taskbar.json');
  }

  Future<Map<String, dynamic>> _readJson() async {
    try {
      final value = jsonDecode(await file.readAsString());
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object');
      }
      return value;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == 2) return {};
      rethrow;
    }
  }

  Future<void> _writeJson(Map<String, dynamic> json) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.$pid.${_sequence++}.tmp');
    try {
      await temp.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(json)}\n',
        flush: true,
      );
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<TaskbarPreferences> read() async =>
      TaskbarPreferences.fromJson(await _readJson());

  Future<void> writePins(List<PinnedApplication> pins) async {
    final json = await _readJson();
    json['pinnedApplications'] = pins.map((pin) => pin.toJson()).toList();
    await _writeJson(json);
  }

  Future<void> writeTrayLayout({
    required List<String> inlineKeys,
    required List<String> overflowKeys,
  }) async {
    final json = await _readJson();
    json['inlineTrayKeys'] = List<String>.of(inlineKeys);
    json['overflowTrayKeys'] = List<String>.of(overflowKeys);
    await _writeJson(json);
  }

  Future<void> writeShowBatteryPercentage(bool show) async {
    final json = await _readJson();
    json['showBatteryPercentage'] = show;
    await _writeJson(json);
  }
}

/// Live ordering is independent of focus and catalog enumeration. Only pinned
/// relative order is restored between sessions; new running apps append.
class TaskbarOrder {
  final _keys = <String>[];
  List<String> _pins = [];

  List<String> update(Iterable<String> live, Iterable<String> pinned) {
    final nextPins = pinned.toList();
    final liveKeys = live.toList();
    final valid = {...liveKeys, ...nextPins};
    _keys.removeWhere((key) => !valid.contains(key));
    if (_keys.isEmpty) _keys.addAll(nextPins);
    if (!_same(_pins, nextPins)) {
      for (final key in nextPins) {
        if (!_keys.contains(key)) _keys.add(key);
      }
      final slots = [
        for (var i = 0; i < _keys.length; i++)
          if (nextPins.contains(_keys[i])) i,
      ];
      for (var i = 0; i < slots.length; i++) {
        _keys[slots[i]] = nextPins[i];
      }
      _pins = List.of(nextPins);
    }
    for (final key in liveKeys) {
      if (!_keys.contains(key)) _keys.add(key);
    }
    return List.unmodifiable(_keys);
  }

  List<String> reorder(int from, int to) {
    if (from < 0 || from >= _keys.length || to < 0 || to >= _keys.length) {
      return List.unmodifiable(_keys);
    }
    final key = _keys.removeAt(from);
    _keys.insert(to, key);
    return List.unmodifiable(_keys);
  }

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);
}
