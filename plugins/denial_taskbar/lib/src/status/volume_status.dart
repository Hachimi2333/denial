import 'package:denial_flutter_sdk/controls.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../taskbar_chrome.dart';

String taskbarFormatPercent(ShellStrings strings, double value) =>
    '${strings.numberValue((value * 100).round())}${strings.percentSign}';

IconData taskbarVolumeGlyph(double volume, bool muted, bool available) {
  if (!available || muted || volume <= 0.01) return Icons.volume_off_rounded;
  if (volume < 0.5) return Icons.volume_down_rounded;
  return Icons.volume_up_rounded;
}

/// Independent borderless Volume taskbar button supporting wheel volume step,
/// middle-click mute toggle, and a dedicated Audio flyout combining master
/// volume, output device selection, and per-application volume mixer.
class TaskbarVolumeButton extends ConsumerStatefulWidget {
  const TaskbarVolumeButton({required this.monitorId, super.key});

  final int monitorId;

  @override
  ConsumerState<TaskbarVolumeButton> createState() =>
      _TaskbarVolumeButtonState();
}

class _TaskbarVolumeButtonState extends ConsumerState<TaskbarVolumeButton> {
  ShellAudioServices? _audio;
  double? _pendingVolume;

  void _finishVolumeInteraction() {
    if (_pendingVolume case final value?) {
      _pendingVolume = null;
      _audio?.commitVolume(value);
    }
  }

  @override
  void dispose() {
    _finishVolumeInteraction();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    _audio = services;

    final available = ref.watch(services.volumeAvailable);
    final volume = ref.watch(services.volume);
    final muted = ref.watch(services.muted);
    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;

    void stepVolume(double delta) {
      if (!available) return;
      services.commitVolume((volume + delta).clamp(0.0, 1.0));
    }

    final tooltip = !available
        ? '${strings.volumeTitle} · ${tbStrings.unavailable}'
        : muted
        ? '${strings.volumeTitle} · ${tbStrings.muted}'
        : '${strings.volumeTitle} ${taskbarFormatPercent(strings, volume)}';

    return TaskbarFlyoutAnchor(
      monitorId: widget.monitorId,
      debugLabel: 'Taskbar volume flyout',
      flyoutWidth: 332,
      maxFlyoutHeight: 480,
      horizontalAnchor: TaskbarFlyoutHorizontalAnchor.trailing,
      onOpen: () {
        ref.read(audioDevicesProvider.notifier).refresh();
        ref.read(appAudioProvider.notifier).refresh();
      },
      onClose: _finishVolumeInteraction,
      extraShortcuts: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            stepVolume(0.05),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            stepVolume(0.05),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            stepVolume(-0.05),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            stepVolume(-0.05),
        const SingleActivator(LogicalKeyboardKey.home): () {
          if (available) services.commitVolume(0);
        },
        const SingleActivator(LogicalKeyboardKey.end): () {
          if (available) services.commitVolume(1);
        },
      },
      flyoutBuilder: (context, _) => _TaskbarVolumeFlyout(
        onStartDrag: (initial) {
          _pendingVolume = initial;
          services.beginVolumeInteraction();
        },
        onChangeDrag: (value) {
          _pendingVolume = value;
          services.setVolume(value);
        },
        onEndDrag: (value) {
          _pendingVolume = null;
          services.commitVolume(value);
        },
      ),
      childBuilder: (context, open, toggle, _, _, focusNode) {
        final fg = open
            ? theme.accent
            : !available || muted
            ? colors.textTertiary
            : colors.textPrimary;
        return TaskbarInteractivePill(
          focusNode: focusNode,
          semanticLabel: tooltip,
          tooltip: tooltip,
          monitorId: widget.monitorId,
          active: open,
          expanded: open,
          minWidth: 36,
          height: 40,
          padding: EdgeInsets.zero,
          baseRadius: 8,
          onTap: toggle,
          onMiddleTap: available ? () => services.setMuted(!muted) : null,
          onScroll: available ? (dir) => stepVolume(dir * 0.05) : null,
          child: Icon(
            taskbarVolumeGlyph(volume, muted, available),
            size: 18,
            color: fg,
          ),
        );
      },
    );
  }
}

class _TaskbarVolumeFlyout extends ConsumerWidget {
  const _TaskbarVolumeFlyout({
    required this.onStartDrag,
    required this.onChangeDrag,
    required this.onEndDrag,
  });

