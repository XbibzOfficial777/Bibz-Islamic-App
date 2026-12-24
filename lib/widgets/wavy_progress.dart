part of '../main.dart';

/// Indikator loading bergelombang gaya Material 3 Expressive.
///
/// Flutter yang dipakai belum menyediakan wavy progress indicator
/// native, jadi ini custom painter ringan yang setia pada bentuk M3E:
/// garis aktif bergelombang sinus dengan ujung membulat, track rata
/// berwarna container, dan titik berhenti di ujung track. Animasi
/// hanya berjalan saat widget terlihat dan app di foreground, dan
/// berhenti total bila reduce-motion aktif.
abstract class _WavyProgressState<T extends StatefulWidget> extends State<T>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController controller;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations;
    if (_foreground && reduceMotion != true) {
      if (!controller.isAnimating) controller.repeat();
    } else {
      controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }
}

/// Progress linear bergelombang. [value] null = tak tentu.
class WavyLinearProgress extends StatefulWidget {
  const WavyLinearProgress({super.key, this.value, this.color});

  final double? value;
  final Color? color;

  @override
  State<WavyLinearProgress> createState() => _WavyLinearProgressState();
}

class _WavyLinearProgressState extends _WavyProgressState<WavyLinearProgress> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: SizedBox(
        height: 12,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => CustomPaint(
            painter: _WavyLinearPainter(
              value: widget.value?.clamp(0.0, 1.0),
              phase: controller.value,
              color: widget.color ?? scheme.primary,
              trackColor: scheme.surfaceContainerHighest,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyLinearPainter extends CustomPainter {
  const _WavyLinearPainter({
    required this.value,
    required this.phase,
    required this.color,
    required this.trackColor,
  });

  final double? value;
  final double phase;
  final Color color;
  final Color trackColor;

  static const _amplitude = 3.0;
  static const _wavelength = 28.0;
  static const _stroke = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;
    final activePaint = Paint()
      ..color = color
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    double start;
    double end;
    if (value == null) {
      // Tak tentu: segmen gelombang berjalan melintasi track.
      final segment = size.width * 0.38;
      final travel = size.width + segment;
      start = phase * travel - segment;
      end = start + segment;
    } else {
      start = 0;
      end = size.width * value!;
    }
    final clampedStart = start.clamp(0.0, size.width);
    final clampedEnd = end.clamp(0.0, size.width);

    // Track rata di sisa ruang, dengan celah kecil sesudah gelombang.
    final trackStart = value == null ? 0.0 : clampedEnd + 6;
    if (trackStart < size.width) {
      canvas.drawLine(
        Offset(trackStart, centerY),
        Offset(size.width, centerY),
        trackPaint,
      );
    }
    if (value != null && value! < 1) {
      // Titik berhenti khas M3E di ujung track.
      canvas.drawCircle(
        Offset(size.width - 2, centerY),
        2,
        Paint()..color = color,
      );
    }

    if (clampedEnd <= clampedStart) return;
    final path = Path();
    final phaseOffset = phase * _wavelength;
    for (var x = clampedStart; x <= clampedEnd; x += 2) {
      final y =
          centerY +
          _amplitude * math.sin((x + phaseOffset) / _wavelength * 2 * math.pi);
      if (x == clampedStart) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, activePaint);
  }

  @override
  bool shouldRepaint(_WavyLinearPainter old) =>
      old.value != value ||
      old.phase != phase ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Loading melingkar bergelombang untuk keadaan tak tentu.
class WavyCircularProgress extends StatefulWidget {
  const WavyCircularProgress({super.key, this.size = 40, this.color});

  final double size;
  final Color? color;

  @override
  State<WavyCircularProgress> createState() => _WavyCircularProgressState();
}

class _WavyCircularProgressState
    extends _WavyProgressState<WavyCircularProgress> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => CustomPaint(
            painter: _WavyCircularPainter(
              phase: controller.value,
              color: widget.color ?? scheme.primary,
              trackColor: scheme.surfaceContainerHighest,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyCircularPainter extends CustomPainter {
  const _WavyCircularPainter({
    required this.phase,
    required this.color,
    required this.trackColor,
  });

  final double phase;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.shortestSide / 2 - 4;
    final stroke = size.shortestSide < 24 ? 2.5 : 4.0;

    // Track lingkaran rata.
    canvas.drawCircle(
      center,
      baseRadius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    // Busur aktif bergelombang: radius berosilasi sinus sepanjang busur,
    // busur berputar mengikuti fase.
    final path = Path();
    final startAngle = phase * 2 * math.pi - math.pi / 2;
    const sweep = math.pi * 1.35;
    const steps = 72;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final angle = startAngle + sweep * t;
      final radius =
          baseRadius + 2.2 * math.sin(t * math.pi * 6 - phase * 2 * math.pi);
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WavyCircularPainter old) =>
      old.phase != phase || old.color != color || old.trackColor != trackColor;
}
