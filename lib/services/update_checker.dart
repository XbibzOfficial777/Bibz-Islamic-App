part of '../main.dart';

/// Versi bawaan build ini. WAJIB sama dengan versionName di
/// pubspec.yaml (ada test yang menjaga); hanya dipakai sebagai
/// fallback bila versi terpasang dari Android tidak terbaca.
/// Bug 1.8.7: konstanta ini tertinggal di 1.8.6 sehingga app yang
/// sudah 1.8.7 terus ditawari update 1.8.7 dan cleanup APK tidak jalan.
const appVersion = '1.8.28';
const _updateRepo = 'XbibzOfficial777/QuranX';

const _updaterChannel = MethodChannel('quranx/updater');
String? _installedVersionCache;

/// Versi yang benar-benar terpasang di perangkat (versionName dari
/// PackageManager Android), bukan konstanta build. Inilah yang
/// dibandingkan dengan tag release dan dipakai cleanup APK.
Future<String> installedAppVersion() async {
  final cached = _installedVersionCache;
  if (cached != null) return cached;
  var version = appVersion;
  try {
    final fromPlatform = await _updaterChannel.invokeMethod<String>(
      'installedVersion',
    );
    if (fromPlatform != null && fromPlatform.trim().isNotEmpty) {
      version = fromPlatform.trim();
    }
  } catch (_) {
    // Fallback ke versi bawaan build.
  }
  _installedVersionCache = version;
  return version;
}

class UpdateAsset {
  const UpdateAsset({
    required this.name,
    required this.url,
    required this.size,
  });
  final String name;
  final String url;
  final int size;
  factory UpdateAsset.fromJson(Map<String, dynamic> json) => UpdateAsset(
    name: json['name'] as String? ?? '',
    url: json['browser_download_url'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
  );
}

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.releaseUrl,
    required this.notes,
    required this.assets,
  });
  final String version;
  final String releaseUrl;

  /// Changelog Markdown dari body GitHub Release.
  final String notes;
  final List<UpdateAsset> assets;

  UpdateAsset? get checksumAsset {
    for (final asset in assets) {
      if (asset.name == 'SHA256SUMS.txt') return asset;
    }
    return null;
  }
}

/// Bandingkan versi, termasuk suffix rilis seperti "-animation":
/// 1.8.2-animation lebih baru dari 1.8.2 polos dan 1.8.0, sedangkan
/// rilis berikutnya tanpa suffix (1.8.3) tetap lebih baru lagi.
int compareVersions(String a, String b) {
  (List<int>, String) parse(String value) {
    final cleaned = value.replaceFirst(RegExp(r'^v'), '');
    final dash = cleaned.indexOf('-');
    final numeric = dash < 0 ? cleaned : cleaned.substring(0, dash);
    final suffix = dash < 0 ? '' : cleaned.substring(dash + 1);
    final parts = numeric
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
    return (parts, suffix);
  }

  final (left, leftSuffix) = parse(a);
  final (right, rightSuffix) = parse(b);
  for (var i = 0; i < 3; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  if (leftSuffix == rightSuffix) return 0;
  // Suffix rilis (mis. -animation) adalah build lebih baru dari
  // versi polos yang sama.
  if (leftSuffix.isNotEmpty && rightSuffix.isEmpty) return 1;
  if (leftSuffix.isEmpty && rightSuffix.isNotEmpty) return -1;
  return leftSuffix.compareTo(rightSuffix);
}

const _abiAssetNames = <String, String>{
  'arm64-v8a': 'quranx-arm64-release.apk',
  'armeabi-v7a': 'quranx-armv7-release.apk',
  'x86_64': 'quranx-x86_64-release.apk',
};

/// APK sesuai arsitektur perangkat sendiri; universal hanya fallback.
UpdateAsset? selectUpdateAsset(
  List<UpdateAsset> assets,
  List<String> supportedAbis,
) {
  for (final abi in supportedAbis) {
    final wanted = _abiAssetNames[abi];
    if (wanted == null) continue;
    for (final asset in assets) {
      if (asset.name == wanted) return asset;
    }
  }
  for (final asset in assets) {
    if (asset.name == 'quranx-universal-release.apk') return asset;
  }
  return null;
}

Map<String, String> parseSha256Sums(String text) {
  final result = <String, String>{};
  for (final line in text.split('\n')) {
    final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$')
        .firstMatch(line.trim());
    if (match != null) {
      result[match.group(2)!.trim()] = match.group(1)!.toLowerCase();
    }
  }
  return result;
}

String _unescapeHtml(String text) => text
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Changelog yang ditampilkan di sheet update: hanya bagian
/// QuranX {versi} / • Fixed / Add New Features beserta itemnya.
/// Bagian ekor body Release ("Unduhan", "Verifikasi berkas",
/// "What's Changed" otomatis GitHub) dipotong — user membaca
/// apa yang di-fix dan fitur baru di dalam app, bukan daftar
/// unduhan dan bukan disuruh mondar-mandir ke GitHub.
/// Bug 1.8.20: sheet menampilkan ekor body itu karena body
/// Release dari workflow memang generik dan changelog format
/// user baru ditempel manual setelah publish.
String cleanReleaseNotes(String raw) {
  final kept = <String>[];
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    final heading = trimmed.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
    if (RegExp(
      r"^(Unduhan|What's Changed|Full Changelog|Verifikasi berkas)\b",
      caseSensitive: false,
    ).hasMatch(heading)) {
      break;
    }
    kept.add(line.trimRight());
  }
  return kept.join('\n').trim();
}

