part of '../main.dart';

class PrayerCity {
  const PrayerCity({required this.id, required this.name});

  final String id;
  final String name;

  factory PrayerCity.fromJson(Map<String, dynamic> json) => PrayerCity(
    id: '${json['id']}',
    name: json['lokasi'] as String? ?? 'Wilayah tidak bernama',
  );
}

/// Lima sholat wajib yang membunyikan adzan. Imsak, Terbit, dan
/// Dhuha hanya penanda di jadwal: tidak pernah masuk daftar ini,
/// jadi tidak ada jalur alarm/notifikasi adzan untuk ketiganya.
const adhanPrayerNames = <String>[
  'subuh',
  'dzuhur',
  'ashar',
  'maghrib',
  'isya',
];

class PrayerSchedule {
  const PrayerSchedule({
    required this.cityId,
    required this.cityName,
    required this.regionName,
    required this.date,
    required this.times,
  });

  final int cityId;
  final String cityName;
  final String regionName;
  final DateTime date;
  final Map<String, String> times;

  static const names = <String>[
    'imsak',
    'subuh',
    'terbit',
    'dhuha',
    'dzuhur',
    'ashar',
    'maghrib',
    'isya',
  ];

  factory PrayerSchedule.fromApi(
    Map<String, dynamic> body, {
    required int requestedCityId,
    required DateTime requestedDate,
  }) {
    if (body['success'] != true) {
      throw ApiException(
        body['message'] as String? ?? 'Jadwal sholat gagal dimuat',
      );
    }
    final data = Map<String, dynamic>.from(body['data'] as Map);
    if (data['isLiveDataFromInternet'] != true || data['schedule'] is! Map) {
      throw const FormatException(
        'Respons bukan jadwal Kemenag live untuk kota yang dipilih',
      );
    }
    final city = Map<String, dynamic>.from(data['cityInfo'] as Map);
    final cityId = int.tryParse('${city['id']}');
    if (cityId == null || cityId != requestedCityId) {
      throw const FormatException('Kota pada respons API tidak sesuai pilihan');
    }
    final rawSchedule = Map<String, dynamic>.from(data['schedule'] as Map);
    final isoDate = rawSchedule['date'] as String?;
    final date = isoDate == null ? null : DateTime.tryParse(isoDate);
    if (date == null ||
        date.year != requestedDate.year ||
        date.month != requestedDate.month ||
        date.day != requestedDate.day) {
      throw const FormatException('Tanggal jadwal API tidak sesuai permintaan');
    }
    final times = <String, String>{};
    for (final name in names) {
      final value = rawSchedule[name];
      if (value is! String || !RegExp(r'^\d{2}:\d{2}$').hasMatch(value)) {
        throw FormatException('Waktu sholat $name tidak valid');
      }
      times[name] = value;
    }
    return PrayerSchedule(
      cityId: cityId,
      cityName: city['lokasi'] as String? ?? 'Wilayah tidak bernama',
      regionName: city['daerah'] as String? ?? '',
      date: DateTime(date.year, date.month, date.day),
      times: times,
    );
  }
}

