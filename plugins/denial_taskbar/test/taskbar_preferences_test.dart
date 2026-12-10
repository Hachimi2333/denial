import 'dart:convert';
import 'dart:io';

import 'package:denial_taskbar/src/taskbar_preferences.dart';

void check(Object? actual, Object? expected) {
  if (actual != expected) throw StateError('$actual != $expected');
}

typedef _FakeTray = ({String id, String title, String icon});

Future<void> main() async {
  // 1. App ordering & pin ordering
  final order = TaskbarOrder();
  check(order.update(['b', 'a'], ['p', 'q']).join(','), 'p,q,b,a');
  check(order.update(['a', 'b'], ['p', 'q']).join(','), 'p,q,b,a');
  check(order.reorder(3, 1).join(','), 'p,a,q,b');
  check(order.update(['c', 'b', 'a'], ['p', 'q']).join(','), 'p,a,q,b,c');
  check(order.update(['c', 'b'], ['p', 'q']).join(','), 'p,q,b,c');
  check(order.reorder(0, 2).join(','), 'q,b,p,c');
  check(order.update(['b', 'c'], ['q', 'p']).join(','), 'q,b,p,c');
  check(order.update([], ['q', 'p']).join(','), 'q,p');
  check(TaskbarOrder().update(['b'], ['q', 'p']).join(','), 'q,p,b');
  check(order.update([], ['p']).join(','), 'p');
  check(order.update([], []).join(','), '');

  final running = TaskbarOrder();
  running.update(['a', 'b', 'c'], []);
  check(running.update(['a', 'b', 'c'], ['b']).join(','), 'a,b,c');
  check(running.update(['a', 'c'], ['b']).join(','), 'a,b,c');
  check(running.update(['a', 'c'], ['c', 'b']).join(','), 'a,c,b');
  check(normalizeApplicationId(' Editor.DESKTOP '), 'editor');
  check(formatTaskbarYyyyMmDd(DateTime(2026, 12, 10)), '2026/12/10');
  check(formatTaskbarYyyyMmDd(DateTime(2026, 1, 5)), '2026/01/05');

  // 2. Tray stable preference keys & Fcitx5 tray deduplication
  check(
    trayPreferenceBaseKey(
      id: 'status-notifier:org.fcitx.Fcitx5:/StatusNotifierItem',
      title: 'Fcitx',
      iconName: 'fcitx',
    ),
    'sni:org.fcitx.fcitx5:/StatusNotifierItem',
  );
  check(
    trayPreferenceBaseKey(
      id: 'status-notifier::1.84:/StatusNotifierItem',
      title: 'Discord',
      iconName: 'discord',
    ),
    'title:discord',
  );
  check(
    trayPreferenceBaseKey(
      id: 'status-notifier::1.126:/org/ayatana/NotificationItem/clash',
      itemId: 'clash_verge_rev',
      title: '↑ 12 KB/s ↓ 4.2 MB/s',
      iconName: 'clash',
    ),
    'sni-id:clash_verge_rev',
  );
  check(
    trayPreferenceBaseKey(
      id: 'xembed:12345',
      title: '',
      iconName: 'nm-applet',
    ),
    'icon:nm-applet',
  );
  check(
    isFcitx5TrayCandidate(
      id: 'status-notifier::1.241:/StatusNotifierItem',
      itemId: 'Fcitx',
      iconName: 'input-keyboard',
    ),
    true,
  );
  check(
    isFcitx5TrayCandidate(
      id: 'status-notifier::1.126:/StatusNotifierItem',
      itemId: 'clash_verge',
      iconName: 'clash',
    ),
    false,
  );

  // 3. Tray layout engine (default overflow, drag out, drag in, reorder, offline retention)
  const rawTray = <_FakeTray>[
    (
      id: 'status-notifier:org.fcitx.Fcitx5:/StatusNotifierItem',
      title: 'Fcitx',
      icon: 'fcitx',
    ),
    (
      id: 'status-notifier::1.42:/StatusNotifierItem',
      title: 'Discord',
      icon: 'discord',
    ),
    (
      id: 'status-notifier::1.99:/StatusNotifierItem',
      title: 'Steam',
      icon: 'steam',
    ),
  ];
  final keyed = TrayLayoutEngine.keyItems<_FakeTray>(
    rawTray,
    idOf: (t) => t.id,
    titleOf: (t) => t.title,
    iconNameOf: (t) => t.icon,
  );
  final initial = TrayLayoutEngine.partition(
    live: keyed,
    savedInlineKeys: const [],
    savedOverflowKeys: const [],
  );
  check(initial.inline.length, 0);
  check(
    initial.overflow.map((e) => e.key).join(','),
    'sni:org.fcitx.fcitx5:/StatusNotifierItem,title:discord,title:steam',
  );

  // Drag Discord out to inline slot 0
  final pinnedDiscord = TrayLayoutEngine.move(
    savedInlineKeys: const ['title:offline-app'],
    savedOverflowKeys: const [],
    liveInlineKeys: const [],
    liveOverflowKeys: initial.overflow.map((e) => e.key).toList(),
    key: 'title:discord',
    toInline: true,
    targetIndex: 0,
  );
  check(pinnedDiscord.inlineKeys.join(','), 'title:discord,title:offline-app');
  check(
    pinnedDiscord.overflowKeys.join(','),
    'sni:org.fcitx.fcitx5:/StatusNotifierItem,title:steam',
  );

  // Partition restores Discord inline and keeps Fcitx + Steam in overflow
  final afterPin = TrayLayoutEngine.partition(
    live: keyed,
    savedInlineKeys: pinnedDiscord.inlineKeys,
    savedOverflowKeys: pinnedDiscord.overflowKeys,
  );
  check(afterPin.inline.map((e) => e.key).join(','), 'title:discord');
  check(
    afterPin.overflow.map((e) => e.key).join(','),
    'sni:org.fcitx.fcitx5:/StatusNotifierItem,title:steam',
  );

  // Reorder inside overflow: move Steam before Fcitx
  final reorderedOverflow = TrayLayoutEngine.move(
    savedInlineKeys: pinnedDiscord.inlineKeys,
    savedOverflowKeys: pinnedDiscord.overflowKeys,
    liveInlineKeys: afterPin.inline.map((e) => e.key).toList(),
    liveOverflowKeys: afterPin.overflow.map((e) => e.key).toList(),
    key: 'title:steam',
    toInline: false,
    targetIndex: 0,
  );
  check(
    reorderedOverflow.overflowKeys.join(','),
    'title:steam,sni:org.fcitx.fcitx5:/StatusNotifierItem',
  );

  // Drag Discord back into overflow at index 1
  final stowed = TrayLayoutEngine.move(
    savedInlineKeys: reorderedOverflow.inlineKeys,
    savedOverflowKeys: reorderedOverflow.overflowKeys,
    liveInlineKeys: ['title:discord'],
    liveOverflowKeys: [
      'title:steam',
      'sni:org.fcitx.fcitx5:/StatusNotifierItem',
    ],
    key: 'title:discord',
    toInline: false,
    targetIndex: 1,
  );
  check(stowed.inlineKeys.join(','), 'title:offline-app');
  check(
    stowed.overflowKeys.join(','),
    'title:steam,title:discord,sni:org.fcitx.fcitx5:/StatusNotifierItem',
  );

  // 4. Atomic preferences persistence
  final directory = await Directory.systemTemp.createTemp(
    'denial-taskbar-test-',
  );
  try {
    final file = File('${directory.path}/nested/settings.json');
    final store = TaskbarPreferencesStore(file);
    check((await store.read()).pinned.length, 0);
    await file.parent.create();
    await file.writeAsString(
      jsonEncode({'iconAlignment': 'left', 'futureSetting': 42}),
    );
    const first = PinnedApplication(
      id: 'desktop:editor.desktop',
      appId: 'editor.desktop',
      name: 'Editor',
    );
    const second = PinnedApplication(
      id: 'local:settings',
      appId: 'settings',
      name: 'Settings',
    );
    await store.writePins([second, first]);
    await store.writeTrayLayout(
      inlineKeys: const ['title:discord'],
      overflowKeys: const ['title:steam', 'title:discord'],
    );
    final loaded = await TaskbarPreferencesStore(file).read();
    check(loaded.leftAligned, true);
    check(loaded.showBatteryPercentage, false);
    check(
      loaded.pinned.map((pin) => pin.id).join(','),
      'local:settings,desktop:editor.desktop',
    );
    check(loaded.inlineTrayKeys.join(','), 'title:discord');
    check(loaded.overflowTrayKeys.join(','), 'title:steam');
    check((jsonDecode(await file.readAsString()) as Map)['futureSetting'], 42);
    await store.writeShowBatteryPercentage(true);
    await store.writePins([first]);
    final reloaded = await store.read();
    check(reloaded.pinned.single.name, 'Editor');
    check(reloaded.inlineTrayKeys.join(','), 'title:discord');
    check(reloaded.showBatteryPercentage, true);
    check((await file.parent.list().toList()).length, 1);

    final parsed = TaskbarPreferences.fromJson({
      'pinnedApplications': [
        first.toJson(),
        first.toJson(),
        {'id': 7},
        null,
      ],
    });
    check(parsed.pinned.length, 1);
    await file.writeAsString('{broken');
    var rejected = false;
    try {
      await store.writePins([]);
    } on FormatException {
      rejected = true;
    }
    check(rejected, true);
    check(await file.readAsString(), '{broken');
  } finally {
    await directory.delete(recursive: true);
  }
  stdout.writeln(
    'Taskbar ordering, tray layout, and atomic preference checks passed.',
  );
}
