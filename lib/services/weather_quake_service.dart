part of '../main.dart';

/// Cuaca (Open-Meteo, tanpa API key) + gempa BMKG (data terbuka).
/// Endpoint diverifikasi hidup 2026-12-24:
/// - https://api.open-meteo.com/v1/forecast
/// - https://data.bmkg.go.id/DataMKG/TEWS/autogempa.json
/// - https://data.bmkg.go.id/DataMKG/TEWS/gempaterkini.json
/// - Shakemap: https://bmkg-content-inatews.storage.googleapis.com/<file>
/// - Fallback lokasi jaringan: https://ipwho.is/
class WeatherInfo {
  const WeatherInfo({
    required this.placeLabel,
    required this.fromNetwork,
    required this.temperature,
    required this.humidity,
    required this.windSpeed,
    required this.weatherCode,
    required this.daily,
  });

  final String placeLabel;

  /// true bila lokasi dari perkiraan jaringan (IP), bukan GPS.
  final bool fromNetwork;
  final double temperature;
  final int humidity;
  final double windSpeed;
  final int weatherCode;
  final List<({String date, int code, double max, double min})> daily;

  String get condition => weatherConditionLabel(weatherCode);
  IconData get icon => weatherConditionIcon(weatherCode);
}

String weatherConditionLabel(int code) {
  switch (code) {
    case 0:
      return 'Cerah';
    case 1:
    case 2:
      return 'Cerah berawan';
    case 3:
      return 'Berawan';
    case 45:
    case 48:
      return 'Berkabut';
    case 51:
    case 53:
    case 55:
      return 'Gerimis';
    case 61:
    case 63:
    case 65:
      return 'Hujan';
    case 66:
    case 67:
      return 'Hujan es ringan';
    case 71:
    case 73:
    case 75:
    case 77:
      return 'Salju';
    case 80:
    case 81:
    case 82:
      return 'Hujan deras sesaat';
    case 85:
    case 86:
      return 'Hujan salju';
    case 95:
      return 'Badai petir';
    case 96:
    case 99:
      return 'Badai petir + hujan es';
    default:
      return 'Tidak diketahui';
  }
}

IconData weatherConditionIcon(int code) {
  switch (code) {
    case 0:
      return Icons.wb_sunny_outlined;
    case 1:
    case 2:
      return Icons.wb_cloudy_outlined;
    case 3:
      return Icons.cloud_outlined;
    case 45:
    case 48:
      return Icons.foggy;
    case 51:
    case 53:
    case 55:
    case 61:
    case 63:
    case 65:
    case 80:
    case 81:
    case 82:
      return Icons.water_drop_outlined;
    case 95:
    case 96:
    case 99:
      return Icons.thunderstorm_outlined;
    default:
      return Icons.cloud_outlined;
  }
}

class EarthquakeInfo {
  const EarthquakeInfo({
    required this.dateText,
    required this.timeText,
    required this.magnitude,
    required this.depth,
    required this.coordinates,
    required this.region,
    required this.potential,
    required this.felt,
    required this.shakemapFile,
  });

  final String dateText;
  final String timeText;
  final String magnitude;
  final String depth;
  final String coordinates;
  final String region;
  final String potential;
  final String felt;
  final String shakemapFile;

  String get shakemapUrl =>
      'https://bmkg-content-inatews.storage.googleapis.com/$shakemapFile';

  factory EarthquakeInfo.fromJson(Map<String, dynamic> json) => EarthquakeInfo(
    dateText: json['Tanggal'] as String? ?? '',
    timeText: json['Jam'] as String? ?? '',
    magnitude: '${json['Magnitude'] ?? '-'}',
    depth: json['Kedalaman'] as String? ?? '-',
    coordinates: '${json['Lintang'] ?? ''} ${json['Bujur'] ?? ''}'.trim(),
    region: json['Wilayah'] as String? ?? '',
    potential: json['Potensi'] as String? ?? '',
    felt: json['Dirasakan'] as String? ?? '',
    shakemapFile: json['Shakemap'] as String? ?? '',
  );
}

class WeatherQuakeService {
  WeatherQuakeService(this.preferences, {http.Client? client})
    : _client = client ?? http.Client();

  final SharedPreferences preferences;
  final http.Client _client;

