<div align="center">

<img src="docs/logo.svg" alt="QuranX" width="160" height="160" />

# QuranX

**English** · [Bahasa Indonesia](README.id.md)

An offline-first Android Quran app with a page-by-page mushaf reading
mode, location-synced prayer times and adhan, and in-app updates from
GitHub Releases. Developed by **Xbibz Official Technology ID**.

[![Release](https://img.shields.io/github/v/release/XbibzOfficial777/QuranX?style=flat-square)](https://github.com/XbibzOfficial777/QuranX/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/XbibzOfficial777/QuranX/android-release.yml?style=flat-square&label=CI)](https://github.com/XbibzOfficial777/QuranX/actions/workflows/android-release.yml)
[![Downloads](https://img.shields.io/github/downloads/XbibzOfficial777/QuranX/total?style=flat-square)](https://github.com/XbibzOfficial777/QuranX/releases)
[![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android-3ddc84?style=flat-square&logo=android&logoColor=white)](#download)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569b?style=flat-square&logo=flutter&logoColor=white)](#build-from-source)
[![Material You](https://img.shields.io/badge/Material%20You-dynamic%20color-6750a4?style=flat-square)](#features)

</div>

## Features

- **Mushaf mode** — read page by page like a printed mushaf, turning
  pages with a paper-opening animation that follows your finger, or
  switch to the ayah list with transliteration and Indonesian
  translation. Tap an ayah for its translation, audio, and bookmark.
- **114 surahs** — surah list with Arabic names, Makkiyah/Madaniyah,
  and ayah counts; search by name, number, juz, or ayah keyword.
- **Offline-first** — downloaded surahs and audio stay readable and
  playable without a network; downloads are managed per surah with
  selection mode and batch delete.
- **Prayer times and adhan** — location from GPS coordinates (saved,
  never refetched on every open), countdown, a lock-screen
  "waiting for adhan" notification with a stop button, and 11 adhan
  tones with preview.
- **Complete date** — day, Javanese pasaran (Legi, Pahing, Pon, Wage,
  Kliwon), Hijri date, a monthly calendar, and Indonesian national
  holiday notes.
- **Realtime seasonal themes** — the interface adapts to Friday,
  Ramadan, Eid al-Fitr, Eid al-Adha, and Christmas (snow), and can be
  turned off in Settings. Light and dark modes follow Material You.
- **Weather and earthquakes** — location weather and BMKG earthquake
  data with shakemaps.
- **Controlled storage** — cache and downloaded-media management with
  real sizes and batch delete.
- **In-app updates** — checks GitHub Releases, shows the changelog,
  downloads the APK for your device architecture with percentage and
  resume, then cleans up the old APK after installation.

## Download

APKs are published on
[GitHub Releases](https://github.com/XbibzOfficial777/QuranX/releases/latest),
split per architecture:

| File | Device |
| --- | --- |
| `quranx-arm64-release.apk` | Modern Android phones (most devices) |
| `quranx-armv7-release.apk` | Older 32-bit phones |
| `quranx-x86_64-release.apk` | Emulators |
| `quranx-universal-release.apk` | All architectures in one file |

Verify downloads against the `SHA256SUMS.txt` included in every
release. After installing, later updates can be done from inside the
app.

## Build from source

Requirements: Flutter 3.50.4, Dart 3.14, Java 17, Android SDK
platform 37.

```bash
git clone https://github.com/XbibzOfficial777/QuranX.git
cd QuranX
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

Official release builds are signed through GitHub Actions; see the
[Android Release workflow](.github/workflows/android-release.yml).

## Technology

Flutter and Dart, Material 3 with dynamic color, just_audio for ayah
and adhan audio, surah data from the Bibz Islamic API with a validated
local cache, Open-Meteo weather with animated
[Meteocons](https://github.com/basmilius/meteocons) icons by Bas
Milius (MIT), and BMKG earthquake data.

## Contributing

Bug reports and feature requests are welcome in
[Issues](https://github.com/XbibzOfficial777/QuranX/issues) and
[Discussions](https://github.com/XbibzOfficial777/QuranX/discussions).
Read [CONTRIBUTING.md](CONTRIBUTING.md) before sending a pull request,
and [SECURITY.md](SECURITY.md) for reporting security issues.

## Support

QuranX development can be supported through
[Sociabuzz](https://sociabuzz.com/xbibzofficial/donate).

## License

[MIT](LICENSE) © Xbibz Official Technology ID
