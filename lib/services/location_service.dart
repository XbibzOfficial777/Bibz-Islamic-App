part of '../main.dart';

class GpsServiceDisabledException extends StateError {
  GpsServiceDisabledException()
    : super('Layanan lokasi/GPS perangkat sedang nonaktif.');
}

class GpsPermissionDeniedException extends StateError {
  GpsPermissionDeniedException({required this.permanentlyDenied})
    : super(
        permanentlyDenied
            ? 'Izin lokasi ditolak permanen. Aktifkan izin lokasi QuranX dari Pengaturan aplikasi.'
            : 'Izin lokasi diperlukan untuk jadwal sholat otomatis.',
      );

  final bool permanentlyDenied;
}

String _normalizePrayerLocationName(String value) {
  final withoutPunctuation = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  return withoutPunctuation
      .replaceAll(
        RegExp(
          r'\b(kecamatan|kabupaten|kab|kota|provinsi|province|district)\b',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<String> buildPrayerLocationQueries(Iterable<String?> values) {
  final queries = <String>[];
  for (final value in values) {
    final original = value?.trim() ?? '';
    if (original.isEmpty) continue;
    if (!queries.contains(original)) queries.add(original);

    final normalized = _normalizePrayerLocationName(original);
    if (normalized.isNotEmpty && !queries.contains(normalized)) {
      queries.add(normalized);
    }
  }
  return queries;
}

/// Pencocokan kota jadwal harus persis sama setelah normalisasi.
/// Substring dilarang: nama kecamatan "Bandung" di Kab. Tulungagung
/// (Jawa Timur) pernah menang atas "KAB. BANDUNG" (Jawa Barat) hanya
/// karena namanya mirip.
PrayerCity? selectPrayerCity(String query, List<PrayerCity> cities) {
  final matches = exactPrayerCityMatches(query, cities);
  return matches.isEmpty ? null : matches.first;
}

List<PrayerCity> exactPrayerCityMatches(String query, List<PrayerCity> cities) {
  final normalizedQuery = _normalizePrayerLocationName(query);
  if (normalizedQuery.isEmpty) return const [];
  return [
    for (final city in cities)
      if (_normalizePrayerLocationName(city.name) == normalizedQuery) city,
  ];
}

/// Urutkan kandidat persis: awalan KAB./KOTA yang cocok dengan
/// subAdministrativeArea ("Kabupaten …" / "Kota …") didahulukan.
List<PrayerCity> _preferAdministrativeKind(
  String? subAdministrativeArea,
  List<PrayerCity> candidates,
) {
  final sub = (subAdministrativeArea ?? '').toLowerCase();
  final preferredPrefix = sub.startsWith('kabupaten')
      ? 'kab.'
      : sub.startsWith('kota')
      ? 'kota'
      : null;
  if (preferredPrefix == null) return candidates;
  return [
    ...candidates.where(
      (city) => city.name.toLowerCase().startsWith(preferredPrefix),
    ),
    ...candidates.where(
      (city) => !city.name.toLowerCase().startsWith(preferredPrefix),
    ),
  ];
}

/// Selesaikan kota jadwal dari hasil reverse-geocode GPS.
///
/// Urutan query: kabupaten/kota (subAdministrativeArea) dulu, baru
/// locality (kecamatan/desa) — bukan sebaliknya. Setiap kandidat
/// persis divalidasi provinsinya lewat [regionOf] (daerah pada jadwal
/// Kemenag) terhadap administrativeArea; kandidat provinsi lain
/// ditolak walaupun namanya sama persis.
Future<PrayerCity?> resolvePrayerCityFromPlacemark({
  String? locality,
  String? subAdministrativeArea,
  String? administrativeArea,
  required Future<List<PrayerCity>> Function(String query) searchCities,
  required Future<String> Function(PrayerCity city) regionOf,
}) async {
  final province = _normalizePrayerLocationName(administrativeArea ?? '');
  final queries = <String>[
    if ((subAdministrativeArea ?? '').trim().isNotEmpty)
      subAdministrativeArea!.trim(),
    if ((locality ?? '').trim().isNotEmpty) locality!.trim(),
  ];
  for (final query in queries) {
    final results = await searchCities(query);
    final candidates = _preferAdministrativeKind(
      subAdministrativeArea,
      exactPrayerCityMatches(query, results),
    );
    for (final candidate in candidates) {
      if (province.isEmpty) return candidate;
      String region;
      try {
        region = await regionOf(candidate);
      } catch (_) {
        // Provinsi kandidat tidak terbaca (jaringan); jangan menebak
        // dari nama saja, lanjut ke kandidat/query berikutnya.
        continue;
      }
      if (_normalizePrayerLocationName(region) == province) {
        return candidate;
      }
    }
  }
  return null;
}

const prayerCityIdKey = 'prayer_city_id';
const prayerCityNameKey = 'prayer_city_name';
const prayerCityRegionKey = 'prayer_city_region';

PrayerCity? readSavedPrayerCity(SharedPreferences preferences) {
  final id = int.tryParse(preferences.getString(prayerCityIdKey) ?? '');
  final name = preferences.getString(prayerCityNameKey);
  if (id == null || name == null || name.isEmpty) return null;
  return PrayerCity(id: '$id', name: name);
}

Future<void> savePrayerCity(
  SharedPreferences preferences,
  PrayerCity city, {
  String regionName = '',
}) async {
  await preferences.setString(prayerCityIdKey, city.id);
  await preferences.setString(prayerCityNameKey, city.name);
  await preferences.setString(prayerCityRegionKey, regionName);
}

/// Hasil deteksi lokasi dari koordinat GPS, ditampilkan ke user
/// supaya bisa diverifikasi (koordinat, kabupaten, provinsi).
class DetectedLocation {
  const DetectedLocation({
    required this.latitude,
    required this.longitude,
    required this.county,
    required this.province,
  });
  final double latitude;
  final double longitude;
  final String county;
  final String province;

  String get label =>
      '${latitude.toStringAsFixed(4)}, ${longitude.toStringAsFixed(4)}'
      ' • $county, $province';
}

/// Parse respons reverse-geocode Nominatim (OpenStreetMap) zoom 10:
/// address.county = kabupaten/kota dari batas administratif koordinat,
/// address.state = provinsi. Ini penentuan dari KOORDINAT, bukan nama
/// kecamatan. Contoh terverifikasi: -8.16, 111.79 ->
/// county "Tulungagung", state "Jawa Timur".
DetectedLocation? parseNominatimPlace(
  Map<String, dynamic> body, {
  required double latitude,
  required double longitude,
}) {
  final address = body['address'];
  if (address is! Map) return null;
  final county =
      (address['county'] as String?) ??
      (address['city'] as String?) ??
      (address['municipality'] as String?) ??
      '';
  final province = (address['state'] as String?) ?? '';
  if (county.trim().isEmpty || province.trim().isEmpty) return null;
  return DetectedLocation(
    latitude: latitude,
    longitude: longitude,
    county: county.trim(),
    province: province.trim(),
  );
}

const detectedLocationLabelKey = 'detected_location_label';
const detectedLocationAtKey = 'detected_location_at';
const detectedLocationSourceKey = 'detected_location_source';

class SavedDetectedLocation {
  const SavedDetectedLocation({
    required this.label,
    required this.updatedAt,
    required this.source,
  });
  final String label;
  final DateTime? updatedAt;

  /// gps | manual | jaringan
  final String source;
}

Future<void> saveDetectedLocation(
  SharedPreferences preferences, {
  required String label,
  required String source,
  DateTime? at,
}) async {
  await preferences.setString(detectedLocationLabelKey, label);
  await preferences.setString(detectedLocationSourceKey, source);
  await preferences.setString(
    detectedLocationAtKey,
    (at ?? DateTime.now()).toIso8601String(),
  );
}

SavedDetectedLocation? readDetectedLocation(SharedPreferences preferences) {
  final label = preferences.getString(detectedLocationLabelKey);
  if (label == null || label.isEmpty) return null;
  return SavedDetectedLocation(
    label: label,
    updatedAt: DateTime.tryParse(
      preferences.getString(detectedLocationAtKey) ?? '',
    ),
    source: preferences.getString(detectedLocationSourceKey) ?? 'gps',
  );
}

/// Startup tidak fetch GPS bila lokasi tersimpan sudah ada; fetch
/// hanya bila belum pernah ada lokasi tersimpan atau user menekan
/// "Perbarui Lokasi" / memilih kota manual.
bool shouldFetchLocationOnStartup(bool hasSavedLocation) => !hasSavedLocation;

class GpsPrayerResolver {
  GpsPrayerResolver({http.Client? client}) : _client = client ?? http.Client();
  final Geocoding geocoder = Geocoding();
  final http.Client _client;

  /// Deteksi koordinat terakhir untuk ditampilkan di UI lokasi.
  DetectedLocation? lastDetection;

  Future<DetectedLocation?> _reverseGeocodeCoordinates(
    double latitude,
    double longitude,
  ) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?lat=$latitude&lon=$longitude&format=jsonv2&zoom=10'
        '&addressdetails=1&accept-language=id',
      );
      final response = await _client
          .get(
            uri,
            headers: const {
              'user-agent':
                  'QuranX/1.8.2 (github.com/XbibzOfficial777/Bibz-Islamic-App)',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return parseNominatimPlace(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map),
        latitude: latitude,
        longitude: longitude,
      );
    } catch (_) {
      return null;
    }
  }

  Future<PrayerCity> resolveCity(PrayerApiClient api) async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw GpsPermissionDeniedException(permanentlyDenied: true);
    }
    if (permission == LocationPermission.denied) {
      throw GpsPermissionDeniedException(permanentlyDenied: false);
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw GpsServiceDisabledException();
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 20),
      ),
    );
    // Penentuan utama dari KOORDINAT: reverse-geocode batas
    // administratif (kabupaten + provinsi). Nama kecamatan tidak
    // pernah dipakai sebagai penentu.
    final detected = await _reverseGeocodeCoordinates(
      position.latitude,
      position.longitude,
    );
    if (detected != null) {
      lastDetection = detected;
      final city = await resolvePrayerCityFromPlacemark(
        subAdministrativeArea: detected.county,
        administrativeArea: detected.province,
        searchCities: api.searchCities,
        regionOf: (candidate) async {
          final id = int.tryParse(candidate.id);
          if (id == null) return '';
          final schedule = await api.fetchSchedule(id, DateTime.now());
          return schedule.regionName;
        },
      );
      if (city != null) return city;
    }

    // Fallback: geocoder perangkat, tetap kabupaten dulu + provinsi.
    final placemarks = await geocoder.placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    final placemark = placemarks.isEmpty ? null : placemarks.first;
    if (placemark == null) {
      throw StateError('Nama wilayah tidak dapat ditentukan dari GPS.');
    }
    lastDetection = DetectedLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      county: placemark.subAdministrativeArea ?? placemark.locality ?? '-',
      province: placemark.administrativeArea ?? '-',
    );
    final city = await resolvePrayerCityFromPlacemark(
      locality: placemark.locality,
      subAdministrativeArea: placemark.subAdministrativeArea,
      administrativeArea: placemark.administrativeArea,
      searchCities: api.searchCities,
      regionOf: (candidate) async {
        final id = int.tryParse(candidate.id);
        if (id == null) return '';
        final schedule = await api.fetchSchedule(id, DateTime.now());
        return schedule.regionName;
      },
    );
    if (city != null) return city;

    throw StateError(
      'Wilayah GPS tidak ditemukan pada API QuranX. '
      'Wilayah: ${placemark.subAdministrativeArea ?? placemark.locality ?? '-'}'
      ', ${placemark.administrativeArea ?? '-'}. '
      'Cari kota/kabupaten secara manual.',
    );
  }
}
