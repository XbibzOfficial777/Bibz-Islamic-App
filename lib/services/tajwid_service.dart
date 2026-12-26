part of '../main.dart';

class TajwidResult {
  const TajwidResult({
    required this.originalText,
    required this.totalRules,
    required this.rules,
    required this.guidance,
  });

  final String originalText;
  final int totalRules;
  final List<String> rules;
  final String guidance;

  factory TajwidResult.fromJson(Map<String, dynamic> json) {
    final rawRules = (json['rulesDetected'] as List? ?? const <dynamic>[])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .map((item) => item['ruleName'] as String? ?? 'Aturan tidak bernama')
        .toList();
    return TajwidResult(
      originalText: json['originalText'] as String? ?? '',
      totalRules: json['totalRulesDetected'] as int? ?? rawRules.length,
      rules: rawRules,
      guidance: json['recitationGuidance'] as String? ?? '',
    );
  }
}

class TajwidService {
  TajwidService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<TajwidResult> analyze(String text) async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/quran/tajwid'))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('Analisis Tajwid gagal: HTTP ${response.statusCode}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true) {
      throw ApiException(body['message'] as String? ?? 'Analisis Tajwid gagal');
    }
    final result = TajwidResult.fromJson(
      Map<String, dynamic>.from(body['data'] as Map),
    );
    if (result.originalText.isEmpty) {
      throw const FormatException('Respons Tajwid tidak memiliki teks sumber');
    }
    return result;
  }
}

/// Satu potong teks Uthmani dengan kode hukum tajwidnya
/// (null = teks biasa tanpa hukum khusus).
class TajwidSegment {
  const TajwidSegment(this.code, this.text);
  final String? code;
  final String text;
}

/// Parser markup edition `quran-tajweed` AlQuran Cloud
/// (data anotasi cpfair/quran-tajweed, riwayat Hafs):
/// `[h:82[ٱ]` membuka span berkode h, `]` menutupnya.
/// Kode: h hamzat wasl, s silent, l lam syamsiyah,
/// n mad thabi'i, p mad jaiz, o mad wajib muttasil,
/// m mad lazim, g ghunnah, f ikhfa, c ikhfa syafawi,
/// a idgham bighunnah, u idgham bilaghunnah,
/// d idgham mutajanisain, b idgham mutaqaribain,
/// w idgham syafawi, i iqlab, q qalqalah.
List<TajwidSegment> parseTajwidMarkup(String markup) {
  final segments = <TajwidSegment>[];
  final stack = <String>[];
  final buffer = StringBuffer();
  void flush() {
    if (buffer.isEmpty) return;
    segments.add(
      TajwidSegment(stack.isEmpty ? null : stack.last, buffer.toString()),
    );
    buffer.clear();
  }

  var index = 0;
  while (index < markup.length) {
    final char = markup[index];
    if (char == '[') {
      final match = RegExp(r'^\[([a-z])(?::\d+)?\[')
          .firstMatch(markup.substring(index));
      if (match != null) {
        flush();
        stack.add(match.group(1)!);
        index += match.end;
        continue;
      }
    } else if (char == ']' && stack.isNotEmpty) {
      flush();
      stack.removeLast();
      index++;
      continue;
    }
    buffer.write(char);
    index++;
  }
  flush();
  return segments;
}

/// Teks Uthmani polos dari markup tajwid (tanpa kode).
String stripTajwidMarkup(String markup) =>
    parseTajwidMarkup(markup).map((segment) => segment.text).join();

/// Warna per hukum tajwid, mengikuti kelompok warna mushaf
/// tajwid cetak: mad gradasi merah/oranye, ghunnah-ikhfa
/// hijau, idgham ungu/biru, iqlab merah muda, qalqalah biru,
/// huruf senyap abu-abu. Varian gelap lebih terang agar
/// terbaca di kertas gelap.
Color tajwidRuleColor(String code, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (code) {
    'n' => dark ? const Color(0xffffab91) : const Color(0xffd84315),
    'p' => dark ? const Color(0xffffcc80) : const Color(0xffef6c00),
    'o' => dark ? const Color(0xffef9a9a) : const Color(0xffc62828),
    'm' => dark ? const Color(0xfff48fb1) : const Color(0xff880e4f),
    'g' => dark ? const Color(0xff81c784) : const Color(0xff2e7d32),
    'f' || 'c' => dark ? const Color(0xff80cbc4) : const Color(0xff00838f),
    'a' => dark ? const Color(0xffa5d6a7) : const Color(0xff388e3c),
    'u' ||
    'd' ||
    'b' => dark ? const Color(0xffb39ddb) : const Color(0xff5e35b1),
    'w' => dark ? const Color(0xff90caf9) : const Color(0xff1565c0),
    'i' => dark ? const Color(0xfff48fb1) : const Color(0xffad1457),
    'q' => dark ? const Color(0xff64b5f6) : const Color(0xff0d47a1),
    _ => dark ? const Color(0xff9e9e9e) : const Color(0xff757575),
  };
}

/// Legenda singkat yang tampil saat Mode tajwid aktif:
/// (label, kode wakil untuk warnanya).
const tajwidLegend = <(String, String)>[
  ('Mad', 'o'),
  ('Ghunnah', 'g'),
  ('Ikhfa', 'f'),
  ('Idgham', 'u'),
  ('Iqlab', 'i'),
  ('Qalqalah', 'q'),
  ('Senyap', 's'),
];

/// Markup tajwid per surah dari AlQuran Cloud, dicache di
/// SharedPreferences agar tetap berwarna saat offline.
/// Gagal ambil + tidak ada cache = null, reader jatuh ke
/// teks Arab biasa tanpa warna (tidak mengarang pewarnaan).
class TajwidMarkupService {
  TajwidMarkupService(this.preferences, {http.Client? client})
    : _client = client ?? http.Client();
  final SharedPreferences preferences;
  final http.Client _client;

  Future<Map<int, String>?> markupForSurah(int surah) async {
    final key = 'tajwid_markup_$surah';
    final cached = preferences.getString(key);
    if (cached != null) {
      try {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        return decoded.map(
          (ayah, markup) => MapEntry(int.parse(ayah), markup as String),
        );
      } catch (_) {
        // Cache rusak: ambil ulang dari jaringan di bawah.
      }
    }
    try {
      final response = await _client
          .get(
            Uri.parse(
              'https://api.alquran.cloud/v1/surah/$surah/quran-tajweed',
            ),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final ayahs = (body['data'] as Map<String, dynamic>)['ayahs'] as List;
      final markup = <int, String>{
        for (final item in ayahs)
          (item as Map<String, dynamic>)['numberInSurah'] as int:
              item['text'] as String,
      };
      if (markup.isEmpty) return null;
      await preferences.setString(
        key,
        jsonEncode(markup.map((ayah, text) => MapEntry('$ayah', text))),
      );
      return markup;
    } catch (_) {
      return null;
    }
  }
}