  final ValueChanged<double> onStartDrag;
  final ValueChanged<double> onChangeDrag;
  final ValueChanged<double> onEndDrag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final available = ref.watch(services.volumeAvailable);
    final volume = ref.watch(services.volume);
    final muted = ref.watch(services.muted);
    final devices = ref.watch(audioDevicesProvider);
    final appAudio = ref.watch(appAudioProvider);

    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final l10n = context.l10n;
    final theme = context.shellTheme;
    final colors = theme.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                taskbarVolumeGlyph(volume, muted, available),
                size: 18,
                color: theme.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.volumeTitle,
                  style: theme.text.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              TaskbarFlyoutIconButton(
                icon: Icons.refresh_rounded,
                semanticLabel: tbStrings.outputDevice,
                busy: devices.loading || appAudio.loading,
                onTap: () {
                  ref.read(audioDevicesProvider.notifier).refresh();
                  ref.read(appAudioProvider.notifier).refresh();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TaskbarFlyoutIconButton(
                icon: taskbarVolumeGlyph(volume, muted, available),
                semanticLabel: muted ? tbStrings.unmute : tbStrings.mute,
                active: available && muted,
                enabled: available,
                onTap: () => services.setMuted(!muted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: available
                    ? RangeBar(
                        value: volume,
                        activeColor: muted
                            ? colors.glyphInactive
                            : theme.accent,
                        inactiveColor: colors.volumeTrack,
                        height: 34,
                        onChangeStart: () => onStartDrag(volume),
                        onChanged: onChangeDrag,
                        onChangeEnd: onEndDrag,
                      )
                    : IgnorePointer(
                        child: Opacity(
                          opacity: 0.45,
                          child: RangeBar(
                            value: 0,
                            activeColor: theme.accent,
                            inactiveColor: colors.volumeTrack,
                            height: 34,
                            showValueMarker: false,
                            onChanged: (_) {},
                            onChangeEnd: (_) {},
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 38,
                child: Text(
                  available ? taskbarFormatPercent(strings, volume) : '–',
                  textAlign: TextAlign.right,
                  style: theme.text.base.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: available && !muted
                        ? colors.textPrimary
                        : colors.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const TaskbarMenuDivider(),
          const SizedBox(height: 8),
          Text(
            tbStrings.outputDevice,
            style: theme.text.base.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          if (devices.devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                devices.loading
                    ? l10n.desktopLoadingAudioOutputDevices
                    : l10n.desktopNoAudioOutputDevices,
                style: theme.text.base.copyWith(
                  fontSize: 12,
                  color: colors.textTertiary,
                ),
              ),
            )
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final device in devices.devices)
                  _AudioDeviceOption(
                    device: device,
                    onTap: () => ref
                        .read(audioDevicesProvider.notifier)
                        .select(device.name),
                  ),
              ],
            ),
          if (appAudio.streams.isNotEmpty) ...[
            const SizedBox(height: 8),
            const TaskbarMenuDivider(),
            const SizedBox(height: 8),
            Text(
              tbStrings.appMixer,
              style: theme.text.base.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < appAudio.streams.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _AppMixerRow(stream: appAudio.streams[i]),
            ],
          ],
        ],
      ),
    );
  }
}

class _AudioDeviceOption extends ConsumerStatefulWidget {
  const _AudioDeviceOption({required this.device, required this.onTap});

  final AudioOutputDevice device;
  final VoidCallback onTap;

  @override
  ConsumerState<_AudioDeviceOption> createState() => _AudioDeviceOptionState();
}

class _AudioDeviceOptionState extends ConsumerState<_AudioDeviceOption> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);
    final device = widget.device;

    return MouseRegion(
      cursor: device.available ? services.linkCursor : services.normalCursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: device.available && !device.active ? widget.onTap : null,
        child: AnimatedContainer(
          duration: taskbarScaledDuration(context, ref, Motion.pill),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: device.active
                ? palette.cardActiveFill
                : _hovered
                ? palette.cardHoverFill
                : palette.cardFill,
            borderRadius: theme.borderRadius(9),
          ),
          child: Row(
            children: [
              Icon(
                Icons.speaker_rounded,
                size: 16,
                color: device.active ? theme.accent : colors.textSecondary,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  device.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text.base.copyWith(
                    fontSize: 12,
                    fontWeight: device.active
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: device.available
                        ? colors.textPrimary
                        : colors.textTertiary,
                  ),
                ),
              ),
              if (device.active) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.check_circle_rounded,
                  size: 15,
                  color: theme.accent,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AppMixerRow extends ConsumerWidget {
  const _AppMixerRow({required this.stream});

  final AppAudioStream stream;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final controller = ref.read(appAudioProvider.notifier);
    final strings = services.strings(context);
    final tbStrings = TaskbarStrings.of(context);
    final theme = context.shellTheme;
    final colors = theme.colors;
    final palette = TaskbarPalette.of(theme);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.cardFill,
        borderRadius: theme.borderRadius(9),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (stream.appId.isNotEmpty) ...[
                  SizedBox.square(
                    dimension: 16,
                    child: services.buildApplicationIcon(context, stream.appId),
                  ),
                  const SizedBox(width: 7),
                ],
                Expanded(
                  child: Text(
                    stream.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.text.base.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  taskbarFormatPercent(strings, stream.level),
                  style: theme.text.base.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: stream.muted
                        ? colors.textTertiary
                        : colors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                TaskbarFlyoutIconButton(
                  icon: taskbarVolumeGlyph(stream.level, stream.muted, true),
                  semanticLabel: stream.muted
                      ? tbStrings.unmute
                      : tbStrings.mute,
                  active: stream.muted,
                  size: 26,
                  iconSize: 14,
                  onTap: () => controller.setMuted(stream.id, !stream.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RangeBar(
                    value: stream.level,
                    activeColor: stream.muted
                        ? colors.glyphInactive
                        : theme.accent,
                    inactiveColor: colors.volumeTrack,
                    height: 24,
                    showValueMarker: false,
                    onChanged: (value) =>
                        controller.setVolume(stream.id, value),
                    onChangeEnd: (value) =>
                        controller.commitVolume(stream.id, value),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
