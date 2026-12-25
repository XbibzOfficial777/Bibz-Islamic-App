part of '../main.dart';

class QuranXAppearance {
  const QuranXAppearance({
    this.themePreference = AppThemePreference.system,
    this.colorPreset = 'dynamic',
    this.fontFamily = 'system',
    this.textScale = 1.0,
    this.showTranslation = true,
    this.showTransliteration = true,
    this.tajwidMode = false,
    this.seasonalThemeEnabled = true,
    this.seasonalPreview = 'auto',
  });

  final AppThemePreference themePreference;
  final String colorPreset;
  final String fontFamily;
  final double textScale;
  final bool showTranslation;
  final bool showTransliteration;
  final bool tajwidMode;
  final bool seasonalThemeEnabled;

  /// 'auto' = deteksi realtime; nilai lain memaksa pratinjau tema.
  final String seasonalPreview;

  ThemeMode get themeMode {
    switch (themePreference) {
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.dark:
        return ThemeMode.dark;
      case AppThemePreference.system:
        return ThemeMode.system;
    }
  }

  /// Warna Material You dari wallpaper perangkat dipakai bila preset
  /// 'dynamic' (default). Seed ini fallback untuk preset lain/perangkat
  /// yang tidak menyediakan dynamic color.
  bool get useDynamicColor => colorPreset == 'dynamic';

  Color get seedColor {
    switch (colorPreset) {
      case 'navy':
        return const Color(0xff1e40af);
      case 'amber':
        return const Color(0xffb45309);
      case 'rose':
        return const Color(0xffbe123c);
      case 'emerald':
      default:
        return const Color(0xff0e6b55);
    }
  }

  String get resolvedFontFamily {
    switch (fontFamily) {
      case 'serif':
        return 'serif';
      case 'mono':
        return 'monospace';
      case 'system':
      default:
        return 'sans-serif';
    }
  }

  QuranXAppearance copyWith({
    AppThemePreference? themePreference,
    String? colorPreset,
    String? fontFamily,
    double? textScale,
    bool? showTranslation,
    bool? showTransliteration,
    bool? tajwidMode,
    bool? seasonalThemeEnabled,
    String? seasonalPreview,
  }) => QuranXAppearance(
    themePreference: themePreference ?? this.themePreference,
    colorPreset: colorPreset ?? this.colorPreset,
    fontFamily: fontFamily ?? this.fontFamily,
    textScale: textScale ?? this.textScale,
    showTranslation: showTranslation ?? this.showTranslation,
    showTransliteration: showTransliteration ?? this.showTransliteration,
    tajwidMode: tajwidMode ?? this.tajwidMode,
    seasonalThemeEnabled: seasonalThemeEnabled ?? this.seasonalThemeEnabled,
    seasonalPreview: seasonalPreview ?? this.seasonalPreview,
  );
}

extension AppearanceStore on LocalStore {
  QuranXAppearance appearance() {
    // Default lama sempat Monospace dan membuat seluruh UI kaku.
    // Sekali saja: nilai mono tersimpan dikembalikan ke System Sans;
    // sesudah itu user bebas memilih Monospace lagi sebagai opsi.
    var fontFamily = preferences.getString('font_family') ?? 'system';
    if (fontFamily == 'mono' &&
        !(preferences.getBool('font_default_migrated_v181') ?? false)) {
      fontFamily = 'system';
      preferences.setString('font_family', fontFamily);
      preferences.setBool('font_default_migrated_v181', true);
    }
    return QuranXAppearance(
      themePreference: themePreference(),
      colorPreset: preferences.getString('color_preset') ?? 'dynamic',
      fontFamily: fontFamily,
      textScale: preferences.getDouble('text_scale') ?? 1.0,
      showTranslation: preferences.getBool('show_translation') ?? true,
      showTransliteration: preferences.getBool('show_transliteration') ?? true,
      tajwidMode: preferences.getBool('tajwid_mode') ?? false,
      seasonalThemeEnabled:
          preferences.getBool('seasonal_theme_enabled') ?? true,
      seasonalPreview: preferences.getString('seasonal_preview') ?? 'auto',
    );
  }

  Future<void> saveAppearance(QuranXAppearance value) async {
    await Future.wait([
      setThemePreference(value.themePreference),
      preferences.setString('color_preset', value.colorPreset),
      preferences.setString('font_family', value.fontFamily),
      preferences.setDouble('text_scale', value.textScale),
      preferences.setBool('show_translation', value.showTranslation),
      preferences.setBool('show_transliteration', value.showTransliteration),
      preferences.setBool('tajwid_mode', value.tajwidMode),
      preferences.setBool('seasonal_theme_enabled', value.seasonalThemeEnabled),
      preferences.setString('seasonal_preview', value.seasonalPreview),
    ]);
  }
}
