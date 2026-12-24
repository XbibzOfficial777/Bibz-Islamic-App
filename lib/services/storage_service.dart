part of '../main.dart';

/// Format ukuran berkas yang terbaca manusia (B/KB/MB/GB).
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = units.first;
  for (final next in units.skip(1)) {
    if (value < 1024) break;
    value /= 1024;
    unit = next;
  }
  var text = value >= 100
      ? value.round().toString()
      : value.toStringAsFixed(1).replaceAll('.', ',');
  if (text.endsWith(',0')) text = text.substring(0, text.length - 2);
  return '$text $unit';
}

enum StorageKind { cache, quran, audio, adhan }

class StorageEntry {
  const StorageEntry({
    required this.id,
    required this.label,
    required this.kind,
    required this.bytes,
    this.detail,
    this.protected = false,
  });
  final String id;
  final String label;
  final StorageKind kind;
  final int bytes;
  final String? detail;

  /// True bila item sedang dipakai (nada adzan terpilih): tidak ikut
  /// batch delete, hapus satu-satu tetap boleh dengan reset pilihan.
  final bool protected;
}

class StorageReport {
  const StorageReport({required this.cache, required this.media});
  final List<StorageEntry> cache;
  final List<StorageEntry> media;
  int get cacheBytes => cache.fold(0, (sum, e) => sum + e.bytes);
  int get mediaBytes => media.fold(0, (sum, e) => sum + e.bytes);
  int get totalBytes => cacheBytes + mediaBytes;
}

/// Kunci preferensi yang aman dihapus sebagai cache jaringan.
/// Data penting (bookmark, lokasi, pengaturan, unduhan, nada adzan)
/// tidak pernah masuk daftar ini.
const networkCacheKeys = <String>[
  'github_profile_cache_v1',
  'github_profile_etag_v1',
  'github_profile_fetched_at_v1',
];

/// Kelola penyimpanan app: ukur cache + media terunduhan, hapus cache
/// per kategori/semua, hapus media per item/batch. Direktori bisa
/// disuntikkan untuk test.
class StorageManager {
  StorageManager({
    required this.repository,
    required this.downloads,
    Future<Directory> Function()? supportDir,
    Future<Directory> Function()? documentsDir,
    Future<Directory> Function()? tempDir,
  }) : _supportDir = supportDir ?? getApplicationSupportDirectory,
       _documentsDir = documentsDir ?? getApplicationDocumentsDirectory,
       _tempDir = tempDir ?? getTemporaryDirectory;

  final QuranRepository repository;
  final BackgroundDownloadCoordinator downloads;
  final Future<Directory> Function() _supportDir;
  final Future<Directory> Function() _documentsDir;
  final Future<Directory> Function() _tempDir;

  SharedPreferences get _prefs => repository.store.preferences;

  Future<int> _dirBytes(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  Future<int> _deleteDirContents(Directory dir) async {
    if (!await dir.exists()) return 0;
    var freed = 0;
    await for (final entity in dir.list(followLinks: false)) {
      try {
        freed += entity is File
            ? await entity.length()
            : await _dirBytes(entity as Directory);
        await entity.delete(recursive: true);
      } catch (_) {}
    }
    return freed;
  }

  /// Berkas APK update sisa: hanya yang versinya sudah terpasang/
  /// lebih lama atau .part lama; APK siap-pasang tidak dihitung cache.
  Future<List<File>> _staleUpdateFiles() async {
    final files = <File>[];
    final savedRaw = _prefs.getString('update_download_state_v1');
    String? savedVersion;
    String? savedAsset;
    if (savedRaw != null) {
      try {
        final saved = Map<String, dynamic>.from(jsonDecode(savedRaw) as Map);
        savedVersion = saved['version'] as String?;
        savedAsset = saved['asset'] as String?;
      } catch (_) {}
    }
    final installed = await installedAppVersion();
    for (final root in [await _supportDir(), await _documentsDir()]) {
      final dir = Directory('${root.path}/updates');
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.split('/').last;
        final isPart = name.endsWith('.apk.part');
        if (!name.endsWith('.apk') && !isPart) continue;
        final base = isPart ? name.substring(0, name.length - 5) : name;
        final version = base == savedAsset ? savedVersion : null;
        if (shouldDeleteDownloadedApk(
          fileVersion: version,
          installedVersion: installed,
        )) {
          files.add(entity);
        }
      }
    }
    return files;
  }

