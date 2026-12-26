#!/usr/bin/env bash
# Tes render mushaf di emulator KVM: buka beberapa surah
# lewat deep link, screenshot mode gelap dan terang,
# verifikasi nama surah + legenda tajwid tampil di UI dump.
# QS. 4:12 adalah ayat dengan tanda waqf jim yang
# dilaporkan melayang; Ali 'Imran 3:4 tanda qaf-laa yang
# dilingkari user 2026-12-26; Al-Ikhlas surah pendek,
# Al-Baqarah surah panjang.
set -euo pipefail

APK=build/app/outputs/flutter-apk/app-debug.apk
PKG=com.all.bibz

adb wait-for-device
adb install -r "$APK"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true

# $1 surah, $2 ayat, $3 teks penanda di UI, $4 nama berkas
open_surah() {
  adb shell am force-stop "$PKG" || true
  adb shell am start -a android.intent.action.VIEW \
    -d "quranx://surah/$1?ayah=$2" "$PKG"
  # Tunggu surah + markup tajwid termuat dari jaringan.
  for i in $(seq 1 45); do
    sleep 2
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
    adb pull /sdcard/ui.xml "ui-$4.xml" >/dev/null 2>&1 || true
    # Dialog ANR Pixel Launcher kadang menutupi app di
    # emulator CI: ketuk "Wait" lalu buka ulang deep link.
    if grep -q "isn't responding" "ui-$4.xml" 2>/dev/null; then
      adb shell input tap 540 1359 || true
      sleep 2
      adb shell am start -a android.intent.action.VIEW \
        -d "quranx://surah/$1?ayah=$2" "$PKG" || true
    fi
    if grep -q "$3" "ui-$4.xml" 2>/dev/null && \
       grep -q "Qalqalah" "ui-$4.xml" 2>/dev/null; then
      echo "Surah $1 ayat $2 tampil setelah $((i * 2)) detik"
      sleep 3
      adb exec-out screencap -p > "screenshot-$4.png"
      return 0
    fi
  done
  echo "Surah $1 ayat $2 tidak tampil" >&2
  adb logcat -d > logcat.txt || true
  return 1
}

# Mode gelap (seperti screenshot user).
adb shell cmd uimode night yes
open_surah 4 12 "An-Nisa" mushaf-dark
open_surah 3 1 "Imran" ali-imran-dark
open_surah 112 1 "Al-Ikhlas" ikhlas-dark
open_surah 2 255 "Al-Baqarah" baqarah-dark

# Mode terang.
adb shell cmd uimode night no
open_surah 4 12 "An-Nisa" mushaf-light
open_surah 3 1 "Imran" ali-imran-light
open_surah 112 1 "Al-Ikhlas" ikhlas-light

adb logcat -d > logcat.txt || true
ls -lh screenshot-*.png
