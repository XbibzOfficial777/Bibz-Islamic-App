part of '../main.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Batasi cache gambar agar RAM tidak membengkak di HP kelas menengah.
  PaintingBinding.instance.imageCache.maximumSize = 50;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 20 * 1024 * 1024;

  final previousDebugPrint = debugPrint;
  var presentingFlutterError = false;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (!presentingFlutterError &&
        message != null &&
        message.trim().isNotEmpty) {
      DiagnosticLog.recordInfo(message, context: 'flutter.debugPrint');
    }
    previousDebugPrint(message, wrapWidth: wrapWidth);
  };

  FlutterError.onError = (details) {
    final stack = details.stack ?? StackTrace.current;
    DiagnosticLog.recordEvent(
      DiagnosticLevel.error,
      message: details.exceptionAsString(),
      context: 'flutter.framework',
      error: details.exception,
      stack: stack,
    );
    presentingFlutterError = true;
    try {
      FlutterError.presentError(details);
    } finally {
      presentingFlutterError = false;
    }
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    DiagnosticLog.record(error, stack, context: 'flutter.platform');
    return true;
  };

  final preferences = await SharedPreferences.getInstance();
  await DiagnosticLog.initialize(preferences);
  ErrorReporter.initialize(preferences);
  final repository = QuranRepository(QuranApiClient(), LocalStore(preferences));
  final downloads = BackgroundDownloadCoordinator(repository);
  await downloads.initialize();
  runZonedGuarded(
    () => runApp(BibzApp(repository: repository, downloads: downloads)),
    (error, stack) => DiagnosticLog.record(error, stack, context: 'dart.zone'),
  );
}

/// Parse tautan langsung surah: `quranx://surah/4?ayah=1`,
/// `/surah/4`, atau nama route mentah dari platform.
/// Null bila bukan tautan surah yang valid.
({int surah, int ayah})? parseSurahDeepLink(String? route) {
  if (route == null || route.isEmpty || route == '/') return null;
  final uri = Uri.tryParse(route);
  if (uri == null) return null;
  final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  int? surah;
  if (uri.host == 'surah' && segments.isNotEmpty) {
    surah = int.tryParse(segments.first);
  } else if (segments.length >= 2 && segments.first == 'surah') {
    surah = int.tryParse(segments[1]);
  }
  if (surah == null || surah < 1 || surah > 114) return null;
  final ayah = int.tryParse(uri.queryParameters['ayah'] ?? '') ?? 1;
  return (surah: surah, ayah: ayah < 1 ? 1 : ayah);
}

class BibzApp extends StatefulWidget {
  const BibzApp({super.key, required this.repository, this.downloads});
  final QuranRepository repository;
  final BackgroundDownloadCoordinator? downloads;

  @override
  State<BibzApp> createState() => _BibzAppState();
}

class _BibzAppState extends State<BibzApp> with WidgetsBindingObserver {
  late QuranXAppearance appearance;
  late SeasonalState seasonal;
  Timer? _seasonalTimer;
  // Cache tema: ColorScheme.fromSeed + ThemeData tidak dibangun
  // ulang pada setiap rebuild app.
  final _themeCache = <String, ThemeData>{};
  late final AudioController audio;
  late final NetworkMonitor network;

  /// Trigger update hidup di level app (bukan HomeScreen) dengan
  /// navigator global: tawaran tampil di layar mana pun user berada
  /// (Beranda, Tentang, reader), bukan hanya saat HomeScreen aktif.
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final UpdateChecker _updateChecker;
  Timer? _updateTimer;
  bool _updateSheetOpen = false;
  late final BackgroundDownloadCoordinator downloads;
  late final bool ownsDownloads;