  Future<StorageReport> scan() async {
    final support = await _supportDir();
    final documents = await _documentsDir();
    final temp = await _tempDir();

    final staleApks = await _staleUpdateFiles();
    var staleBytes = 0;
    for (final file in staleApks) {
      try {
        staleBytes += await file.length();
      } catch (_) {}
    }
    var networkBytes = 0;
    for (final key in networkCacheKeys) {
      final value = _prefs.get(key);
      if (value is String) networkBytes += utf8.encode(value).length;
      if (value is int) networkBytes += 8;
    }
    final cache = <StorageEntry>[
      StorageEntry(
        id: 'cache_temp',
        label: 'Berkas sementara',
        kind: StorageKind.cache,
        bytes: await _dirBytes(temp),
      ),
      StorageEntry(
        id: 'cache_image',
        label: 'Cache gambar',
        kind: StorageKind.cache,
        bytes: PaintingBinding.instance.imageCache.currentSizeBytes,
      ),
      StorageEntry(
        id: 'cache_network',
        label: 'Cache jaringan',
        kind: StorageKind.cache,
        bytes: networkBytes,
        detail: 'Profil GitHub dan data serupa',
      ),
      StorageEntry(
        id: 'cache_apk',
        label: 'APK update lama',
        kind: StorageKind.cache,
        bytes: staleBytes,
        detail: 'Versi yang sudah terpasang',
      ),
    ];

    final media = <StorageEntry>[];
    for (final summary in surahCatalog) {
      final raw = _prefs.getString('surah_${summary.number}');
      final jsonFile = File(
        '${support.path}/quranx/quran/surah_${summary.number}.json',
      );
      final jsonBytes = await jsonFile.exists() ? await jsonFile.length() : 0;
      if (raw != null || jsonBytes > 0) {
        media.add(
          StorageEntry(
            id: 'quran:${summary.number}',
            label: '${summary.number}. ${summary.name}',
            kind: StorageKind.quran,
            bytes: (raw == null ? 0 : utf8.encode(raw).length) + jsonBytes,
            detail: 'Data Quran offline',
          ),
        );
      }
      final audio = downloads.audioFile(summary.number);
      if (audio != null) {
        media.add(
          StorageEntry(
            id: 'audio:${summary.number}',
            label: '${summary.number}. ${summary.name}',
            kind: StorageKind.audio,
            bytes: await audio.length(),
            detail: 'Audio surah',
          ),
        );
      }
    }
    final adhanDir = Directory('${support.path}/adhan');
    if (await adhanDir.exists()) {
      final selectedId = _prefs.getString(adhanVoiceIdKey);
      await for (final entity in adhanDir.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.mp3')) continue;
        final id = entity.path.split('/').last.replaceAll('.mp3', '');
        final voice = adhanVoices.where((v) => v.id == id).firstOrNull;
        media.add(
          StorageEntry(
            id: 'adhan:$id',
            label: voice?.name ?? id,
            kind: StorageKind.adhan,
            bytes: await entity.length(),
            detail: id == selectedId
                ? 'Nada adzan terpilih'
                : 'Nada adzan terunduh',
            protected: id == selectedId,
          ),
        );
      }
    }
    // Audio lama di documents yang tidak tercatat preferensi tetap
    // terhitung lewat audioFile(); berkas yatim di quranx/audio
    // dibersihkan sebagai berkas sementara lama.
    final orphanAudio = Directory('${documents.path}/quranx/audio');
    if (await orphanAudio.exists()) {
      final known = <String>{
        for (final s in surahCatalog)
          if (downloads.audioFile(s.number) != null)
            downloads.audioFile(s.number)!.path,
      };
      var orphanBytes = 0;
      await for (final entity in orphanAudio.list(followLinks: false)) {
        if (entity is File && !known.contains(entity.path)) {
          orphanBytes += await entity.length();
        }
      }
      if (orphanBytes > 0) {
        cache.add(
          StorageEntry(
            id: 'cache_orphan',
            label: 'Berkas unduhan lama',
            kind: StorageKind.cache,
            bytes: orphanBytes,
          ),
        );
      }
    }
    media.sort((a, b) => b.bytes.compareTo(a.bytes));
    return StorageReport(cache: cache, media: media);
  }

