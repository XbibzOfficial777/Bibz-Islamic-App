part of '../main.dart';

/// Satu pilihan dzikir di Tasbih Digital.
class TasbihDzikir {
  const TasbihDzikir(this.id, this.latin, this.arabic);
  final String id;
  final String latin;
  final String arabic;
}

const tasbihDzikirList = <TasbihDzikir>[
  TasbihDzikir('subhanallah', 'Subhanallah', 'سُبْحَانَ اللّٰه'),
  TasbihDzikir('alhamdulillah', 'Alhamdulillah', 'الْحَمْدُ لِلّٰه'),
  TasbihDzikir('allahu-akbar', 'Allahu Akbar', 'اللّٰهُ أَكْبَر'),
  TasbihDzikir(
    'la-ilaha-illallah',
    'La ilaha illallah',
    'لَا إِلٰهَ إِلَّا اللّٰه',
  ),
  TasbihDzikir('astaghfirullah', 'Astaghfirullah', 'أَسْتَغْفِرُ اللّٰه'),
  TasbihDzikir(
    'shalawat',
    'Allahumma shalli ala Muhammad',
    'اللّٰهُمَّ صَلِّ عَلَى مُحَمَّد',
  ),
];

/// Tiga tampilan tasbih yang bisa diganti user.
enum TasbihStyle { lingkaran, manik, minimal }

/// Penyimpanan Tasbih Digital: hitungan per dzikir, total hari
/// ini, dzikir/target/tampilan/getar terpilih. Semua persisten di
/// SharedPreferences, tidak hilang saat app ditutup.
class TasbihStore {
  TasbihStore(this.preferences);
  final SharedPreferences preferences;

  static const _countsKey = 'tasbih.counts';
  static const _todayDateKey = 'tasbih.todayDate';
  static const _todayTotalKey = 'tasbih.todayTotal';
  static const _selectedKey = 'tasbih.selected';
  static const _targetKey = 'tasbih.target';
  static const _styleKey = 'tasbih.style';
  static const _hapticKey = 'tasbih.haptic';

  Map<String, int> counts() {
    final raw = preferences.getString(_countsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.value is num)
              entry.key.toString(): (entry.value as num).toInt(),
        };
      }
    } catch (_) {
      // Data rusak dianggap kosong, bukan crash.
    }
    return {};
  }

  int countOf(String id) => counts()[id] ?? 0;

  Future<void> setCount(String id, int value) async {
    final all = counts();
    if (value <= 0) {
      all.remove(id);
    } else {
      all[id] = value;
    }
    await preferences.setString(_countsKey, jsonEncode(all));
  }

  String get _todayKey {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  /// Total ketukan hari ini; otomatis mulai dari nol saat tanggal
  /// berganti.
  int todayTotal() {
    if (preferences.getString(_todayDateKey) != _todayKey) return 0;
    return preferences.getInt(_todayTotalKey) ?? 0;
  }

  Future<void> addToday(int delta) async {
    final next = (todayTotal() + delta).clamp(0, 1 << 31);
    await preferences.setString(_todayDateKey, _todayKey);
    await preferences.setInt(_todayTotalKey, next);
  }

  String get selectedId =>
      preferences.getString(_selectedKey) ?? tasbihDzikirList.first.id;

  Future<void> setSelectedId(String id) =>
      preferences.setString(_selectedKey, id);

  /// 0 = bebas, selain itu 33 atau 100.
  int get target => preferences.getInt(_targetKey) ?? 33;

  Future<void> setTarget(int value) => preferences.setInt(_targetKey, value);

  TasbihStyle get style {
    final index = preferences.getInt(_styleKey) ?? 0;
    return TasbihStyle.values[index.clamp(0, TasbihStyle.values.length - 1)];
  }

  Future<void> setStyle(TasbihStyle value) =>
      preferences.setInt(_styleKey, value.index);

  bool get haptic => preferences.getBool(_hapticKey) ?? true;

  Future<void> setHaptic(bool value) => preferences.setBool(_hapticKey, value);
}

