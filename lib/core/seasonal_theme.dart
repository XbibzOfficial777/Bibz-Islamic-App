part of '../main.dart';

/// Tema musiman realtime, bertumpuk bukan saling menimpa.
///
/// Pola deteksi momen Islam dari tanggal Hijriah seperti helper
/// `isRamadan`/`isEid` di islamic_toolkit dan konversi di hijri_date
/// (pub.dev, open source). Di sini dipakai kalender Hijriah tabular
/// (aritmetika 30 tahun, algoritma Kuwaiti/Dershowitz-Reingold)
/// agar offline dan tanpa dependensi baru; hasilnya cocok dengan
/// tanggal contoh terverifikasi (1 Ramadan 1446 = 1 Mar 2025,
/// 1 Syawal 1446 = 31 Mar 2025 di Indonesia). Penetapan resmi
/// pemerintah bisa bergeser sehari, jadi rentang Lebaran dibuat
/// beberapa hari.
///
/// Jumat adalah lapisan sendiri: Jumat yang jatuh saat Natal,
/// Ramadan, atau Lebaran tetap tampil elemen Jumatnya bersama
/// tema musimannya, tidak ditimpa.
///
/// Tidak ada kartu sapaan "Selamat ... / Tema ... aktif otomatis":
/// user menilai kartu itu tidak berguna. Tema terasa dari aksen
/// warna, dekorasi terintegrasi di banner, dan salju ringan Natal.
enum SeasonalMoment { none, friday, ramadan, eidFitr, eidAdha, christmas }

extension SeasonalMomentInfo on SeasonalMoment {
  String get label => switch (this) {
    SeasonalMoment.none => 'Biasa',
    SeasonalMoment.friday => 'Jumat',
    SeasonalMoment.ramadan => 'Ramadan',
    SeasonalMoment.eidFitr => 'Idul Fitri',
    SeasonalMoment.eidAdha => 'Idul Adha',
    SeasonalMoment.christmas => 'Natal',
  };

  /// Seed aksen musiman. Skema tetap dibuat ColorScheme.fromSeed
  /// agar kontras teks aman di terang/gelap.
  Color get seedColor => switch (this) {
    SeasonalMoment.none => const Color(0xff0e6b55),
    SeasonalMoment.friday => const Color(0xff0f766e),
    SeasonalMoment.ramadan => const Color(0xff4338ca),
    SeasonalMoment.eidFitr => const Color(0xff4d7c0f),
    SeasonalMoment.eidAdha => const Color(0xffb45309),
    SeasonalMoment.christmas => const Color(0xff166534),
  };
}

/// Keadaan tema hari ini: satu momen musiman utama (Natal/Ramadan/
/// Lebaran, boleh kosong) ditambah lapisan Jumat yang berdiri
/// sendiri, jadi keduanya bisa tampil bersamaan.
class SeasonalState {
  const SeasonalState({
    this.primary = SeasonalMoment.none,
    this.isFriday = false,
  });

  static const none = SeasonalState();

  final SeasonalMoment primary;
  final bool isFriday;

  bool get isActive => primary != SeasonalMoment.none || isFriday;
  bool get snowing => primary == SeasonalMoment.christmas;

  /// Semua momen yang tampil, musiman dulu lalu Jumat.
  List<SeasonalMoment> get moments => [
    if (primary != SeasonalMoment.none) primary,
    if (isFriday) SeasonalMoment.friday,
  ];

  /// "Natal & Jumat", "Ramadan", "Jumat", atau "Musiman" bila kosong.
  String get label =>
      moments.isEmpty ? 'Musiman' : moments.map((m) => m.label).join(' & ');

  /// Label toggle Pengaturan persis konsep user.
  String get disableLabel => 'Nonaktifkan Tema $label';