  @override
  void initState() {
    super.initState();
    appearance = widget.repository.store.appearance();
    seasonal = _resolveSeasonal();
    WidgetsBinding.instance.addObserver(this);
    _scheduleSeasonalRefresh();
    audio = AudioController();
    network = NetworkMonitor();
    ownsDownloads = widget.downloads == null;
    downloads =
        widget.downloads ?? BackgroundDownloadCoordinator(widget.repository);
    _updateChecker = UpdateChecker(
      preferences: widget.repository.store.preferences,
    );
    // Trigger update realtime: cek saat app terbuka, berkala tiap
    // 2 menit (conditional ETag + fallback redirect anti
    // rate-limit), dan setiap kembali ke foreground.
    unawaited(_cleanupDownloadedUpdates());
    unawaited(_checkForUpdate());
    _updateTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => unawaited(_checkForUpdate()),
    );
  }

  SeasonalState _resolveSeasonal() => resolveSeasonalState(
    DateTime.now(),
    enabled: appearance.seasonalThemeEnabled,
    preview: appearance.seasonalPreview,
  );

  /// Tema hari ini/musim ini untuk label Pengaturan, tetap terbaca
  /// walau tema sedang dinonaktifkan user.
  SeasonalState get _todaySeasonal => resolveSeasonalState(
    DateTime.now(),
    enabled: true,
    preview: appearance.seasonalPreview,
  );

  /// Realtime tanpa timer berkala: satu timer tepat setelah tengah
  /// malam berikutnya, lalu dijadwalkan ulang. Berganti sendiri
  /// saat tanggal berubah selagi app terbuka, tanpa restart dan
  /// tanpa rebuild berkala.
  void _scheduleSeasonalRefresh() {
    _seasonalTimer?.cancel();
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _seasonalTimer = Timer(
      nextMidnight.difference(now) + const Duration(seconds: 1),
      () {
        _refreshSeasonal();
        _scheduleSeasonalRefresh();
      },
    );
  }

  void _refreshSeasonal() {
    final next = _resolveSeasonal();
    if (mounted && next != seasonal) {
      setState(() => seasonal = next);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshSeasonal();
      // Kembali ke foreground (termasuk dari installer): bersihkan
      // APK yang sudah terpasang dan cek update saat itu juga,
      // timer berkala tidak jalan saat proses ditidurkan HyperOS.
      unawaited(_cleanupDownloadedUpdates());
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _cleanupDownloadedUpdates() async {
    try {
      await UpdateDownloader(preferences: widget.repository.store.preferences)
          .cleanupInstalledUpdates();
    } catch (_) {
      // Cleanup tidak boleh mengganggu app.
    }
  }

  Future<void> _checkForUpdate() async {
    final update = await _updateChecker.check();
    if (update == null || _updateSheetOpen) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    _updateSheetOpen = true;
    // Ditandai sudah ditawari hanya sekarang, saat sheet benar-
    // benar akan tampil; bukan di dalam check().
    _updateChecker.markOffered(update.version);
    try {
      final result = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => _UpdateSheet(
          update: update,
          preferences: widget.repository.store.preferences,
        ),
      );
      if (result == 'later') await _updateChecker.snooze(update.version);
    } finally {
      _updateSheetOpen = false;
    }
  }

  @override
  void dispose() {
    _seasonalTimer?.cancel();
    _updateTimer?.cancel();
    _updateChecker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    audio.dispose();
    network.dispose();
    if (ownsDownloads) downloads.dispose();
    super.dispose();
  }

  Future<void> setAppearance(QuranXAppearance value) async {
    await widget.repository.store.saveAppearance(value);
    if (mounted) {
      setState(() {
        appearance = value;
        seasonal = _resolveSeasonal();
      });
    }
  }

  ThemeData _theme(ColorScheme? dynamicScheme, Brightness brightness) {
    final key =
        '${brightness.name}|${appearance.themePreference.name}|'
        '${appearance.colorPreset}|${appearance.fontFamily}|'
        '${seasonal.label}|${dynamicScheme?.primary.toARGB32()}';
    return _themeCache.putIfAbsent(
      key,
      () => quranxTheme(
        appearance,
        dynamicScheme,
        brightness,
        seasonal: seasonal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DynamicColorBuilder(
    builder: (lightDynamic, darkDynamic) => MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'QuranX',
      debugShowCheckedModeBanner: false,
      themeMode: appearance.themeMode,
      // Ganti tema musiman/terang-gelap bertransisi halus, tidak
      // berganti sekejap.
      themeAnimationDuration: const Duration(milliseconds: 350),
      themeAnimationCurve: Curves.easeOutCubic,
      theme: _theme(lightDynamic, Brightness.light),
      darkTheme: _theme(darkDynamic, Brightness.dark),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Skala teks sistem (aksesibilitas) tidak ditimpa; pilihan
        // user mengalikannya, dibatasi agar layout tidak pecah.
        final scale = (media.textScaler.scale(1) * appearance.textScale).clamp(
          0.85,
          2.0,
        );
        final dark =
            appearance.themeMode == ThemeMode.dark ||
            (appearance.themeMode == ThemeMode.system &&
                media.platformBrightness == Brightness.dark);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(scale)),
          // Salju Natal di semua halaman: overlay di atas Navigator
          // (tab, halaman turunan, drawer, dialog semua kebagian),
          // tapi ringan: 22 keping, repaint ~24 fps, hanya
          // CustomPaint-nya sendiri yang repaint. Lihat
          // SnowfallOverlay. Berhenti saat background/reduce-motion.
          child: Stack(
            children: [
              child ?? const SizedBox.shrink(),
              if (seasonal.snowing)
                Positioned.fill(
                  child: SnowfallOverlay(
                    color: dark ? Colors.white : const Color(0xff38bdf8),
                  ),
                ),
            ],
          ),
        );
      },
      onGenerateInitialRoutes: (initialRoute) {
        final home = MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: (_) => HomeScreen(
            repository: widget.repository,
            appearance: appearance,
            onAppearanceChanged: setAppearance,
            audio: audio,
            network: network,
            downloads: downloads,
            seasonal: seasonal,
            todaySeasonal: _todaySeasonal,
          ),
        );
        final link = parseSurahDeepLink(initialRoute);
        if (link == null) return [home];
        return [
          home,
          MaterialPageRoute<void>(
            settings: RouteSettings(name: initialRoute),
            builder: (_) => ReaderScreen(
              repository: widget.repository,
              number: link.surah,
              initialAyah: link.ayah,
              appearance: appearance,
              audio: audio,
            ),
          ),
        ];
      },
      onGenerateRoute: (settings) {
        final link = parseSurahDeepLink(settings.name);
        if (link == null) return null;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ReaderScreen(
            repository: widget.repository,
            number: link.surah,
            initialAyah: link.ayah,
            appearance: appearance,
            audio: audio,
          ),
        );
      },
    ),
  );
}