  /// Hapus satu kategori cache; mengembalikan byte yang dibebaskan.
  /// Tidak menyentuh bookmark/lokasi/pengaturan/unduhan/nada adzan.
  Future<int> clearCache(String id) async {
    switch (id) {
      case 'cache_temp':
        return _deleteDirContents(await _tempDir());
      case 'cache_image':
        final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        return bytes;
      case 'cache_network':
        var freed = 0;
        for (final key in networkCacheKeys) {
          final value = _prefs.get(key);
          if (value is String) freed += utf8.encode(value).length;
          await _prefs.remove(key);
        }
        return freed;
      case 'cache_apk':
        var freed = 0;
        for (final file in await _staleUpdateFiles()) {
          try {
            freed += await file.length();
            await file.delete();
          } catch (_) {}
        }
        return freed;
      case 'cache_orphan':
        final documents = await _documentsDir();
        final dir = Directory('${documents.path}/quranx/audio');
        if (!await dir.exists()) return 0;
        final known = <String>{
          for (final s in surahCatalog)
            if (downloads.audioFile(s.number) != null)
              downloads.audioFile(s.number)!.path,
        };
        var freed = 0;
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File && !known.contains(entity.path)) {
            try {
              freed += await entity.length();
              await entity.delete();
            } catch (_) {}
          }
        }
        return freed;
      default:
        return 0;
    }
  }

  Future<int> clearAllCache() async {
    var freed = 0;
    for (final id in [
      'cache_temp',
      'cache_image',
      'cache_network',
      'cache_apk',
      'cache_orphan',
    ]) {
      freed += await clearCache(id);
    }
    return freed;
  }

  /// Hapus media terpilih (batch). Item protected dilewati.
  /// Mengembalikan byte yang dibebaskan.
  Future<int> deleteMedia(Iterable<StorageEntry> entries) async {
    var freed = 0;
    for (final entry in entries) {
      if (entry.protected) continue;
      freed += await _deleteMediaEntry(entry);
    }
    return freed;
  }

  /// Hapus satu media; item protected boleh dihapus satu-satu dan
  /// pilihan nada adzan direset ke bawaan.
  Future<int> deleteMediaItem(StorageEntry entry) => _deleteMediaEntry(entry);

  Future<int> _deleteMediaEntry(StorageEntry entry) async {
    final parts = entry.id.split(':');
    if (parts.length != 2) return 0;
    final key = parts[1];
    switch (entry.kind) {
      case StorageKind.quran:
        final number = int.tryParse(key);
        if (number == null) return 0;
        await _prefs.remove('surah_$number');
        final support = await _supportDir();
        final jsonFile = File(
          '${support.path}/quranx/quran/surah_$number.json',
        );
        if (await jsonFile.exists()) await jsonFile.delete();
        downloads.refresh();
        return entry.bytes;
      case StorageKind.audio:
        final number = int.tryParse(key);
        if (number == null) return 0;
        final file = downloads.audioFile(number);
        if (file != null && await file.exists()) await file.delete();
        await _prefs.remove('audio_path_$number');
        downloads.refresh();
        return entry.bytes;
      case StorageKind.adhan:
        final support = await _supportDir();
        final file = File('${support.path}/adhan/$key.mp3');
        var freed = 0;
        if (await file.exists()) {
          freed = await file.length();
          await file.delete();
        }
        if (_prefs.getString(adhanVoiceIdKey) == key) {
          await _prefs.remove(adhanVoiceIdKey);
          await _prefs.remove(adhanVoiceFileKey);
        }
        return freed;
      case StorageKind.cache:
        return clearCache(entry.id);
    }
  }
}