  Future<({double lat, double lon, String label, bool fromNetwork})>
  _resolveLocation() async {
    // 1) GPS perangkat bila izin + layanan aktif (sumber sama jadwal).
    try {
      final permission = await Geolocator.checkPermission();
      final granted =
          permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      if (granted && await Geolocator.isLocationServiceEnabled()) {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 15),
          ),
        );
        final saved = readSavedPrayerCity(preferences);
        return (
          lat: position.latitude,
          lon: position.longitude,
          label: saved?.name ?? 'Lokasi perangkat',
          fromNetwork: false,
        );
      }
    } catch (_) {
      // Lanjut ke fallback jaringan.
    }
    // 2) Fallback perkiraan jaringan internet (IP geolocation).
    final response = await _client
        .get(Uri.parse('https://ipwho.is/'))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw ApiException('Lokasi jaringan tidak dapat ditentukan.');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true) {
      throw ApiException('Lokasi jaringan tidak dapat ditentukan.');
    }
    final city = body['city'] as String? ?? '';
    final region = body['region'] as String? ?? '';
    return (
      lat: (body['latitude'] as num).toDouble(),
      lon: (body['longitude'] as num).toDouble(),
      label: [city, region].where((e) => e.isNotEmpty).join(', '),
      fromNetwork: true,
    );
  }

  Future<WeatherInfo> fetchWeather() async {
    final location = await _resolveLocation();
    final uri = Uri.parse(
      'https://api.open-meteo.com/v1/forecast'
      '?latitude=${location.lat}&longitude=${location.lon}'
      '&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m'
      '&daily=weather_code,temperature_2m_max,temperature_2m_min'
      '&timezone=auto&forecast_days=5',
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('Cuaca gagal dimuat (HTTP ${response.statusCode}).');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final current = Map<String, dynamic>.from(body['current'] as Map);
    final dailyRaw = Map<String, dynamic>.from(body['daily'] as Map);
    final dates = (dailyRaw['time'] as List).cast<String>();
    final codes = (dailyRaw['weather_code'] as List).cast<num>();
    final maxs = (dailyRaw['temperature_2m_max'] as List).cast<num>();
    final mins = (dailyRaw['temperature_2m_min'] as List).cast<num>();
    return WeatherInfo(
      placeLabel: location.label,
      fromNetwork: location.fromNetwork,
      temperature: (current['temperature_2m'] as num).toDouble(),
      humidity: (current['relative_humidity_2m'] as num).toInt(),
      windSpeed: (current['wind_speed_10m'] as num).toDouble(),
      weatherCode: (current['weather_code'] as num).toInt(),
      daily: [
        for (var i = 0; i < dates.length; i++)
          (
            date: dates[i],
            code: codes[i].toInt(),
            max: maxs[i].toDouble(),
            min: mins[i].toDouble(),
          ),
      ],
    );
  }

  /// Gempa terkini BMKG (autogempa = gempa dirasakan terakhir +
  /// shakemap; gempaterkini = daftar M5+). Ini info kejadian nyata,
  /// bukan prediksi gempa.
  Future<({EarthquakeInfo latest, List<EarthquakeInfo> recent})>
  fetchEarthquakes() async {
    final autoResponse = await _client
        .get(Uri.parse('https://data.bmkg.go.id/DataMKG/TEWS/autogempa.json'))
        .timeout(const Duration(seconds: 20));
    if (autoResponse.statusCode != 200) {
      throw ApiException(
        'Data gempa BMKG gagal dimuat (HTTP ${autoResponse.statusCode}).',
      );
    }
    final autoBody = jsonDecode(autoResponse.body) as Map<String, dynamic>;
    final latest = EarthquakeInfo.fromJson(
      Map<String, dynamic>.from((autoBody['Infogempa'] as Map)['gempa'] as Map),
    );
    var recent = <EarthquakeInfo>[];
    try {
      final recentResponse = await _client
          .get(
            Uri.parse('https://data.bmkg.go.id/DataMKG/TEWS/gempaterkini.json'),
          )
          .timeout(const Duration(seconds: 20));
      if (recentResponse.statusCode == 200) {
        final recentBody =
            jsonDecode(recentResponse.body) as Map<String, dynamic>;
        recent = ((recentBody['Infogempa'] as Map)['gempa'] as List)
            .take(5)
            .map(
              (item) => EarthquakeInfo.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList();
      }
    } catch (_) {
      // Daftar tambahan opsional; gempa utama tetap tampil.
    }
    return (latest: latest, recent: recent);
  }
}