/// Tema app sebagai fungsi bebas agar bisa diuji layout-nya
/// (regresi tombol merebut lebar teks, v1.8.7).
ThemeData quranxTheme(
  QuranXAppearance appearance,
  ColorScheme? dynamicScheme,
  Brightness brightness, {
  SeasonalState seasonal = SeasonalState.none,
}) {
  // Tema musiman mengganti seed aksen; komponen Material 3 dan
  // kontras dari ColorScheme.fromSeed tetap sama amannya.
  final scheme = seasonal.seedColor != null
      ? ColorScheme.fromSeed(
          seedColor: seasonal.seedColor!,
          brightness: brightness,
        )
      : appearance.useDynamicColor && dynamicScheme != null
      ? dynamicScheme.harmonized()
      : ColorScheme.fromSeed(
          seedColor: appearance.seedColor,
          brightness: brightness,
        );
  return ThemeData(
    brightness: brightness,
    fontFamily: appearance.resolvedFontFamily,
    colorScheme: scheme,
    useMaterial3: true,
    // Target sentuh tidak menyusut di perangkat mana pun.
    visualDensity: VisualDensity.standard,
    textTheme: _quranxTextTheme(appearance, brightness),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      margin: const EdgeInsets.only(bottom: 12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        // BUKAN Size.fromHeight: lebar minimumnya tak terbatas,
        // tombol di trailing ListTile/dialog merebut seluruh lebar
        // dan teks di sebelahnya terjepit satu huruf per baris.
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 2,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w600,
      ),
      subtitleTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontSize: 13,
        height: 1.4,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check, size: 16)
            : null,
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 6,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.12),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.6),
      thickness: 1,
      space: 24,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w700,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      showDragHandle: true,
    ),
    // Menu popup satu gaya dengan field/picker: membulat, warna
    // permukaan Material 3, bukan kotak gaya lama.
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainer,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      width: 320,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
    ),
  );
}

