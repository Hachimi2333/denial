part of 'desktop_system_bar.dart';

/// One load meter: a caption tag naming the source, a sparkline of the recent
/// history, the animated percentage, and an optional direct sensor reading.
/// Identity comes from the tag, never from the line color alone.
class _MeterModule extends StatelessWidget {
  const _MeterModule({
    required this.accent,
    required this.label,
    required this.series,
  });

  final WallpaperAccent accent;
  final String label;
  final LoadSeries series;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedDefaultTextStyle(
          duration: Motion.wallpaperReveal,
          curve: Motion.standard,
          style: ShellText.systemBarCaption.copyWith(
            color: accent.captionColor(context.shellTheme),
          ),
          child: Text(label),
        ),
        const SizedBox(width: 6),
        RepaintBoundary(
          child: CustomPaint(
            size: const Size(38, 14),
            painter: _SparklinePainter(
              history: series.history,
              accent: context.shellTheme.accent,
            ),
          ),
        ),
        const SizedBox(width: 7),
        SizedBox(
          width: 34,
          child: Text.rich(
            // A load needs two samples; until then there is no value, not 0 %.
            switch (series.current) {
              final current? => TextSpan(
                text: context.pluginStrings.numberValue(
                  (current * 100).round(),
                ),
                style: ShellText.systemBarValue,
                children: [
                  TextSpan(
                    text: context.pluginStrings.percentSign,
                    style: ShellText.systemBarCaption.copyWith(
                      color: accent.captionColor(context.shellTheme),
                    ),
                  ),
                ],
              ),
              null => const TextSpan(
                text: '–',
                style: ShellText.systemBarValue,
              ),
            },
            textAlign: TextAlign.right,
            maxLines: 1,
          ),
        ),
        if (series.temperatureC case final temperature?) ...[
          const SizedBox(width: 7),
          _TemperatureValue(accent: accent, temperatureC: temperature),
        ],
      ],
    );
  }
}

class _TemperatureValue extends StatelessWidget {
  const _TemperatureValue({required this.accent, required this.temperatureC});

  final WallpaperAccent accent;
  final double temperatureC;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: context.pluginStrings.numberValue(temperatureC.round()),
        style: ShellText.systemBarValue,
        children: [
          TextSpan(
            text: context.pluginStrings.celsiusUnit,
            style: ShellText.systemBarCaption.copyWith(
              color: accent.captionColor(context.shellTheme),
            ),
          ),
        ],
      ),
      maxLines: 1,
    );
  }
}

/// A borderless translucent pill hosting one system bar module. The softly
/// top-lit gradient animates between wallpaper accents at the wallpaper
/// reveal's pace so the bar re-themes as part of the same gesture.
class _SystemBarCard extends StatelessWidget {
  const _SystemBarCard({required this.accent, required this.child});

  final WallpaperAccent accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = ShellTheme.of(context);
    // The card is the bar's own outer shape.
    final radius = theme.outerBorderRadius(999);
    final topFill = accent.cardFillTop(theme);
    final bottomFill = accent.cardFill(theme);
    return ShellBackdropBlur(
      blur: theme.effectiveCardOpacity < 1.0,
      borderRadius: radius,
      // The bar often lands on fractional physical pixels at scaled output
      // factors. Preserve the wallpaper beneath the rounded clip's
      // antialiasing fringe instead of replacing partial coverage with the
      // filter layer's transparent black.
      blendMode: BlendMode.srcOver,
      child: AnimatedContainer(
        duration: Motion.wallpaperReveal,
        curve: Motion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [theme.cardColor(topFill), theme.cardColor(bottomFill)],
          ),
          borderRadius: radius,
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}

/// One-shot mount transition for a pill: it springs in from the trailing
/// edge, staggered by [index], while its main-axis extent grows so the
/// neighbouring pills glide instead of jumping. Costs nothing once settled.
class _SystemBarEntrance extends StatefulWidget {
  const _SystemBarEntrance({
    required this.index,
    required this.horizontal,
    required this.child,
    super.key,
  });

  final int index;
  final bool horizontal;
  final Widget child;

  @override
  State<_SystemBarEntrance> createState() => _SystemBarEntranceState();
}

class _SystemBarEntranceState extends State<_SystemBarEntrance>
    with SingleTickerProviderStateMixin {
  static const double _slideDistance = 12.0;
  static const Duration _stagger = Duration(milliseconds: 60);

  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
  );
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _delay = Timer(_stagger * widget.index, () {
      if (mounted) {
        springTo(_controller, 1.0, telemetryLabel: 'system_bar_entrance');
      }
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final travel = (1.0 - t) * _slideDistance;
        return Align(
          alignment: widget.horizontal
              ? Alignment.centerRight
              : Alignment.bottomCenter,
          widthFactor: widget.horizontal ? unit(t) : null,
          heightFactor: widget.horizontal ? null : unit(t),
          child: Opacity(
            opacity: unit(t),
            child: Transform.translate(
              offset: widget.horizontal
                  ? Offset(travel, 0.0)
                  : Offset(0.0, travel),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Paints the CPU load history as an accent polyline over a gradient fill.
/// The newest sample hugs the trailing edge and the line slides left as the
/// window fills. Plain path drawing only — no mask filters, no save layers.
class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.history, required this.accent});

  final List<double> history;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final points = sparklinePoints(history, size);
    if (points.length < 2) {
      return;
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.35),
            accent.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.history != history || oldDelegate.accent != accent;
  }
}

/// Maps [history] (oldest first, 0-1 values) onto sparkline points inside
/// [size]. The newest sample sits on the right edge; a partial history leaves
/// the left side empty so the line grows leftward as samples arrive.
@visibleForTesting
List<Offset> sparklinePoints(List<double> history, Size size) {
  if (history.isEmpty || size.isEmpty) {
    return const <Offset>[];
  }
  final step = size.width / (LoadSeries.capacity - 1);
  return List<Offset>.generate(history.length, (index) {
    final fromEnd = history.length - 1 - index;
    return Offset(
      size.width - fromEnd * step,
      size.height * (1.0 - history[index].clamp(0.0, 1.0)),
    );
  }, growable: false);
}