class TasbihScreen extends StatefulWidget {
  const TasbihScreen({super.key, required this.preferences});
  final SharedPreferences preferences;

  @override
  State<TasbihScreen> createState() => _TasbihScreenState();
}

class _TasbihScreenState extends State<TasbihScreen>
    with SingleTickerProviderStateMixin {
  late final TasbihStore store;
  late TasbihDzikir dzikir;
  late int count;
  late int target;
  late TasbihStyle style;
  late bool haptic;
  late int todayTotal;

  /// Denyut tiap ketukan: lingkaran/manik membesar halus lalu
  /// kembali, transform saja, tidak membangun ulang pohon widget.
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    store = TasbihStore(widget.preferences);
    dzikir = tasbihDzikirList.firstWhere(
      (item) => item.id == store.selectedId,
      orElse: () => tasbihDzikirList.first,
    );
    count = store.countOf(dzikir.id);
    target = store.target;
    style = store.style;
    haptic = store.haptic;
    todayTotal = store.todayTotal();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  int get _cycleLength => target == 0 ? 100 : target;
  int get _inCycle => count % _cycleLength;
  int get _cycles => count ~/ _cycleLength;
  double get _progress => _inCycle / _cycleLength;

  Future<void> _tap() async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      count++;
      todayTotal++;
    });
    if (!reduceMotion) {
      _pulse.forward(from: 0);
    }
    final reached = target != 0 && count % target == 0;
    if (haptic) {
      if (reached) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.selectionClick();
      }
    }
    await store.setCount(dzikir.id, count);
    await store.addToday(1);
    if (reached && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Target $target ${dzikir.latin} tercapai'),
            action: SnackBarAction(label: 'Reset', onPressed: _reset),
          ),
        );
    }
  }

  Future<void> _undoOne() async {
    if (count == 0) return;
    setState(() {
      count--;
      if (todayTotal > 0) todayTotal--;
    });
    if (haptic) HapticFeedback.selectionClick();
    await store.setCount(dzikir.id, count);
    await store.addToday(-1);
  }

  Future<void> _reset() async {
    if (count == 0) return;
    final resetDzikir = dzikir;
    final previous = count;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset hitungan?'),
        content: Text(
          '${resetDzikir.latin}: $previous dihitung dari awal lagi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Reset benar-benar mengosongkan hitungan itu, termasuk
    // kontribusinya ke total "Hari ini": total hari ini berkurang
    // sebesar hitungan yang direset (tidak sampai negatif bila
    // sebagian hitungan berasal dari hari sebelumnya).
    final removedFromToday = previous.clamp(0, todayTotal);
    setState(() {
      count = 0;
      todayTotal -= removedFromToday;
    });
    await store.setCount(resetDzikir.id, 0);
    await store.addToday(-removedFromToday);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Hitungan ${resetDzikir.latin} direset'),
          action: SnackBarAction(
            label: 'Urungkan',
            onPressed: () async {
              // Kembalikan persis yang direset: hitungan dzikir itu
              // dan total hari ini, tanpa menghapus ketukan baru
              // yang sempat masuk sesudah reset.
              if (mounted) {
                setState(() {
                  if (dzikir.id == resetDzikir.id) count += previous;
                  todayTotal += removedFromToday;
                });
              }
              await store.setCount(
                resetDzikir.id,
                store.countOf(resetDzikir.id) + previous,
              );
              await store.addToday(removedFromToday);
            },
          ),
        ),
      );
  }

  Future<void> _selectDzikir(TasbihDzikir value) async {
    setState(() {
      dzikir = value;
      count = store.countOf(value.id);
    });
    await store.setSelectedId(value.id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tasbih Digital'),
        actions: [
          IconButton(
            tooltip: haptic ? 'Getar aktif' : 'Getar nonaktif',
            onPressed: () async {
              setState(() => haptic = !haptic);
              await store.setHaptic(haptic);
            },
            icon: Icon(haptic ? Icons.vibration : Icons.phone_android_outlined),
          ),
          IconButton(
            tooltip: 'Reset hitungan',
            onPressed: count == 0 ? null : _reset,
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: tasbihDzikirList.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = tasbihDzikirList[index];
                    return ChoiceChip(
                      label: Text(item.latin),
                      selected: item.id == dzikir.id,
                      onSelected: (_) => _selectDzikir(item),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 33, label: Text('33')),
                          ButtonSegment(value: 100, label: Text('100')),
                          ButtonSegment(value: 0, label: Text('Bebas')),
                        ],
                        selected: {target},
                        onSelectionChanged: (values) async {
                          setState(() => target = values.first);
                          await store.setTarget(target);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<TasbihStyle>(
                  // Label tidak boleh patah dua baris ("Lingkara n")
                  // di layar sempit: ikon lebih kecil, padding rapat,
                  // tanpa ikon centang terpilih yang makan tempat,
                  // dan tiap label dipaksa satu baris.
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 10,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: TasbihStyle.lingkaran,
                      icon: Icon(Icons.donut_large_outlined, size: 18),
                      label: Text('Lingkaran', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: TasbihStyle.manik,
                      icon: Icon(Icons.bubble_chart_outlined, size: 18),
                      label: Text('Manik', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: TasbihStyle.minimal,
                      icon: Icon(Icons.text_fields, size: 18),
                      label: Text('Minimal', maxLines: 1, softWrap: false),
                    ),
                  ],
                  selected: {style},
                  onSelectionChanged: (values) async {
                    setState(() => style = values.first);
                    await store.setStyle(style);
                  },
                ),
              ),
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('tasbih-tap-area'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _tap,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.94,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(style),
                      child: switch (style) {
                        TasbihStyle.lingkaran => _circleStyle(context),
                        TasbihStyle.manik => _beadsStyle(context),
                        TasbihStyle.minimal => _minimalStyle(context),
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: count == 0 ? null : _undoOne,
                      icon: const Icon(Icons.undo),
                      label: const Text('-1'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Hari ini: $todayTotal'
                        '${_cycles > 0 ? ' • Putaran ke-${_cycles + 1}' : ''}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: count == 0 ? null : _reset,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pulseWrap(Widget child) {
    return AnimatedBuilder(
      animation: _pulse,
      child: child,
      builder: (context, child) {
        // Membesar halus di tengah denyut lalu kembali: kurva
        // sinus, bukan lompatan kaku.
        final scale = 1 + math.sin(_pulse.value * math.pi) * 0.035;
        return Transform.scale(scale: scale, child: child);
      },
    );
  }

  Widget _countText(BuildContext context, {required double size}) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.25),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: Text(
        '$count',
        key: ValueKey(count),
        style: TextStyle(
          fontSize: size,
          height: 1,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _dzikirText(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          dzikir.arabic,
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: arabicFontFamily,
            fontSize: 30,
            height: 1.4,
            color: scheme.primary,
          ),
        ),
        Text(
          dzikir.latin,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          target == 0 ? 'Ketuk untuk menghitung' : '$_inCycle dari $target',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  /// Tampilan 1: cincin progress besar yang mengisi mengikuti
  /// hitungan, berdenyut tiap ketukan.
  Widget _circleStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _pulseWrap(
          SizedBox(
            width: 300,
            height: 300,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: _progress),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CustomPaint(
                    size: const Size(300, 300),
                    painter: _TasbihRingPainter(
                      progress: value,
                      trackColor: scheme.surfaceContainerHighest,
                      progressColor: scheme.primary,
                      glowColor: scheme.primary.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _dzikirText(context),
                    const SizedBox(height: 8),
                    _countText(context, size: 72),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tampilan 2: manik-manik tasbih melingkar. Manik yang sudah
  /// dilewati menyala, dan seluruh untaian berputar selangkah tiap
  /// ketukan seperti tasbih asli digeser jari.
  Widget _beadsStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final beadCount = target == 100 ? 50 : 33;
    final lit = target == 0
        ? count % 33
        : (_inCycle * beadCount / _cycleLength).floor();
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _pulseWrap(
          SizedBox(
            width: 310,
            height: 310,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: count.toDouble()),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CustomPaint(
                    size: const Size(310, 310),
                    painter: _TasbihBeadsPainter(
                      beadCount: beadCount,
                      lit: lit,
                      rotation: value * (2 * math.pi / beadCount),
                      beadColor: scheme.surfaceContainerHighest,
                      litColor: scheme.primary,
                      headColor: scheme.tertiary,
                      stringColor: scheme.outlineVariant,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _dzikirText(context),
                    const SizedBox(height: 8),
                    _countText(context, size: 64),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tampilan 3: minimal, angka sangat besar di atas latar yang
  /// warnanya bergeser halus tiap putaran selesai.
  Widget _minimalStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hues = [
      scheme.primaryContainer,
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
    ];
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
          decoration: BoxDecoration(
            color: hues[_cycles % hues.length].withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(36),
          ),
          child: _pulseWrap(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dzikirText(context),
                const SizedBox(height: 12),
                _countText(context, size: 110),
                const SizedBox(height: 16),
                SizedBox(
                  width: 220,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: _progress),
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TasbihRingPainter extends CustomPainter {
  const _TasbihRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.glowColor,
  });
  final double progress;
  final Color trackColor;
  final Color progressColor;
  final Color glowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 18;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);
    if (progress <= 0) return;
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 26
      ..strokeCap = StrokeCap.round
      ..color = glowColor;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = progressColor;
    final sweep = 2 * math.pi * progress.clamp(0, 1);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, glow);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arc);
    // Titik ujung progress.
    final angle = -math.pi / 2 + sweep;
    final tip = Offset(
      center.dx + radius * math.cos(angle),
      center.dy + radius * math.sin(angle),
    );
    canvas.drawCircle(tip, 11, Paint()..color = progressColor);
    canvas.drawCircle(
      tip,
      5,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_TasbihRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.progressColor != progressColor;
}

class _TasbihBeadsPainter extends CustomPainter {
  const _TasbihBeadsPainter({
    required this.beadCount,
    required this.lit,
    required this.rotation,
    required this.beadColor,
    required this.litColor,
    required this.headColor,
    required this.stringColor,
  });
  final int beadCount;
  final int lit;
  final double rotation;
  final Color beadColor;
  final Color litColor;
  final Color headColor;
  final Color stringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 24;
    // Benang untaian.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = stringColor,
    );
    final beadRadius = beadCount > 33 ? 9.0 : 12.0;
    for (var i = 0; i < beadCount; i++) {
      final angle = -math.pi / 2 + rotation + i * 2 * math.pi / beadCount;
      final pos = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      final isLit = i < lit;
      final isHead = i == 0;
      canvas.drawCircle(
        pos,
        isHead ? beadRadius + 3 : beadRadius,
        Paint()
          ..color = isHead
              ? headColor
              : isLit
              ? litColor
              : beadColor,
      );
      // Kilau kecil agar manik terlihat bulat, bukan titik datar.
      canvas.drawCircle(
        pos + Offset(-beadRadius * 0.35, -beadRadius * 0.35),
        beadRadius * 0.28,
        Paint()..color = Colors.white.withValues(alpha: isLit ? 0.55 : 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(_TasbihBeadsPainter old) =>
      old.lit != lit ||
      old.rotation != rotation ||
      old.beadCount != beadCount ||
      old.litColor != litColor;
}