TextTheme _quranxTextTheme(QuranXAppearance appearance, Brightness brightness) {
  final base = brightness == Brightness.dark
      ? Typography.material2021().white
      : Typography.material2021().black;
  return base
      .copyWith(
        headlineMedium: base.headlineMedium?.copyWith(
          fontSize: 28,
          height: 1.2,
          fontWeight: FontWeight.w800,
        ),
        headlineSmall: base.headlineSmall?.copyWith(
          fontSize: 24,
          height: 1.25,
          fontWeight: FontWeight.w800,
        ),
        titleLarge: base.titleLarge?.copyWith(
          fontSize: 22,
          height: 1.27,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.titleMedium?.copyWith(
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w700,
        ),
        titleSmall: base.titleSmall?.copyWith(
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.bodyLarge?.copyWith(fontSize: 16, height: 1.5),
        bodyMedium: base.bodyMedium?.copyWith(fontSize: 14, height: 1.45),
        bodySmall: base.bodySmall?.copyWith(fontSize: 12, height: 1.4),
        labelLarge: base.labelLarge?.copyWith(
          fontSize: 14,
          height: 1.35,
          fontWeight: FontWeight.w600,
        ),
      )
      .apply(fontFamily: appearance.resolvedFontFamily);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.appearance,
    required this.onAppearanceChanged,
    required this.audio,
    required this.network,
    required this.downloads,
    this.seasonal = SeasonalState.none,
    this.todaySeasonal = SeasonalState.none,
  });
  final QuranRepository repository;
  final QuranXAppearance appearance;
  final SeasonalState seasonal;

  /// Tema hari ini untuk label "Nonaktifkan Tema ..." di Pengaturan.
  final SeasonalState todaySeasonal;
  final Future<void> Function(QuranXAppearance) onAppearanceChanged;
  final AudioController audio;
  final NetworkMonitor network;
  final BackgroundDownloadCoordinator downloads;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  int _previousTab = 0;

  /// Tab dibangun malas: hanya tab yang pernah dibuka yang ada di
  /// pohon widget. Sebelumnya keempat tab selalu dibangun dan
  /// di-layout bersamaan walau tidak terlihat.
  final _visitedTabs = <int>{0};

  /// Cache widget tab Quran/Pengaturan: tanpa ini, tiap
  /// rebuild HomeScreen (ketik pencarian, ganti tab, jaringan)
  /// membangun ulang semua tab yang pernah dibuka. Widget yang
  /// identik dilewati Flutter; tema tetap memperbarui lewat
  /// dependensi Theme. Dibuang saat penampilan/tema berubah dan
  /// setelah kembali dari reader (bookmark/terakhir dibaca).
  final _tabCache = <int, Widget>{};

  /// Naik tiap bookmark dihapus/diurungkan: key Dismissible ikut
  /// berubah sehingga item yang kembali dari Urungkan dibuat
  /// segar, bukan memakai state Dismissible lama yang sudah
  /// terbuang (state itu tetap menyembunyikan item walau daftar
  /// dibangun ulang).
  int _bookmarkEpoch = 0;
  Brightness? _tabCacheBrightness;
  final searchController = TextEditingController();
  List<Map<String, dynamic>> searchResults = [];
  bool searching = false;

  /// True saat Beranda sedang di-scroll atau banner sudah keluar
  /// layar: animasi Lottie banner berhenti agar scroll tidak
  /// berebut frame dengan 1.346 path animasi masjid. Hanya
  /// banner yang mendengarkan, bukan seluruh Beranda.
  final _bannerPaused = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appearance != widget.appearance ||
        oldWidget.seasonal != widget.seasonal ||
        oldWidget.todaySeasonal != widget.todaySeasonal) {
      _tabCache.clear();
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    _bannerPaused.dispose();
    super.dispose();
  }

  Future<void> runSearch(String value) async {
    final query = value.trim();
    if (query.isEmpty) {
      setState(() => searchResults = []);
      return;
    }
    setState(() => searching = true);
    try {
      final local = widget.repository.searchLocal(query);
      final results = local.isNotEmpty
          ? local
          : await widget.repository.api.search(query);
      if (mounted) setState(() => searchResults = results);
    } catch (error, stack) {
      final detail = DiagnosticLog.record(error, stack, context: 'home.search');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Pencarian tidak tersedia.'),
            action: SnackBarAction(
              label: 'Lihat',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DiagnosticsScreen()),
              ),
            ),
          ),
        );
        developer.log(detail, name: 'QuranX.search');
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    drawer: Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    child: Icon(
                      Icons.mosque_outlined,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'QuranX',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Xbibz Official Technology ID',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  SeasonalDecorations(state: widget.seasonal, size: 36),
                ],
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.search,
              label: 'Cari Surah / Juz',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SearchScreen(
                    repository: widget.repository,
                    network: widget.network,
                  ),
                ),
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.download_outlined,
              label: 'Unduhan Quran & Audio',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DownloadsScreen(
                    repository: widget.repository,
                    audio: widget.audio,
                    downloads: widget.downloads,
                  ),
                ),
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.notifications_active_outlined,
              label: 'Jadwal Sholat & Pengingat',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PrayerSettingsScreen(repository: widget.repository),
                ),
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.radio_button_checked_outlined,
              label: 'Tasbih Digital',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TasbihScreen(
                    preferences: widget.repository.store.preferences,
                  ),
                ),
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.cloud_outlined,
              label: 'Cuaca & Gempa BMKG',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      WeatherQuakeScreen(repository: widget.repository),
                ),
              ),
            ),
            _drawerItem(
              context,
              icon: Icons.volunteer_activism_outlined,
              label: 'Donasi',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DonateScreen()),
              ),
            ),
            const Divider(height: 24),
            _drawerItem(
              context,
              icon: Icons.settings_outlined,
              label: 'Pengaturan',
              onTap: () => _selectTab(3),
            ),
            _drawerItem(
              context,
              icon: Icons.bug_report_outlined,
              label: 'Log kesalahan',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DiagnosticsScreen()),
              ),
            ),
          ],
        ),
      ),
    ),
    appBar: AppBar(
      leading: Builder(
        builder: (context) => IconButton(
          tooltip: 'Buka menu',
          onPressed: () => Scaffold.of(context).openDrawer(),
          icon: const Icon(Icons.menu),
        ),
      ),
      title: const Text(
        'QuranX',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        IconButton(
          tooltip: 'Cari',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SearchScreen(
                repository: widget.repository,
                network: widget.network,
              ),
            ),
          ),
          icon: const Icon(Icons.search),
        ),
      ],
    ),
    body: Column(
      children: [
        ListenableBuilder(
          listenable: widget.network,
          builder: (context, child) => AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: widget.network.online
                ? const SizedBox(width: double.infinity)
                : Container(
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.errorContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: const Text('Offline. Data terunduh saja.'),
                  ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Stack(
                children: [
                  for (var i = 0; i < 4; i++)
                    if (_visitedTabs.contains(i))
                      Positioned.fill(
                        child: Visibility(
                          visible: tab == i,
                          maintainState: true,
                          child: TickerMode(
                            enabled: tab == i,
                            child: IgnorePointer(
                              ignoring: tab != i,
                              child: ExcludeSemantics(
                                excluding: tab != i,
                                child: _tabContent(context, i),
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: _selectTab,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Beranda',
        ),
        NavigationDestination(
          icon: Icon(Icons.menu_book_outlined),
          selectedIcon: Icon(Icons.menu_book),
          label: 'Quran',
        ),
        NavigationDestination(
          icon: Icon(Icons.bookmark_outline),
          selectedIcon: Icon(Icons.bookmark),
          label: 'Bookmark',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Pengaturan',
        ),
      ],
    ),
  );

  void _selectTab(int value) => setState(() {
    _previousTab = tab;
    tab = value;
    _visitedTabs.add(value);
  });

  /// Isi tab dengan fade+geser halus saat tab menjadi aktif.
  /// Child diteruskan sebagai child TweenAnimationBuilder agar
  /// tidak dibangun ulang tiap frame animasi.
  Widget _tabContent(BuildContext context, int i) {
    // Warna tab cache ditangkap dari tema saat dibangun; terang/
    // gelap sistem berubah harus membuang cache agar tidak basi.
    final brightness = Theme.of(context).brightness;
    if (_tabCacheBrightness != brightness) {
      _tabCacheBrightness = brightness;
      _tabCache.clear();
    }
    // Beranda dan Bookmark tidak di-cache: isinya berubah dari
    // aksi user (pencarian/terakhir dibaca; geser hapus bookmark
    // dan Urungkan). Widget cache yang identik dilewati Flutter,
    // jadi setState setelah Urungkan tidak membangun ulang daftar
    // dan Dismissible yang sudah terbuang tetap hilang (bug
    // 1.8.15-1.8.18: tap Urungkan tidak mengembalikan bookmark).
    // Tab lain memakai widget identik dari cache.
    final content = switch (i) {
      0 => _homeTab(context),
      2 => _bookmarksTab(context),
      _ => _tabCache.putIfAbsent(
        i,
        () => i == 1 ? _quranTab(context) : _settingsTab(context),
      ),
    };
    if (tab != i) return content;
    return TweenAnimationBuilder<double>(
      key: ValueKey('tab-fade-$i'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: content,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          // Geser dari arah tab asal: ke kanan masuk dari kanan,
          // ke kiri masuk dari kiri, plus naik sedikit.
          offset: Offset(
            (i - _previousTab).sign * (1 - value) * 18,
            (1 - value) * 8,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _drawerItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      leading: Icon(icon),
      title: Text(label),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
  }

  Widget _homeTab(BuildContext context) {
    final last = widget.repository.store.lastRead();
    final savedCity = readSavedPrayerCity(widget.repository.store.preferences);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // Banner berhenti beranimasi saat scroll aktif dan selama
        // banner di luar layar; jalan lagi saat scroll berhenti
        // dan banner terlihat. Nilai hanya diubah saat berganti
        // agar tidak ada rebuild per frame scroll.
        final offscreen = notification.metrics.pixels > 300;
        final paused = switch (notification) {
          ScrollStartNotification() || ScrollUpdateNotification() => true,
          ScrollEndNotification() => offscreen,
          _ => _bannerPaused.value,
        };
        if (paused != _bannerPaused.value) _bannerPaused.value = paused;
        return false;
      },
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Entrance(
            child: ValueListenableBuilder<bool>(
              valueListenable: _bannerPaused,
              builder: (context, paused, _) => _MosqueBanner(
                active: tab == 0 && !paused,
                seasonal: widget.seasonal,
                preferences: widget.repository.store.preferences,
                savedCityName: savedCity?.name,
                onOpenPrayer: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        PrayerSettingsScreen(repository: widget.repository),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (last != null)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.play_arrow)),
                title: Text('Lanjutkan Surah ${last['surah']}'),
                subtitle: Text('Ayat ${last['ayah']}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openSurah(
                  context,
                  last['surah'] as int,
                  last['ayah'] as int,
                ),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: searchController,
            onSubmitted: runSearch,
            decoration: InputDecoration(
              hintText: 'Cari ayat lokal atau online',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: WavyCircularProgress(size: 18),
                    )
                  : IconButton(
                      onPressed: () => runSearch(searchController.text),
                      icon: const Icon(Icons.arrow_forward),
                    ),
            ),
          ),
          if (searchResults.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...searchResults
                .take(8)
                .map(
                  (result) => Card(
                    child: ListTile(
                      title: Text(
                        result['title'] as String? ??
                            'QS. ${result['surahNumber']}:${result['ayahNumber']}',
                      ),
                      subtitle: Text(
                        result['subtitle'] as String? ??
                            result['translationId'] as String? ??
                            '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _openSurah(
                        context,
                        result['surahNumber'] as int,
                        result['ayahNumber'] as int,
                      ),
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: Icon(
                  Icons.radio_button_checked_outlined,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
              title: const Text('Tasbih Digital'),
              subtitle: const Text('Dzikir dengan 3 tampilan'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TasbihScreen(
                    preferences: widget.repository.store.preferences,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('Surah pilihan', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          ...surahCatalog
              .take(5)
              .map((surah) => _surahTile(context, surah, entrance: true)),
        ],
      ),
    );
  }

  Widget _quranTab(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.all(12),
    scrollCacheExtent: const ScrollCacheExtent.pixels(400),
    itemCount: surahCatalog.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Text(
            '114 Surah',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        );
      }
      return _surahTile(context, surahCatalog[index - 1], entrance: index <= 8);
    },
  );

  Widget _surahTile(
    BuildContext context,
    SurahSummary summary, {
    bool entrance = false,
  }) => _Entrance(
    enabled: entrance,
    index: summary.number % 7,
    child: Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
          child: Text('${summary.number}'),
        ),
        title: Text(
          summary.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${surahRevelationTypes[summary.number - 1]} • '
          '${summary.ayahCount} ayat',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              surahArabicNames[summary.number - 1],
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: arabicFontFamily,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: () => _openSurah(context, summary.number, 1),
      ),
    ),
  );

  Widget _bookmarkDeleteBackground(BuildContext context, Alignment alignment) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: alignment,
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(Icons.delete_outline, color: scheme.onError),
    );
  }

  Widget _bookmarksTab(BuildContext context) {
    final values = widget.repository.store.bookmarks();
    if (values.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bookmark_border,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'Belum ada bookmark.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Bookmark',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        ...values.map((key) {
          final parts = key.split(':');
          // Geser kanan/kiri = hapus bookmark, dengan latar
          // merah + ikon hapus dan Urungkan agar tidak hilang
          // tanpa sengaja.
          return Dismissible(
            key: ValueKey('bookmark-$key-$_bookmarkEpoch'),
            direction: DismissDirection.horizontal,
            background: _bookmarkDeleteBackground(
              context,
              Alignment.centerLeft,
            ),
            secondaryBackground: _bookmarkDeleteBackground(
              context,
              Alignment.centerRight,
            ),
            onDismissed: (_) async {
              final messenger = ScaffoldMessenger.of(context);
              final store = widget.repository.store;
              final updated = store.bookmarks()..remove(key);
              await store.setBookmarks(updated);
              if (!mounted) return;
              setState(() => _bookmarkEpoch++);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      'Bookmark QS. ${parts[0]}:${parts[1]} dihapus',
                    ),
                    action: SnackBarAction(
                      label: 'Urungkan',
                      onPressed: () async {
                        final restored = store.bookmarks()..add(key);
                        await store.setBookmarks(restored);
                        if (mounted) {
                          setState(() => _bookmarkEpoch++);
                        }
                      },
                    ),
                  ),
                );
            },
            child: ListTile(
              leading: const Icon(Icons.bookmark),
              title: Text('QS. ${parts[0]}:${parts[1]}'),
              onTap: () =>
                  _openSurah(context, int.parse(parts[0]), int.parse(parts[1])),
            ),
          );
        }),
      ],
    );
  }

  Widget _settingsTab(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Pengaturan', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      AppearanceSettingsCard(
        appearance: widget.appearance,
        todaySeasonal: widget.todaySeasonal,
        onChanged: widget.onAppearanceChanged,
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Unduh Quran / Audio'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DownloadsScreen(
                repository: widget.repository,
                audio: widget.audio,
                downloads: widget.downloads,
              ),
            ),
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Penyimpanan'),
          subtitle: const Text('Cache dan media terunduh'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StorageScreen(
                repository: widget.repository,
                downloads: widget.downloads,
              ),
            ),
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.bug_report_outlined),
          title: const Text('Log kesalahan dan crash'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DiagnosticsScreen()),
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.volunteer_activism_outlined),
          title: const Text('Donasi'),
          subtitle: const Text('Sociabuzz'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DonateScreen()),
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('Tentang QuranX'),
          subtitle: const Text('Xbibz Official Technology ID'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AboutScreen(repository: widget.repository),
            ),
          ),
        ),
      ),
    ],
  );

  Future<void> _openSurah(BuildContext context, int number, int ayah) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderScreen(
          repository: widget.repository,
          number: number,
          initialAyah: ayah,
          appearance: widget.appearance,
          audio: widget.audio,
        ),
      ),
    );
    _tabCache.remove(2);
    if (mounted) setState(() {});
  }
}