  /// Aksen dari momen musiman; Jumat murni memakai aksen Jumat.
  Color? get seedColor {
    if (primary != SeasonalMoment.none) return primary.seedColor;
    if (isFriday) return SeasonalMoment.friday.seedColor;
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SeasonalState &&
      other.primary == primary &&
      other.isFriday == isFriday;

  @override
  int get hashCode => Object.hash(primary, isFriday);

  @override
  String toString() => 'SeasonalState($label)';
}

class HijriDateParts {
  const HijriDateParts(this.year, this.month, this.day);
  final int year;
  final int month;
  final int day;
  @override
  String toString() => '$day/$month/$year H';
}

/// Konversi Masehi -> Hijriah tabular (offline, tanpa dependensi).
HijriDateParts hijriFromGregorian(DateTime date) {
  final ordinal =
      DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime.utc(1, 1, 1)).inDays +
      1;
  const epoch = 227015; // 1 Muharram 1 H dalam nomor hari Rata Die.
  int yearStart(int year) => epoch + (year - 1) * 354 + (3 + 11 * year) ~/ 30;
  var year = (30 * (ordinal - epoch) + 10646) ~/ 10631;
  while (ordinal < yearStart(year)) {
    year--;
  }
  while (ordinal >= yearStart(year + 1)) {
    year++;
  }
  final dayOfYear = ordinal - yearStart(year);
  var month = 1;
  for (var m = 1; m <= 12; m++) {
    if (dayOfYear >= (29.5 * (m - 1)).ceil()) month = m;
  }
  final day = dayOfYear - (29.5 * (month - 1)).ceil() + 1;
  return HijriDateParts(year, month, day);
}

/// Deteksi keadaan tema dari tanggal lokal. Momen musiman dan
/// Jumat dideteksi terpisah agar bisa bertumpuk.
SeasonalState detectSeasonalState(DateTime date) {
  final hijri = hijriFromGregorian(date);
  final primary = switch ((hijri.month, hijri.day)) {
    (10, >= 1 && <= 3) => SeasonalMoment.eidFitr,
    (12, >= 10 && <= 13) => SeasonalMoment.eidAdha,
    (9, _) => SeasonalMoment.ramadan,
    _ =>
      (date.month == 12 && date.day >= 24 && date.day <= 26)
          ? SeasonalMoment.christmas
          : SeasonalMoment.none,
  };
  return SeasonalState(
    primary: primary,
    isFriday: date.weekday == DateTime.friday,
  );
}

SeasonalMoment seasonalMomentFromPreview(String preview) => switch (preview) {
  'friday' => SeasonalMoment.friday,
  'ramadan' => SeasonalMoment.ramadan,
  'eid_fitr' => SeasonalMoment.eidFitr,
  'eid_adha' => SeasonalMoment.eidAdha,
  'christmas' => SeasonalMoment.christmas,
  _ => SeasonalMoment.none,
};

/// Keadaan efektif: nonaktif selalu tema biasa; pratinjau di
/// Pengaturan memaksa momen musiman itu (lapisan Jumat tetap
/// mengikuti hari sebenarnya, pratinjau Jumat memaksa Jumat);
/// selain itu deteksi realtime dari tanggal.
SeasonalState resolveSeasonalState(
  DateTime now, {
  required bool enabled,
  required String preview,
}) {
  if (!enabled) return SeasonalState.none;
  if (preview == 'auto') return detectSeasonalState(now);
  final moment = seasonalMomentFromPreview(preview);
  if (moment == SeasonalMoment.friday) {
    return const SeasonalState(isFriday: true);
  }
  return SeasonalState(
    primary: moment,
    isFriday: now.weekday == DateTime.friday,
  );
}

/// Dekorasi vektor ringan khas tiap momen, digambar custom painter
/// (tanpa berkas gambar): topi Natal, bulan sabit + bintang
/// Ramadan, ketupat Idul Fitri, kubah Idul Adha/Jumat.
class SeasonalDecoration extends StatefulWidget {
  const SeasonalDecoration({super.key, required this.moment, this.size = 40});

  final SeasonalMoment moment;
  final double size;

