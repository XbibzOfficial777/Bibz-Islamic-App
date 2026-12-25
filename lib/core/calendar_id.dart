part of '../main.dart';

/// Tanggal lengkap Indonesia: hari, Masehi, Hijriah, pasaran Jawa,
/// dan catatan libur nasional. Ringan: perhitungan lokal, data
/// libur di-cache per tahun, tidak ada polling jaringan.
///
/// Pasaran dihitung dari jangkar terverifikasi 17 Agustus 1945 =
/// Jumat Legi (hari Proklamasi), siklus 5 hari Legi, Pahing, Pon,
/// Wage, Kliwon. Contoh cocok: 25 Desember 2026 = Jumat Legi.
///
/// Data libur dari api-harilibur.vercel.app (teruji hidup,
/// berisi flag libur nasional), di-cache offline per tahun.
/// Bila jaringan/API kosong (mis. tahun berikutnya belum terbit),
/// dipakai fallback libur tetap + libur Hijriah dari kalender
/// tabular app, jadi catatan tidak pernah mengarang tanggal.
const _weekdayNames = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];
const _monthNames = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];
const _hijriMonthNames = [
  'Muharram',
  'Safar',
  'Rabiulawal',
  'Rabiulakhir',
  'Jumadilawal',
  'Jumadilakhir',
  'Rajab',
  'Syakban',
  'Ramadan',
  'Syawal',
  'Dzulkaidah',
  'Dzulhijjah',
];
const _pasaranNames = ['Legi', 'Pahing', 'Pon', 'Wage', 'Kliwon'];

String weekdayNameId(DateTime date) => _weekdayNames[date.weekday - 1];
String monthNameId(int month) => _monthNames[month - 1];

/// Pasaran Jawa dari jangkar 17 Agustus 1945 = Legi.
String pasaranName(DateTime date) {
  final anchor = DateTime.utc(1945, 8, 17);
  final days = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(anchor).inDays;
  return _pasaranNames[days % 5];
}

/// "Jumat Legi, 25 Desember 2026"
String formatDateId(DateTime date) =>
    '${weekdayNameId(date)} ${pasaranName(date)}, '
    '${date.day} ${monthNameId(date.month)} ${date.year}';

/// "15 Rajab 1448 H" (kalender Hijriah tabular app).
String formatHijriId(DateTime date) {
  final hijri = hijriFromGregorian(date);
  return '${hijri.day} ${_hijriMonthNames[hijri.month - 1]} ${hijri.year} H';
}

class HolidayEntry {
  const HolidayEntry(this.date, this.name, {this.isNational = true});
  final DateTime date;
  final String name;
  final bool isNational;

  bool isSameDay(DateTime other) =>
      date.year == other.year &&
      date.month == other.month &&
      date.day == other.day;
}

/// Fallback libur nasional: tanggal tetap yang memang tetap,
/// plus hari besar Hijriah dari kalender tabular. Dipakai saat
/// API tidak terjangkau/kosong, bukan pengganti data resmi.
List<HolidayEntry> fallbackHolidays(int year) {
  final entries = <HolidayEntry>[
    HolidayEntry(DateTime(year, 1, 1), 'Tahun Baru Masehi'),
    HolidayEntry(DateTime(year, 5, 1), 'Hari Buruh Internasional'),
    HolidayEntry(DateTime(year, 6, 1), 'Hari Lahir Pancasila'),
    HolidayEntry(DateTime(year, 8, 17), 'Hari Kemerdekaan RI'),
    HolidayEntry(DateTime(year, 12, 25), 'Hari Raya Natal'),
  ];
  // Hari besar Hijriah yang jatuh di tahun Masehi ini.
  var day = DateTime(year, 1, 1);
  final end = DateTime(year, 12, 31);
  while (!day.isAfter(end)) {
    final hijri = hijriFromGregorian(day);
    final name = switch ((hijri.month, hijri.day)) {
      (1, 1) => 'Tahun Baru Islam ${hijri.year} H',
      (3, 12) => 'Maulid Nabi Muhammad SAW',
      (7, 27) => 'Isra Mikraj Nabi Muhammad SAW',
      (10, 1) => 'Hari Raya Idul Fitri ${hijri.year} H',
      (10, 2) => 'Hari Raya Idul Fitri ${hijri.year} H',
      (12, 10) => 'Hari Raya Idul Adha ${hijri.year} H',
      _ => null,
    };
    if (name != null) entries.add(HolidayEntry(day, name));
    day = day.add(const Duration(days: 1));
  }
  entries.sort((a, b) => a.date.compareTo(b.date));
  return entries;
}