/// Animasi masuk ringan untuk kartu/baris list: fade + naik
/// sedikit, hanya opacity/transform, sekali jalan. Hormati
/// reduce-motion. Dipakai agar tidak ada elemen yang muncul
/// sekejap/kaku.
class _Entrance extends StatelessWidget {
  const _Entrance({required this.child, this.index = 0, this.enabled = true});
  final Widget child;

  /// Mati untuk item list jauh di bawah: menganimasikan tiap item
  /// yang baru dibangun saat scroll hanya menambah layer
  /// compositing dan bikin scroll berat.
  final bool enabled;

  /// Urutan dalam daftar: jeda bertingkat kecil, dibatasi agar
  /// item jauh di bawah tidak menunggu lama.
  final int index;

  @override
  Widget build(BuildContext context) {
    if (!enabled || MediaQuery.disableAnimationsOf(context)) return child;
    final delay = (index.clamp(0, 6)) * 0.06;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Interval(delay, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 10),
          child: child,
        ),
      ),
    );
  }
}

/// Banner atas beranda: sapaan di area teks sendiri, animasi Lottie
/// masjid dari file user sebagai ilustrasi di bawahnya, lalu pintasan
/// jadwal sholat. Tidak ada teks yang ditumpuk di atas animasi.
class _MosqueBanner extends StatefulWidget {
  const _MosqueBanner({
    this.onOpenPrayer,
    this.savedCityName,
    this.active = true,
    this.seasonal = SeasonalState.none,
    this.preferences,
  });

