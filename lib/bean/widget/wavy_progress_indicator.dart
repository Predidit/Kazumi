import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:kazumi/bean/widget/expressive_motion.dart';

// Compose Material 3 linear wavy progress indicator tokens.
const double _thickness = 4;
const double _amplitude = 3;
const double _wavelength = 40;
const double _trackGap = 4;
const double _height = 10;

class LinearWavyProgressIndicator extends StatefulWidget {
  const LinearWavyProgressIndicator({
    super.key,
    required this.value,
    this.trackColor,
    this.semanticsLabel,
  });

  final double value;
  final Color? trackColor;
  final String? semanticsLabel;

  @override
  State<LinearWavyProgressIndicator> createState() =>
      _LinearWavyProgressIndicatorState();
}

class _LinearWavyProgressIndicatorState
    extends State<LinearWavyProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _phase.stop();
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final value = widget.value.clamp(0.0, 1.0);
    return Semantics(
      label: widget.semanticsLabel,
      value: '${(value * 100).round()}%',
      child: SpringBuilder(
        value: value,
        spring: ExpressiveMotion.defaultSpatial,
        builder: (context, progress, _) => SpringBuilder(
          value: value <= 0.1 || value >= 0.95 ? 0 : 1,
          spring: ExpressiveMotion.defaultSpatial,
          builder: (context, wave, _) => RepaintBoundary(
            child: CustomPaint(
              size: const Size(double.infinity, _height),
              painter: _WavyPainter(
                phase: _phase,
                progress: progress.clamp(0, 1),
                amplitude: _amplitude * wave.clamp(0, 1),
                color: colors.primary,
                trackColor: widget.trackColor ?? colors.secondaryContainer,
                textDirection: Directionality.of(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyPainter extends CustomPainter {
  _WavyPainter({
    required this.phase,
    required this.progress,
    required this.amplitude,
    required this.color,
    required this.trackColor,
    required this.textDirection,
  }) : super(repaint: phase);

  final Animation<double> phase;
  final double progress;
  final double amplitude;
  final Color color;
  final Color trackColor;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (textDirection == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    const cap = _thickness / 2;
    final y = size.height / 2;
    final end = cap + (size.width - _thickness) * progress;
    final stroke = Paint()
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final trackStart = end + _trackGap + _thickness;
    if (trackStart < size.width - cap) {
      canvas.drawLine(
        Offset(trackStart, y),
        Offset(size.width - cap, y),
        stroke..color = trackColor,
      );
      canvas.drawCircle(
        Offset(size.width - cap, y),
        cap,
        Paint()..color = color,
      );
    }

    double waveY(double x) =>
        y + amplitude * math.sin((x / _wavelength - phase.value) * 2 * math.pi);
    final path = Path()..moveTo(cap, waveY(cap));
    for (var x = cap + 2; x < end; x += 2) {
      path.lineTo(x, waveY(x));
    }
    path.lineTo(end, waveY(end));
    canvas.drawPath(path, stroke..color = color);
  }

  @override
  bool shouldRepaint(_WavyPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.textDirection != textDirection;
}
