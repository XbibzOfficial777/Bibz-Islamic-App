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

class BibzApp extends StatefulWidget {
  const BibzApp({super.key, required this.repository, this.downloads});
  final QuranRepository repository;
  final BackgroundDownloadCoordinator? downloads;

  @override
  State<BibzApp> createState() => _BibzAppState();
}

class _BibzAppState extends State<BibzApp> {
  late QuranXAppearance appearance;
  late final AudioController audio;
  late final NetworkMonitor network;
  late final BackgroundDownloadCoordinator downloads;
  late final bool ownsDownloads;

  @override
  void initState() {
    super.initState();
    appearance = widget.repository.store.appearance();
    audio = AudioController();
    network = NetworkMonitor();
    ownsDownloads = widget.downloads == null;
    downloads =
        widget.downloads ?? BackgroundDownloadCoordinator(widget.repository);
  }

  @override
  void dispose() {
    audio.dispose();
    network.dispose();
    if (ownsDownloads) downloads.dispose();
    super.dispose();
  }

  Future<void> setAppearance(QuranXAppearance value) async {
    await widget.repository.store.saveAppearance(value);
    if (mounted) setState(() => appearance = value);
  }

  ThemeData _theme(ColorScheme? dynamicScheme, Brightness brightness) {
    final scheme = appearance.useDynamicColor && dynamicScheme != null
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
      visualDensity: VisualDensity.adaptivePlatformDensity,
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
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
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
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 16,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DynamicColorBuilder(
    builder: (lightDynamic, darkDynamic) => MaterialApp(
      title: 'QuranX',
      debugShowCheckedModeBanner: false,
      themeMode: appearance.themeMode,
      theme: _theme(lightDynamic, Brightness.light),
      darkTheme: _theme(darkDynamic, Brightness.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(appearance.textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: HomeScreen(
        repository: widget.repository,
        appearance: appearance,
        onAppearanceChanged: setAppearance,
        audio: audio,
        network: network,
        downloads: downloads,
      ),
    ),
  );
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
  });
  final QuranRepository repository;
  final QuranXAppearance appearance;
  final Future<void> Function(QuranXAppearance) onAppearanceChanged;
  final AudioController audio;
  final NetworkMonitor network;
  final BackgroundDownloadCoordinator downloads;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final UpdateChecker _updateChecker = UpdateChecker();
  Timer? _updateTimer;
  bool _updateDialogOpen = false;
  int tab = 0;
  final searchController = TextEditingController();
  List<Map<String, dynamic>> searchResults = [];
  bool searching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Trigger update sinkron: cek saat app terbuka, berkala tiap
    // 15 menit, dan setiap kembali ke foreground — tanpa perlu
    // tutup-buka aplikasi.
    unawaited(_cleanupDownloadedUpdates());
    unawaited(_checkForUpdate());
    _updateTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(_checkForUpdate()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Setelah kembali dari installer, APK yang versinya sudah
      // terpasang dibersihkan agar tidak memenuhi memori.
      unawaited(_cleanupDownloadedUpdates());
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _cleanupDownloadedUpdates() async {
    try {
      await UpdateDownloader(
        preferences: widget.repository.store.preferences,
      ).cleanupInstalledUpdates();
    } catch (_) {
      // Cleanup tidak boleh mengganggu app.
    }
  }

  Future<void> _checkForUpdate() async {
    final update = await _updateChecker.check();
    if (update == null || !mounted || _updateDialogOpen) return;
    _updateDialogOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => _UpdateSheet(
          update: update,
          preferences: widget.repository.store.preferences,
        ),
      );
    } finally {
      _updateDialogOpen = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    _updateChecker.dispose();
    searchController.dispose();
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
            content: const Text(
              'Pencarian tidak tersedia. Detail tersimpan di Log kesalahan.',
            ),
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
              label: 'Donate',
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
              onTap: () => setState(() => tab = 3),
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
          tooltip: 'Search',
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
          builder: (context, child) => widget.network.online
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  color: Theme.of(context).colorScheme.errorContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: const Text(
                    'Offline mode: hanya data dan audio yang sudah diunduh yang tersedia.',
                  ),
                ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: IndexedStack(
                index: tab,
                children: [
                  _homeTab(context),
                  _quranTab(context),
                  _bookmarksTab(context),
                  _settingsTab(context),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (value) => setState(() => tab = value),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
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
          label: 'Settings',
        ),
      ],
    ),
  );

