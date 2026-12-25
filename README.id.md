<div align="center">

<img src="docs/logo.png" alt="QuranX" width="160" height="160" />

# QuranX

[English](README.md) · **Bahasa Indonesia**

Aplikasi Al-Quran Android offline-first dengan mode mushaf per halaman,
jadwal sholat dan adzan yang tersinkron lokasi, serta pembaruan langsung
dari GitHub Releases. Dikembangkan oleh **Xbibz Official Technology ID**.

[![Release](https://img.shields.io/github/v/release/XbibzOfficial777/QuranX?style=flat-square)](https://github.com/XbibzOfficial777/QuranX/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/XbibzOfficial777/QuranX/android-release.yml?style=flat-square&label=CI)](https://github.com/XbibzOfficial777/QuranX/actions/workflows/android-release.yml)
[![Downloads](https://img.shields.io/github/downloads/XbibzOfficial777/QuranX/total?style=flat-square)](https://github.com/XbibzOfficial777/QuranX/releases)
[![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android-3ddc84?style=flat-square&logo=android&logoColor=white)](#unduh)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569b?style=flat-square&logo=flutter&logoColor=white)](#build-dari-source)
[![Material You](https://img.shields.io/badge/Material%20You-dynamic%20color-6750a4?style=flat-square)](#fitur)

</div>

## Fitur

- **Mode mushaf** — membaca per halaman seperti mushaf, geser halaman
  dengan animasi kertas dibuka mengikuti jari, atau mode daftar ayat
  dengan transliterasi dan terjemahan Indonesia. Ketuk ayat untuk
  terjemahan, audio, dan bookmark.
- **114 surah** — daftar surah dengan nama Arab, Makkiyah/Madaniyah,
  dan jumlah ayat; pencarian nama, nomor, juz, dan kata kunci ayat.
- **Offline-first** — surah dan audio yang sudah diunduh tetap bisa
  dibaca dan diputar tanpa jaringan; unduhan dikelola per surah dengan
  mode pilih dan hapus massal.
- **Jadwal sholat dan adzan** — lokasi dari koordinat GPS (tersimpan,
  tidak fetch ulang tiap dibuka), hitung mundur, notifikasi
  "Sedang Menunggu Adzan" di lock screen dengan tombol Hentikan, dan
  11 pilihan nada adzan dengan pratinjau.
- **Tanggal lengkap** — hari, pasaran Jawa (Legi, Pahing, Pon, Wage,
  Kliwon), tanggal Hijriah, kalender bulanan, dan catatan libur
  nasional Indonesia.
- **Tema musiman realtime** — tampilan menyesuaikan hari Jumat,
  Ramadan, Idul Fitri, Idul Adha, dan Natal (salju), bisa dinonaktifkan
  dari Pengaturan. Mode terang dan gelap mengikuti Material You.
- **Cuaca dan gempa** — cuaca dari lokasi dan data gempa BMKG beserta
  shakemap.
- **Penyimpanan terkendali** — manajemen cache dan media terunduh
  dengan ukuran nyata dan hapus massal.
- **Update dalam aplikasi** — memeriksa GitHub Releases, menampilkan
  changelog, mengunduh APK sesuai arsitektur perangkat dengan
  persentase dan resume, lalu membersihkan APK lama setelah terpasang.

## Unduh

APK tersedia di [GitHub Releases](https://github.com/XbibzOfficial777/QuranX/releases/latest),
dipecah per arsitektur:

| Berkas | Perangkat |
| --- | --- |
| `quranx-arm64-release.apk` | HP Android modern (kebanyakan perangkat) |
| `quranx-armv7-release.apk` | HP 32-bit lama |
| `quranx-x86_64-release.apk` | Emulator |
| `quranx-universal-release.apk` | Semua arsitektur dalam satu berkas |

Verifikasi berkas dengan `SHA256SUMS.txt` yang disertakan di setiap
release. Setelah terpasang, pembaruan berikutnya bisa dilakukan dari
dalam aplikasi.

## Build dari source

Prasyarat: Flutter 3.50.4, Dart 3.14, Java 17, Android SDK platform 37.

```bash
git clone https://github.com/XbibzOfficial777/QuranX.git
cd QuranX
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

Build release resmi ditandatangani melalui GitHub Actions; lihat
[workflow Android Release](.github/workflows/android-release.yml).

## Teknologi

Flutter dan Dart, Material 3 dengan dynamic color, just_audio untuk
audio ayat dan adzan, data surah dari Bibz Islamic API dengan cache
lokal tervalidasi, cuaca Open-Meteo dengan animasi
[Meteocons](https://github.com/basmilius/meteocons) karya Bas
Milius (MIT), dan data gempa BMKG.

## Kontribusi

Laporan bug dan usulan fitur diterima melalui
[Issues](https://github.com/XbibzOfficial777/QuranX/issues) dan
[Discussions](https://github.com/XbibzOfficial777/QuranX/discussions).
Baca [CONTRIBUTING.md](CONTRIBUTING.md) sebelum mengirim pull request,
dan [SECURITY.md](SECURITY.md) untuk melaporkan masalah keamanan.

## Dukungan

Pengembangan QuranX bisa didukung melalui
[Sociabuzz](https://sociabuzz.com/xbibzofficial/donate).

## Lisensi

[MIT](LICENSE) © Xbibz Official Technology ID