  /// Null = banner hanya menampilkan lokasi, tanpa tombol aksi
  /// (layar Jadwal Sholat/Tentang tidak butuh tombol duplikat/mati).
  final VoidCallback? onOpenPrayer;
  final String? savedCityName;

  /// False saat tab lain aktif: animasi Lottie berhenti total.
  final bool active;

  /// Dekorasi musiman terintegrasi di banner (topi Natal, bulan
  /// sabit Ramadan, ketupat Lebaran, kubah Jumat), tanpa kartu
  /// teks tambahan.
  final SeasonalState seasonal;

  /// Bila ada, banner menampilkan tanggal lengkap hari ini
  /// (hari, pasaran, Masehi, Hijriah, catatan libur).
  final SharedPreferences? preferences;

  @override
  State<_MosqueBanner> createState() => _MosqueBannerState();
}

class _MosqueBannerState extends State<_MosqueBanner>
    with WidgetsBindingObserver {
  bool _animate = true;

  /// Banner di luar layar (sudah di-scroll lewat di Beranda,
  /// Jadwal, atau Tentang) tidak beranimasi sama sekali.
  bool _onScreen = true;
  ScrollPosition? _scrollPosition;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scrollPosition) {
      _scrollPosition?.removeListener(_checkVisibility);
      _scrollPosition = position;
      _scrollPosition?.addListener(_checkVisibility);
    }
  }

  void _checkVisibility() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final visible = top + box.size.height > 0 && top < viewportHeight;
    if (visible != _onScreen) {
      setState(() => _onScreen = visible);
    }
  }

  @override
  void dispose() {
    _scrollPosition?.removeListener(_checkVisibility);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final animate = state == AppLifecycleState.resumed && widget.active;
    if (animate != _animate && mounted) {
      setState(() => _animate = animate);
    }
  }

  @override
  void didUpdateWidget(_MosqueBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _animate = widget.active;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Jadwal Sholat',
                        style: textTheme.titleLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SeasonalDecorations(state: widget.seasonal, size: 44),
                  ],
                ),
                if (widget.preferences != null)
                  TodayDateLine(
                    preferences: widget.preferences,
                    color: scheme.onPrimaryContainer,
                  ),
              ],
            ),
          ),
          // Ilustrasi dibatasi tingginya dan diisolasi repaint-nya agar
          // animasi tidak menggambar ulang seluruh layar. File user
          // ini kompleks (1.346 path, 8.467 titik, hanya 16 properti
          // yang benar-benar beranimasi), jadi render-nya yang
          // diringankan: tinggi 100 dan 18 fps cukup untuk gerakan
          // masjid/bintang yang lambat, jauh lebih sedikit path yang
          // dirasterisasi per detik dibanding 112/24 fps, dan
          // berhenti total saat scroll/tab lain/background.
          RepaintBoundary(
            child: SizedBox(
              height: 100,
              child: Lottie.asset(
                'assets/lottie/mosque_animation.json',
                fit: BoxFit.contain,
                alignment: Alignment.bottomCenter,
                repeat: true,
                animate: _animate && widget.active && _onScreen,
                frameRate: const FrameRate(18),
                renderCache: RenderCache.drawingCommands,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
          if (widget.onOpenPrayer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: FilledButton.tonalIcon(
                onPressed: widget.onOpenPrayer,
                icon: const Icon(Icons.mosque_outlined),
                label: Text(
                  widget.savedCityName == null
                      ? 'Atur jadwal sholat'
                      : 'Jadwal • ${widget.savedCityName}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// Lembar update: changelog Markdown rapi, unduhan APK sesuai ABI
/// perangkat dengan persentase nyata, resume bila terjeda, dan state
/// siap-pasang tanpa unduh ulang.
class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({required this.update, required this.preferences});
  final AppUpdate update;
  final SharedPreferences preferences;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  late final UpdateDownloader _downloader;
  UpdateAsset? _asset;
  String _abiLabel = '';
  UpdateDownloadState? _state;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _downloader = UpdateDownloader(preferences: widget.preferences);
    _prepare();
  }

  @override
  void dispose() {
    _downloader.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    var abis = const <String>[];
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      abis = info.supportedAbis;
    } catch (_) {
      abis = const [];
    }
    final asset = selectUpdateAsset(widget.update.assets, abis);
    if (!mounted) return;
    setState(() {
      _asset = asset;
      _abiLabel = abis.isEmpty ? 'universal' : abis.first;
    });
    if (asset != null) {
      final state = await _downloader.currentState(widget.update, asset);
      if (mounted) setState(() => _state = state);
    }
  }

  Future<void> _downloadOrInstall() async {
    final asset = _asset;
    if (asset == null || _busy) return;
    final state = _state;
    if (state?.phase == UpdatePhase.readyToInstall && state?.filePath != null) {
      await _install(state!.filePath!);
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await _downloader.download(
        widget.update,
        asset,
        onProgress: (value) {
          if (mounted) setState(() => _state = value);
        },
      );
      if (!mounted) return;
      setState(() => _state = result);
      if (result.phase == UpdatePhase.readyToInstall &&
          result.filePath != null) {
        await _install(result.filePath!);
      }
    } catch (error, stack) {
      DiagnosticLog.record(error, stack, context: 'update.download');
      if (mounted) {
        setState(
          () => _state = UpdateDownloadState(
            phase: UpdatePhase.failed,
            downloaded: _state?.downloaded ?? 0,
            total: asset.size,
            error: 'Unduhan gagal. Ketuk Lanjutkan untuk meneruskan.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install(String path) async {
    final status = await _downloader.install(path);
    if (!mounted || status == 'started') return;
    final message = switch (status) {
      'permission' =>
        'Izinkan QuranX memasang aplikasi di pengaturan yang terbuka, '
            'lalu kembali dan ketuk Pasang lagi.',
      'not_found' =>
        'Berkas update tidak ditemukan. Ketuk Update untuk mengunduh ulang.',
      'no_installer' =>
        'Tidak ada aplikasi installer di perangkat ini. '
            'Unduh APK dari halaman Release GitHub lalu pasang manual.',
      _ =>
        'Installer tidak dapat dibuka. Coba ketuk Pasang lagi; bila tetap '
            'gagal, unduh ulang update-nya.',
    };
    if (status == 'not_found') {
      setState(
        () => _state = UpdateDownloadState(
          phase: UpdatePhase.available,
          downloaded: 0,
          total: _asset?.size ?? 0,
        ),
      );
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String get _buttonLabel {
    final state = _state;
    if (state == null) return 'Update';
    return switch (state.phase) {
      UpdatePhase.readyToInstall => 'Pasang update',
      UpdatePhase.downloading => 'Mengunduh ${state.percent}%',
      UpdatePhase.failed =>
        state.downloaded > 0 ? 'Lanjutkan unduhan' : 'Coba lagi',
      UpdatePhase.available =>
        state.downloaded > 0
            ? 'Lanjutkan unduhan (${state.percent}%)'
            : 'Update',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = _state;
    final notes = widget.update.notes.isEmpty
        ? 'Tidak ada catatan rilis.'
        : widget.update.notes;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Update QuranX ${widget.update.version}',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _asset == null
                  ? 'Paket untuk perangkat ini belum tersedia.'
                  : '${_asset!.name} • $_abiLabel'
                        // Ukuran sebenarnya: dari aset, atau total
                        // unduhan yang sedang berjalan. Tidak pernah
                        // menampilkan 0.0 MB.
                        '${(_asset!.size > 0 ? _asset!.size : (state?.total ?? 0)) > 0 ? ' • ${((_asset!.size > 0 ? _asset!.size : state!.total) / 1048576).toStringAsFixed(1)} MB' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: Markdown(
                data: notes,
                shrinkWrap: true,
                selectable: true,
                onTapLink: (text, href, title) {
                  if (href != null) {
                    launchUrl(
                      Uri.parse(href),
                      mode: LaunchMode.externalApplication,
                    );
                  }
                },
              ),
            ),
            if (state != null &&
                (state.phase == UpdatePhase.downloading ||
                    state.downloaded > 0)) ...[
              const SizedBox(height: 16),
              WavyLinearProgress(value: state.progress),
              const SizedBox(height: 6),
              Text(
                state.phase == UpdatePhase.readyToInstall
                    ? 'Unduhan selesai. Siap dipasang.'
                    : '${state.percent}% • '
                          '${(state.downloaded / 1048576).toStringAsFixed(1)}'
                          ' / ${(state.total / 1048576).toStringAsFixed(1)} MB',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (state?.error != null) ...[
              const SizedBox(height: 8),
              Text(
                state!.error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, 'later'),
                    child: const Text('Nanti'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _busy || _asset == null
                        ? null
                        : _downloadOrInstall,
                    icon: Icon(
                      state?.phase == UpdatePhase.readyToInstall
                          ? Icons.install_mobile_outlined
                          : Icons.download_outlined,
                    ),
                    label: Text(_buttonLabel),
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
