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
                    child: Center(child: CircularProgressIndicator()),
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
                  'Sumber: Open-Meteo (cuaca) dan data terbuka BMKG '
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
                const SizedBox(width: 10),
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
              const LinearProgressIndicator()
            else ...[
              Row(
                children: [
                  Icon(value.icon, size: 56, color: scheme.primary),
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
                              const SizedBox(height: 6),
                              Icon(
                                weatherConditionIcon(day.code),
                                color: scheme.primary,
                              ),
                              const SizedBox(height: 6),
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
                const SizedBox(width: 10),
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
              const LinearProgressIndicator()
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
                  const SizedBox(width: 14),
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.waves_outlined, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(value.potential)),
                  ],
                ),
              ],
              if (value.shakemapFile.isNotEmpty) ...[
                const SizedBox(height: 14),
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
                            child: Center(child: CircularProgressIndicator()),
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
      const SizedBox(width: 10),
      Expanded(child: Text(message)),
      TextButton(
        onPressed: loading ? null : _load,
        child: const Text('Coba lagi'),
      ),
    ],
  );
}
