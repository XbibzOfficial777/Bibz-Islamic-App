part of '../main.dart';

/// Tema musiman realtime.
///
/// Pola dicontek dari app/paket open source populer:
/// - Deteksi momen Islam dari tanggal Hijriah seperti helper
///   `isRamadan`/`isEid` di islamic_toolkit dan konversi Umm al-Qura
///   di hijri_date (pub.dev). Di sini dipakai kalender Hijriah tabular
///   (aritmetika 30 tahun, algoritma Kuwaiti/Dershowitz-Reingold)
///   agar offline dan tanpa dependensi baru; hasilnya cocok dengan
///   tanggal contoh terverifikasi (1 Ramadan 1446 = 1 Mar 2025,
///   1 Syawal 1446 = 31 Mar 2025 di Indonesia). Penetapan resmi
///   pemerintah bisa bergeser sehari, jadi rentang tema dibuat
///   beberapa hari untuk Lebaran.
/// - Efek salju Natal seperti snowfall_or_anythings: partikel
///   digambar langsung di canvas (tanpa rebuild widget per frame),
///   overlay tidak menghalangi sentuhan, kecepatan berbasis waktu.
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

  String get greeting => switch (this) {
    SeasonalMoment.none => '',
    SeasonalMoment.friday => 'Jumat berkah',
    SeasonalMoment.ramadan => 'Selamat berpuasa',
    SeasonalMoment.eidFitr => 'Selamat Idul Fitri',
    SeasonalMoment.eidAdha => 'Selamat Idul Adha',
    SeasonalMoment.christmas => 'Selamat Natal',
  };

  IconData get icon => switch (this) {
    SeasonalMoment.none => Icons.palette_outlined,
    SeasonalMoment.friday => Icons.mosque_outlined,
    SeasonalMoment.ramadan => Icons.nightlight_outlined,
    SeasonalMoment.eidFitr => Icons.celebration_outlined,
    SeasonalMoment.eidAdha => Icons.volunteer_activism_outlined,
    SeasonalMoment.christmas => Icons.ac_unit_outlined,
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

/// Deteksi momen dari tanggal lokal.
///
/// Prioritas bila bertabrakan: Idul Fitri > Idul Adha > Ramadan >
/// Natal > Jumat. Jadi Jumat di bulan Ramadan memakai tema Ramadan,
/// dan Natal yang jatuh hari Jumat memakai tema Natal bersalju.
SeasonalMoment detectSeasonalMoment(DateTime date) {
  final hijri = hijriFromGregorian(date);
  if (hijri.month == 10 && hijri.day >= 1 && hijri.day <= 3) {
    return SeasonalMoment.eidFitr;
  }
  if (hijri.month == 12 && hijri.day >= 10 && hijri.day <= 13) {
    return SeasonalMoment.eidAdha;
  }
  if (hijri.month == 9) return SeasonalMoment.ramadan;
  if (date.month == 12 && date.day >= 24 && date.day <= 26) {
    return SeasonalMoment.christmas;
  }
  if (date.weekday == DateTime.friday) return SeasonalMoment.friday;
  return SeasonalMoment.none;
}

SeasonalMoment seasonalMomentFromPreview(String preview) => switch (preview) {
  'friday' => SeasonalMoment.friday,
  'ramadan' => SeasonalMoment.ramadan,
  'eid_fitr' => SeasonalMoment.eidFitr,
  'eid_adha' => SeasonalMoment.eidAdha,
  'christmas' => SeasonalMoment.christmas,
  _ => SeasonalMoment.none,
};

/// Momen efektif: toggle mati selalu tema biasa; pratinjau di
/// Pengaturan memaksa satu tema agar bisa dilihat tanpa menunggu
/// tanggalnya; selain itu deteksi realtime dari tanggal.
SeasonalMoment resolveSeasonalMoment(
  DateTime now, {
  required bool enabled,
  required String preview,
}) {
  if (!enabled) return SeasonalMoment.none;
  if (preview != 'auto') return seasonalMomentFromPreview(preview);
  return detectSeasonalMoment(now);
}

/// Overlay salju ringan: canvas, tanpa rebuild widget per frame,
/// tidak menghalangi sentuhan, berhenti saat app di background,
/// dan mati total bila reduce-motion aktif.
class SnowfallOverlay extends StatefulWidget {
  const SnowfallOverlay({super.key, required this.color});
  final Color color;
  @override
  State<SnowfallOverlay> createState() => _SnowfallOverlayState();
}

class _SnowfallOverlayState extends State<SnowfallOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  final _flakes = _Snowflake.generate(70);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SnowPainter(
            flakes: _flakes,
            color: widget.color,
            animation: _controller,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _Snowflake {
  const _Snowflake(this.x, this.radius, this.speed, this.phase, this.drift);
  final double x;
  final double radius;
  final double speed;
  final double phase;
  final double drift;

  static List<_Snowflake> generate(int count) {
    final random = math.Random(42);
    return List.generate(
      count,
      (_) => _Snowflake(
        random.nextDouble(),
        1.2 + random.nextDouble() * 2.6,
        0.5 + random.nextDouble() * 0.9,
        random.nextDouble(),
        0.5 + random.nextDouble(),
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter({
    required this.flakes,
    required this.color,
    required this.animation,
  }) : super(repaint: animation);

  final List<_Snowflake> flakes;
  final Color color;
  final Animation<double> animation;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    // Posisi dari progres animasi berbasis waktu, jadi kecepatan
    // sama di layar 60/90/120 Hz.
    final t = animation.value;
    for (final flake in flakes) {
      final progress = (flake.phase + t * flake.speed) % 1.1;
      final y = (progress - 0.05) * size.height;
      final x =
          (flake.x + math.sin((t + flake.phase) * 6.28 * flake.drift) * 0.015) *
          size.width;
      _paint.color = color.withValues(alpha: 0.35 + flake.radius * 0.14);
      canvas.drawCircle(Offset(x, y), flake.radius, _paint);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.flakes != flakes;
}
