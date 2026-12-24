part of '../main.dart';

const appVersion = '1.8.0';
const _updateRepo = 'XbibzOfficial777/Bibz-Islamic-App';

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.releaseUrl,
    required this.notes,
  });

  final String version;
  final String releaseUrl;
  final String notes;
}

/// Bandingkan versi semver sederhana "1.8.0" vs "v1.9.0".
int compareVersions(String a, String b) {
  List<int> parts(String value) => value
      .replaceFirst(RegExp(r'^v'), '')
      .split('.')
      .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final left = parts(a);
  final right = parts(b);
  for (var i = 0; i < 3; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  return 0;
}

/// Cek update realtime dari GitHub Releases repo ini. Dipanggil berkala
/// saat app terbuka dan setiap app kembali ke foreground, jadi prompt
/// update muncul tanpa tutup-buka aplikasi.
class UpdateChecker {
  UpdateChecker({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  String? _lastNotifiedVersion;

  Future<AppUpdate?> check({bool force = false}) async {
    try {
      final response = await _client
          .get(
            Uri.parse(
              'https://api.github.com/repos/$_updateRepo/releases/latest',
            ),
            headers: const {'accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final tag = (body['tag_name'] as String? ?? '').trim();
      if (tag.isEmpty) return null;
      if (compareVersions(tag, appVersion) <= 0) return null;
      if (!force && _lastNotifiedVersion == tag) return null;
      _lastNotifiedVersion = tag;
      return AppUpdate(
        version: tag.replaceFirst(RegExp(r'^v'), ''),
        releaseUrl:
            body['html_url'] as String? ??
            'https://github.com/$_updateRepo/releases',
        notes: (body['body'] as String? ?? '').trim(),
      );
    } catch (_) {
      // Offline / belum ada release: diam, dicoba lagi pada cek berikut.
      return null;
    }
  }

  void dispose() => _client.close();
}
