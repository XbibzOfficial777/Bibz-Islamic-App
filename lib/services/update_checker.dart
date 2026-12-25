part of '../main.dart';

/// Versi bawaan build ini. WAJIB sama dengan versionName di
/// pubspec.yaml (ada test yang menjaga); hanya dipakai sebagai
/// fallback bila versi terpasang dari Android tidak terbaca.
/// Bug 1.8.7: konstanta ini tertinggal di 1.8.6 sehingga app yang
/// sudah 1.8.7 terus ditawari update 1.8.7 dan cleanup APK tidak jalan.
const appVersion = '1.8.14';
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

/// Cek update realtime dari GitHub Releases: berkala saat app terbuka
/// dan setiap kembali ke foreground, tanpa tutup-buka aplikasi.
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

  static const _etagKey = 'update_release_etag_v1';
  static const _cachedBodyKey = 'update_release_body_v1';

  static const _snoozedVersionKey = 'update_snoozed_version';
  static const _snoozedAtKey = 'update_snoozed_at_ms';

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

  Future<AppUpdate?> check({bool force = false}) async {
    try {
      // Conditional request ETag: cek berkala 2 menit tetap
      // ringan, jawaban 304 memakai body cache dan tidak
      // menghabiskan kuota API GitHub.
      final etag = preferences?.getString(_etagKey);
      final response = await _client
          .get(
            Uri.parse(
              'https://api.github.com/repos/$_updateRepo/releases/latest',
            ),
            headers: {
              'accept': 'application/vnd.github+json',
              if (etag != null && etag.isNotEmpty) 'if-none-match': etag,
            },
          )
          .timeout(const Duration(seconds: 15));
      final String rawBody;
      if (response.statusCode == 304) {
        final cached = preferences?.getString(_cachedBodyKey);
        if (cached == null || cached.isEmpty) return null;
        rawBody = cached;
      } else if (response.statusCode == 200) {
        rawBody = response.body;
        final newEtag = response.headers['etag'];
        if (newEtag != null && newEtag.isNotEmpty) {
          await preferences?.setString(_etagKey, newEtag);
          await preferences?.setString(_cachedBodyKey, rawBody);
        }
      } else {
        return null;
      }
      final body = jsonDecode(rawBody) as Map<String, dynamic>;
      final tag = (body['tag_name'] as String? ?? '').trim();
      if (tag.isEmpty) return null;
      final installed = await _installedVersionProvider();
      // Sudah di versi terbaru (atau lebih baru): tidak ditawari lagi.
      if (compareVersions(tag, installed) <= 0) return null;
      final version = tag.replaceFirst(RegExp(r'^v'), '');
      // Snooze "Nanti" hanya menahan versi yang di-snooze;
      // versi yang lebih baru tetap muncul.
      if (!force && _isSnoozed(version)) return null;
      // Sheet yang ditutup tanpa "Nanti" tidak mengunci sesi:
      // versi sama ditawari lagi setelah 30 menit, versi lebih
      // baru langsung muncul.
      if (!force &&
          _lastOfferedVersion == version &&
          _lastOfferedAt != null &&
          _now().difference(_lastOfferedAt!) <
              const Duration(minutes: 30)) {
        return null;
      }
      _lastOfferedVersion = version;
      _lastOfferedAt = _now();
      return AppUpdate(
        version: version,
        releaseUrl:
            body['html_url'] as String? ??
            'https://github.com/$_updateRepo/releases',
        notes: (body['body'] as String? ?? '').trim(),
        assets: [
          for (final item in (body['assets'] as List? ?? const []))
            UpdateAsset.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() => _client.close();
}