/// Ambil libur satu tahun: cache offline dulu, jaringan sekali,
/// fallback bila gagal/kosong. Tidak ada polling berulang.
Future<List<HolidayEntry>> loadHolidays(
  int year, {
  SharedPreferences? preferences,
  http.Client? client,
}) async {
  final cacheKey = 'holidays_$year';
  final cached = preferences?.getString(cacheKey);
  if (cached != null && cached.isNotEmpty) {
    final parsed = _parseHolidays(cached);
    if (parsed.isNotEmpty) return parsed;
  }
  try {
    final response = await (client ?? http.Client())
        .get(Uri.parse('https://api-harilibur.vercel.app/api?year=$year'))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 200) {
      final parsed = _parseHolidays(response.body);
      if (parsed.isNotEmpty) {
        await preferences?.setString(cacheKey, response.body);
        return parsed;
      }
    }
  } catch (_) {
    // Offline/API kosong: fallback di bawah.
  }
  return fallbackHolidays(year);
}

List<HolidayEntry> _parseHolidays(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! List) return const [];
    final entries = <HolidayEntry>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final rawDate = item['holiday_date']?.toString() ?? '';
      final parts = rawDate.split('-');
      if (parts.length != 3) continue;
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      final day = int.tryParse(parts[2]);
      final name = item['holiday_name']?.toString() ?? '';
      if (year == null || month == null || day == null || name.isEmpty) {
        continue;
      }
      entries.add(
        HolidayEntry(
          DateTime(year, month, day),
          name,
          isNational: item['is_national_holiday'] == true,
        ),
      );
    }
    entries.sort((a, b) => a.date.compareTo(b.date));
    return entries;
  } catch (_) {
    return const [];
  }
}

HolidayEntry? holidayOn(List<HolidayEntry> holidays, DateTime date) {
  for (final holiday in holidays) {
    if (holiday.isSameDay(date)) return holiday;
  }
  return null;
}

HolidayEntry? nextHoliday(List<HolidayEntry> holidays, DateTime from) {
  final start = DateTime(from.year, from.month, from.day);
  for (final holiday in holidays) {
    if (holiday.date.isAfter(start)) return holiday;
  }
  return null;
}

/// Baris tanggal hari ini di banner: lengkap, realtime berganti
/// tengah malam (timer sekali, hanya widget ini yang rebuild),
/// ketuk untuk kalender bulanan.
class TodayDateLine extends StatefulWidget {
  const TodayDateLine({super.key, this.preferences, this.color});

  final SharedPreferences? preferences;
  final Color? color;

  @override
  State<TodayDateLine> createState() => _TodayDateLineState();
}

class _TodayDateLineState extends State<TodayDateLine> {
  late DateTime _today;
  Timer? _midnightTimer;
  List<HolidayEntry> _holidays = const [];

  @override
  void initState() {
    super.initState();
    _today = DateTime.now();
    _scheduleMidnight();
    unawaited(_loadHolidays());
  }

