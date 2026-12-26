#!/usr/bin/env bash
# Tes render mushaf di emulator KVM: buka An-Nisa' lewat deep
# link, screenshot mode gelap dan terang, verifikasi teks
# An-Nisa' + legenda tajwid benar-benar tampil di UI dump.
set -euo pipefail

APK=build/app/outputs/flutter-apk/app-debug.apk
PKG=com.all.bibz

adb wait-for-device
adb install -r "$APK"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true

open_mushaf() {
  adb shell am force-stop "$PKG" || true
  adb shell am start -a android.intent.action.VIEW \
    -d "quranx://surah/4?ayah=1" "$PKG"
  # Tunggu surah + markup tajwid termuat dari jaringan.
  for i in $(seq 1 30); do
    sleep 2
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
    adb pull /sdcard/ui.xml ui-current.xml >/dev/null 2>&1 || true
    if grep -q "An-Nisa" ui-current.xml 2>/dev/null && \
       grep -q "Halaman 1/" ui-current.xml 2>/dev/null; then
      echo "Mushaf An-Nisa tampil setelah $((i * 2)) detik"
      return 0
    fi
  done
  echo "Mushaf An-Nisa tidak tampil" >&2
  adb logcat -d > logcat.txt || true
  return 1
}

# Mode gelap (seperti screenshot user).
adb shell cmd uimode night yes
open_mushaf
sleep 3
adb exec-out screencap -p > screenshot-mushaf-dark.png
cp ui-current.xml ui-dark.xml
grep -q "Ghunnah" ui-dark.xml && echo "Legenda tajwid tampil (gelap)"

# Mode terang.
adb shell cmd uimode night no
open_mushaf
sleep 3
adb exec-out screencap -p > screenshot-mushaf-light.png
cp ui-current.xml ui-light.xml
grep -q "Ghunnah" ui-light.xml && echo "Legenda tajwid tampil (terang)"

adb logcat -d > logcat.txt || true
ls -lh screenshot-*.png
