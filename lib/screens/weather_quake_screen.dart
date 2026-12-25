part of '../main.dart';

class WeatherQuakeScreen extends StatefulWidget {
  const WeatherQuakeScreen({super.key, required this.repository});

  final QuranRepository repository;

  @override
  State<WeatherQuakeScreen> createState() => _WeatherQuakeScreenState();
}

class _WeatherQuakeScreenState extends State<WeatherQuakeScreen> {
  late final WeatherQuakeService service;
  WeatherInfo? weather;
  EarthquakeInfo? latestQuake;
  List<EarthquakeInfo> recentQuakes = const [];
  String? weatherError;
  String? quakeError;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    service = WeatherQuakeService(widget.repository.store.preferences);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      weatherError = null;
      quakeError = null;
    });
    await Future.wait([
      () async {
        try {
          weather = await service.fetchWeather();
        } catch (value, stack) {
          DiagnosticLog.record(value, stack, context: 'weather.fetch');
          weatherError = friendlyErrorMessage(value);
        }
      }(),
      () async {
        try {
          final result = await service.fetchEarthquakes();
          latestQuake = result.latest;
          recentQuakes = result.recent;
        } catch (value, stack) {
          DiagnosticLog.record(value, stack, context: 'quake.fetch');
          quakeError = friendlyErrorMessage(value);
        }
      }(),
    ]);
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cuaca & Gempa'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh),
            onPressed: loading ? null : _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (loading && weather == null && latestQuake == null)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: WavyCircularProgress()),
                  ),
                _weatherCard(context, scheme),
                const SizedBox(height: 16),
                _quakeCard(context, scheme),
                if (recentQuakes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Gempa M5+ terkini (BMKG)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: recentQuakes
                          .map(
                            (quake) => ListTile(
                              leading: CircleAvatar(
                                backgroundColor: scheme.errorContainer,
                                child: Text(
                                  quake.magnitude,
                                  style: TextStyle(
                                    color: scheme.onErrorContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              title: Text(quake.region),
                              subtitle: Text(
                                '${quake.dateText} ${quake.timeText} • '
                                'Kedalaman ${quake.depth} • ${quake.potential}',
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Sumber: Open-Meteo (cuaca), animasi Meteocons '
                  '(MIT, Bas Milius), dan data terbuka BMKG '
                  '(gempa). Info gempa adalah kejadian terkini yang '
                  'sudah terjadi, bukan prediksi.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _weatherCard(BuildContext context, ColorScheme scheme) {
    final value = weather;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Text(
                  'Cuaca sekarang',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (weatherError != null)
              _errorRow(weatherError!)
            else if (value == null)
              const WavyLinearProgress()
            else ...[
              Row(
                children: [
                  WeatherAnimation(
                    code: value.weatherCode,
                    isDay: value.isDay,
                    windSpeed: value.windSpeed,
                    size: 72,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${value.temperature.toStringAsFixed(1)}°C • '
                          '${value.condition}',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        Text(
                          value.fromNetwork
                              ? '${value.placeLabel} '
                                    '(perkiraan dari jaringan internet, '
                                    'GPS nonaktif)'
                              : value.placeLabel,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.water_drop_outlined, size: 18),
                    label: Text('Kelembapan ${value.humidity}%'),
                  ),
                  Chip(
                    avatar: const Icon(Icons.air_outlined, size: 18),
                    label: Text(
                      'Angin ${value.windSpeed.toStringAsFixed(1)} km/j',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Perkiraan 5 hari',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: value.daily
                      .map(
                        (day) => Container(
                          width: 104,
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: 0.55,
                            ),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              Text(
                                day.date.substring(5),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              WeatherAnimation(code: day.code, size: 40),
                              const SizedBox(height: 8),
                              Text(
                                weatherConditionLabel(day.code),
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Text(
                                '${day.min.toStringAsFixed(0)}–'
                                '${day.max.toStringAsFixed(0)}°C',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _quakeCard(BuildContext context, ColorScheme scheme) {
    final value = latestQuake;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.monitor_heart_outlined, color: scheme.error),
                const SizedBox(width: 12),
                Text(
                  'Gempa terkini BMKG',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (quakeError != null)
              _errorRow(quakeError!)
            else if (value == null)
              const WavyLinearProgress()
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: scheme.errorContainer,
                    child: Text(
                      'M${value.magnitude}',
                      style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          value.region,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('${value.dateText} • ${value.timeText}'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.arrow_downward, size: 18),
                    label: Text('Kedalaman ${value.depth}'),
                  ),
                  Chip(
                    avatar: const Icon(Icons.place_outlined, size: 18),
                    label: Text(value.coordinates),
                  ),
                  if (value.felt.isNotEmpty)
                    Chip(
                      avatar: const Icon(Icons.vibration_outlined, size: 18),
                      label: Text('Dirasakan: ${value.felt}'),
                    ),
                ],
              ),
              if (value.potential.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.waves_outlined, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(value.potential)),
                  ],
                ),
              ],
              if (value.shakemapFile.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Peta guncangan (shakemap BMKG)',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.network(
                    value.shakemapUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 720,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                        ? child
                        : const Padding(
                            padding: EdgeInsets.all(32),
                            child: Center(child: WavyCircularProgress()),
                          ),
                    errorBuilder: (context, error, stack) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Gambar shakemap belum dapat dimuat. '
                        'Detail gempa di atas tetap dari BMKG.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _errorRow(String message) => Row(
    children: [
      const Icon(Icons.cloud_off_outlined),
      const SizedBox(width: 12),
      Expanded(child: Text(message)),
      TextButton(
        onPressed: loading ? null : _load,
        child: const Text('Coba lagi'),
      ),
    ],
  );
}

/// Animasi cuaca Lottie (Meteocons, MIT) yang ringan: render
/// dibatasi ukurannya, 24 fps, repaint terisolasi, berhenti saat
/// app background atau reduce-motion (frame diam), dan jatuh ke
/// ikon lama bila aset gagal dimuat.
class WeatherAnimation extends StatefulWidget {
  const WeatherAnimation({
    super.key,
    required this.code,
    this.isDay = true,
    this.windSpeed = 0,
    this.size = 56,
  });

  final int code;
  final bool isDay;
  final double windSpeed;
  final double size;

  @override
  State<WeatherAnimation> createState() => _WeatherAnimationState();
}

class _WeatherAnimationState extends State<WeatherAnimation>
    with WidgetsBindingObserver {
  bool _foreground = true;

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
    final foreground = state == AppLifecycleState.resumed;
    if (foreground != _foreground && mounted) {
      setState(() => _foreground = foreground);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Lottie.asset(
          weatherAnimationAsset(
            widget.code,
            isDay: widget.isDay,
            windSpeed: widget.windSpeed,
          ),
          fit: BoxFit.contain,
          repeat: true,
          animate: _foreground && !reduceMotion,
          frameRate: const FrameRate(24),
          renderCache: RenderCache.drawingCommands,
          errorBuilder: (context, error, stack) => Icon(
            weatherConditionIcon(widget.code),
            size: widget.size * 0.8,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