  void _scheduleMidnight() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(
      next.difference(now) + const Duration(seconds: 1),
      () {
        if (!mounted) return;
        setState(() => _today = DateTime.now());
        _scheduleMidnight();
        unawaited(_loadHolidays());
      },
    );
  }

  Future<void> _loadHolidays() async {
    final holidays = await loadHolidays(
      _today.year,
      preferences: widget.preferences,
    );
    // Libur berikutnya bisa menyeberang tahun (mis. akhir Desember).
    var all = holidays;
    if (nextHoliday(holidays, _today) == null) {
      all = [
        ...holidays,
        ...await loadHolidays(_today.year + 1, preferences: widget.preferences),
      ];
    }
    if (mounted) setState(() => _holidays = all);
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.color ?? theme.colorScheme.onPrimaryContainer;
    final todayHoliday = holidayOn(_holidays, _today);
    final upcoming = todayHoliday == null
        ? nextHoliday(_holidays, _today)
        : null;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => CalendarSheet(
          initialMonth: _today,
          preferences: widget.preferences,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.calendar_month_outlined, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${formatDateId(_today)} • ${formatHijriId(_today)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: color),
              ],
            ),
            if (todayHoliday != null)
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 2),
                child: Text(
                  todayHoliday.isNational
                      ? 'Libur nasional: ${todayHoliday.name}'
                      : todayHoliday.name,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              )
            else if (upcoming != null)
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 2),
                child: Text(
                  'Libur berikutnya: ${upcoming.date.day} '
                  '${monthNameId(upcoming.date.month)} '
                  '${upcoming.date.year} • ${upcoming.name}',
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Kalender bulanan ringan: hari ini ditandai jelas, libur diberi
/// titik + daftar catatan, pasaran tampil kecil di tiap tanggal.
class CalendarSheet extends StatefulWidget {
  const CalendarSheet({
    super.key,
    required this.initialMonth,
    this.preferences,
  });

  final DateTime initialMonth;
  final SharedPreferences? preferences;

  @override
  State<CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<CalendarSheet> {
  late DateTime _month;

  /// Arah perpindahan bulan terakhir untuk animasi geser:
  /// 1 = bulan berikutnya, -1 = bulan sebelumnya.
  int _direction = 1;
  List<HolidayEntry> _holidays = const [];

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    unawaited(_load());
  }

  Future<void> _load() async {
    final holidays = await loadHolidays(
      _month.year,
      preferences: widget.preferences,
    );
    if (mounted) setState(() => _holidays = holidays);
  }

  void _moveMonth(int delta) {
    setState(() {
      _direction = delta.sign;
      _month = DateTime(_month.year, _month.month + delta);
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final firstDay = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday - 1; // Senin dulu.
    final monthHolidays = _holidays
        .where(
          (h) => h.date.year == _month.year && h.date.month == _month.month,
        )
        .toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: Offset(0.12 * _direction, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previous, ?current],
                    ),
                    child: Text(
                      '${monthNameId(_month.month)} ${_month.year}',
                      key: ValueKey(_month),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Bulan sebelumnya',
                  onPressed: () => _moveMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Bulan berikutnya',
                  onPressed: () => _moveMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Text(
              'Hari ini: ${formatDateId(now)} • ${formatHijriId(now)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              // Geser kiri/kanan untuk ganti bulan, searah animasinya.
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity < -250) {
                  _moveMonth(1);
                } else if (velocity > 250) {
                  _moveMonth(-1);
                }
              },
              child: AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final incoming = child.key == ValueKey(_month);
                    final begin = Offset(
                      (incoming ? 0.18 : -0.18) * _direction,
                      0,
                    );
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: begin,
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, ?current],
                  ),
                  child: Column(
                    key: ValueKey(_month),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          for (final name in const [
                            'Sen',
                            'Sel',
                            'Rab',
                            'Kam',
                            'Jum',
                            'Sab',
                            'Min',
                          ])
                            Expanded(
                              child: Text(
                                name,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              mainAxisExtent: 52,
                            ),
                        itemCount: leadingBlanks + daysInMonth,
                        itemBuilder: (context, index) {
                          if (index < leadingBlanks) {
                            return const SizedBox.shrink();
                          }
                          final day = index - leadingBlanks + 1;
                          final date = DateTime(_month.year, _month.month, day);
                          final isToday =
                              date.year == now.year &&
                              date.month == now.month &&
                              date.day == now.day;
                          final holiday = holidayOn(_holidays, date);
                          return Container(
                            margin: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: isToday
                                  ? theme.colorScheme.primary
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: holiday != null && !isToday
                                  ? Border.all(color: theme.colorScheme.error)
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$day',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: isToday
                                        ? theme.colorScheme.onPrimary
                                        : holiday != null
                                        ? theme.colorScheme.error
                                        : null,
                                    fontWeight: isToday
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  pasaranName(date),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 9,
                                    color: isToday
                                        ? theme.colorScheme.onPrimary
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (monthHolidays.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        for (final holiday in monthHolidays)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '${holiday.date.day} ${monthNameId(holiday.date.month)}'
                              ' • ${holiday.name}'
                              '${holiday.isNational ? ' (libur nasional)' : ''}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