  Widget _drawerItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      leading: Icon(icon),
      title: Text(label, style: Theme.of(context).textTheme.titleSmall),
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
    );
  }

  Widget _homeTab(BuildContext context) {
    final last = widget.repository.store.lastRead();
    final savedCity = readSavedPrayerCity(widget.repository.store.preferences);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _MosqueBanner(
          savedCityName: savedCity?.name,
          onOpenPrayer: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  PrayerSettingsScreen(repository: widget.repository),
            ),
          ),
        ),
        const SizedBox(height: 18),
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
        const SizedBox(height: 18),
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
                      'QS. ${result['surahNumber']}:${result['ayahNumber']}',
                    ),
                    subtitle: Text(result['translationId'] as String? ?? ''),
                    onTap: () => _openSurah(
                      context,
                      result['surahNumber'] as int,
                      result['ayahNumber'] as int,
                    ),
                  ),
                ),
              ),
        ],
        const SizedBox(height: 24),
        const Text(
          'Surah pilihan',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        ...surahCatalog.take(5).map((surah) => _surahTile(context, surah)),
      ],
    );
  }

  Widget _quranTab(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.all(12),
    itemCount: surahCatalog.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return const Padding(
          padding: EdgeInsets.fromLTRB(8, 8, 8, 14),
          child: Text(
            '114 Surah',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        );
      }
      return _surahTile(context, surahCatalog[index - 1]);
    },
  );

  Widget _surahTile(BuildContext context, SurahSummary summary) => Card(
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
      subtitle: Text('${summary.ayahCount} ayat'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openSurah(context, summary.number, 1),
    ),
  );

  Widget _bookmarksTab(BuildContext context) {
    final values = widget.repository.store.bookmarks();
    if (values.isEmpty) return const Center(child: Text('Belum ada bookmark.'));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text(
            'Bookmark',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ),
        ...values.map((key) {
          final parts = key.split(':');
          return ListTile(
            leading: const Icon(Icons.bookmark),
            title: Text('QS. ${parts[0]}:${parts[1]}'),
            onTap: () =>
                _openSurah(context, int.parse(parts[0]), int.parse(parts[1])),
          );
        }),
      ],
    );
  }

  Widget _settingsTab(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        'Pengaturan',
        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 16),
      AppearanceSettingsCard(
        appearance: widget.appearance,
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
          subtitle: Text(
            '${widget.repository.store.bookmarks().length} bookmark tersimpan lokal.',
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
          title: const Text('Donate'),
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
    if (mounted) setState(() {});
  }
}

/// Banner atas beranda: sapaan di area teks sendiri, animasi Lottie
/// masjid dari file user sebagai ilustrasi di bawahnya, lalu pintasan
/// jadwal sholat. Tidak ada teks yang ditumpuk di atas animasi.
class _MosqueBanner extends StatefulWidget {
  const _MosqueBanner({required this.onOpenPrayer, this.savedCityName});

  final VoidCallback onOpenPrayer;
  final String? savedCityName;

  @override
  State<_MosqueBanner> createState() => _MosqueBannerState();
}

class _MosqueBannerState extends State<_MosqueBanner>
    with WidgetsBindingObserver {
  bool _animate = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final animate = state == AppLifecycleState.resumed;
    if (animate != _animate && mounted) {
      setState(() => _animate = animate);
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
                Text(
                  'Jadwal Sholat',
                  style: textTheme.titleLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          // Ilustrasi dibatasi tingginya dan diisolasi repaint-nya agar
          // animasi tidak menggambar ulang seluruh layar.
          RepaintBoundary(
            child: SizedBox(
              height: 112,
              child: Lottie.asset(
                'assets/lottie/mosque_animation.json',
                fit: BoxFit.contain,
                alignment: Alignment.bottomCenter,
                repeat: true,
                animate: _animate,
                frameRate: const FrameRate(24),
                renderCache: RenderCache.drawingCommands,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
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
          ),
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
                  : '${_asset!.name} • $_abiLabel • '
                        '${(_asset!.size / 1048576).toStringAsFixed(1)} MB',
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
                    onPressed: _busy ? null : () => Navigator.pop(context),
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
