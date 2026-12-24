part of '../main.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
    unawaited(_checkForUpdate());
    _updateTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(_checkForUpdate()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _checkForUpdate() async {
    final update = await _updateChecker.check();
    if (update == null || !mounted || _updateDialogOpen) return;
    _updateDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.system_update_outlined),
          title: Text('Update QuranX ${update.version} tersedia'),
          content: Text(
            update.notes.isEmpty
                ? 'Versi baru sudah rilis. Unduh dari halaman release '
                      'GitHub untuk memperbarui aplikasi.'
                : update.notes.length > 500
                ? '${update.notes.substring(0, 500)}…'
                : update.notes,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Nanti'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(context);
                await launchUrl(
                  Uri.parse(update.releaseUrl),
                  mode: LaunchMode.externalApplication,
                );
              },
              icon: const Icon(Icons.download_outlined),
              label: const Text('Unduh update'),
            ),
          ],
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
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
            ),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                'QuranX',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('Search Surah / Juz'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SearchScreen(
                    repository: widget.repository,
                    network: widget.network,
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Unduhan Quran & Audio'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DownloadsScreen(
                    repository: widget.repository,
                    audio: widget.audio,
                    downloads: widget.downloads,
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Jadwal Sholat & Pengingat'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PrayerSettingsScreen(repository: widget.repository),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Cuaca & Gempa BMKG'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      WeatherQuakeScreen(repository: widget.repository),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.volunteer_activism_outlined),
            title: const Text('Donate'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DonateScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Settings'),
            onTap: () {
              Navigator.pop(context);
              setState(() => tab = 3);
            },
          ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Log kesalahan'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DiagnosticsScreen()),
              );
            },
          ),
        ],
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
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.015),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey<int>(tab),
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
            labelText: 'Cari ayat lokal atau online',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: searching
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(strokeWidth: 2),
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

  Widget _quranTab(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(8, 8, 8, 14),
        child: Text(
          '114 Surah',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
      ),
      ...surahCatalog.map((surah) => _surahTile(context, surah)),
    ],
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
          subtitle: const Text(
            'Pilih surah dan jenis data yang ingin disimpan offline.',
          ),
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
          leading: const Icon(Icons.offline_bolt),
          title: const Text('Offline-first'),
          subtitle: const Text(
            'Surah dan audio yang sudah diunduh tetap tersedia tanpa internet.',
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
          subtitle: const Text(
            'Lihat dan salin full error beserta stack trace.',
          ),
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
          subtitle: const Text(
            'Dukung pengembangan lewat Sociabuzz, di dalam aplikasi.',
          ),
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
          subtitle: const Text(
            'Xbibz Official Technology ID • profil GitHub real-time',
          ),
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

/// Banner atas beranda: animasi Lottie masjid dari file user, di atas
/// gradasi Material You, dengan sapaan dan pintasan jadwal sholat.
class _MosqueBanner extends StatelessWidget {
  const _MosqueBanner({required this.onOpenPrayer, this.savedCityName});

  final VoidCallback onOpenPrayer;
  final String? savedCityName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final bannerHeight = (width * 0.52).clamp(190.0, 300.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Container(
        height: bannerHeight,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primaryContainer, scheme.tertiaryContainer],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Lottie.asset(
              'assets/lottie/mosque_animation.json',
              fit: BoxFit.cover,
              alignment: Alignment.bottomCenter,
              repeat: true,
              errorBuilder: (context, error, stack) => const SizedBox.shrink(),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assalamu’alaikum',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Lanjutkan tilawah\ndengan tenang.',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onOpenPrayer,
                      icon: const Icon(Icons.mosque_outlined),
                      label: Text(
                        savedCityName == null
                            ? 'Atur jadwal sholat'
                            : 'Jadwal • $savedCityName',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
