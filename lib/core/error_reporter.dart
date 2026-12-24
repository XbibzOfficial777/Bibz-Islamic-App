part of '../main.dart';

/// Alamat tujuan laporan error QuranX.
const errorReportEmail = 'xbibzreal@xbibzofficial.my.id';

/// Endpoint HTTPS milik pengembang yang meneruskan laporan ke email di atas.
///
/// App mobile tidak bisa mengirim email langsung tanpa backend/secret, jadi
/// pengiriman otomatis hanya aktif bila endpoint ini diisi saat build:
/// `flutter build apk --dart-define=ERROR_REPORT_ENDPOINT=https://...`
/// Endpoint menerima POST JSON {to, subject, body, app, device, context}.
/// Bila kosong, laporan tetap diantrekan offline dan user bisa mengirimnya
/// manual lewat tombol email (mailto) di layar log kesalahan.
const errorReportEndpoint = String.fromEnvironment('ERROR_REPORT_ENDPOINT');

const _errorQueueKey = 'error_report_queue_v1';
const _maxQueuedReports = 20;
const _maxReportBodyLength = 12000;

/// Pesan error yang aman ditampilkan ke user: tanpa stack trace, tanpa
/// nama class internal. Detail teknis tetap tercatat di DiagnosticLog.
String friendlyErrorMessage(Object error) {
  if (error is GpsServiceDisabledException) {
    return 'Layanan lokasi/GPS perangkat sedang nonaktif. '
        'Aktifkan GPS, atau cari kota/kabupaten secara manual di bawah.';
  }
  if (error is GpsPermissionDeniedException) {
    return error.permanentlyDenied
        ? 'Izin lokasi ditolak permanen. Aktifkan izin lokasi QuranX '
              'dari Pengaturan aplikasi, atau cari kota secara manual.'
        : 'Izin lokasi diperlukan untuk jadwal sholat otomatis. '
              'Kamu juga bisa mencari kota secara manual.';
  }
  if (error is TimeoutException) {
    return 'Koneksi terlalu lama merespons. Periksa internet lalu coba lagi.';
  }
  if (error is SocketException) {
    return 'Tidak ada koneksi internet. Periksa jaringan lalu coba lagi.';
  }
  if (error is ApiException) return error.message;
  if (error is FormatException) {
    return 'Data dari server tidak sesuai format yang diharapkan. '
        'Coba lagi beberapa saat.';
  }
  if (error is FileSystemException) {
    return error.message.isEmpty
        ? 'Penyimpanan perangkat tidak dapat diakses.'
        : error.message;
  }
  if (error is PlatformException) {
    return error.message ?? 'Terjadi kesalahan pada perangkat.';
  }
  if (error is StateError) return error.message;
  return 'Terjadi kesalahan tak terduga. Detailnya tersimpan di '
      'Log kesalahan dan bisa dikirim ke pengembang.';
}

/// Antrean laporan error offline + pengiriman otomatis via endpoint
/// (bila dikonfigurasi) + fallback mailto.
class ErrorReporter {
  static SharedPreferences? _preferences;
  static bool _flushing = false;

  static bool get autoSendConfigured => errorReportEndpoint.isNotEmpty;

  static void initialize(SharedPreferences preferences) {
    _preferences = preferences;
    unawaited(flush());
  }

  static List<Map<String, dynamic>> _queue() {
    final raw = _preferences?.getStringList(_errorQueueKey) ?? const [];
    return raw
        .map((item) {
          try {
            return Map<String, dynamic>.from(jsonDecode(item) as Map);
          } catch (_) {
            return <String, dynamic>{};
          }
        })
        .where((item) => item.isNotEmpty)
        .toList();
  }

  static Future<void> _saveQueue(List<Map<String, dynamic>> queue) async {
    await _preferences?.setStringList(
      _errorQueueKey,
      queue.map(jsonEncode).toList(),
    );
  }

  static int get pendingCount => _queue().length;

  /// Dipanggil DiagnosticLog untuk setiap error. Tidak pernah melempar.
  static void enqueue({
    required String context,
    required String message,
    String? detail,
  }) {
    try {
      final queue = _queue();
      final body = (detail ?? message);
      queue.add({
        'to': errorReportEmail,
        'subject': '[QuranX] Error: $context',
        'context': context,
        'message': message,
        'body': body.length > _maxReportBodyLength
            ? body.substring(0, _maxReportBodyLength)
            : body,
        'app': 'QuranX $appVersion',
        'platform': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      });
      while (queue.length > _maxQueuedReports) {
        queue.removeAt(0);
      }
      unawaited(_saveQueue(queue).then((_) => flush()));
    } catch (_) {
      // Reporter tidak boleh membuat app ikut error.
    }
  }

  /// Kirim antrean ke endpoint bila dikonfigurasi. Tanpa endpoint,
  /// antrean dibiarkan tersimpan untuk pengiriman manual via email.
  static Future<void> flush() async {
    if (!autoSendConfigured || _flushing) return;
    _flushing = true;
    try {
      var queue = _queue();
      while (queue.isNotEmpty) {
        final report = queue.first;
        final response = await http
            .post(
              Uri.parse(errorReportEndpoint),
              headers: const {'content-type': 'application/json'},
              body: jsonEncode(report),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode < 200 || response.statusCode >= 300) break;
        queue = _queue()..removeAt(0);
        await _saveQueue(queue);
      }
    } catch (_) {
      // Offline / endpoint gagal: tetap di antrean, dicoba lagi nanti.
    } finally {
      _flushing = false;
    }
  }

  /// Buka aplikasi email user dengan laporan terisi ke alamat pengembang.
  static Future<bool> sendViaEmailApp({String? detail}) async {
    final queue = _queue();
    final body =
        detail ??
        (queue.isEmpty
            ? 'Halo, saya menemukan error di QuranX:\n\n'
            : queue.map((r) => '${r['body']}').join('\n\n---\n\n'));
    final uri = Uri(
      scheme: 'mailto',
      path: errorReportEmail,
      queryParameters: {
        'subject': '[QuranX] Laporan error',
        'body': body.length > 6000 ? body.substring(0, 6000) : body,
      },
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