class PrayerApiClient {
  PrayerApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<PrayerCity>> searchCities(String query) async {
    final encoded = Uri.encodeQueryComponent(query.trim());
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/falak/cities?q=$encoded'))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('Daftar kota gagal: HTTP ${response.statusCode}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true) {
      throw ApiException(body['message'] as String? ?? 'Daftar kota gagal');
    }
    final data = Map<String, dynamic>.from(body['data'] as Map);
    return (data['cities'] as List)
        .map(
          (item) => PrayerCity.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  Future<PrayerSchedule> fetchSchedule(int cityId, DateTime date) async {
    final dateText =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final response = await _client
        .get(
          Uri.parse(
            '$apiBaseUrl/falak/prayer-times?cityId=$cityId&date=$dateText',
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw ApiException('Jadwal sholat gagal: HTTP ${response.statusCode}');
    }
    return PrayerSchedule.fromApi(
      jsonDecode(response.body) as Map<String, dynamic>,
      requestedCityId: cityId,
      requestedDate: date,
    );
  }

  void dispose() => _client.close();
}

const _adhanChannelId = 'quranx_prayer_adhan_v5';
const _fallbackPrayerChannelId = 'quranx_prayer_default_v4';
const quranxAdhanResourceUri =
    'android.resource://com.all.bibz/raw/quranx_adhan';
const _adhanAudioChannel = MethodChannel('quranx/adhan_audio');

class PrayerReminderService {
  PrayerReminderService(this.preferences);

  final SharedPreferences preferences;
  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  bool _timezoneConfigured = false;
  bool? _customAdhanSoundUsable;
  bool _customAdhanWarningRecorded = false;
  Future<void>? _initializing;

  Future<void> initialize() {
    return _initializing ??= _initialize();
  }

  bool get remindersEnabled =>
      preferences.getBool('prayer_reminders_enabled') ?? false;

  /// Suara adzan saat waktu sholat wajib tiba. Default aktif.
  /// Nonaktif: notifikasi tetap muncul, suara tidak diputar.
  bool get adhanSoundEnabled =>
      preferences.getBool('adhan_sound_enabled') ?? true;

  Future<void> setAdhanSoundEnabled(bool enabled) async {
    await preferences.setBool('adhan_sound_enabled', enabled);
    // Langsung ke native tanpa initialize penuh: handler channel
    // selalu terdaftar, prefs native dibaca jalur alarm.
    await _adhanAudioChannel.invokeMethod<void>('setAdhanSoundEnabled', {
      'enabled': enabled,
    });
  }

  /// Daftarkan file nada adzan terpilih ke pemutar native.
  /// null = kembali ke nada bawaan lokal (raw resource).
  Future<void> setAdhanSoundFile(String? path) async {
    await initialize();
    await _adhanAudioChannel.invokeMethod<void>('setAdhanSoundFile', {
      'path': path,
    });
  }

  Future<void> _initialize() async {
    tz.initializeTimeZones();
    await _syncDeviceTimezone();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_stat_adhan'),
    );
    await plugin.initialize(settings: settings);
    // Samakan setting suara adzan ke native: jalur alarm membaca
    // prefs native yang sama walau app ditutup/reboot.
    try {
      await _adhanAudioChannel.invokeMethod<void>('setAdhanSoundEnabled', {
        'enabled': adhanSoundEnabled,
      });
    } catch (_) {
      // Native belum siap; toggle berikutnya menyinkronkan lagi.
    }
    await _cancelLegacyDuplicateNotifications();
    await _recordPendingNativeAudioError();
  }

  /// Versi lama memasang notifikasi terjadwal Flutter DAN alarm native
  /// untuk sholat yang sama, jadi notifikasi menumpuk duplikat.
  /// Sekali saja: batalkan jalur Flutter lama (ID 5000-5079); alarm
  /// native tetap jalan. Jalur Flutter sekarang hanya fallback bila
  /// penjadwalan native gagal.
  Future<void> _cancelLegacyDuplicateNotifications() async {
    if (preferences.getBool('prayer_notif_dedupe_v1') ?? false) return;
    for (var id = 5000; id < 5080; id++) {
      await plugin.cancel(id: id);
    }
    await preferences.setBool('prayer_notif_dedupe_v1', true);
  }

  Future<void> _recordPendingNativeAudioError() async {
    try {
      final nativeError = await _adhanAudioChannel.invokeMethod<String?>(
        'getLastAdhanAudioError',
      );
      if (nativeError == null || nativeError.isEmpty) return;
      DiagnosticLog.record(
        PlatformException(code: 'native_adhan_error', message: nativeError),
        StackTrace.current,
        context: 'prayer.notification_sound.native',
      );
      await _adhanAudioChannel.invokeMethod<void>('clearLastAdhanAudioError');
    } catch (value, stack) {
      DiagnosticLog.recordWarning(
        'Status audio native tidak dapat dibaca.',
        context: 'prayer.notification_sound.diagnostics',
        stack: stack,
      );
    }
  }

  Future<void> _syncDeviceTimezone() async {
    try {
      final deviceTimezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(deviceTimezone.identifier));
      _timezoneConfigured = true;
    } catch (value, stack) {
      final deviceOffset = DateTime.now().timeZoneOffset;
      final abbreviation = DateTime.now().timeZoneName;
      tz.setLocalLocation(
        tz.Location('QuranX/device-offset', const <int>[], const <int>[], [
          tz.TimeZone(
            deviceOffset,
            isDst: false,
            abbreviation: abbreviation.isEmpty ? 'LOCAL' : abbreviation,
          ),
        ]),
      );
      _timezoneConfigured = true;
      DiagnosticLog.recordWarning(
        'Timezone IANA perangkat tidak dapat dibaca; QuranX memakai offset lokal saat ini.',
        context: 'prayer.timezone',
        stack: stack,
      );
    }
  }

