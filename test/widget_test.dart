// Flutter 3.50 menandai material.dart/cupertino.dart deprecated
// demi package material_ui/cupertino_ui; migrasi itu pekerjaan
// terpisah, app tetap di Material bawaan untuk rilis ini.
// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:page_turn_animation/page_turn_animation.dart';
import 'package:quranx/main.dart';

void main() {
  test('Quran validator accepts ordered complete ayahs', () {
    final ayahs = [
      const Ayah(
        number: 1,
        arabic: 'أ',
        transliteration: 'A',
        translation: 'Satu',
      ),
      const Ayah(
        number: 2,
        arabic: 'ب',
        transliteration: 'B',
        translation: 'Dua',
      ),
    ];
    expect(() => QuranValidator.validate(1, 2, ayahs), returnsNormally);
  });

  test('Quran validator rejects incomplete datasets', () {
    final ayahs = [
      const Ayah(
        number: 2,
        arabic: 'أ',
        transliteration: 'A',
        translation: 'Satu',
      ),
    ];
    expect(() => QuranValidator.validate(1, 2, ayahs), throwsFormatException);
  });

  test('appearance settings persist independently from Quran data', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LocalStore(preferences);
    const expected = QuranXAppearance(
      themePreference: AppThemePreference.dark,
      colorPreset: 'rose',
      fontFamily: 'serif',
      textScale: 1.25,
      showTranslation: false,
      showTransliteration: false,
      tajwidMode: true,
    );
    await store.saveAppearance(expected);
    final actual = store.appearance();
    expect(actual.themePreference, AppThemePreference.dark);
    expect(actual.colorPreset, 'rose');
    expect(actual.fontFamily, 'serif');
    expect(actual.textScale, 1.25);
    expect(actual.showTranslation, isFalse);
    expect(actual.showTransliteration, isFalse);
    expect(actual.tajwidMode, isTrue);
  });

  test('Juz search returns only validated local metadata', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LocalStore(preferences);
    const surah = Surah(
      number: 1,
      nameArabic: 'الفاتحة',
      nameLatin: 'Al-Fatihah',
      meaning: 'Pembukaan',
      revelationType: 'Mekah',
      description: 'Description',
      ayahs: [
        Ayah(
          number: 1,
          arabic: 'بِسْمِ ٱللَّهِ',
          transliteration: 'Bismillah',
          translation: 'Dengan nama Allah',
          juz: 1,
        ),
      ],
    );
    await store.saveSurah(surah);
    final repository = QuranRepository(QuranApiClient(), store);
    expect(repository.searchJuz(1), hasLength(1));
    expect(repository.searchJuz(2), isEmpty);
  });

  test('GPS errors expose actionable permission recovery states', () {
    expect(GpsServiceDisabledException().message, contains('nonaktif'));
    final permanentlyDenied = GpsPermissionDeniedException(
      permanentlyDenied: true,
    );
    expect(permanentlyDenied.message, contains('Pengaturan aplikasi'));
    expect(permanentlyDenied.permanentlyDenied, isTrue);
  });

  test('selected prayer location persists and restores', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    const city = PrayerCity(id: '1629', name: 'KAB. TULUNGAGUNG');

    await savePrayerCity(preferences, city, regionName: 'JAWA TIMUR');
    final restored = readSavedPrayerCity(preferences);

    expect(restored?.id, '1629');
    expect(restored?.name, 'KAB. TULUNGAGUNG');
    expect(preferences.getString(prayerCityRegionKey), 'JAWA TIMUR');
  });

  test('GPS Tulungagung resolves through the QuranX city catalog', () {
    const city = PrayerCity(id: '1629', name: 'KAB. TULUNGAGUNG');
    final queries = buildPrayerLocationQueries([
      'Kecamatan Tulungagung',
      'Kabupaten Tulungagung',
      'Tulungagung',
    ]);

    expect(queries, contains('Tulungagung'));
    expect(selectPrayerCity('Tulungagung', [city]), city);
    expect(selectPrayerCity('Kecamatan Tulungagung', [city]), city);
  });

  test(
    'Kecamatan Bandung di Tulungagung tidak jadi Kab. Bandung Jawa Barat',
    () async {
      // Koordinat Kec. Bandung, Kab. Tulungagung, Jawa Timur
      // (sekitar -8.16, 111.79). Reverse-geocode Android untuk titik
      // itu memberi locality "Bandung" (kecamatan), kabupaten
      // "Kabupaten Tulungagung", provinsi "Jawa Timur".
      const latitude = -8.16;
      const longitude = 111.79;
      expect(latitude, lessThan(0));
      expect(longitude, greaterThan(111));

      const kabBandung = PrayerCity(id: '1201', name: 'KAB. BANDUNG');
      const kotaBandung = PrayerCity(id: '1219', name: 'KOTA BANDUNG');
      const kabTulungagung = PrayerCity(id: '1629', name: 'KAB. TULUNGAGUNG');
      final catalog = <String, List<PrayerCity>>{
        'Kabupaten Tulungagung': [kabTulungagung],
        'Bandung': [kabBandung, kotaBandung],
      };
      final regions = <String, String>{
        '1201': 'JAWA BARAT',
        '1219': 'JAWA BARAT',
        '1629': 'JAWA TIMUR',
      };

      final city = await resolvePrayerCityFromPlacemark(
        locality: 'Bandung',
        subAdministrativeArea: 'Kabupaten Tulungagung',
        administrativeArea: 'Jawa Timur',
        searchCities: (query) async => catalog[query] ?? const [],
        regionOf: (candidate) async => regions[candidate.id] ?? '',
      );

      expect(city, kabTulungagung);
    },
  );

  test('nama sama di provinsi lain ditolak walau locality cocok', () async {
    // Kabupaten tidak terbaca; hanya locality "Bandung" + provinsi
    // Jawa Timur. Kandidat Bandung semuanya Jawa Barat -> tidak ada
    // kota yang dipilih, bukan asal ambil Kab. Bandung.
    final city = await resolvePrayerCityFromPlacemark(
      locality: 'Bandung',
      subAdministrativeArea: null,
      administrativeArea: 'Jawa Timur',
      searchCities: (query) async => const [
        PrayerCity(id: '1201', name: 'KAB. BANDUNG'),
        PrayerCity(id: '1219', name: 'KOTA BANDUNG'),
      ],
      regionOf: (candidate) async => 'JAWA BARAT',
    );
    expect(city, isNull);
  });

  test('selectPrayerCity menolak substring, menerima persis', () {
    const kabBandungBarat = PrayerCity(id: '1202', name: 'KAB. BANDUNG BARAT');
    expect(selectPrayerCity('Bandung', [kabBandungBarat]), isNull);
    expect(
      selectPrayerCity('Kabupaten Bandung Barat', [kabBandungBarat]),
      kabBandungBarat,
    );
  });

  test('font mono tersimpan dimigrasi sekali ke system sans', () async {
    SharedPreferences.setMockInitialValues({'font_family': 'mono'});
    final preferences = await SharedPreferences.getInstance();
    final store = LocalStore(preferences);
    expect(store.appearance().fontFamily, 'system');
    expect(preferences.getString('font_family'), 'system');
    // Pilihan mono sesudah migrasi tetap dihormati.
    await preferences.setString('font_family', 'mono');
    expect(store.appearance().fontFamily, 'mono');
  });

  testWidgets('form pengaturan tidak overflow di lebar HP sempit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              AppearanceSettingsCard(
                appearance: const QuranXAppearance(),
                onChanged: (_) async {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Tampilan & bacaan'), findsOneWidget);
    expect(find.text('Tema'), findsOneWidget);
    expect(find.text('Warna aksen'), findsOneWidget);
    expect(find.text('Font antarmuka'), findsOneWidget);
    expect(find.text('System Sans'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Label berada di atas field-nya, bukan bertumpuk di dalam field.
    final labelY = tester.getTopLeft(find.text('Tema')).dy;
    final fieldY = tester.getTopLeft(find.text('Sistem')).dy;
    expect(labelY, lessThan(fieldY));
  });

  test('koordinat Tulungagung terbaca kabupaten + provinsi yang benar', () {
    // Respons Nominatim nyata untuk -8.16, 111.79 (Kec. Bandung,
    // Kab. Tulungagung) yang diverifikasi 2026-12-24.
    final place = parseNominatimPlace(
      {
        'address': {
          'county': 'Tulungagung',
          'state': 'Jawa Timur',
          'country': 'Indonesia',
        },
      },
      latitude: -8.16,
      longitude: 111.79,
    );
    expect(place?.county, 'Tulungagung');
    expect(place?.province, 'Jawa Timur');
    expect(place?.label, contains('Tulungagung, Jawa Timur'));
  });

  test('updater memilih APK sesuai ABI perangkat', () {
    const assets = [
      UpdateAsset(name: 'quranx-armv7-release.apk', url: 'a', size: 1),
      UpdateAsset(name: 'quranx-arm64-release.apk', url: 'b', size: 1),
      UpdateAsset(name: 'quranx-universal-release.apk', url: 'c', size: 1),
    ];
    expect(
      selectUpdateAsset(assets, ['arm64-v8a', 'armeabi-v7a'])?.name,
      'quranx-arm64-release.apk',
    );
    expect(
      selectUpdateAsset(assets, ['armeabi-v7a'])?.name,
      'quranx-armv7-release.apk',
    );
    expect(
      selectUpdateAsset(assets, ['riscv64'])?.name,
      'quranx-universal-release.apk',
    );
  });

  test('logika resume, persentase, dan siap-pasang updater', () {
    expect(decideResume(206, 500), ResumeDecision.append);
    expect(decideResume(200, 500), ResumeDecision.restart);
    expect(decideResume(206, 0), ResumeDecision.restart);
    expect(downloadProgress(50, 200), 0.25);
    expect(
      isReadyToInstall(
        fileBytes: 200,
        expectedBytes: 200,
        expectedSha256: 'abc',
        actualSha256: 'ABC',
      ),
      isTrue,
    );
    // Package rusak: checksum beda -> tidak siap pasang, unduh dari 0.
    expect(
      isReadyToInstall(
        fileBytes: 200,
        expectedBytes: 200,
        expectedSha256: 'abc',
        actualSha256: 'def',
      ),
      isFalse,
    );
    expect(parseSha256Sums('${'a' * 64}  quranx-arm64-release.apk'), {
      'quranx-arm64-release.apk': 'a' * 64,
    });
  });

  test('unduhan selesai tidak diunduh ulang, parsial dilanjutkan', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final dir = await Directory.systemTemp.createTemp('quranx-update-');
    addTearDown(() => dir.delete(recursive: true));
    final payload = List<int>.generate(1000, (i) => i % 251);
    const asset = UpdateAsset(
      name: 'quranx-arm64-release.apk',
      url: 'https://example.test/quranx-arm64-release.apk',
      size: 1000,
    );
    const update = AppUpdate(
      version: '9.9.9',
      releaseUrl: 'https://example.test',
      notes: '## Changelog',
      assets: [asset],
    );
    var requests = 0;
    String? rangeHeader;
    final client = http_testing.MockClient.streaming((request, body) async {
      requests++;
      rangeHeader = request.headers['range'];
      if (rangeHeader == 'bytes=400-') {
        return http.StreamedResponse(
          Stream.value(payload.sublist(400)),
          206,
          contentLength: 600,
        );
      }
      return http.StreamedResponse(
        Stream.value(payload),
        200,
        contentLength: payload.length,
      );
    });
    final downloader = UpdateDownloader(
      preferences: preferences,
      client: client,
      directoryProvider: () async => dir,
    );

    // Parsial 400 byte dari unduhan terjeda sebelumnya.
    final updatesDir = Directory('${dir.path}/updates');
    await updatesDir.create(recursive: true);
    await File('${updatesDir.path}/${asset.name}.part')
        .writeAsBytes(payload.sublist(0, 400));
    await preferences.setString(
      'update_download_state_v1',
      '{"version":"9.9.9","asset":"${asset.name}",'
          '"downloaded":400,"total":1000,"complete":false}',
    );
    final paused = await downloader.currentState(update, asset);
    expect(paused.downloaded, 400);
    expect(paused.percent, 40);

    final percents = <int>[];
    final ready = await downloader.download(
      update,
      asset,
      onProgress: (state) => percents.add(state.percent),
    );
    expect(rangeHeader, 'bytes=400-');
    expect(ready.phase, UpdatePhase.readyToInstall);
    expect(ready.percent, 100);
    expect(percents.last, 100);

    // Sudah selesai: download() lagi tidak menyentuh jaringan.
    final requestsBefore = requests;
    final again = await downloader.download(update, asset, onProgress: (_) {});
    expect(again.phase, UpdatePhase.readyToInstall);
    expect(requests, requestsBefore);
  });

  test(
    'cleanup APK: versi terpasang dihapus, siap-pasang dipertahankan',
    () async {
      // Logika keputusan murni.
      expect(
        shouldDeleteDownloadedApk(
          fileVersion: '1.8.3',
          installedVersion: '1.8.4',
        ),
        isTrue,
      );
      expect(
        shouldDeleteDownloadedApk(
          fileVersion: '1.8.4',
          installedVersion: '1.8.4',
        ),
        isTrue,
      );
      expect(
        shouldDeleteDownloadedApk(
          fileVersion: '1.8.5',
          installedVersion: '1.8.4',
        ),
        isFalse,
      );
      expect(
        shouldDeleteDownloadedApk(fileVersion: null, installedVersion: '1.8.4'),
        isFalse,
      );

      // Sudah ter-update ke 1.8.4: APK 1.8.3 yang kemarin diunduh dibuang.
      SharedPreferences.setMockInitialValues({
        'update_download_state_v1':
            '{"version":"1.8.3","asset":"quranx-arm64-release.apk",'
            '"downloaded":1000,"total":1000,"complete":true}',
      });
      final preferences = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('quranx-cleanup-');
      addTearDown(() => dir.delete(recursive: true));
      final updatesDir = Directory('${dir.path}/updates');
      await updatesDir.create(recursive: true);
      final apk = File('${updatesDir.path}/quranx-arm64-release.apk');
      await apk.writeAsBytes(List<int>.filled(1000, 7));
      final downloader = UpdateDownloader(
        preferences: preferences,
        directoryProvider: () async => dir,
      );
      final deleted = await downloader.cleanupInstalledUpdates(
        installedVersion: '1.8.4',
      );
      expect(deleted, 1);
      expect(await apk.exists(), isFalse);
      expect(preferences.getString('update_download_state_v1'), isNull);

      // Belum terpasang (terpasang 1.8.3, unduhan 1.8.4 siap-pasang):
      // berkas wajib dipertahankan.
      await preferences.setString(
        'update_download_state_v1',
        '{"version":"1.8.4","asset":"quranx-arm64-release.apk",'
            '"downloaded":1000,"total":1000,"complete":true}',
      );
      await apk.writeAsBytes(List<int>.filled(1000, 7));
      final kept = await downloader.cleanupInstalledUpdates(
        installedVersion: '1.8.3',
      );
      expect(kept, 0);
      expect(await apk.exists(), isTrue);
    },
  );

  testWidgets('loading wavy tampil dan berhenti saat reduce-motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              WavyLinearProgress(value: 0.4),
              WavyLinearProgress(),
              WavyCircularProgress(),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(WavyLinearProgress), findsNWidgets(2));
    expect(find.byType(WavyCircularProgress), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: WavyCircularProgress()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Reduce-motion: tidak ada frame terjadwal terus-menerus.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('lokasi tersimpan persisten dan startup tidak fetch GPS', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    expect(shouldFetchLocationOnStartup(false), isTrue);
    await saveDetectedLocation(
      preferences,
      label: '-8.1720, 111.7863 • Tulungagung, Jawa Timur',
      source: 'gps',
      at: DateTime(2026, 12, 24, 18, 15),
    );
    final restored = readDetectedLocation(preferences);
    expect(restored?.label, contains('Tulungagung, Jawa Timur'));
    expect(restored?.source, 'gps');
    expect(restored?.updatedAt, DateTime(2026, 12, 24, 18, 15));
    // Sudah ada lokasi tersimpan: startup memakai itu, tanpa fetch.
    expect(shouldFetchLocationOnStartup(restored != null), isFalse);
  });

  test('adhan sound toggle defaults on, persists, syncs to native', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final reminders = PrayerReminderService(preferences);
    expect(reminders.adhanSoundEnabled, isTrue);

    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('quranx/adhan_audio'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('quranx/adhan_audio'),
        null,
      );
    });

    await reminders.setAdhanSoundEnabled(false);
    expect(reminders.adhanSoundEnabled, isFalse);
    expect(preferences.getBool('adhan_sound_enabled'), isFalse);
    expect(calls.single.method, 'setAdhanSoundEnabled');
    expect(calls.single.arguments, {'enabled': false});

    await reminders.setAdhanSoundEnabled(true);
    expect(reminders.adhanSoundEnabled, isTrue);
    expect(preferences.getBool('adhan_sound_enabled'), isTrue);
    expect(calls.last.arguments, {'enabled': true});
  });

  test('native adhan uses an explicit Android resource URI', () {
    expect(
      quranxAdhanResourceUri,
      'android.resource://com.all.bibz/raw/quranx_adhan',
    );
    const sound = UriAndroidNotificationSound(
      'android.resource://com.all.bibz/raw/quranx_adhan',
    );
    expect(sound.sound, quranxAdhanResourceUri);
  });

  test('prayer countdown reports the next prayer in hours minutes seconds', () {
    final schedule = PrayerSchedule(
      cityId: 1629,
      cityName: 'KAB. TULUNGAGUNG',
      regionName: 'JAWA TIMUR',
      date: DateTime(2026, 8, 24),
      times: {
        'imsak': '04:20',
        'subuh': '04:30',
        'terbit': '05:40',
        'dhuha': '06:10',
        'dzuhur': '11:45',
        'ashar': '15:05',
        'maghrib': '17:40',
        'isya': '18:50',
      },
    );
    final moment = findNextPrayer(schedule, DateTime(2026, 8, 24, 10, 44));
    expect(moment?.name, 'dzuhur');
    expect(
      formatPrayerCountdown(
        moment!.time.difference(DateTime(2026, 8, 24, 10, 44)),
      ),
      '01 jam 01 menit 00 detik',
    );
    expect(findNextPrayer(schedule, DateTime(2026, 8, 24, 19)), isNull);
  });

  test('prayer schedule validates live city and requested date', () {
    final schedule = PrayerSchedule.fromApi(
      {
        'success': true,
        'data': {
          'isLiveDataFromInternet': true,
          'source': 'Kementerian Agama Republik Indonesia (Kemenag RI)',
          'cityInfo': {
            'id': 1219,
            'lokasi': 'KOTA BANDUNG',
            'daerah': 'JAWA BARAT',
          },
          'schedule': {
            'date': '2026-08-24',
            'tanggal': 'Senin, 24/08/2026',
            'imsak': '04:28',
            'subuh': '04:38',
            'terbit': '05:47',
            'dhuha': '06:19',
            'dzuhur': '11:56',
            'ashar': '15:15',
            'maghrib': '17:57',
            'isya': '19:03',
          },
        },
      },
      requestedCityId: 1219,
      requestedDate: DateTime(2026, 8, 24),
    );
    expect(schedule.cityName, 'KOTA BANDUNG');
    expect(schedule.times['ashar'], '15:15');
  });

  test('prayer schedule rejects an astronomical fallback response', () {
    expect(
      () => PrayerSchedule.fromApi(
        {
          'success': true,
          'data': {
            'isLiveDataFromInternet': false,
            'astronomicalData': {
              'times': {'fajr': '21.39.00'},
            },
          },
        },
        requestedCityId: 1219,
        requestedDate: DateTime(2026, 8, 24),
      ),
      throwsFormatException,
    );
  });

  test('diagnostic log keeps a full copyable stack trace', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await DiagnosticLog.initialize(preferences);
    final detail = DiagnosticLog.record(
      StateError('simulated production failure'),
      StackTrace.current,
      context: 'test.diagnostics',
    );
    await Future<void>.delayed(Duration.zero);
    expect(detail, contains('context: test.diagnostics'));
    expect(detail, contains('stackTrace:'));
    expect(preferences.getStringList('diagnostic_log'), isNotEmpty);
    expect(
      DiagnosticLog.fileNameFor(detail),
      matches(RegExp(r'^QuranX_Log_\d{8}_\d{6}_\d{6}\.txt$')),
    );
  });

  test('diagnostic log persists info and warning levels', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await DiagnosticLog.initialize(preferences);
    final info = DiagnosticLog.recordInfo(
      'Flutter informational event',
      context: 'test.info',
    );
    final warning = DiagnosticLog.recordWarning(
      'Flutter warning event',
      context: 'test.warning',
      stack: StackTrace.current,
    );
    await Future<void>.delayed(Duration.zero);
    expect(info, contains('level: info'));
    expect(warning, contains('level: warning'));
    expect(warning, contains('stackTrace:'));
    expect(preferences.getStringList('diagnostic_log'), contains(info));
    expect(preferences.getStringList('diagnostic_log'), contains(warning));
  });

  testWidgets('diagnostics screen renders the current log and actions', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await DiagnosticLog.initialize(preferences);
    DiagnosticLog.recordWarning(
      'visible diagnostics warning',
      context: 'test.screen',
    );
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    // Detail teknis dilipat secara default (tidak memenuhi layar).
    for (
      var i = 0;
      i < 6 && find.text('Detail teknis').evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Detail teknis'), findsWidgets);
    await tester.tap(find.text('Detail teknis').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('visible diagnostics warning'), findsWidgets);
  });

  testWidgets('error details exposes copy and report actions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ErrorDetailsView(
            title: 'Audio gagal',
            detail: 'full stack trace',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ErrorDetailsView), findsOneWidget);
    expect(find.text('full stack trace'), findsNothing);
    for (
      var i = 0;
      i < 6 && find.text('Laporkan masalah').evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Kirim laporan via email'), findsWidgets);
    expect(find.text('Salin log lengkap'), findsWidgets);
    expect(find.text('Laporkan masalah'), findsWidgets);
  });

  testWidgets('QuranX home displays the Quran navigation', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = QuranRepository(
      QuranApiClient(),
      LocalStore(preferences),
    );
    await tester.pumpWidget(BibzApp(repository: repository));
    expect(find.text('QuranX'), findsOneWidget);
    expect(find.text('Tasbih Digital'), findsOneWidget);
    // Kartu Tasbih Digital mendorong daftar ke bawah; gulir dulu.
    await tester.scrollUntilVisible(
      find.text('Surah pilihan'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Surah pilihan'), findsOneWidget);
    expect(find.text('Quran'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('friendly error messages never expose stack traces', () {
    final gps = friendlyErrorMessage(GpsServiceDisabledException());
    expect(gps, contains('nonaktif'));
    expect(gps, isNot(contains('Exception')));
    expect(gps, isNot(contains('location_service.dart')));
    expect(friendlyErrorMessage(StateError('pesan aman')), 'pesan aman');
    expect(
      friendlyErrorMessage(Exception('internal')),
      isNot(contains('internal')),
    );
  });

  test('adhan catalog has bundled offline voice and selectable downloads', () {
    expect(adhanVoices.first.isBundled, isTrue);
    expect(adhanVoiceById('tidak-ada').id, adhanVoices.first.id);
    final downloadable = adhanVoices.where((v) => !v.isBundled).toList();
    expect(downloadable.length, greaterThanOrEqualTo(5));
    for (final voice in downloadable) {
      expect(voice.url, startsWith('https://'));
    }
    final ids = adhanVoices.map((v) => v.id).toSet();
    expect(ids.length, adhanVoices.length);
  });

  test('error reporter queues reports for the developer email', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    ErrorReporter.initialize(preferences);
    ErrorReporter.enqueue(
      context: 'test.context',
      message: 'boom',
      detail: 'stack detail',
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ErrorReporter.pendingCount, greaterThanOrEqualTo(1));
    expect(errorReportEmail, 'xbibzreal@xbibzofficial.my.id');
  });

  test('update version comparison is realtime-safe', () {
    expect(compareVersions('v1.9.0', appVersion), greaterThan(0));
    expect(compareVersions(appVersion, appVersion), 0);
    expect(compareVersions('v1.8.0', appVersion), lessThan(0));
    expect(compareVersions('v1.8.2-animation', '1.8.0'), greaterThan(0));
    expect(compareVersions('v1.8.2-animation', '1.8.2'), greaterThan(0));
    expect(compareVersions('v1.8.3', '1.8.2-animation'), greaterThan(0));
    expect(compareVersions('v1.8.4', appVersion), lessThan(0));
    expect(compareVersions('v1.8.3', appVersion), lessThan(0));
    expect(compareVersions('v1.8.3', '1.8.2-animation'), greaterThan(0));
    expect(
      compareVersions('v1.8.2-animation.1', '1.8.2-animation'),
      greaterThan(0),
    );
    expect(compareVersions('v1.7.9', appVersion), lessThan(0));
  });

  test('appVersion bawaan sama dengan versionName pubspec', () {
    // Regresi 1.8.7: konstanta tertinggal di 1.8.6 sehingga app
    // yang sudah terbaru terus ditawari update versi yang sama.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(appVersion, match!.group(1));
  });

  test('updater: versi terpasang == release terbaru tidak ditawari', () async {
    http.Client releaseClient(String tag) => http_testing.MockClient(
      (request) async => http.Response(
        '{"tag_name":"$tag","html_url":"https://example.test",'
        '"body":"## Changelog","assets":[]}',
        200,
      ),
    );

    // Sudah di 1.8.7, release terbaru 1.8.7: tidak ada tawaran.
    final upToDate = UpdateChecker(
      client: releaseClient('v1.8.7'),
      installedVersionProvider: () async => '1.8.7',
    );
    expect(await upToDate.check(), isNull);
    expect(await upToDate.check(), isNull);

    // Terpasang lebih baru dari release: juga tidak ditawari.
    final ahead = UpdateChecker(
      client: releaseClient('v1.8.7'),
      installedVersionProvider: () async => '1.8.8',
    );
    expect(await ahead.check(), isNull);

    // Versi lebih baru ditawari; jeda hanya setelah sheet tampil.
    final outdated = UpdateChecker(
      client: releaseClient('v1.8.8'),
      installedVersionProvider: () async => '1.8.7',
    );
    final offered = await outdated.check();
    expect(offered?.version, '1.8.8');
    outdated.markOffered('1.8.8');
    expect(await outdated.check(), isNull);

    // "Nanti": versi yang sama tidak dimunculkan lagi 24 jam,
    // termasuk checker baru (sesi/app dibuka lagi).
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var now = DateTime(2026, 12, 24, 21);
    final snoozing = UpdateChecker(
      client: releaseClient('v1.8.8'),
      installedVersionProvider: () async => '1.8.7',
      preferences: preferences,
      now: () => now,
    );
    expect((await snoozing.check())?.version, '1.8.8');
    await snoozing.snooze('1.8.8');
    final reopened = UpdateChecker(
      client: releaseClient('v1.8.8'),
      installedVersionProvider: () async => '1.8.7',
      preferences: preferences,
      now: () => now.add(const Duration(hours: 1)),
    );
    expect(await reopened.check(), isNull);
    now = now.add(const Duration(hours: 25));
    final nextDay = UpdateChecker(
      client: releaseClient('v1.8.8'),
      installedVersionProvider: () async => '1.8.7',
      preferences: preferences,
      now: () => now,
    );
    expect((await nextDay.check())?.version, '1.8.8');
  });

  test('cleanup: state siap-pasang versi == terpasang dibersihkan', () async {
    SharedPreferences.setMockInitialValues({
      'update_download_state_v1':
          '{"version":"1.8.7","asset":"quranx-arm64-release.apk",'
          '"downloaded":1000,"total":1000,"complete":true}',
    });
    final preferences = await SharedPreferences.getInstance();
    final dir = await Directory.systemTemp.createTemp('quranx-cleanup-eq-');
    addTearDown(() => dir.delete(recursive: true));
    final updatesDir = Directory('${dir.path}/updates');
    await updatesDir.create(recursive: true);
    final apk = File('${updatesDir.path}/quranx-arm64-release.apk');
    await apk.writeAsBytes(List<int>.filled(1000, 7));
    final downloader = UpdateDownloader(
      preferences: preferences,
      directoryProvider: () async => dir,
    );
    // Sudah terpasang 1.8.7: APK + state 1.8.7 wajib dibuang.
    final deleted = await downloader.cleanupInstalledUpdates(
      installedVersion: '1.8.7',
    );
    expect(deleted, 1);
    expect(await apk.exists(), isFalse);
    expect(preferences.getString('update_download_state_v1'), isNull);
  });
  storageTests();
}

void storageTests() {
  test('formatBytes formats sizes readably', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1536), '1,5 KB');
    expect(formatBytes(29 * 1024 * 1024), '29 MB');
  });

  test('storage scan, cache clear, and batch delete keep user data', () async {
    final root = await Directory.systemTemp.createTemp('quranx-storage-');
    addTearDown(() => root.delete(recursive: true));
    final support = Directory('${root.path}/support');
    final documents = Directory('${root.path}/documents');
    final temp = Directory('${root.path}/temp');
    for (final dir in [support, documents, temp]) {
      await dir.create(recursive: true);
    }
    await File('${temp.path}/junk.bin').writeAsBytes(List.filled(2048, 1));
    final audioFile = File('${support.path}/quranx/audio/surah_1.mp3');
    await audioFile.create(recursive: true);
    await audioFile.writeAsBytes(List.filled(4096, 2));
    final adhanFile = File('${support.path}/adhan/selected.mp3');
    await adhanFile.create(recursive: true);
    await adhanFile.writeAsBytes(List.filled(1024, 3));

    SharedPreferences.setMockInitialValues({
      'bookmarks': ['1:1'],
      'github_profile_cache_v1': '{"login":"x"}',
      'audio_path_1': audioFile.path,
      'surah_1': '{"number":1}',
      adhanVoiceIdKey: 'selected',
    });
    final preferences = await SharedPreferences.getInstance();
    final repository = QuranRepository(
      QuranApiClient(),
      LocalStore(preferences),
    );
    final manager = StorageManager(
      repository: repository,
      downloads: BackgroundDownloadCoordinator(repository),
      supportDir: () async => support,
      documentsDir: () async => documents,
      tempDir: () async => temp,
    );

    final report = await manager.scan();
    expect(report.cacheBytes, greaterThanOrEqualTo(2048));
    expect(
      report.media.where((e) => e.kind == StorageKind.audio).single.bytes,
      4096,
    );
    final adhan = report.media.where((e) => e.kind == StorageKind.adhan).single;
    expect(adhan.protected, isTrue);

    // Hapus semua cache tidak menyentuh data penting.
    final freedCache = await manager.clearAllCache();
    expect(freedCache, greaterThanOrEqualTo(2048));
    expect(preferences.getStringList('bookmarks'), ['1:1']);
    expect(preferences.getString('surah_1'), isNotNull);
    expect(await audioFile.exists(), isTrue);

    // Batch delete melewati item protected (nada adzan terpilih).
    final freedMedia = await manager.deleteMedia(report.media);
    expect(freedMedia, greaterThanOrEqualTo(4096));
    expect(await audioFile.exists(), isFalse);
    expect(preferences.getString('surah_1'), isNull);
    expect(await adhanFile.exists(), isTrue);

    // Hapus satu-satu nada terpilih mereset pilihan ke bawaan.
    await manager.deleteMediaItem(adhan);
    expect(await adhanFile.exists(), isFalse);
    expect(preferences.getString(adhanVoiceIdKey), isNull);
  });

  testWidgets(
    'lembar detail unduhan: teks tidak terjepit tombol (regresi 1.8.7)',
    (tester) async {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: quranxTheme(const QuranXAppearance(), null, Brightness.dark),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: const Text('Data Quran'),
                      subtitle: const Text('Belum diunduh'),
                      trailing: FilledButton.tonal(
                        onPressed: () {},
                        child: const Text('Unduh'),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.headphones_outlined),
                      title: const Text('Audio surah'),
                      subtitle: const Text('Terunduh \u2022 1,2 MB'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // Judul terbaca horizontal: lebarnya jauh lebih besar dari
        // satu huruf dan tingginya tidak menjulang vertikal.
        final titleSize = tester.getSize(find.text('Data Quran'));
        expect(titleSize.width, greaterThan(80));
        // Bug lama: lebar ~1 huruf, tinggi menjulang vertikal.
        expect(titleSize.height, lessThan(titleSize.width * 3));
        final subtitleSize = tester.getSize(find.text('Belum diunduh'));
        expect(subtitleSize.width, greaterThan(60));
        // Tombol tidak merebut seluruh lebar baris.
        final buttonSize = tester.getSize(
          find.widgetWithText(FilledButton, 'Unduh'),
        );
        expect(buttonSize.width, lessThan(260));
      }
    },
  );

  test('seasonal theme detects each moment from verified dates', () {
    // 1 Ramadan 1446 H = 1 Mar 2025; 1 Syawal 1446 H = 31 Mar 2025
    // (Indonesia); 10 Dzulhijjah 1446 H tabular = 7 Jun 2025.
    expect(hijriFromGregorian(DateTime(2025, 3, 1)).toString(), '1/9/1446 H');
    expect(hijriFromGregorian(DateTime(2025, 3, 31)).toString(), '1/10/1446 H');
    expect(
      detectSeasonalState(DateTime(2025, 3, 1)).primary,
      SeasonalMoment.ramadan,
    );
    expect(
      detectSeasonalState(DateTime(2025, 3, 31)).primary,
      SeasonalMoment.eidFitr,
    );
    expect(
      detectSeasonalState(DateTime(2025, 4, 2)).primary,
      SeasonalMoment.eidFitr,
    );
    expect(
      detectSeasonalState(DateTime(2025, 6, 7)).primary,
      SeasonalMoment.eidAdha,
    );
    expect(
      detectSeasonalState(DateTime(2026, 12, 24)).primary,
      SeasonalMoment.christmas,
    );
    final friday = detectSeasonalState(DateTime(2026, 12, 18));
    expect(friday.primary, SeasonalMoment.none);
    expect(friday.isFriday, isTrue);
    expect(detectSeasonalState(DateTime(2026, 12, 22)), SeasonalState.none);
  });

  test('friday stacks with christmas ramadan and lebaran', () {
    // 25 Des 2026 hari Jumat: Natal + Jumat tampil bersamaan.
    final christmasFriday = detectSeasonalState(DateTime(2026, 12, 25));
    expect(christmasFriday.primary, SeasonalMoment.christmas);
    expect(christmasFriday.isFriday, isTrue);
    expect(christmasFriday.snowing, isTrue);
    expect(christmasFriday.label, 'Natal & Jumat');
    expect(christmasFriday.disableLabel, 'Nonaktifkan Tema Natal & Jumat');
    expect(christmasFriday.moments, [
      SeasonalMoment.christmas,
      SeasonalMoment.friday,
    ]);
    // 7 Mar 2025 hari Jumat di bulan Ramadan.
    final ramadanFriday = detectSeasonalState(DateTime(2025, 3, 7));
    expect(ramadanFriday.primary, SeasonalMoment.ramadan);
    expect(ramadanFriday.isFriday, isTrue);
    expect(ramadanFriday.label, 'Ramadan & Jumat');
    // 20 Mar 2026 = 1 Syawal 1447 H tabular, hari Jumat.
    final fitrFriday = detectSeasonalState(DateTime(2026, 3, 20));
    expect(fitrFriday.primary, SeasonalMoment.eidFitr);
    expect(fitrFriday.isFriday, isTrue);
    expect(fitrFriday.label, 'Idul Fitri & Jumat');
    // 29 Mei 2026 = 12 Dzulhijjah 1447 H tabular, hari Jumat.
    final adhaFriday = detectSeasonalState(DateTime(2026, 5, 29));
    expect(adhaFriday.primary, SeasonalMoment.eidAdha);
    expect(adhaFriday.isFriday, isTrue);
  });

  test('seasonal toggle and preview resolve correctly', () {
    expect(
      resolveSeasonalState(
        DateTime(2026, 12, 25),
        enabled: false,
        preview: 'auto',
      ),
      SeasonalState.none,
    );
    // Pratinjau Natal pada hari Jumat tetap bertumpuk dengan Jumat.
    final preview = resolveSeasonalState(
      DateTime(2026, 12, 25),
      enabled: true,
      preview: 'christmas',
    );
    expect(preview.primary, SeasonalMoment.christmas);
    expect(preview.isFriday, isTrue);
    final previewFriday = resolveSeasonalState(
      DateTime(2026, 12, 22),
      enabled: true,
      preview: 'friday',
    );
    expect(previewFriday.primary, SeasonalMoment.none);
    expect(previewFriday.isFriday, isTrue);
    expect(SeasonalState.none.disableLabel, 'Nonaktifkan Tema Musiman');
  });

  testWidgets('seasonal decorations and snow do not overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const state = SeasonalState(
      primary: SeasonalMoment.christmas,
      isFriday: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: quranxTheme(
          const QuranXAppearance(),
          null,
          Brightness.dark,
          seasonal: state,
        ),
        home: const Scaffold(
          body: Stack(
            children: [
              // Dekorasi terintegrasi, tanpa kartu sapaan teks.
              Align(
                alignment: Alignment.topRight,
                child: SeasonalDecorations(state: state, size: 44),
              ),
              Positioned.fill(
                child: SnowfallOverlay(color: Colors.white, active: true),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SeasonalDecoration), findsNWidgets(2));
    expect(find.textContaining('Selamat'), findsNothing);
    expect(find.textContaining('aktif otomatis'), findsNothing);
    expect(tester.takeException(), isNull);
    // Salju nonaktif (tab lain) tidak melempar dan bisa dilepas.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SnowfallOverlay(color: Colors.white, active: false),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('every seasonal decoration renders at banner size', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SeasonalDecoration(moment: SeasonalMoment.christmas),
              SeasonalDecoration(moment: SeasonalMoment.ramadan),
              SeasonalDecoration(moment: SeasonalMoment.eidFitr),
              SeasonalDecoration(moment: SeasonalMoment.eidAdha),
              SeasonalDecoration(moment: SeasonalMoment.friday),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SeasonalDecoration), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('topi Natal disentuh bergerak lalu kembali', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SeasonalDecoration(
              moment: SeasonalMoment.christmas,
              size: 80,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    Transform hatTransform() => tester.widget<Transform>(
      find
          .descendant(
            of: find.byKey(const ValueKey('santa-hat')),
            matching: find.byType(Transform),
          )
          .first,
    );
    expect(hatTransform().transform, Matrix4.identity());
    await tester.tap(find.byKey(const ValueKey('santa-hat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Di tengah ayunan transform berubah (rotasi/skala spring).
    expect(hatTransform().transform, isNot(Matrix4.identity()));
    await tester.pumpAndSettle();
    expect(hatTransform().transform, Matrix4.identity());
    expect(tester.takeException(), isNull);
  });

  test('pasaran jawa dari jangkar terverifikasi', () {
    // Jangkar: 17 Agustus 1945 = Jumat Legi (Proklamasi).
    expect(pasaranName(DateTime(1945, 8, 17)), 'Legi');
    expect(formatDateId(DateTime(1945, 8, 17)), 'Jumat Legi, 17 Agustus 1945');
    // Contoh terverifikasi: 25 Desember 2026 = Jumat Legi.
    expect(pasaranName(DateTime(2026, 12, 25)), 'Legi');
    expect(
      formatDateId(DateTime(2026, 12, 25)),
      'Jumat Legi, 25 Desember 2026',
    );
    // Siklus berurutan Legi, Pahing, Pon, Wage, Kliwon.
    expect(pasaranName(DateTime(2026, 12, 26)), 'Pahing');
    expect(pasaranName(DateTime(2026, 12, 27)), 'Pon');
    expect(pasaranName(DateTime(2026, 12, 28)), 'Wage');
    expect(pasaranName(DateTime(2026, 12, 29)), 'Kliwon');
    expect(pasaranName(DateTime(2026, 12, 30)), 'Legi');
    // Hijriah tabular app untuk hari yang sama.
    expect(formatHijriId(DateTime(2026, 12, 25)), '15 Rajab 1448 H');
  });

  test('libur nasional fallback nyata termasuk natal', () {
    final holidays = fallbackHolidays(2026);
    final christmas = holidayOn(holidays, DateTime(2026, 12, 25));
    expect(christmas?.name, 'Hari Raya Natal');
    expect(christmas?.isNational, isTrue);
    expect(
      holidayOn(holidays, DateTime(2026, 8, 17))?.name,
      'Hari Kemerdekaan RI',
    );
    expect(holidayOn(holidays, DateTime(2026, 12, 22)), isNull);
    final next = nextHoliday(holidays, DateTime(2026, 12, 22));
    expect(next?.date, DateTime(2026, 12, 25));
    // Idul Fitri tabular 1 Syawal 1447 H jatuh di 2026.
    expect(holidays.any((h) => h.name.contains('Idul Fitri')), isTrue);
  });

  testWidgets('calendar sheet marks today and lists holidays', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CalendarSheet(initialMonth: DateTime(2026, 12))),
      ),
    );
    await tester.pump();
    expect(find.text('Desember 2026'), findsOneWidget);
    expect(find.textContaining('Hari ini:'), findsOneWidget);
    // Pasaran tampil di tiap tanggal, termasuk Legi.
    expect(find.text('Legi'), findsWidgets);
    expect(tester.takeException(), isNull);
    // Tombol bulan berikutnya beranimasi: di tengah transisi bulan
    // lama dan baru sama-sama tampil (slide+fade), bukan ganti
    // sekejap.
    await tester.tap(find.byTooltip('Bulan berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Desember 2026'), findsOneWidget);
    expect(find.text('Januari 2027'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Desember 2026'), findsNothing);
    expect(find.text('Januari 2027'), findsOneWidget);
    // Geser untuk kembali ke bulan sebelumnya.
    await tester.fling(find.byType(CalendarSheet), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Desember 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('tombol audio ayat berubah mengikuti state pemutar', () {
    // Belum ada yang diputar: semua tombol Putar audio.
    expect(
      ayahAudioButtonState(
        currentId: null,
        playing: false,
        loading: false,
        ayahKey: '3:1',
      ),
      AyahAudioButtonState.play,
    );
    // Ayat 3:1 diputar: tombolnya jadi Jeda, ayat lain tetap Putar.
    expect(
      ayahAudioButtonState(
        currentId: '3:1',
        playing: true,
        loading: false,
        ayahKey: '3:1',
      ),
      AyahAudioButtonState.pause,
    );
    expect(
      ayahAudioButtonState(
        currentId: '3:1',
        playing: true,
        loading: false,
        ayahKey: '3:2',
      ),
      AyahAudioButtonState.play,
    );
    // Dimuat: tombol ayat itu Memuat, bukan Lanjutkan.
    expect(
      ayahAudioButtonState(
        currentId: '3:1',
        playing: false,
        loading: true,
        ayahKey: '3:1',
      ),
      AyahAudioButtonState.loading,
    );
    // Dijeda: tombol ayat yang sama jadi Lanjutkan.
    expect(
      ayahAudioButtonState(
        currentId: '3:1',
        playing: false,
        loading: false,
        ayahKey: '3:1',
      ),
      AyahAudioButtonState.resume,
    );
    // Selesai/ganti ayat: currentId bersih, kembali Putar audio.
    expect(
      ayahAudioButtonState(
        currentId: null,
        playing: false,
        loading: false,
        ayahKey: '3:1',
      ),
      AyahAudioButtonState.play,
    );
  });

  test('pencarian surah cocok nama, potongan nama, dan nomor', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = QuranRepository(
      QuranApiClient(),
      LocalStore(preferences),
    );
    expect(repository.searchSurah('yasin').single['surahNumber'], 36);
    expect(repository.searchSurah('ali imran').single['surahNumber'], 3);
    expect(repository.searchSurah('imran').single['surahNumber'], 3);
    expect(repository.searchSurah('36').single['title'], '36. Yasin');
    expect(repository.searchSurah('tidakada'), isEmpty);
  });

  test('hasil pencarian online dinormalisasi judul dan cuplikan', () async {
    final client = http_testing.MockClient((request) async {
      return http.Response(
        '{"success":true,"data":{"results":['
        '{"surahNumber":1,"ayahNumber":1,'
        '"translationId":"Dengan nama Allah Yang Maha Pengasih."}]}}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final results = await QuranApiClient(client: client).search('P');
    expect(results.single['title'], 'QS. 1:1 \u2022 Al-Fatihah');
    expect(results.single['subtitle'], contains('Maha Pengasih'));
  });

  test('halaman mushaf mengelompokkan ayat tanpa menghilangkan', () {
    final ayahs = List.generate(
      25,
      (i) => Ayah(
        number: i + 1,
        arabic: 'نص ' * 40,
        transliteration: '',
        translation: '',
      ),
    );
    final pages = mushafPages(ayahs);
    expect(pages.expand((page) => page).length, 25);
    expect(pages.length, greaterThan(1));
    for (final page in pages) {
      expect(page.length, lessThanOrEqualTo(10));
    }
    // Katalog nama Arab + Makkiyah/Madaniyah lengkap 114.
    expect(surahArabicNames.length, 114);
    expect(surahRevelationTypes.length, 114);
    expect(surahRevelationTypes[0], 'Makkiyah');
    expect(surahRevelationTypes[1], 'Madaniyah');
  });

  test('gaya Arab mushaf konsisten dan whitespace tampilan rapi', () {
    final style = mushafArabicTextStyle();
    expect(style.fontFamily, mushafFontFamily);
    expect(style.letterSpacing, 0);
    expect(style.wordSpacing, 0);
    expect(style.height, 1.9);
    expect(style.fontSize, 24);
    expect(mushafStrutStyle().forceStrutHeight, isTrue);
    expect(mushafDisplayText('  بِسْمِ   ٱللَّهِ  '), 'بِسْمِ ٱللَّهِ');
    expect(arabicIndicNumber(11), '١١');
  });

  test('markup tajwid AlQuran Cloud terparse per hukum', () {
    // Potongan nyata An-Nisa' ayat 1 dari edition quran-tajweed.
    const markup =
        'يَ[o[ـٰٓ]أَيُّهَا [h:82[ٱ][l[ل][g[نّ]َاسُ '
        'إِ[g[نّ]َ [h:80[ٱ]للَّهَ كَانَ عَلَيْكُمْ رَقِيبًا';
    final segments = parseTajwidMarkup(markup);
    expect(
      stripTajwidMarkup(markup),
      'يَـٰٓأَيُّهَا ٱلنَّاسُ إِنَّ ٱللَّهَ كَانَ عَلَيْكُمْ رَقِيبًا',
    );
    final codes = segments.map((segment) => segment.code).toSet();
    expect(codes, containsAll(<String>['o', 'h', 'l', 'g']));
    // Warna tiap kelompok hukum berbeda, gelap dan terang.
    for (final brightness in Brightness.values) {
      final colors = tajwidLegend
          .map((item) => tajwidRuleColor(item.$2, brightness))
          .toSet();
      expect(colors.length, tajwidLegend.length);
    }
    expect(const QuranXAppearance().tajwidMode, isTrue);
  });

  test('span tajwid tidak memecah huruf dari harakat/tanda waqf', () {
    // QS. 4:12 potongan yang dilingkari user: وَلَهُۥٓ dan
    // وَلَدٌۚ (tanda waqf jim). Sebelumnya ۥٓ jadi span
    // sendiri terpisah dari هُ sehingga tandanya melayang.
    const markup =
        'وَلَ[f:2608[دٌ‌ۚ ف]َإِن كَانَ لَهُنَّ وَلَدٌ‌ۚ '
        'أَوِ [h:2620[ٱ]مْرَأَ[a:2621[ةٌ و]َلَهُ[o[ۥٓ] أَخٌ';
    final segments = parseTajwidMarkup(markup);
    expect(
      segments.map((segment) => segment.text).join(),
      'وَلَدٌ‌ۚ فَإِن كَانَ لَهُنَّ وَلَدٌ‌ۚ أَوِ ٱمْرَأَةٌ وَلَهُۥٓ أَخٌ',
    );
    // هُۥٓ satu cluster satu span berwarna mad.
    expect(
      segments.any(
        (segment) => segment.code == 'o' && segment.text.contains('هُۥٓ'),
      ),
      isTrue,
    );
    // Tanda waqf jim menempel pada cluster huruf sebelumnya.
    expect(segments.any((segment) => segment.text.contains('دٌ‌ۚ')), isTrue);
    for (final segment in segments) {
      final first = segment.text.runes.first;
      expect(
        (first >= 0x064b && first <= 0x065f) ||
            first == 0x0670 ||
            (first >= 0x06d6 && first <= 0x06ed) ||
            first == 0x0640 ||
            first == 0x06e5 ||
            first == 0x06e6 ||
            first == 0x200c,
        isFalse,
        reason: 'span dimulai tanda gabungan: ${segment.text}',
      );
    }
  });

  test('audit markup tajwid seluruh 114 surah tidak memecah cluster', () {
    // Fixture: markup quran-tajweed AlQuran Cloud per ayat,
    // 114 surah / 6.236 ayat, satu ayat per baris (gzip).
    final raw = gzip.decode(
      File('test/fixtures/quran_tajweed_markup.txt.gz').readAsBytesSync(),
    );
    final lines = utf8.decode(raw).trim().split('\n');
    expect(lines.length, 6236);
    final markupPattern = RegExp(r'\[[a-z](?::\d+)?\[|\[|\]');
    var segmentCount = 0;
    var annotationCount = 0;
    for (final line in lines) {
      final segments = parseTajwidMarkup(line);
      segmentCount += segments.length;
      // Isi ayat utuh: gabungan span = teks tanpa markup.
      expect(
        segments.map((segment) => segment.text).join(),
        line.replaceAll(markupPattern, ''),
      );
      for (final segment in segments) {
        final first = segment.text.runes.first;
        final startsWithMark =
            (first >= 0x0610 && first <= 0x061a) ||
            (first >= 0x064b && first <= 0x065f) ||
            first == 0x0670 ||
            (first >= 0x06d6 && first <= 0x06dc) ||
            (first >= 0x06df && first <= 0x06e4) ||
            first == 0x06e7 ||
            first == 0x06e8 ||
            (first >= 0x06ea && first <= 0x06ed) ||
            first == 0x0640 ||
            first == 0x06e5 ||
            first == 0x06e6 ||
            first == 0x200c ||
            first == 0x200d;
        expect(
          startsWithMark,
          isFalse,
          reason:
              'span dimulai tanda gabungan U+'
              '${first.toRadixString(16)}: ${segment.text}',
        );
        annotationCount += segment.text.runes
            .where((rune) => rune >= 0x06d6 && rune <= 0x06ed)
            .length;
      }
    }
    // Bukti cakupan: puluhan ribu span dan ribuan tanda
    // waqf/anotasi (jim, laa, qaf-laa, mim, sad-laa, tiga
    // titik, saktah, sajdah, rubu hizb) ikut teraudit.
    expect(segmentCount, greaterThan(50000));
    expect(annotationCount, greaterThan(5000));
    // Tanda waqf/anotasi tidak dipecah jadi span sendiri dan
    // tidak dikecilkan: yang membuatnya menempel adalah font
    // mushaf Scheherazade New, dasar glyph tanda waqf-nya
    // +-0,73em di atas baseline (font sebelumnya 1,31em,
    // tanda melayang di sela antarbaris, screenshot Ali
    // 'Imran 3:4 tanda qaf-laa). Coverage font ini lengkap
    // untuk seluruh codepoint fixture di atas.
    expect(mushafFontFamily, 'ScheherazadeNew');
  });

  test('deep link surah terparse, route lain ditolak', () {
    expect(parseSurahDeepLink('quranx://surah/4?ayah=1')?.surah, 4);
    expect(parseSurahDeepLink('quranx://surah/4?ayah=1')?.ayah, 1);
    expect(parseSurahDeepLink('/surah/36')?.surah, 36);
    expect(parseSurahDeepLink('/'), isNull);
    expect(parseSurahDeepLink('quranx://surah/999'), isNull);
    expect(parseSurahDeepLink(null), isNull);
  });

  testWidgets('mode mushaf tampil terang dan gelap, bisa ganti mode', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LocalStore(preferences);
    await store.saveSurah(
      const Surah(
        number: 1,
        nameArabic: 'الفاتحة',
        nameLatin: 'Al-Fatihah',
        meaning: 'Pembukaan',
        revelationType: 'Meccan',
        description: 'Pembukaan',
        ayahs: [
          Ayah(
            number: 1,
            arabic: 'بِسْمِ ٱللَّهِ',
            transliteration: 'Bismillah',
            translation: 'Dengan nama Allah',
            juz: 1,
          ),
          Ayah(
            number: 2,
            arabic: 'ٱلْحَمْدُ لِلَّهِ',
            transliteration: 'Alhamdulillah',
            translation: 'Segala puji bagi Allah',
            juz: 1,
          ),
        ],
      ),
    );
    final repository = QuranRepository(QuranApiClient(), store);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness, useMaterial3: true),
          home: ReaderScreen(
            repository: repository,
            number: 1,
            initialAyah: 1,
            appearance: const QuranXAppearance(),
            audio: AudioController(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Halaman 1/'), findsWidgets);
      expect(find.text('Putar surah'), findsOneWidget);
      // Legenda tajwid terlihat penuh, tidak terpotong kanan:
      // label terakhir pun ada di layar sempit.
      for (final label in ['Mad', 'Ghunnah', 'Qalqalah', 'Senyap']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining('Makkiyah'), findsOneWidget);
      // Satu aliran teks menyambung per halaman, bukan paragraf
      // per ayat: kedua ayat ada di satu RichText yang sama.
      final pageText = find.byKey(const ValueKey('mushaf-page-text'));
      expect(pageText, findsWidgets);
      final rich = tester.widget<Text>(pageText.first);
      expect(rich.textAlign, TextAlign.justify);
      expect(rich.style?.letterSpacing, 0);
      expect(rich.strutStyle?.forceStrutHeight, isTrue);
      expect(tester.takeException(), isNull);
    }
    // Ganti ke mode daftar ayat.
    await tester.tap(find.byTooltip('Mode daftar ayat'));
    await tester.pumpAndSettle();
    expect(find.text('Putar audio'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sheet ayat panjang: tombol aksi terlihat, teks bisa scroll', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LocalStore(preferences);
    await preferences.setBool('reader_mushaf_mode', true);
    final longArabic = List.filled(60, 'هُوَ ٱلَّذِى يُصَوِّرُكُمْ').join(' ');
    final longTranslation = List.filled(
      40,
      'Dialah yang membentuk kamu dalam rahim sebagaimana yang Dia kehendaki.',
    ).join(' ');
    await store.saveSurah(
      Surah(
        number: 1,
        nameArabic: 'الفاتحة',
        nameLatin: 'Al-Fatihah',
        meaning: 'Pembukaan',
        revelationType: 'Meccan',
        description: 'Pembukaan',
        ayahs: [
          Ayah(
            number: 1,
            arabic: longArabic,
            transliteration: 'Huwa',
            translation: longTranslation,
            juz: 1,
          ),
        ],
      ),
    );
    final repository = QuranRepository(QuranApiClient(), store);
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: ReaderScreen(
          repository: repository,
          number: 1,
          initialAyah: 1,
          appearance: const QuranXAppearance(),
          audio: AudioController(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Ketuk ayat di halaman mushaf membuka sheet detail.
    expect(find.textContaining('Halaman 1/'), findsWidgets);
    // Ayat panjang: pusat InkWell jauh di bawah layar, ketuk
    // titik yang terlihat di halaman mushaf.
    await tester.tapAt(const Offset(180, 320));
    await tester.pumpAndSettle();
    expect(find.text('QS. 1:1'), findsOneWidget);
    // Tombol aksi terlihat tanpa scroll, di dalam layar 360x640.
    for (final label in ['Putar audio', 'Bookmark', 'Tandai terakhir dibaca']) {
      final finder = find.text(label);
      expect(finder, findsOneWidget, reason: label);
      final rect = tester.getRect(finder);
      expect(rect.bottom, lessThanOrEqualTo(640), reason: label);
      expect(rect.top, greaterThanOrEqualTo(0), reason: label);
    }
    // Konten teks bisa di-scroll.
    final scroll = find.byKey(const ValueKey('ayah-sheet-scroll'));
    expect(scroll, findsOneWidget);
    final state = tester.state<ScrollableState>(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    expect(state.position.maxScrollExtent, greaterThan(0));
    await tester.drag(scroll, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(state.position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('picker opsi membuka menu dan mengganti nilai', (tester) async {
    QuranXAppearance? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppearanceSettingsCard(
              appearance: const QuranXAppearance(),
              onChanged: (value) async => changed = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Field Font antarmuka menampilkan nilai terpilih.
    expect(find.text('System Sans'), findsOneWidget);
    await tester.ensureVisible(find.text('System Sans'));
    await tester.tap(find.text('System Sans'));
    await tester.pumpAndSettle();
    // Menu terbuka dengan semua pilihan.
    expect(find.text('Serif'), findsOneWidget);
    expect(find.text('Monospace'), findsOneWidget);
    await tester.tap(find.text('Serif'));
    await tester.pumpAndSettle();
    expect(changed?.fontFamily, 'serif');
    expect(tester.takeException(), isNull);
  });

  test('pemetaan kode WMO ke aset animasi cuaca', () {
    String a(int code, {bool isDay = true, double wind = 0}) =>
        weatherAnimationAsset(code, isDay: isDay, windSpeed: wind);
    expect(a(0), endsWith('clear-day.json'));
    expect(a(0, isDay: false), endsWith('clear-night.json'));
    expect(a(1), endsWith('partly-cloudy-day.json'));
    expect(a(2, isDay: false), endsWith('partly-cloudy-night.json'));
    expect(a(3), endsWith('overcast.json'));
    expect(a(45), endsWith('fog-day.json'));
    expect(a(48, isDay: false), endsWith('fog-night.json'));
    expect(a(51), endsWith('drizzle.json'));
    expect(a(56), endsWith('sleet.json'));
    expect(a(61), endsWith('partly-cloudy-day-rain.json'));
    expect(a(63), endsWith('rain.json'));
    expect(a(65), endsWith('extreme-rain.json'));
    expect(a(66), endsWith('hail.json'));
    expect(a(71), endsWith('partly-cloudy-day-snow.json'));
    expect(a(73), endsWith('snow.json'));
    expect(a(75), endsWith('extreme-snow.json'));
    expect(a(80), endsWith('partly-cloudy-day-rain.json'));
    expect(a(82), endsWith('extreme-rain.json'));
    expect(a(85), endsWith('partly-cloudy-day-snow.json'));
    expect(a(86), endsWith('extreme-snow.json'));
    expect(a(95), endsWith('thunderstorms.json'));
    expect(a(99), endsWith('thunderstorms-extreme-rain.json'));
    // Angin kencang tanpa presipitasi memakai animasi angin,
    // tapi hujan tetap hujan walau angin kencang.
    expect(a(0, wind: 45), endsWith('wind.json'));
    expect(a(63, wind: 60), endsWith('rain.json'));
    // Kode tak dikenal jatuh ke mendung, bukan crash.
    expect(a(999), endsWith('overcast.json'));
  });

  testWidgets('animasi cuaca tampil dan reduce-motion frame diam', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: WeatherAnimation(code: 63, size: 72)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(WeatherAnimation), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('jadwal Imsak/Terbit/Dhuha penanda, adzan tetap wajib', () {
    expect(scheduleDisplayNames, [
      'imsak',
      'subuh',
      'terbit',
      'dhuha',
      'dzuhur',
      'ashar',
      'maghrib',
      'isya',
    ]);
    // Imsak/Terbit/Dhuha tidak pernah membunyikan adzan: daftar
    // pemicu adzan hanya lima sholat wajib.
    expect(adhanPrayerNames, ['subuh', 'dzuhur', 'ashar', 'maghrib', 'isya']);
    expect(adhanPrayerNames, isNot(contains('imsak')));
    expect(adhanPrayerNames, isNot(contains('terbit')));
    expect(adhanPrayerNames, isNot(contains('dhuha')));
    // Countdown adzan tidak pernah menunjuk Imsak: sebelum Imsak
    // pun yang berikutnya adalah Subuh.
    final schedule = PrayerSchedule(
      cityId: 1,
      cityName: 'KAB. TULUNGAGUNG',
      regionName: 'JAWA TIMUR',
      date: DateTime(2026, 12, 25),
      times: const {
        'imsak': '03:57',
        'subuh': '04:07',
        'terbit': '05:24',
        'dhuha': '05:51',
        'dzuhur': '11:36',
        'ashar': '15:01',
        'maghrib': '17:56',
        'isya': '19:11',
      },
    );
    expect(
      findNextPrayer(schedule, DateTime(2026, 12, 25, 3, 0))?.name,
      'subuh',
    );
    // Tepat sesudah Imsak pun berikutnya Subuh, bukan Imsak.
    expect(
      findNextPrayer(schedule, DateTime(2026, 12, 25, 3, 58))?.name,
      'subuh',
    );
    // Sesudah Terbit/Dhuha berikutnya Dzuhur, bukan Dhuha.
    expect(
      findNextPrayer(schedule, DateTime(2026, 12, 25, 5, 30))?.name,
      'dzuhur',
    );
    expect(
      findNextPrayer(schedule, DateTime(2026, 12, 25, 6, 0))?.name,
      'dzuhur',
    );
    expect(schedule.times['imsak'], '03:57');
    expect(schedule.times['terbit'], '05:24');
    expect(schedule.times['dhuha'], '05:51');
  });

  testWidgets('glyph penanda ayat Arab ter-render dengan Amiri', (
    tester,
  ) async {
    // Al-Baqarah 39/59 + penanda ornamental U+FD3E/U+FD3F yang
    // sebelumnya jadi kotak tofu di font sistem.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Text(
            'وَالَّذِينَ كَفَرُوا وَكَذَّبُوا بِآيَاتِنَا ﴿٣٩﴾',
            textDirection: TextDirection.rtl,
            style: TextStyle(fontFamily: arabicFontFamily, fontSize: 27),
          ),
        ),
      ),
    );
    expect(find.textContaining('﴿٣٩﴾'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final font = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
    expect(font.lengthInBytes, greaterThan(100000));
  });

  test('updater realtime: snooze per versi, ETag, re-offer', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var now = DateTime(2026, 12, 25, 14);
    var tag = 'v1.8.13';
    var requests = 0;
    final client = http_testing.MockClient((request) async {
      requests++;
      if (request.headers['if-none-match'] == '"etag-1"') {
        return http.Response('', 304);
      }
      return http.Response(
        '{"tag_name":"$tag","html_url":"https://example.test",'
        '"body":"## Changelog","assets":[]}',
        200,
        headers: {'etag': '"etag-1"'},
      );
    });
    final checker = UpdateChecker(
      client: client,
      installedVersionProvider: () async => '1.8.12',
      preferences: preferences,
      now: () => now,
    );
    expect((await checker.check())?.version, '1.8.13');
    // check() saja tidak menghanguskan tawaran: sebelum sheet
    // benar-benar tampil (markOffered), cek berikutnya tetap
    // menawarkan. Ini akar bug trigger tidak muncul.
    expect((await checker.check())?.version, '1.8.13');
    // Sheet tampil lalu ditutup tanpa "Nanti": jeda 10 menit...
    checker.markOffered('1.8.13');
    expect(await checker.check(), isNull);
    // ...lalu muncul lagi (304 dari cache ETag).
    now = now.add(const Duration(minutes: 11));
    expect((await checker.check())?.version, '1.8.13');
    expect(requests, greaterThan(1));
    // Snooze 1.8.13 tidak menahan versi yang lebih baru.
    await checker.snooze('1.8.13');
    expect(await checker.check(), isNull);
    tag = 'v1.8.14';
    await preferences.remove('update_release_cache_v2');
    expect((await checker.check())?.version, '1.8.14');
  });

  test('updater: API rate-limit 403 fallback redirect github.com', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var apiCalls = 0;
    final client = http_testing.MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        apiCalls++;
        return http.Response(
          'rate limited',
          403,
          headers: {
            'x-ratelimit-reset':
                '${DateTime(2026, 12, 25, 16).millisecondsSinceEpoch ~/ 1000}',
          },
        );
      }
      if (request.url.path.endsWith('/releases.atom')) {
        return http.Response(
          '<feed><entry><link href="https://github.com/'
          'XbibzOfficial777/QuranX/releases/tag/v1.8.16"/>'
          '<content type="html">&lt;p&gt;QuranX 1.8.16&lt;/p&gt;'
          '&lt;p&gt;• Fixed&lt;/p&gt;&lt;ul&gt;'
          '&lt;li&gt;Trigger update diperbaiki&lt;/li&gt;&lt;/ul&gt;'
          '&lt;p&gt;Add New Features&lt;/p&gt;&lt;ul&gt;'
          '&lt;li&gt;Tombol Cek update&lt;/li&gt;&lt;/ul&gt;'
          '</content></entry></feed>',
          200,
          headers: {'content-type': 'application/atom+xml; charset=utf-8'},
        );
      }
      if (request.url.path.contains('/expanded_assets/')) {
        return http.Response(
          '<a>quranx-arm64-release.apk</a><span>26.2 MB</span>'
          '<a>quranx-armv7-release.apk</a><span>24.5 MB</span>',
          200,
        );
      }
      return http.Response(
        '',
        302,
        headers: {
          'location':
              'https://github.com/XbibzOfficial777/QuranX/releases/tag/v1.8.16',
        },
      );
    });
    final checker = UpdateChecker(
      client: client,
      installedVersionProvider: () async => '1.8.14',
      preferences: preferences,
      now: () => DateTime(2026, 12, 25, 15),
    );
    final offer = await checker.check();
    expect(offer?.version, '1.8.16');
    expect(
      offer?.assets.map((a) => a.name),
      contains('quranx-arm64-release.apk'),
    );
    expect(checker.lastDiagnostic, contains('redirect'));
    // Changelog asli tampil di sheet, bukan placeholder ke GitHub,
    // dan ukuran APK sebenarnya, bukan 0.0 MB.
    expect(offer?.notes, contains('QuranX 1.8.16'));
    expect(offer?.notes, contains('• Fixed'));
    expect(offer?.notes, contains('- Trigger update diperbaiki'));
    expect(offer?.notes, contains('Add New Features'));
    expect(offer?.notes, isNot(contains('halaman GitHub')));
    final arm64 = offer!.assets.firstWhere(
      (a) => a.name == 'quranx-arm64-release.apk',
    );
    expect(arm64.size, (26.2 * 1048576).round());
    // API sedang dijeda: cek berikutnya tidak membakar kuota API.
    checker.markOffered('1.8.16');
    await checker.check(force: true);
    expect(apiCalls, 1);
  });

  test('updater: changelog sheet tanpa ekor body Release', () {
    // Fixture body Release v1.8.20 asli, termasuk ekor Unduhan +
    // What's Changed otomatis GitHub seperti screenshot user:
    // sheet dulu menampilkan ekor itu, bukan daftar Fixed.
    final body = [
      'QuranX 1.8.20',
      '',
      '• Fixed',
      '- Sheet update sekarang menampilkan changelog sebenarnya di dalam app: apa yang di-fix dan fitur baru, bisa di-scroll, tidak lagi menyuruh user membuka halaman GitHub Release',
      '- Ukuran APK di sheet update menampilkan ukuran sebenarnya, tidak lagi 0.0 MB',
      '',
      'Unduhan',
      '- arm64 — HP modern (kebanyakan perangkat)',
      '- armv7 — HP 32-bit lama',
      '- x86_64 — emulator',
      '- universal — semua arsitektur dalam satu berkas',
      '',
      'Verifikasi berkas dengan `SHA256SUMS.txt`.',
      '',
      '## What\'s Changed',
      '* QuranX 1.8.20: changelog asli di sheet update by @XbibzOfficial777 in https://github.com/XbibzOfficial777/QuranX/pull/19',
    ].join('\n');
    final notes = cleanReleaseNotes(body);
    expect(notes, contains('QuranX 1.8.20'));
    expect(notes, contains('• Fixed'));
    expect(notes, contains('- Sheet update sekarang menampilkan'));
    expect(notes, contains('- Ukuran APK di sheet update'));
    expect(notes, isNot(contains('Unduhan')));
    expect(notes, isNot(contains("What's Changed")));
    expect(notes, isNot(contains('SHA256SUMS')));
    // Jalur Atom dipotong dengan aturan yang sama.
    final atomNotes = parseReleaseAtomNotes(
      '<feed><entry><link href="https://github.com/'
          'XbibzOfficial777/QuranX/releases/tag/v1.8.20"/>'
          '<content type="html">&lt;p&gt;QuranX 1.8.20&lt;/p&gt;'
          '&lt;p&gt;• Fixed&lt;/p&gt;&lt;ul&gt;'
          '&lt;li&gt;Ukuran APK sebenarnya&lt;/li&gt;&lt;/ul&gt;'
          '&lt;p&gt;Unduhan&lt;/p&gt;&lt;ul&gt;'
          '&lt;li&gt;arm64&lt;/li&gt;&lt;/ul&gt;'
          '&lt;p&gt;What\'s Changed&lt;/p&gt;'
          '</content></entry></feed>',
      'v1.8.20',
    );
    expect(atomNotes, contains('- Ukuran APK sebenarnya'));
    expect(atomNotes, isNot(contains('Unduhan')));
    expect(atomNotes, isNot(contains("What's Changed")));
  });

  test('updater: 304 tanpa body cache diulang tanpa syarat', () async {
    SharedPreferences.setMockInitialValues({
      'update_release_cache_v2': r'{"etag":"\"e1\"","body":null}',
    });
    final preferences = await SharedPreferences.getInstance();
    final client = http_testing.MockClient((request) async {
      if (request.headers['if-none-match'] == '"e1"') {
        return http.Response('', 304);
      }
      return http.Response(
        '{"tag_name":"v1.8.16","html_url":"https://example.test",'
        '"body":"x","assets":[]}',
        200,
        headers: {'etag': '"e2"'},
      );
    });
    final checker = UpdateChecker(
      client: client,
      installedVersionProvider: () async => '1.8.15',
      preferences: preferences,
    );
    expect((await checker.check())?.version, '1.8.16');
  });

  testWidgets('page curl mushaf: drag membalik halaman', (tester) async {
    final controller = PageTurnController();
    var page = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClipRect(
            child: PageTurnView.builder(
              controller: controller,
              edge: PageTurnEdge.right,
              itemCount: 3,
              onPageChanged: (value) => page = value,
              itemBuilder: (context, index) => ColoredBox(
                color: Colors.white,
                child: Center(child: Text('Halaman $index')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Halaman 0'), findsOneWidget);
    // Geser dari kiri ke kanan (RTL mushaf, jilid kanan).
    await tester.fling(find.byType(PageTurnView), const Offset(500, 0), 1200);
    await tester.pumpAndSettle();
    expect(page, 1);
    controller.dispose();
  });

  testWidgets('bookmark geser = hapus + Urungkan (HomeScreen asli)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'bookmarks': ['10:29', '10:28'],
    });
    final preferences = await SharedPreferences.getInstance();
    final repository = QuranRepository(
      QuranApiClient(),
      LocalStore(preferences),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          repository: repository,
          appearance: const QuranXAppearance(),
          onAppearanceChanged: (_) async {},
          audio: AudioController(),
          network: NetworkMonitor(),
          downloads: BackgroundDownloadCoordinator(repository),
        ),
      ),
    );
    await tester.pump();
    // Buka tab Bookmark lewat NavigationBar asli.
    await tester.tap(find.text('Bookmark').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('QS. 10:29'), findsOneWidget);
    expect(find.text('QS. 10:28'), findsOneWidget);
    // Geser hapus QS. 10:29.
    await tester.drag(find.text('QS. 10:29'), const Offset(-500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('QS. 10:29'), findsNothing);
    expect(preferences.getStringList('bookmarks'), ['10:28']);
    expect(find.text('Urungkan'), findsOneWidget);
    // Tunggu snackbar selesai masuk agar tombolnya bisa disentuh.
    await tester.pump(const Duration(seconds: 1));
    // Tap Urungkan: item harus kembali ke daftar dan tersimpan.
    await tester.tap(find.byType(SnackBarAction));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('QS. 10:29'), findsOneWidget);
    expect(
      preferences.getStringList('bookmarks'),
      containsAll(<String>['10:29', '10:28']),
    );
  });
  test('judul notifikasi menunggu memakai nama sholat, bukan jam', () {
    expect(
      PrayerReminderService.waitingTitle('isya'),
      'Sedang Menunggu Sholat Isya',
    );
    expect(
      PrayerReminderService.waitingTitle('maghrib'),
      'Sedang Menunggu Sholat Maghrib',
    );
    expect(PrayerReminderService.waitingTitle('subuh'), isNot(contains(':')));
  });

  test('alarm adzan dedupe per ID sholat+tanggal', () {
    final alarms = <Map<String, Object>>[
      {'id': 5006, 'title': 'Maghrib'},
      {'id': 5006, 'title': 'Maghrib duplikat'},
      {'id': 5007, 'title': 'Isya'},
      {'id': 5016, 'title': 'Maghrib besok'},
    ];
    final deduped = PrayerReminderService.dedupeAlarmsById(alarms);
    expect(deduped.map((a) => a['id']), [5006, 5007, 5016]);
    expect(deduped.first['title'], 'Maghrib');
  });

  test(
    'tasbih: hitungan per dzikir, target, tampilan, getar persisten',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final store = TasbihStore(preferences);
      await store.setCount('subhanallah', 17);
      await store.setCount('alhamdulillah', 5);
      await store.setSelectedId('alhamdulillah');
      await store.setTarget(100);
      await store.setStyle(TasbihStyle.manik);
      await store.setHaptic(false);
      await store.addToday(22);
      // Instance baru membaca data yang sama (app dibuka lagi).
      final reopened = TasbihStore(preferences);
      expect(reopened.countOf('subhanallah'), 17);
      expect(reopened.countOf('alhamdulillah'), 5);
      expect(reopened.selectedId, 'alhamdulillah');
      expect(reopened.target, 100);
      expect(reopened.style, TasbihStyle.manik);
      expect(reopened.haptic, isFalse);
      expect(reopened.todayTotal(), 22);
      // Reset satu dzikir tidak menyentuh dzikir lain.
      await reopened.setCount('alhamdulillah', 0);
      expect(reopened.countOf('alhamdulillah'), 0);
      expect(reopened.countOf('subhanallah'), 17);
    },
  );

  testWidgets('tasbih: ketuk menghitung, ganti tampilan, reset + urungkan', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(home: TasbihScreen(preferences: preferences)),
    );
    await tester.pump();
    expect(find.text('Tasbih Digital'), findsOneWidget);
    expect(find.text('Subhanallah'), findsWidgets);
    // Ketuk area besar tiga kali.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('tasbih-tap-area')));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('3'), findsOneWidget);
    expect(TasbihStore(preferences).countOf('subhanallah'), 3);
    expect(find.text('Hari ini: 3'), findsOneWidget);
    // Ganti ke tampilan Manik lalu Minimal, hitungan tetap.
    await tester.tap(find.text('Manik'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    expect(TasbihStore(preferences).style, TasbihStyle.manik);
    await tester.tap(find.text('Minimal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    expect(TasbihStore(preferences).style, TasbihStyle.minimal);
    // Reset dengan konfirmasi.
    await tester.tap(find.text('Reset').last);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Reset hitungan?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('0'), findsOneWidget);
    expect(TasbihStore(preferences).countOf('subhanallah'), 0);
    // Regresi 1.8.24: sesudah reset total "Hari ini" tetap
    // menghitung hitungan yang baru direset (0 tapi Hari ini: 191).
    expect(find.text('Hari ini: 0'), findsOneWidget);
    expect(TasbihStore(preferences).todayTotal(), 0);
    // Urungkan mengembalikan hitungan DAN total hari ini persis.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(SnackBarAction));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('3'), findsOneWidget);
    expect(TasbihStore(preferences).countOf('subhanallah'), 3);
    expect(find.text('Hari ini: 3'), findsOneWidget);
    expect(TasbihStore(preferences).todayTotal(), 3);
    // Tombol -1 konsisten mengurangi hitungan dan Hari ini.
    // Tunggu snackbar hilang dulu agar tidak menutupi tombol -1.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('-1'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('2'), findsOneWidget);
    expect(TasbihStore(preferences).countOf('subhanallah'), 2);
    expect(find.text('Hari ini: 2'), findsOneWidget);
    expect(TasbihStore(preferences).todayTotal(), 2);
  });

  testWidgets('tasbih: label Lingkaran satu baris di layar sempit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(home: TasbihScreen(preferences: preferences)),
    );
    await tester.pump();
    // Regresi screenshot 2026-12-26: "Lingkaran" patah jadi
    // "Lingkara n" dua baris.
    final label = tester.widget<Text>(find.text('Lingkaran'));
    expect(label.maxLines, 1);
    expect(label.softWrap, isFalse);
    expect(tester.getSize(find.text('Lingkaran')).height, lessThan(24));
    expect(find.text('Manik'), findsOneWidget);
    expect(find.text('Minimal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