/// Changelog asli dari feed Atom Release GitHub untuk [tag],
/// diubah dari HTML menjadi Markdown sederhana. Jalur fallback
/// redirect tidak punya body Release; feed ini tidak kena rate
/// limit API, jadi user tetap membaca apa yang di-fix dan fitur
/// baru di dalam app, bukan disuruh membuka GitHub.
String? parseReleaseAtomNotes(String atom, String tag) {
  for (final entry in atom.split('<entry>')) {
    if (!entry.contains('/releases/tag/$tag')) continue;
    final content = RegExp(r'<content type="html">([\s\S]*?)</content>')
        .firstMatch(entry);
    if (content == null) return null;
    var html = _unescapeHtml(content.group(1)!);
    html = html
        .replaceAll(RegExp(r'<li[^>]*>'), '- ')
        .replaceAll('</li>', '\n')
        .replaceAll(RegExp(r'</p>|</ul>|</ol>|<br[^>]*>'), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    html = _unescapeHtml(html);
    final lines = [
      for (final line in html.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final notes = cleanReleaseNotes(lines.join('\n'));
    return notes.isEmpty ? null : notes;
  }
  return null;
}

/// Ukuran aset dari fragmen expanded_assets halaman Release
/// (jalur fallback redirect tidak membawa ukuran dari API,
/// sehingga sheet dulu menampilkan "0.0 MB").
Map<String, int> parseExpandedAssetSizes(String html) {
  final sizes = <String, int>{};
  final pattern = RegExp(
    r'(quranx-[a-z0-9_-]+\.apk|SHA256SUMS\.txt)[\s\S]{0,600}?'
    r'(\d+(?:\.\d+)?)\s*(KB|MB|GB)\b',
  );
  for (final match in pattern.allMatches(html)) {
    final name = match.group(1)!;
    if (sizes.containsKey(name)) continue;
    final value = double.tryParse(match.group(2)!) ?? 0;
    final factor = switch (match.group(3)) {
      'KB' => 1024,
      'GB' => 1073741824,
      _ => 1048576,
    };
    sizes[name] = (value * factor).round();
  }
  return sizes;
}

double downloadProgress(int downloaded, int total) {
  if (total <= 0) return 0;
  return (downloaded / total).clamp(0.0, 1.0);
}

enum ResumeDecision { append, restart }

/// 206 = server menghormati Range, lanjutkan dari byte terakhir.
ResumeDecision decideResume(int statusCode, int existingBytes) {
  if (existingBytes > 0 && statusCode == 206) return ResumeDecision.append;
  return ResumeDecision.restart;
}

/// File selesai + utuh = siap dipasang, jangan unduh ulang.
bool isReadyToInstall({
  required int fileBytes,
  required int expectedBytes,
  required String? expectedSha256,
  required String? actualSha256,
}) {
  if (fileBytes <= 0) return false;
  if (expectedBytes > 0 && fileBytes != expectedBytes) return false;
  if (expectedSha256 != null &&
      actualSha256 != null &&
      expectedSha256.toLowerCase() != actualSha256.toLowerCase()) {
    return false;
  }
  return true;
}

enum UpdatePhase { available, downloading, readyToInstall, failed }

/// APK unduhan yang versinya sudah terpasang (atau lebih lama) boleh
/// dihapus agar tidak memenuhi memori; unduhan versi lebih baru yang
/// belum terpasang (siap-pasang) wajib dipertahankan.
bool shouldDeleteDownloadedApk({
  required String? fileVersion,
  required String installedVersion,
}) {
  if (fileVersion == null || fileVersion.isEmpty) return false;
  return compareVersions(fileVersion, installedVersion) <= 0;
}

class UpdateDownloadState {
  const UpdateDownloadState({
    required this.phase,
    required this.downloaded,
    required this.total,
    this.filePath,
    this.error,
  });
  final UpdatePhase phase;
  final int downloaded;
  final int total;
  final String? filePath;
  final String? error;
  double get progress => downloadProgress(downloaded, total);
  int get percent => (progress * 100).round();
}

/// Unduh APK update: resume HTTP Range, persentase nyata, verifikasi
/// SHA256, state siap-pasang dipertahankan. Selesai tidak diunduh
/// ulang; package rusak dihapus dan diulang dari 0%.
class UpdateDownloader {
  UpdateDownloader({
    required this.preferences,
    http.Client? client,
    Future<Directory> Function()? directoryProvider,
  }) : _client = client ?? http.Client(),
       // getApplicationSupportDirectory = files/ di Android, sama dengan
       // root FileProvider (<files-path path="updates/">). Direktori
       // documents lama (app_flutter/updates) TIDAK tercakup FileProvider
       // sehingga installer gagal dibuka — itu bug "tidak bisa pasang".
       _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final SharedPreferences preferences;
  final http.Client _client;
  final Future<Directory> Function() _directoryProvider;

  static const _stateKey = 'update_download_state_v1';
  static const _installChannel = MethodChannel('quranx/updater');

  Future<Directory> _updateDir() async {
    final root = await _directoryProvider();
    final dir = Directory('${root.path}/updates');
    await dir.create(recursive: true);
    return dir;
  }

  /// Lokasi unduhan versi lama (app_flutter/updates) yang tidak
  /// tercakup FileProvider; hanya untuk migrasi + cleanup.
  Future<Directory?> _legacyUpdateDir() async {
    try {
      final root = await getApplicationDocumentsDirectory();
      final dir = Directory('${root.path}/updates');
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  /// Pindahkan APK/.part dari lokasi lama ke lokasi yang bisa dibuka
  /// installer, supaya unduhan yang sudah selesai tidak diunduh ulang.
  Future<void> _migrateLegacyDownloads() async {
    final legacy = await _legacyUpdateDir();
    if (legacy == null) return;
    final dir = await _updateDir();
    if (legacy.path == dir.path) return;
    await for (final entity in legacy.list()) {
      if (entity is! File) continue;
      final name = entity.path.split('/').last;
      if (!name.endsWith('.apk') && !name.endsWith('.apk.part')) continue;
      final target = File('${dir.path}/$name');
      try {
        if (await target.exists()) {
          await entity.delete();
        } else {
          await entity.rename(target.path);
        }
      } catch (_) {
        try {
          await entity.copy(target.path);
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  /// Hapus berkas .apk/.part hasil unduhan yang versinya sudah
  /// terpasang atau lebih lama (termasuk sisa lokasi lama), supaya
  /// tidak memenuhi memori setelah update berhasil. Unduhan versi
  /// lebih baru yang belum terpasang dipertahankan.
  /// Mengembalikan jumlah berkas yang dihapus.
  Future<int> cleanupInstalledUpdates({String? installedVersion}) async {
    installedVersion ??= await installedAppVersion();
    var deleted = 0;
    final saved = _savedState();
    final savedVersion = saved?['version'] as String?;
    final savedAsset = saved?['asset'] as String?;
    final dirs = <Directory>[await _updateDir()];
    final legacy = await _legacyUpdateDir();
    if (legacy != null && legacy.path != dirs.first.path) dirs.add(legacy);
    for (final dir in dirs) {
      if (!await dir.exists()) continue;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.path.split('/').last;
        final isApk = name.endsWith('.apk');
        final isPart = name.endsWith('.apk.part');
        if (!isApk && !isPart) continue;
        final baseName = isPart ? name.substring(0, name.length - 5) : name;
        // Versi berkas diketahui dari state unduhan; berkas tanpa
        // state yang jelas tidak dihapus (bisa jadi siap-pasang).
        final fileVersion = baseName == savedAsset ? savedVersion : null;
        if (shouldDeleteDownloadedApk(
          fileVersion: fileVersion,
          installedVersion: installedVersion,
        )) {
          try {
            await entity.delete();
            deleted++;
          } catch (_) {}
        }
      }
    }
    if (shouldDeleteDownloadedApk(
      fileVersion: savedVersion,
      installedVersion: installedVersion,
    )) {
      await preferences.remove(_stateKey);
    }
    return deleted;
  }

  Map<String, dynamic>? _savedState() {
    final raw = preferences.getString(_stateKey);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveState(Map<String, dynamic> state) =>
      preferences.setString(_stateKey, jsonEncode(state));

  Future<String?> _sha256Of(File file) async {
    if (!await file.exists()) return null;
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<String?> _expectedSha(AppUpdate update, UpdateAsset asset) async {
    final checksum = update.checksumAsset;
    if (checksum == null) return null;
    try {
      final response = await _client
          .get(Uri.parse(checksum.url))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      return parseSha256Sums(response.body)[asset.name];
    } catch (_) {
      return null;
    }
  }

  Future<UpdateDownloadState> currentState(
    AppUpdate update,
    UpdateAsset asset,
  ) async {
    await _migrateLegacyDownloads();
    final dir = await _updateDir();
    final file = File('${dir.path}/${asset.name}');
    final part = File('${file.path}.part');
    final saved = _savedState();
    final sameRelease =
        saved?['version'] == update.version && saved?['asset'] == asset.name;
    if (sameRelease && await file.exists()) {
      final bytes = await file.length();
      final expectedSha = saved?['sha256'] as String?;
      final actualSha = expectedSha == null ? null : await _sha256Of(file);
      if (isReadyToInstall(
        fileBytes: bytes,
        expectedBytes: asset.size,
        expectedSha256: expectedSha,
        actualSha256: actualSha,
      )) {
        return UpdateDownloadState(
          phase: UpdatePhase.readyToInstall,
          downloaded: bytes,
          total: asset.size,
          filePath: file.path,
        );
      }
      await file.delete().catchError((_) => file);
      await preferences.remove(_stateKey);
      return UpdateDownloadState(
        phase: UpdatePhase.available,
        downloaded: 0,
        total: asset.size,
      );
    }
    if (sameRelease && await part.exists()) {
      final bytes = await part.length();
      if (bytes > 0 && (asset.size == 0 || bytes < asset.size)) {
        return UpdateDownloadState(
          phase: UpdatePhase.available,
          downloaded: bytes,
          total: asset.size,
        );
      }
    }
    return UpdateDownloadState(
      phase: UpdatePhase.available,
      downloaded: 0,
      total: asset.size,
    );
  }

  Future<UpdateDownloadState> download(
    AppUpdate update,
    UpdateAsset asset, {
    required void Function(UpdateDownloadState state) onProgress,
  }) async {
    final initial = await currentState(update, asset);
    if (initial.phase == UpdatePhase.readyToInstall) {
      onProgress(initial);
      return initial;
    }
    final dir = await _updateDir();
    final file = File('${dir.path}/${asset.name}');
    final part = File('${file.path}.part');
    final expectedSha = await _expectedSha(update, asset);

    for (var attempt = 0; attempt < 2; attempt++) {
      var existing = await part.exists() ? await part.length() : 0;
      if (asset.size > 0 && existing >= asset.size) {
        await part.rename(file.path);
        existing = 0;
        final verified = await _verifyFinal(
          update,
          asset,
          file,
          expectedSha,
          onProgress,
        );
        if (verified != null) return verified;
        continue;
      }
      final request = http.Request('GET', Uri.parse(asset.url));
      if (existing > 0) request.headers['range'] = 'bytes=$existing-';
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw HttpException(
          'Unduhan update gagal: HTTP ${response.statusCode}',
        );
      }
      final decision = decideResume(response.statusCode, existing);
      var downloaded = decision == ResumeDecision.append ? existing : 0;
      final total = asset.size > 0
          ? asset.size
          : downloaded + (response.contentLength ?? 0);
      final sink = part.openWrite(
        mode: decision == ResumeDecision.append
            ? FileMode.append
            : FileMode.write,
      );
      var lastSaved = downloaded;
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          downloaded += chunk.length;
          onProgress(
            UpdateDownloadState(
              phase: UpdatePhase.downloading,
              downloaded: downloaded,
              total: total,
            ),
          );
          if (downloaded - lastSaved >= 512 * 1024) {
            lastSaved = downloaded;
            await _saveState({
              'version': update.version,
              'asset': asset.name,
              'downloaded': downloaded,
              'total': total,
              'sha256': expectedSha,
              'complete': false,
            });
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (total > 0 && downloaded < total) {
        await _saveState({
          'version': update.version,
          'asset': asset.name,
          'downloaded': downloaded,
          'total': total,
          'sha256': expectedSha,
          'complete': false,
        });
        final paused = UpdateDownloadState(
          phase: UpdatePhase.failed,
          downloaded: downloaded,
          total: total,
          error: 'Unduhan terjeda. Ketuk Lanjutkan untuk meneruskan.',
        );
        onProgress(paused);
        return paused;
      }
      await part.rename(file.path);
      final verified = await _verifyFinal(
        update,
        asset,
        file,
        expectedSha,
        onProgress,
      );
      if (verified != null) return verified;
    }
    final failed = UpdateDownloadState(
      phase: UpdatePhase.failed,
      downloaded: 0,
      total: asset.size,
      error: 'Package update rusak dan sudah dihapus. Coba unduh lagi.',
    );
    onProgress(failed);
    return failed;
  }

  Future<UpdateDownloadState?> _verifyFinal(
    AppUpdate update,
    UpdateAsset asset,
    File file,
    String? expectedSha,
    void Function(UpdateDownloadState state) onProgress,
  ) async {
    final bytes = await file.exists() ? await file.length() : 0;
    final actualSha = expectedSha == null ? null : await _sha256Of(file);
    if (!isReadyToInstall(
      fileBytes: bytes,
      expectedBytes: asset.size,
      expectedSha256: expectedSha,
      actualSha256: actualSha,
    )) {
      await file.delete().catchError((_) => file);
      await preferences.remove(_stateKey);
      onProgress(
        UpdateDownloadState(
          phase: UpdatePhase.downloading,
          downloaded: 0,
          total: asset.size,
        ),
      );
      return null;
    }
    await _saveState({
      'version': update.version,
      'asset': asset.name,
      'downloaded': bytes,
      'total': asset.size,
      'sha256': expectedSha,
      'complete': true,
    });
    final ready = UpdateDownloadState(
      phase: UpdatePhase.readyToInstall,
      downloaded: bytes,
      total: asset.size,
      filePath: file.path,
    );
    onProgress(ready);
    return ready;
  }

  /// Buka installer Android. Hasil: 'started' (installer terbuka),
  /// 'permission' (izin install belum diberikan, pengaturan dibuka),
  /// 'not_found' (berkas hilang), 'no_installer', atau 'failed'.
  Future<String> install(String filePath) async {
    try {
      final result = await _installChannel.invokeMethod<String>('installApk', {
        'path': filePath,
      });
      return result ?? 'failed';
    } on PlatformException {
      return 'failed';
    }
  }

  void dispose() => _client.close();
}

/// Cek update realtime dari GitHub Releases saat app terbuka
/// dan setiap kembali ke foreground, tanpa tutup-buka aplikasi.
///
/// Pelajaran bug trigger 1.8.13/1.8.15 (rilis publish tapi tawaran
/// tidak muncul di HP): versi lama menelan SEMUA kegagalan diam-diam
/// (catch-all + non-200 -> null tanpa log), padahal endpoint
/// api.github.com unauthenticated hanya 60 request/jam per IP dan
/// IP seluler Indonesia umumnya CGNAT berbagi — polling 2 menit
/// gampang kena 403 rate-limit dan tidak ada yang tahu. Selain itu
/// versi ditandai "sudah ditawari" di dalam check(), sebelum sheet
/// benar-benar tampil, sehingga tawaran bisa hangus 30 menit tanpa
/// pernah dilihat user. Perbaikannya:
/// 1. Setiap hasil cek dicatat (lastDiagnostic + Log kesalahan
///    saat gagal/berubah), tidak ada kegagalan diam-diam.
/// 2. API gagal (403/429/jaringan): pakai body cache bila berisi
///    versi lebih baru, lalu fallback redirect
///    github.com/.../releases/latest yang tidak kena rate limit
///    API; aset dibangun dari pola URL unduhan resmi.
/// 3. "Sudah ditawari" hanya ditandai UI lewat markOffered()
///    setelah sheet benar-benar tampil; jeda tampil ulang 10 menit.
/// 4. Cache ETag+body disimpan atomik satu kunci; 304 tanpa body
///    diulang tanpa syarat, bukan menyerah.
class UpdateChecker {
  UpdateChecker({
    http.Client? client,
    Future<String> Function()? installedVersionProvider,
    this.preferences,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _installedVersionProvider =
           installedVersionProvider ?? installedAppVersion,
       _now = now ?? DateTime.now;
  final http.Client _client;
  final Future<String> Function() _installedVersionProvider;
  final SharedPreferences? preferences;
  final DateTime Function() _now;
  String? _lastOfferedVersion;
  DateTime? _lastOfferedAt;
  DateTime? _apiBlockedUntil;
  Future<AppUpdate?>? _inFlight;
  String? _lastDiagnostic;
  String? _lastLoggedDiagnostic;

  /// Hasil cek terakhir dalam bahasa manusia, untuk Log kesalahan
  /// dan tombol "Cek update" manual. Tidak pernah menelan error.
  String? get lastDiagnostic => _lastDiagnostic;

  static const _cacheKey = 'update_release_cache_v2';
  static const _legacyEtagKey = 'update_release_etag_v1';
  static const _legacyBodyKey = 'update_release_body_v1';
  static const _snoozedVersionKey = 'update_snoozed_version';
  static const _snoozedAtKey = 'update_snoozed_at_ms';

  /// Jeda tampil ulang setelah sheet ditutup tanpa "Nanti".
  static const reofferAfter = Duration(minutes: 10);

  /// User menekan "Nanti": jangan ganggu lagi untuk versi yang sama
  /// selama 24 jam (cek berkala/resume tidak memunculkan sheet lagi).
  Future<void> snooze(String version) async {
    await preferences?.setString(_snoozedVersionKey, version);
    await preferences?.setInt(_snoozedAtKey, _now().millisecondsSinceEpoch);
  }

  bool _isSnoozed(String version) {
    final prefs = preferences;
    if (prefs == null) return false;
    if (prefs.getString(_snoozedVersionKey) != version) return false;
    final at = prefs.getInt(_snoozedAtKey) ?? 0;
    final elapsed = _now().millisecondsSinceEpoch - at;
    return elapsed >= 0 && elapsed < const Duration(hours: 24).inMilliseconds;
  }

  /// Dipanggil UI HANYA setelah sheet update benar-benar tampil.
  /// Sebelum ini check() menandai sendiri, sehingga tawaran bisa
  /// hangus tanpa pernah dilihat user.
  void markOffered(String version) {
    _lastOfferedVersion = version;
    _lastOfferedAt = _now();
  }

  bool _suppressed(String version, {required bool force}) {
    if (force) return false;
    if (_isSnoozed(version)) return true;
    return _lastOfferedVersion == version &&
        _lastOfferedAt != null &&
        _now().difference(_lastOfferedAt!) < reofferAfter;
  }

  void _diagnose(String message, {bool log = false}) {
    _lastDiagnostic = message;
    if (log && message != _lastLoggedDiagnostic) {
      _lastLoggedDiagnostic = message;
      DiagnosticLog.recordInfo(message, context: 'updater.check');
    }
  }

  ({String? etag, String? body}) _readCache() {
    final prefs = preferences;
    if (prefs == null) return (etag: null, body: null);
    final raw = prefs.getString(_cacheKey);
    if (raw != null) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        return (etag: map['etag'] as String?, body: map['body'] as String?);
      } catch (_) {
        // Cache rusak: abaikan, cek berikutnya mengisi ulang.
      }
    }
    // Migrasi cache format lama (dua kunci terpisah).
    return (
      etag: prefs.getString(_legacyEtagKey),
      body: prefs.getString(_legacyBodyKey),
    );
  }

  Future<void> _writeCache(String? etag, String body) async {
    // Satu kunci atomik: ETag dan body tidak bisa terpisah
    // (ETag baru + body lama = 304 selamanya berisi versi lama).
    await preferences?.setString(
      _cacheKey,
      jsonEncode({'etag': etag, 'body': body}),
    );
  }

  /// Parse body release API menjadi tawaran, atau null beserta
  /// alasan yang tercatat di lastDiagnostic.
  AppUpdate? _offerFromBody(
    String rawBody, {
    required String installed,
    required bool force,
    required String source,
  }) {
    final body = jsonDecode(rawBody) as Map<String, dynamic>;
    final tag = (body['tag_name'] as String? ?? '').trim();
    if (tag.isEmpty) {
      _diagnose('Cek update ($source): tag release kosong.', log: true);
      return null;
    }
    final version = tag.replaceFirst(RegExp(r'^v'), '');
    if (compareVersions(tag, installed) <= 0) {
      _diagnose(
        'Cek update ($source): terpasang $installed, terbaru $version.',
      );
      return null;
    }
    if (_suppressed(version, force: force)) {
      _diagnose(
        'Cek update ($source): $version tersedia tapi sedang '
        'di-snooze/jeda tampil ulang.',
      );
      return null;
    }
    _diagnose(
      'Cek update ($source): update $version tersedia '
      '(terpasang $installed).',
      log: true,
    );
    return AppUpdate(
      version: version,
      releaseUrl:
          body['html_url'] as String? ??
          'https://github.com/$_updateRepo/releases',
      notes: cleanReleaseNotes(body['body'] as String? ?? ''),
      assets: [
        for (final item in (body['assets'] as List? ?? const []))
          UpdateAsset.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
    );
  }

  /// Fallback tanpa API: github.com/.../releases/latest me-redirect
  /// ke /releases/tag/vX.Y.Z dan tidak kena rate limit API.
  /// Aset dibangun dari pola URL unduhan resmi yang stabil.
  Future<AppUpdate?> _offerFromRedirect({
    required String installed,
    required bool force,
  }) async {
    final request = http.Request(
      'GET',
      Uri.parse('https://github.com/$_updateRepo/releases/latest'),
    )..followRedirects = false;
    request.headers['user-agent'] = _userAgent;
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    await response.stream.drain<void>().timeout(
      const Duration(seconds: 15),
      onTimeout: () {},
    );
    final location = response.headers['location'] ?? '';
    final match = RegExp(r'/releases/tag/(v[^/]+)$').firstMatch(location);
    if (match == null) {
      _diagnose(
        'Cek update (redirect): HTTP ${response.statusCode}, '
        'tidak ada tag tujuan.',
        log: true,
      );
      return null;
    }
    final tag = match.group(1)!;
    final version = tag.replaceFirst(RegExp(r'^v'), '');
    if (compareVersions(tag, installed) <= 0) {
      _diagnose(
        'Cek update (redirect): terpasang $installed, terbaru $version.',
      );
      return null;
    }
    if (_suppressed(version, force: force)) {
      _diagnose(
        'Cek update (redirect): $version tersedia tapi sedang '
        'di-snooze/jeda tampil ulang.',
      );
      return null;
    }
    _diagnose(
      'Cek update (redirect): update $version tersedia '
      '(terpasang $installed).',
      log: true,
    );
    const names = [
      'quranx-arm64-release.apk',
      'quranx-armv7-release.apk',
      'quranx-x86_64-release.apk',
      'quranx-universal-release.apk',
      'SHA256SUMS.txt',
    ];
    // Changelog + ukuran asli tanpa API (bebas rate limit):
    // feed Atom Release dan fragmen expanded_assets. User membaca
    // apa yang di-fix/fitur baru di sheet, bukan disuruh ke GitHub.
    String? notes;
    var sizes = const <String, int>{};
    try {
      final atom = await _client
          .get(
            Uri.parse('https://github.com/$_updateRepo/releases.atom'),
            headers: {'user-agent': _userAgent},
          )
          .timeout(const Duration(seconds: 15));
      if (atom.statusCode == 200) {
        notes = parseReleaseAtomNotes(atom.body, tag);
      }
    } catch (error) {
      _diagnose('Changelog Atom gagal dimuat: $error', log: true);
    }
    try {
      final expanded = await _client
          .get(
            Uri.parse(
              'https://github.com/$_updateRepo/releases/'
              'expanded_assets/$tag',
            ),
            headers: {'user-agent': _userAgent},
          )
          .timeout(const Duration(seconds: 15));
      if (expanded.statusCode == 200) {
        sizes = parseExpandedAssetSizes(expanded.body);
      }
    } catch (error) {
      _diagnose('Ukuran aset gagal dimuat: $error', log: true);
    }
    return AppUpdate(
      version: version,
      releaseUrl: 'https://github.com/$_updateRepo/releases/tag/$tag',
      notes: notes ?? 'QuranX $version\n\nChangelog belum bisa dimuat.',
      assets: [
        for (final name in names)
          UpdateAsset(
            name: name,
            url:
                'https://github.com/$_updateRepo/releases/download/'
                '$tag/$name',
            size: sizes[name] ?? 0,
          ),
      ],
    );
  }

  static const _userAgent =
      'QuranX/$appVersion (Android; '
      '+https://github.com/XbibzOfficial777/QuranX)';

  Future<AppUpdate?> check({bool force = false}) {
    // Timer berkala + resume bisa memanggil bersamaan; satu
    // request saja yang jalan, hasilnya dipakai bersama.
    final running = _inFlight;
    if (running != null) return running;
    final future = _check(force: force);
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  Future<AppUpdate?> _check({required bool force}) async {
    final installed = await _installedVersionProvider();
    final blockedUntil = _apiBlockedUntil;
    if (blockedUntil == null || !_now().isBefore(blockedUntil)) {
      try {
        final offer = await _checkViaApi(installed: installed, force: force);
        if (offer != null) return offer;
        // API menjawab otoritatif (sudah terbaru/snooze): selesai.
        if (_apiAnswered) return null;
      } catch (error) {
        _diagnose('Cek update (API) gagal: $error', log: true);
      }
    } else {
      _diagnose(
        'Cek update: API GitHub sedang rate-limit sampai '
        '$blockedUntil, memakai jalur redirect.',
        log: true,
      );
    }
    // Jalur cadangan: body cache yang mungkin berisi versi baru,
    // lalu redirect github.com yang bebas rate limit API.
    final cachedBody = _readCache().body;
    if (cachedBody != null && cachedBody.isNotEmpty) {
      try {
        final offer = _offerFromBody(
          cachedBody,
          installed: installed,
          force: force,
          source: 'cache',
        );
        if (offer != null) return offer;
      } catch (_) {
        // Cache rusak tidak boleh menghalangi jalur redirect.
      }
    }
    try {
      return await _offerFromRedirect(installed: installed, force: force);
    } catch (error) {
      _diagnose('Cek update (redirect) gagal: $error', log: true);
      return null;
    }
  }

  bool _apiAnswered = false;

  Future<AppUpdate?> _checkViaApi({
    required String installed,
    required bool force,
  }) async {
    _apiAnswered = false;
    final cache = _readCache();
    var response = await _apiGet(cache.etag);
    if (response.statusCode == 304) {
      final cachedBody = cache.body;
      if (cachedBody != null && cachedBody.isNotEmpty) {
        _apiAnswered = true;
        return _offerFromBody(
          cachedBody,
          installed: installed,
          force: force,
          source: 'API 304',
        );
      }
      // 304 tapi body cache hilang: ulangi tanpa syarat, jangan
      // menyerah (dulu ini mengembalikan null selamanya).
      response = await _apiGet(null);
    }
    if (response.statusCode == 200) {
      await _writeCache(response.headers['etag'], response.body);
      _apiAnswered = true;
      return _offerFromBody(
        response.body,
        installed: installed,
        force: force,
        source: 'API',
      );
    }
    if (response.statusCode == 403 || response.statusCode == 429) {
      // Rate limit unauthenticated 60/jam per IP; hormati reset-nya
      // dan jangan bakar kuota dengan polling buta.
      final reset = int.tryParse(response.headers['x-ratelimit-reset'] ?? '');
      final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
      _apiBlockedUntil = reset != null
          ? DateTime.fromMillisecondsSinceEpoch(reset * 1000)
          : _now().add(
              retryAfter != null
                  ? Duration(seconds: retryAfter)
                  : const Duration(minutes: 15),
            );
      _diagnose(
        'Cek update (API): HTTP ${response.statusCode} rate-limit, '
        'jeda API sampai $_apiBlockedUntil.',
        log: true,
      );
      return null;
    }
    _diagnose(
      'Cek update (API): HTTP ${response.statusCode} tidak terduga.',
      log: true,
    );
    return null;
  }

  Future<http.Response> _apiGet(String? etag) => _client
      .get(
        Uri.parse('https://api.github.com/repos/$_updateRepo/releases/latest'),
        headers: {
          'accept': 'application/vnd.github+json',
          'user-agent': _userAgent,
          if (etag != null && etag.isNotEmpty) 'if-none-match': etag,
        },
      )
      .timeout(const Duration(seconds: 15));

  void dispose() => _client.close();
}