  tz.TZDateTime _now() {
    final current = DateTime.now();
    return _timezoneConfigured
        ? tz.TZDateTime.now(tz.local)
        : tz.TZDateTime.from(current, tz.local);
  }

  tz.TZDateTime _atDeviceLocalTime(DateTime date, int hour, int minute) {
    final localDateTime = DateTime(
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    );
    return _timezoneConfigured
        ? tz.TZDateTime(tz.local, date.year, date.month, date.day, hour, minute)
        : tz.TZDateTime.from(localDateTime, tz.local);
  }

  Future<bool> requestNotificationPermission() async {
    await initialize();
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? true;
  }

  int _notificationId(String name, int dayOffset) =>
      5000 + dayOffset * 10 + PrayerSchedule.names.indexOf(name);

  AndroidNotificationDetails get _androidDetails =>
      const AndroidNotificationDetails(
        _adhanChannelId,
        'Adzan dan Jadwal Sholat QuranX',
        channelDescription: 'Pengingat waktu sholat QuranX dengan audio adzan',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        icon: '@drawable/ic_stat_adhan',
        playSound: false,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
      );

  AndroidNotificationDetails get _fallbackDetails =>
      const AndroidNotificationDetails(
        _fallbackPrayerChannelId,
        'Jadwal Sholat QuranX',
        channelDescription:
            'Pengingat waktu sholat QuranX dengan suara sistem perangkat',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        icon: '@drawable/ic_stat_adhan',
        playSound: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
      );

  Future<void> _scheduleNotification({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required String payload,
    AndroidNotificationDetails? details,
  }) async {
    final notificationDetails = NotificationDetails(
      android:
          details ??
          (!adhanSoundEnabled || _customAdhanSoundUsable != false
              ? _androidDetails
              : _fallbackDetails),
    );
    try {
      try {
        await plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: notificationDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payload,
        );
      } on PlatformException {
        // Izin exact alarm belum diberikan: tetap terjadwal (inexact)
        // daripada pengingat hilang sama sekali.
        await plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: notificationDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
      }
      _customAdhanSoundUsable ??= true;
    } catch (value, stack) {
      if (_customAdhanSoundUsable == false) rethrow;
      _customAdhanSoundUsable = false;
      if (!_customAdhanWarningRecorded) {
        _customAdhanWarningRecorded = true;
        DiagnosticLog.recordWarning(
          'Audio adzan bundled tidak dapat dipakai oleh Android; notifikasi dilanjutkan dengan suara sistem.',
          context: 'prayer.notification_sound',
          stack: stack,
        );
      }
      await plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: NotificationDetails(
          android: adhanSoundEnabled ? _fallbackDetails : _androidDetails,
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
    }
  }

  Future<void> showAdhanTest() async {
    await initialize();
    final granted = await requestNotificationPermission();
    if (!granted) {
      throw const FileSystemException(
        'Izin notifikasi belum diberikan untuk uji audio adzan.',
      );
    }
    await _adhanAudioChannel.invokeMethod<void>('playAdhanNow');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final nativeError = await _adhanAudioChannel.invokeMethod<String?>(
      'getLastAdhanAudioError',
    );
    if (nativeError != null && nativeError.isNotEmpty) {
      throw PlatformException(code: 'native_adhan_error', message: nativeError);
    }
    DiagnosticLog.recordInfo(
      'Pemutaran audio adzan native dimulai dari perangkat.',
      context: 'prayer.notification_sound_test',
    );
  }

  List<Map<String, Object>> _nativeAlarmsForSchedule(
    PrayerSchedule schedule, {
    required int leadMinutes,
    required int dayOffset,
  }) {
    final alarms = <Map<String, Object>>[];
    for (final name in adhanPrayerNames) {
      final parts = schedule.times[name]!.split(':');
      final scheduled = _atDeviceLocalTime(
        schedule.date,
        int.parse(parts[0]),
        int.parse(parts[1]),
      ).subtract(Duration(minutes: leadMinutes));
      if (!scheduled.isAfter(_now())) continue;
      alarms.add(<String, Object>{
        'id': _notificationId(name, dayOffset),
        'triggerAtMillis': scheduled.millisecondsSinceEpoch,
        'title': 'Notifikasi Sholat ${_displayName(name)}',
        'body':
            '${_displayName(name)} ${schedule.times[name]} • ${schedule.cityName}',
        'payload':
            '${schedule.cityId}|${schedule.date.toIso8601String()}|$name',
        'name': _displayName(name),
      });
    }
    return alarms;
  }