  @override
  State<SeasonalDecoration> createState() => _SeasonalDecorationState();
}

class _SeasonalDecorationState extends State<SeasonalDecoration>
    with SingleTickerProviderStateMixin {
  /// Ayunan topi Natal saat disentuh: spring elastic, transform
  /// saja (rotasi + skala), tanpa repaint dekorasi lain.
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  void _onTap() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _bounce.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.moment == SeasonalMoment.none) {
      return const SizedBox.shrink();
    }
    final paint = CustomPaint(
      size: Size.square(widget.size),
      painter: _SeasonalDecorationPainter(widget.moment),
    );
    if (widget.moment != SeasonalMoment.christmas) {
      return IgnorePointer(child: paint);
    }
    return GestureDetector(
      key: const ValueKey('santa-hat'),
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: AnimatedBuilder(
        animation: _bounce,
        builder: (context, child) {
          final t = Curves.elasticOut.transform(_bounce.value);
          final swing = math.sin(t * math.pi) * (1 - _bounce.value);
          return Transform.rotate(
            angle: swing * 0.35,
            child: Transform.scale(scale: 1 + swing * 0.18, child: child),
          );
        },
        child: paint,
      ),
    );
  }
}

/// Baris dekorasi untuk banner: momen musiman + Jumat berdampingan.
class SeasonalDecorations extends StatelessWidget {
  const SeasonalDecorations({super.key, required this.state, this.size = 40});

  final SeasonalState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!state.isActive) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final moment in state.moments) ...[
          SeasonalDecoration(moment: moment, size: size),
          const SizedBox(width: 4),
        ],
      ],
    );
  }
}

