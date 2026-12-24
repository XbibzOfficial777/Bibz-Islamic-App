part of '../main.dart';

/// Satu pilihan nada adzan. Nada bawaan memakai asset lokal (offline),
/// nada lain diunduh sekali dari URL publik lalu disimpan di perangkat
/// supaya notifikasi tetap bunyi tanpa internet.
class AdhanVoice {
  const AdhanVoice({
    required this.id,
    required this.name,
    required this.origin,
    this.url,
    this.assetPath,
  });

  final String id;
  final String name;
  final String origin;

  /// URL MP3 publik (sudah diverifikasi hidup saat katalog dibuat).
  final String? url;

  /// Asset lokal bawaan app, bila ada.
  final String? assetPath;

  bool get isBundled => assetPath != null;
}

const adhanVoices = <AdhanVoice>[
  AdhanVoice(
    id: 'madinah_bundled',
    name: 'Madinah (bawaan)',
    origin: 'Masjid Nabawi — tersimpan di app, bunyi offline',
    assetPath: 'assets/audio/adhan_madinah.mp3',
  ),
  // Nada unduhan dari CDN AlAdhan (Islamic Network) — halaman resmi
  // https://aladhan.com/download-adhans; tiap URL diverifikasi
  // HTTP 200 + audio/mpeg pada 2026-12-24.
  AdhanVoice(
    id: 'makkah_ali_mala',
    name: 'Makkah — Ali ibn Ahmad Mala',
    origin: 'Masjidil Haram • 128 kbps • 3,2 MB',
    url:
        'https://raw.githubusercontent.com/Kiwifu/adhan-mp3/main/'
        'Ali_Ibn_Ahmad_Mala_HQ.mp3',
  ),
  AdhanVoice(
    id: 'madinah_hq',
    name: 'Madinah HQ',
    origin: 'Masjid Nabawi • 192 kbps • 5,0 MB',
    url:
        'https://raw.githubusercontent.com/achaudhry/adhan/master/'
        'Adhan-Madinah.mp3',
  ),
  AdhanVoice(
    id: 'ahmad_al_nafees',
    name: 'Ahmad al-Nafees',
    origin: 'AlAdhan CDN • 3,4 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a1.mp3',
  ),
  AdhanVoice(
    id: 'mustafa_ozcan_turki',
    name: 'Hafiz Mustafa Özcan',
    origin: 'Turki • AlAdhan CDN • 3,8 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a2.mp3',
  ),
  AdhanVoice(
    id: 'mishary_alafasy_dubai',
    name: 'Mishary Rashid Alafasy (Dubai One TV)',
    origin: 'AlAdhan CDN • 5,4 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a4.mp3',
  ),
  AdhanVoice(
    id: 'mishary_alafasy_2',
    name: 'Mishary Rashid Alafasy II',
    origin: 'AlAdhan CDN • 3,9 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a7.mp3',
  ),
  AdhanVoice(
    id: 'mishary_alafasy_3',
    name: 'Mishary Rashid Alafasy III',
    origin: 'AlAdhan CDN • 4,1 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a9.mp3',
  ),
  AdhanVoice(
    id: 'mansour_al_zahrani',
    name: 'Mansour Al-Zahrani',
    origin: 'AlAdhan CDN • 3,4 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a11-mansour-al-zahrani.mp3',
  ),
  AdhanVoice(
    id: 'karl_jenkins',
    name: 'Karl Jenkins — Mass for Peace',
    origin: 'AlAdhan CDN • 3,0 MB',
    url: 'https://cdn.aladhan.com/audio/adhans/a3.mp3',
  ),
  AdhanVoice(
    id: 'indonesia',
    name: 'Adzan Indonesia',
    origin: 'Koleksi adhan-mp3 (GitHub) • 0,4 MB',
    url:
        'https://raw.githubusercontent.com/Kiwifu/adhan-mp3/main/'
        'Adhan_Indonesia_(%D8%A3%D8%B0%D8%A7%D9%86_'
        '%D8%A5%D9%86%D8%AF%D9%88%D9%86%D9%8A%D8%B3%D9%8A%D8%A7).mp3',
  ),
];

const adhanVoiceIdKey = 'adhan_voice_id';
const adhanVoiceFileKey = 'adhan_voice_file';

AdhanVoice adhanVoiceById(String? id) => adhanVoices.firstWhere(
  (voice) => voice.id == id,
  orElse: () => adhanVoices.first,
);

/// Unduh nada pilihan ke penyimpanan app dan daftarkan ke pemutar
/// native (AdhanAudioService) agar notifikasi memakai nada ini.
Future<File> downloadAdhanVoice(AdhanVoice voice, {http.Client? client}) async {
  final url = voice.url;
  if (url == null) {
    throw StateError('Nada ${voice.name} tidak punya sumber unduhan.');
  }
  final root = await getApplicationSupportDirectory();
  final directory = Directory('${root.path}/adhan');
  await directory.create(recursive: true);
  final file = File('${directory.path}/${voice.id}.mp3');
  if (await file.exists() && await file.length() > 10240) return file;

  final ownsClient = client == null;
  final effectiveClient = client ?? http.Client();
  try {
    final response = await effectiveClient
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200 || response.bodyBytes.length <= 10240) {
      throw ApiException(
        'Unduhan nada adzan gagal (HTTP ${response.statusCode}). '
        'Periksa koneksi lalu coba lagi.',
      );
    }
    await file.writeAsBytes(response.bodyBytes, flush: true);
    return file;
  } finally {
    if (ownsClient) effectiveClient.close();
  }
}