  Future<void> schedule(
    PrayerSchedule schedule, {
    int leadMinutes = 0,
    int dayOffset = 0,
    bool clearExisting = true,
  }) async {
    await initialize();
    final granted = await requestNotificationPermission();
    if (!granted) {
      throw const FileSystemException(
        'Izin notifikasi belum diberikan untuk pengingat sholat.',
      );
    }
    if (clearExisting) await plugin.cancelAll();
    final now = _now();
    for (final name in adhanPrayerNames) {
      final parts = schedule.times[name]!.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
        throw const FormatException('Komponen waktu sholat tidak valid');
      }
      final base = _atDeviceLocalTime(schedule.date, hour, minute);
      final scheduled = base.subtract(Duration(minutes: leadMinutes));
      if (!scheduled.isAfter(now)) continue;
      await _scheduleNotification(
        id: _notificationId(name, dayOffset),
        title: 'Notifikasi Sholat ${_displayName(name)}',
        body:
            '${_displayName(name)} ${schedule.times[name]} • ${schedule.cityName}',
        scheduledDate: scheduled,
        payload: '${schedule.cityId}|${schedule.date.toIso8601String()}|$name',
      );
    }
    await preferences.setString('prayer_city_id', '${schedule.cityId}');
    await preferences.setString('prayer_city_name', schedule.cityName);
    await preferences.setString(
      'prayer_schedule_date',
      schedule.date.toIso8601String(),
    );
  }

  Future<void> scheduleSevenDays(
    PrayerApiClient api,
    int cityId, {
    int leadMinutes = 0,
  }) async {
    await initialize();
    final granted = await requestNotificationPermission();
    if (!granted) {
      throw const FileSystemException(
        'Izin notifikasi belum diberikan untuk pengingat sholat.',
      );
    }
    await _syncDeviceTimezone();
    await plugin.cancelAll();
    await _adhanAudioChannel.invokeMethod<void>('cancelAdhanAlarms');
    final today = DateTime.now();
    PrayerSchedule? first;
    final schedules = <PrayerSchedule>[];
    final nativeAlarms = <Map<String, Object>>[];
    for (var offset = 0; offset < 7; offset++) {
      final date = DateTime(today.year, today.month, today.day + offset);
      final value = await api.fetchSchedule(cityId, date);
      first ??= value;
      schedules.add(value);
      // Satu jalur saja: alarm native. Notifikasi terjadwal Flutter
      // untuk sholat yang sama membuat notifikasi duplikat menumpuk;
      // jalur Flutter hanya dipakai bila native gagal (di bawah).
      nativeAlarms.addAll(
        _nativeAlarmsForSchedule(
          value,
          leadMinutes: leadMinutes,
          dayOffset: offset,
        ),
      );
    }
    final dedupedAlarms = dedupeAlarmsById(nativeAlarms);
    try {
      await _adhanAudioChannel.invokeMethod<void>(
        'scheduleAdhanAlarms',
        <String, Object>{'alarms': dedupedAlarms},
      );
    } catch (value, stack) {
      DiagnosticLog.recordWarning(
        'Penjadwalan audio native gagal; notifikasi akan memakai suara sistem.',
        context: 'prayer.notification_sound.schedule',
        stack: stack,
      );
      for (final alarm in dedupedAlarms) {
        await _scheduleNotification(
          id: alarm['id']! as int,
          title: alarm['title']! as String,
          body: alarm['body']! as String,
          scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(
            tz.local,
            alarm['triggerAtMillis']! as int,
          ),
          payload: alarm['payload']! as String,
          // Suara adzan nonaktif: notifikasi tetap muncul, senyap.
          details: adhanSoundEnabled ? _fallbackDetails : _androidDetails,
        );
      }
    }
    if (first != null) {
      await preferences.setString('prayer_city_id', '$cityId');
      await preferences.setString('prayer_city_name', first.cityName);
    }
    await preferences.setBool('prayer_reminders_enabled', true);
    await refreshWaitingNotification(schedules);
  }

  static const _waitingNotificationId = 6900;

  /// Judul notifikasi persisten memakai nama sholat, bukan jam:
  /// "Sedang Menunggu Sholat Isya". Jam ada di baris isi.
  static String waitingTitle(String prayerName) =>
      'Sedang Menunggu Sholat ${_displayName(prayerName)}';

  /// Satu alarm per ID (sholat+tanggal): buang duplikat dari jalur
  /// penjadwalan mana pun, yang pertama menang.
  static List<Map<String, Object>> dedupeAlarmsById(
    List<Map<String, Object>> alarms,
  ) {
    final seen = <Object>{};
    return [
      for (final alarm in alarms)
        if (seen.add(alarm['id']!)) alarm,
    ];
  }

  /// Notifikasi persisten "Sedang Menunggu Sholat {nama}" untuk adzan
  /// berikutnya dari jadwal yang sama dengan trigger bunyi. Tampil di
  /// lock screen (visibility public, tanpa data sensitif).
  Future<void> showWaitingNotification({
    required String prayerName,
    required String timeText,
    required String cityName,
    required DateTime triggerAt,
  }) async {
    await initialize();
    final details = AndroidNotificationDetails(
      'quranx_adhan_waiting_v1',
      'Menunggu Sholat QuranX',
      channelDescription: 'Status sholat berikutnya QuranX',
      importance: Importance.low,
      priority: Priority.low,
      category: AndroidNotificationCategory.alarm,
      visibility: NotificationVisibility.public,
      icon: '@drawable/ic_stat_adhan',
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      playSound: false,
      enableVibration: false,
      showWhen: true,
      when: triggerAt.millisecondsSinceEpoch,
      usesChronometer: true,
      chronometerCountDown: true,
    );
    await plugin.show(
      id: _waitingNotificationId,
      title: waitingTitle(prayerName),
      body: '${_displayName(prayerName)} $timeText • $cityName',
      notificationDetails: NotificationDetails(android: details),
      payload: 'waiting|$prayerName',
    );
  }

  Future<void> cancelWaitingNotification() async {
    await initialize();
    await plugin.cancel(id: _waitingNotificationId);
  }

  /// Hitung adzan berikutnya dari daftar jadwal 7 hari dan tampilkan
  /// notifikasi menunggunya. Satu sumber kebenaran: jadwal yang sama
  /// dipakai alarm native.
  Future<void> refreshWaitingNotification(
    List<PrayerSchedule> schedules,
  ) async {
    final now = DateTime.now();
    for (final schedule in schedules) {
      for (final name in adhanPrayerNames) {
        final parts = schedule.times[name]!.split(':');
        final trigger = DateTime(
          schedule.date.year,
          schedule.date.month,
          schedule.date.day,
          int.parse(parts[0]),
          int.parse(parts[1]),
        );
        if (trigger.isAfter(now)) {
          await showWaitingNotification(
            prayerName: name,
            timeText: schedule.times[name]!,
            cityName: schedule.cityName,
            triggerAt: trigger,
          );
          return;
        }
      }
    }
    await cancelWaitingNotification();
  }

  Future<void> cancel() async {
    await initialize();
    await plugin.cancelAll();
    await _adhanAudioChannel.invokeMethod<void>('cancelAdhanAlarms');
    await cancelWaitingNotification();
    await preferences.setBool('prayer_reminders_enabled', false);
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    await initialize();
    return await _adhanAudioChannel.invokeMethod<bool>(
          'isIgnoringBatteryOptimizations',
        ) ??
        false;
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    await initialize();
    await _adhanAudioChannel.invokeMethod<void>(
      'requestIgnoreBatteryOptimizations',
    );
  }

  Future<void> openAutoStartSettings() async {
    await initialize();
    await _adhanAudioChannel.invokeMethod<void>('openAutoStartSettings');
  }

  static String _displayName(String name) {
    switch (name) {
      case 'imsak':
        return 'Imsak';
      case 'subuh':
        return 'Subuh';
      case 'terbit':
        return 'Terbit';
      case 'dhuha':
        return 'Dhuha';
      case 'dzuhur':
        return 'Dzuhur';
      case 'ashar':
        return 'Ashar';
      case 'maghrib':
        return 'Maghrib';
      case 'isya':
        return 'Isya';
      default:
        return name[0].toUpperCase() + name.substring(1);
    }
  }

  void dispose() {}
}