class _SeasonalDecorationPainter extends CustomPainter {
  const _SeasonalDecorationPainter(this.moment);
  final SeasonalMoment moment;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    switch (moment) {
      case SeasonalMoment.christmas:
        _santaHat(canvas, s);
      case SeasonalMoment.ramadan:
        _crescent(canvas, s, const Color(0xfff59e0b));
        _star(
          canvas,
          Offset(s * 0.72, s * 0.28),
          s * 0.11,
          const Color(0xfffbbf24),
        );
      case SeasonalMoment.eidFitr:
        _ketupat(canvas, s);
      case SeasonalMoment.eidAdha:
        _dome(canvas, s, const Color(0xffb45309));
      case SeasonalMoment.friday:
        _dome(canvas, s, const Color(0xff0f766e));
        _star(
          canvas,
          Offset(s * 0.5, s * 0.16),
          s * 0.09,
          const Color(0xfff59e0b),
        );
      case SeasonalMoment.none:
        break;
    }
  }

  /// Topi Natal: badan merah melengkung, band putih, pompom putih.
  void _santaHat(Canvas canvas, double s) {
    final red = Paint()..color = const Color(0xffdc2626);
    final white = Paint()..color = Colors.white;
    final body = Path()
      ..moveTo(s * 0.16, s * 0.78)
      ..quadraticBezierTo(s * 0.30, s * 0.30, s * 0.62, s * 0.14)
      ..quadraticBezierTo(s * 0.86, s * 0.22, s * 0.84, s * 0.44)
      ..quadraticBezierTo(s * 0.72, s * 0.62, s * 0.84, s * 0.78)
      ..close();
    canvas.drawPath(body, red);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.10, s * 0.72, s * 0.80, s * 0.20),
        Radius.circular(s * 0.10),
      ),
      white,
    );
    canvas.drawCircle(Offset(s * 0.84, s * 0.42), s * 0.13, white);
  }

  void _crescent(Canvas canvas, double s, Color color) {
    final path = Path()
      ..addOval(
        Rect.fromCircle(center: Offset(s * 0.46, s * 0.52), radius: s * 0.36),
      )
      ..addOval(
        Rect.fromCircle(center: Offset(s * 0.62, s * 0.42), radius: s * 0.30),
      )
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = color);
  }

  void _star(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final point = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  /// Ketupat: belah ketupat hijau dengan anyaman dan pita di bawah.
  void _ketupat(Canvas canvas, double s) {
    final center = Offset(s * 0.5, s * 0.46);
    final r = s * 0.34;
    final body = Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + r, center.dy)
      ..lineTo(center.dx, center.dy + r)
      ..lineTo(center.dx - r, center.dy)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xff65a30d));
    final weave = Paint()
      ..color = const Color(0xff3f6212)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.045;
    canvas.save();
    canvas.clipPath(body);
    for (var i = -2; i <= 2; i++) {
      canvas.drawLine(
        Offset(center.dx - r, center.dy + i * r * 0.5),
        Offset(center.dx + r, center.dy + i * r * 0.5),
        weave,
      );
      canvas.drawLine(
        Offset(center.dx + i * r * 0.5, center.dy - r),
        Offset(center.dx + i * r * 0.5, center.dy + r),
        weave,
      );
    }
    canvas.restore();
    final ribbon = Paint()
      ..color = const Color(0xff65a30d)
      ..strokeWidth = s * 0.06
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(s * 0.5, s * 0.80),
      Offset(s * 0.38, s * 0.96),
      ribbon,
    );
    canvas.drawLine(
      Offset(s * 0.5, s * 0.80),
      Offset(s * 0.62, s * 0.96),
      ribbon,
    );
  }

  /// Kubah masjid sederhana dengan menara kecil di sisi.
  void _dome(Canvas canvas, double s, Color color) {
    final paint = Paint()..color = color;
    final dome = Path()
      ..moveTo(s * 0.24, s * 0.86)
      ..lineTo(s * 0.24, s * 0.58)
      ..quadraticBezierTo(s * 0.24, s * 0.34, s * 0.5, s * 0.24)
      ..quadraticBezierTo(s * 0.76, s * 0.34, s * 0.76, s * 0.58)
      ..lineTo(s * 0.76, s * 0.86)
      ..close();
    canvas.drawPath(dome, paint);
    canvas.drawRect(
      Rect.fromLTWH(s * 0.16, s * 0.86, s * 0.68, s * 0.08),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTWH(s * 0.84, s * 0.44, s * 0.07, s * 0.50),
      paint,
    );
    canvas.drawCircle(Offset(s * 0.875, s * 0.40), s * 0.06, paint);
  }

  @override
  bool shouldRepaint(_SeasonalDecorationPainter oldDelegate) =>
      oldDelegate.moment != moment;
}

/// Salju Natal ringan di SEMUA halaman (overlay di atas Navigator
/// dari MaterialApp.builder, jadi Beranda, Quran, Bookmark,
/// Pengaturan, halaman turunan, drawer, dan dialog kebagian).
///
/// Kenapa ini ringan padahal di semua halaman, beda dengan 1.8.9
/// yang terasa berat: 1.8.9 menggambar 70 keping mengikuti vsync
/// (120 Hz di HP user). Di sini 28 keping dan repaint dibatasi
/// ~30 fps, jadi kerja paint per detik kira-kira sepersepuluh
/// 1.8.9. Repaint hanya menyentuh CustomPaint ini sendiri lewat
/// ValueNotifier + RepaintBoundary, widget tree tidak dibangun
/// ulang per frame. Berhenti total saat app background atau
/// reduce-motion. Tidak menghalangi sentuhan (IgnorePointer).
class SnowfallOverlay extends StatefulWidget {
  const SnowfallOverlay({super.key, required this.color, this.active = true});

  final Color color;

  /// False menghentikan ticker total (dipakai test/pratinjau).
  final bool active;

  @override
  State<SnowfallOverlay> createState() => _SnowfallOverlayState();
}

