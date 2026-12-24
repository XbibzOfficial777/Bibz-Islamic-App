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

class GpsPrayerResolver {
  final Geocoding geocoder = Geocoding();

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
    final placemarks = await geocoder.placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    final placemark = placemarks.isEmpty ? null : placemarks.first;
    if (placemark == null) {
      throw StateError('Nama wilayah tidak dapat ditentukan dari GPS.');
    }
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