class _SnowfallOverlayState extends State<SnowfallOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// ~24 fps cukup untuk salju yang jatuh lambat; beban repaint
  /// layar penuh jauh di bawah mengikuti vsync 60/120 Hz, penting
  /// di Beranda yang juga menggambar banner Lottie.
  static const _frameInterval = Duration(milliseconds: 42);

  late final Ticker _ticker;
  final _repaint = ValueNotifier<double>(0);
  final _flakes = _Snowflake.generate(22);
  Duration _lastPaint = Duration.zero;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  void _onTick(Duration elapsed) {
    if (elapsed - _lastPaint < _frameInterval) return;
    _lastPaint = elapsed;
    _repaint.value = elapsed.inMilliseconds / 14000 % 1;
  }

  void _syncTicker() {
    final shouldRun = widget.active && _resumed;
    if (shouldRun && !_ticker.isActive) {
      _lastPaint = Duration.zero;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didUpdateWidget(SnowfallOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            isComplex: false,
            willChange: true,
            painter: _SnowPainter(
              flakes: _flakes,
              color: widget.color,
              repaint: _repaint,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _Snowflake {
  const _Snowflake(
    this.x,
    this.radius,
    this.speed,
    this.phase,
    this.drift,
    this.spin,
  );
  final double x;

  /// Jari-jari keping snowflake: kecil-kecil, variasi sempit.
  final double radius;
  final double speed;
  final double phase;
  final double drift;

  /// Kecepatan putar keping (radian per siklus), pelan.
  final double spin;

  static List<_Snowflake> generate(int count) {
    final random = math.Random(42);
    return List.generate(
      count,
      (_) => _Snowflake(
        random.nextDouble(),
        1.2 + random.nextDouble() * 3.3,
        0.5 + random.nextDouble() * 0.9,
        random.nextDouble(),
        0.5 + random.nextDouble(),
        (random.nextDouble() - 0.5) * 2.4,
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter({
    required this.flakes,
    required this.color,
    required ValueNotifier<double> repaint,
  }) : _progress = repaint,
       // Tiga tingkat alpha dihitung sekali, bukan per keping
       // per frame.
       _paints = [
         for (final alpha in const [0.5, 0.7, 0.9])
           Paint()
             ..color = color.withValues(alpha: alpha)
             ..style = PaintingStyle.stroke
             ..strokeWidth = 0.16
             ..strokeCap = StrokeCap.round,
       ],
       super(repaint: repaint);

  final List<_Snowflake> flakes;
  final Color color;
  final ValueNotifier<double> _progress;
  final List<Paint> _paints;

  /// Path snowflake satuan (jari-jari 1, enam lengan bercabang)
  /// dibuat sekali dan dipakai ulang semua keping: per keping
  /// hanya translate/rotate/scale + drawPath, tanpa widget dan
  /// tanpa path baru per frame.
  static final Path _flakePath = _buildFlakePath();

  static Path _buildFlakePath() {
    final path = Path();
    for (var arm = 0; arm < 6; arm++) {
      final angle = arm * math.pi / 3;
      final dx = math.cos(angle);
      final dy = math.sin(angle);
      path
        ..moveTo(0, 0)
        ..lineTo(dx, dy);
      // Dua cabang miring di tiap lengan.
      for (final at in const [0.45, 0.72]) {
        for (final side in const [-1, 1]) {
          final branchAngle = angle + side * 0.7;
          path
            ..moveTo(dx * at, dy * at)
            ..lineTo(
              dx * at + math.cos(branchAngle) * 0.32,
              dy * at + math.sin(branchAngle) * 0.32,
            );
        }
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = _progress.value;
    for (var i = 0; i < flakes.length; i++) {
      final flake = flakes[i];
      final progress = (flake.phase + t * flake.speed) % 1.1;
      final y = (progress - 0.05) * size.height;
      final x =
          (flake.x + math.sin((t + flake.phase) * 6.28 * flake.drift) * 0.015) *
          size.width;
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(flake.phase * 6.28 + t * flake.spin)
        ..scale(flake.radius)
        ..drawPath(_flakePath, _paints[i % 3])
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.flakes != flakes;
}
