part of '../main.dart';

/// Baris jadwal yang ditampilkan, urut waktu: Imsak, Subuh,
/// Terbit, Dhuha, Dzuhur, Ashar, Maghrib, Isya. Semua dari data
/// Kemenag yang sama (API menyediakan terbit dan dhuha, divalidasi
/// di PrayerSchedule.fromApi). Imsak/Terbit/Dhuha hanya penanda:
/// tidak ikut countdown sholat wajib dan tidak bunyi adzan
/// (lihat adhanPrayerNames).
const scheduleDisplayNames = PrayerSchedule.names;

class PrayerSettingsScreen extends StatefulWidget {
  const PrayerSettingsScreen({super.key, required this.repository});

  final QuranRepository repository;

  @override
  State<PrayerSettingsScreen> createState() => _PrayerSettingsScreenState();
}

class _PrayerSettingsScreenState extends State<PrayerSettingsScreen>
    with WidgetsBindingObserver {
  final api = PrayerApiClient();
  final gps = GpsPrayerResolver();
  final locationController = TextEditingController();
  late final PrayerReminderService reminders;
  PrayerCity? selectedCity;
  String? detectedLocationLabel;
  DateTime? detectedLocationUpdatedAt;
  String detectedLocationSource = 'gps';
  PrayerSchedule? schedule;
  List<PrayerCity> searchResults = const [];
  String? error;
  Object? errorSource;
  String? locationSearchError;
  late AdhanVoice selectedVoice;
  final AudioPlayer previewPlayer = AudioPlayer();
  String? previewingVoiceId;
  bool downloadingVoice = false;
  bool loading = false;
  bool scheduling = false;
  bool testingAdhan = false;
  bool searchingLocations = false;
  // Countdown hanya me-rebuild kartu countdown, bukan seluruh layar
  // (banner Lottie, daftar nada, dll. tidak ikut digambar ulang).
  final ValueNotifier<DateTime> nowNotifier = ValueNotifier(DateTime.now());
  Timer? countdownTimer;
  Timer? searchDebounce;
  // Kartu "Agar adzan tidak telat" hanya tampil bila belum
  // selesai: izin latar belakang dicek dari sistem, auto-start
  // HyperOS tidak ada API resmi sehingga ditandai selesai
  // setelah user membuka pengaturannya dan kembali ke app.
  bool adhanSoundEnabled = true;
  bool batteryOk = false;
  bool autoStartDone = false;
  bool _openedAutoStart = false;
  bool get _adhanSetupDone => batteryOk && autoStartDone;

  @override
  void initState() {
    super.initState();
    reminders = PrayerReminderService(widget.repository.store.preferences);
    adhanSoundEnabled = reminders.adhanSoundEnabled;
    final savedDetection = readDetectedLocation(
      widget.repository.store.preferences,
    );
    detectedLocationLabel = savedDetection?.label;
    detectedLocationUpdatedAt = savedDetection?.updatedAt;
    detectedLocationSource = savedDetection?.source ?? 'gps';
    selectedVoice = adhanVoiceById(
      widget.repository.store.preferences.getString(adhanVoiceIdKey),
    );
    previewPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      if (state.processingState == ProcessingState.completed) {
        setState(() => previewingVoiceId = null);
      }
    });
    countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) nowNotifier.value = DateTime.now();
    });
    autoStartDone =
        widget.repository.store.preferences.getBool('autostart_setup_done') ??
        false;
    WidgetsBinding.instance.addObserver(this);
    _refreshBatteryStatus();
    _restoreSavedLocation();
  }

  Future<void> _refreshBatteryStatus() async {
    final ok = await reminders.isIgnoringBatteryOptimizations();
    if (mounted && ok != batteryOk) setState(() => batteryOk = ok);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshBatteryStatus();
    if (_openedAutoStart) {
      _openedAutoStart = false;
      widget.repository.store.preferences.setBool('autostart_setup_done', true);
      if (mounted) setState(() => autoStartDone = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    countdownTimer?.cancel();
    nowNotifier.dispose();
    searchDebounce?.cancel();
    previewPlayer.dispose();
    locationController.dispose();
    api.dispose();
    super.dispose();
  }

  Future<void> _restoreSavedLocation() async {
    await reminders.initialize();
    final savedCity = readSavedPrayerCity(widget.repository.store.preferences);
    if (!mounted) return;
    // Lokasi tersimpan langsung dipakai tanpa fetch GPS ulang.
    // Fetch baru hanya lewat tombol "Perbarui Lokasi" atau pilihan
    // kota manual, bebas kapan saja.
    if (!shouldFetchLocationOnStartup(savedCity != null) && savedCity != null) {
      await _selectCity(savedCity, clearSearch: false);
    }
  }

  Future<void> _saveDetectionLabel() async {
    final label = gps.lastDetection?.label;
    if (label == null) return;
    await saveDetectedLocation(
      widget.repository.store.preferences,
      label: label,
      source: 'gps',
    );
    if (mounted) {
      setState(() {
        detectedLocationLabel = label;
        detectedLocationUpdatedAt = DateTime.now();
        detectedLocationSource = 'gps';
      });
    }
  }

  Future<void> _showLocationRecovery(Object value) async {
    if (!mounted) return;
    if (value is GpsServiceDisabledException) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Aktifkan lokasi'),
          content: const Text('GPS perangkat nonaktif.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Nanti'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await Geolocator.openLocationSettings();
              },
              child: const Text('Buka pengaturan'),
            ),
          ],
        ),
      );
    } else if (value is GpsPermissionDeniedException &&
        value.permanentlyDenied) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Izin lokasi diperlukan'),
          content: const Text('Aktifkan izin lokasi QuranX di Pengaturan.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await Geolocator.openAppSettings();
              },
              child: const Text('Buka pengaturan'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _useGps() async {
    // Jadwal lokasi tersimpan tidak dikosongkan selama refresh;
    // bila refresh gagal, jadwal lama tetap tampil.
    setState(() {
      loading = true;
      error = null;
      errorSource = null;
    });
    try {
      final city = await gps.resolveCity(api);
      await _saveDetectionLabel();
      await _selectCity(city);
    } catch (value, stack) {
      DiagnosticLog.record(value, stack, context: 'prayer.gps');
      if (!mounted) return;
      setState(() {
        loading = false;
        error = friendlyErrorMessage(value);
        errorSource = value;
      });
      await _showLocationRecovery(value);
    }
  }

  void _onLocationQueryChanged(String value) {
    searchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        searchResults = const [];
        locationSearchError = null;
        searchingLocations = false;
      });
      return;
    }
    setState(() {
      searchingLocations = true;
      locationSearchError = null;
    });
    searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _searchLocations(query);
    });
  }

  Future<void> _searchLocations(String query) async {
    try {
      final results = await api.searchCities(query);
      if (!mounted || locationController.text.trim() != query) return;
      setState(() {
        searchResults = results.take(12).toList();
        searchingLocations = false;
      });
    } catch (value, stack) {
      if (!mounted || locationController.text.trim() != query) return;
      setState(() {
        searchingLocations = false;
        searchResults = const [];
        DiagnosticLog.record(value, stack, context: 'prayer.location_search');
        locationSearchError = friendlyErrorMessage(value);
      });
    }
  }

  Future<void> _selectCity(PrayerCity city, {bool clearSearch = true}) async {
    final cityId = int.tryParse(city.id);
    if (cityId == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (clearSearch) locationController.clear();
    setState(() {
      selectedCity = city;
      searchResults = const [];
      locationSearchError = null;
      loading = true;
      error = null;
      errorSource = null;
      schedule = null;
    });
    try {
      final loaded = await api.fetchSchedule(cityId, DateTime.now());
      if (clearSearch) {
        final label = '${loaded.cityName}, ${loaded.regionName}';
        await saveDetectedLocation(
          widget.repository.store.preferences,
          label: label,
          source: 'manual',
        );
        if (mounted) {
          setState(() {
            detectedLocationLabel = label;
            detectedLocationUpdatedAt = DateTime.now();
            detectedLocationSource = 'manual';
          });
        }
      }
      await savePrayerCity(
        widget.repository.store.preferences,
        city,
        regionName: loaded.regionName,
      );
      if (!mounted) return;
      setState(() {
        schedule = loaded;
        loading = false;
        nowNotifier.value = DateTime.now();
      });
      // Lokasi berubah: jadwalkan ulang adzan agar selalu sinkron
      // dengan kota terpilih + timezone perangkat.
      if (reminders.remindersEnabled) {
        unawaited(_rescheduleQuietly(cityId));
      }
    } catch (value, stack) {
      DiagnosticLog.record(value, stack, context: 'prayer.schedule.$cityId');
      if (!mounted) return;
      setState(() {
        loading = false;
        error = friendlyErrorMessage(value);
        errorSource = value;
      });
    }
  }

  Future<void> _testAdhan() async {
    setState(() => testingAdhan = true);
    try {
      await reminders.showAdhanTest();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Notifikasi uji audio dikirim.')),
        );
      }
    } catch (value, stack) {
      DiagnosticLog.record(
        value,
        stack,
        context: 'prayer.notification_sound_test',
      );
      if (mounted) {
        setState(() {
          error = friendlyErrorMessage(value);
          errorSource = value;
        });
      }
    } finally {
      if (mounted) setState(() => testingAdhan = false);
    }
  }

  Future<void> _scheduleReminders() async {
    final value = schedule;
    if (value == null) return;
    setState(() => scheduling = true);
    try {
      await reminders.scheduleSevenDays(api, value.cityId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Notifikasi sholat aktif.')),
        );
      }
    } catch (value, stack) {
      DiagnosticLog.record(
        value,
        stack,
        context: 'prayer.schedule_notifications',
      );
      if (mounted) {
        setState(() {
          error = friendlyErrorMessage(value);
          errorSource = value;
        });
      }
    } finally {
      if (mounted) setState(() => scheduling = false);
    }
  }

  Future<void> _rescheduleQuietly(int cityId) async {
    try {
      await reminders.scheduleSevenDays(api, cityId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pengingat adzan diperbarui.')),
        );
      }
    } catch (value, stack) {
      DiagnosticLog.record(value, stack, context: 'prayer.auto_reschedule');
    }
  }

  Future<void> _previewVoice(AdhanVoice voice) async {
    if (previewingVoiceId == voice.id) {
      await previewPlayer.stop();
      if (mounted) setState(() => previewingVoiceId = null);
      return;
    }
    try {
      await previewPlayer.stop();
      if (voice.isBundled) {
        await previewPlayer.setAsset(voice.assetPath!);
      } else {
        await previewPlayer.setUrl(voice.url!);
      }
      if (!mounted) return;
      setState(() => previewingVoiceId = voice.id);
      await previewPlayer.play();
    } catch (value, stack) {
      DiagnosticLog.record(value, stack, context: 'prayer.adhan_preview');
      if (mounted) {
        setState(() {
          previewingVoiceId = null;
          error = 'Pratinjau nada gagal diputar.';
          errorSource = value;
        });
      }
    }
  }

  Future<void> _selectVoice(AdhanVoice voice) async {
    if (downloadingVoice) return;
    setState(() => downloadingVoice = true);
    try {
      final preferences = widget.repository.store.preferences;
      if (voice.isBundled) {
        await reminders.setAdhanSoundFile(null);
        await preferences.remove(adhanVoiceFileKey);
      } else {
        final file = await downloadAdhanVoice(voice);
        await reminders.setAdhanSoundFile(file.path);
        await preferences.setString(adhanVoiceFileKey, file.path);
      }
      await preferences.setString(adhanVoiceIdKey, voice.id);
      if (!mounted) return;
      setState(() => selectedVoice = voice);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Nada adzan: ${voice.name}')));
      // Nada berubah: jadwalkan ulang agar alarm native memakai nada baru.
      final city = selectedCity;
      if (city != null && reminders.remindersEnabled) {
        final cityId = int.tryParse(city.id);
        if (cityId != null) unawaited(_rescheduleQuietly(cityId));
      }
    } catch (value, stack) {
      DiagnosticLog.record(value, stack, context: 'prayer.adhan_select');
      if (mounted) {
        setState(() {
          error = friendlyErrorMessage(value);
          errorSource = value;
        });
      }
    } finally {
      if (mounted) setState(() => downloadingVoice = false);
    }
  }

  Widget _errorCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final source = errorSource;
    return Card(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.location_off_outlined,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (source is GpsServiceDisabledException)
                  FilledButton.tonalIcon(
                    onPressed: () => Geolocator.openLocationSettings(),
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Buka pengaturan lokasi'),
                  ),
                if (source is GpsPermissionDeniedException &&
                    source.permanentlyDenied)
                  FilledButton.tonalIcon(
                    onPressed: () => Geolocator.openAppSettings(),
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Buka pengaturan aplikasi'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: loading ? null : _useGps,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Coba lagi'),
                ),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DiagnosticsScreen(),
                    ),
                  ),
                  child: const Text('Lihat log'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _adhanVoicePicker(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Icon(Icons.library_music_outlined, color: scheme.primary),
                  const SizedBox(width: 12),
                  Text(
                    'Nada adzan',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (downloadingVoice) ...[
                    const SizedBox(width: 12),
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: WavyCircularProgress(size: 18),
                    ),
                  ],
                ],
              ),
            ),
            for (final voice in adhanVoices)
              ListTile(
                leading: Icon(
                  selectedVoice.id == voice.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selectedVoice.id == voice.id
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                title: Text(voice.name),
                subtitle: Text(voice.origin),
                trailing: IconButton(
                  tooltip: previewingVoiceId == voice.id
                      ? 'Berhenti'
                      : 'Pratinjau ${voice.name}',
                  icon: Icon(
                    previewingVoiceId == voice.id
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_outline,
                  ),
                  onPressed: () => _previewVoice(voice),
                ),
                onTap: downloadingVoice ? null : () => _selectVoice(voice),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Jadwal Sholat')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // Tanpa tombol: aksi lokasi ada tepat di bawahnya,
              // tidak ada tombol duplikat yang membingungkan.
              _MosqueBanner(
                savedCityName: selectedCity?.name,
                preferences: widget.repository.store.preferences,
              ),
              const SizedBox(height: 20),
              Text('Lokasi', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: loading ? null : _useGps,
                icon: loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: WavyCircularProgress(size: 18),
                      )
                    : const Icon(Icons.my_location),
                label: Text(loading ? 'Memperbarui…' : 'Perbarui Lokasi'),
              ),
              if (detectedLocationLabel != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.my_location,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        detectedLocationUpdatedAt == null
                            ? detectedLocationLabel!
                            : '${detectedLocationLabel!} • diperbarui '
                                  '${detectedLocationUpdatedAt!.day}/'
                                  '${detectedLocationUpdatedAt!.month} '
                                  '${detectedLocationUpdatedAt!.hour.toString().padLeft(2, '0')}:'
                                  '${detectedLocationUpdatedAt!.minute.toString().padLeft(2, '0')}'
                                  ' (${detectedLocationSource == 'manual' ? 'manual' : 'GPS'})',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: locationController,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Cari kota atau kabupaten',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _onLocationQueryChanged,
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  children: [
                    if (searchingLocations)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: WavyLinearProgress(),
                      ),
                    if (locationSearchError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(
                          children: [
                            Icon(Icons.cloud_off_outlined, color: scheme.error),
                            const SizedBox(width: 12),
                            Expanded(child: Text(locationSearchError!)),
                          ],
                        ),
                      ),
                    if (searchResults.isNotEmpty)
                      Card(
                        child: Column(
                          children: searchResults
                              .map(
                                (city) => ListTile(
                                  title: Text(city.name),
                                  leading: const Icon(
                                    Icons.location_city_outlined,
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _selectCity(city),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                  ],
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                _errorCard(context),
              ],
              if (selectedCity != null) ...[
                const SizedBox(height: 20),
                Text(
                  selectedCity!.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (schedule != null) ...[
                  Text(
                    '${schedule!.regionName} • ${schedule!.date.toIso8601String().substring(0, 10)}',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  _PrayerCountdown(
                    schedule: schedule!,
                    nowNotifier: nowNotifier,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ValueListenableBuilder<DateTime>(
                      valueListenable: nowNotifier,
                      builder: (context, now, _) {
                        final next = findNextPrayer(schedule!, now)?.name;
                        return Column(
                          children: scheduleDisplayNames
                              .map(
                                (name) => _PrayerTimeRow(
                                  name: name,
                                  time: schedule!.times[name] ?? '--:--',
                                  isNext: name == next,
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ),
                  Card(
                    child: SwitchListTile(
                      secondary: Icon(
                        adhanSoundEnabled
                            ? Icons.volume_up_outlined
                            : Icons.volume_off_outlined,
                        color: scheme.primary,
                      ),
                      title: const Text('Suara adzan'),
                      subtitle: const Text(
                        'Nonaktif: notifikasi tetap muncul tanpa suara',
                      ),
                      value: adhanSoundEnabled,
                      onChanged: (value) async {
                        setState(() => adhanSoundEnabled = value);
                        await reminders.setAdhanSoundEnabled(value);
                      },
                    ),
                  ),
                  _adhanVoicePicker(context),
                  FilledButton.icon(
                    onPressed: scheduling ? null : _scheduleReminders,
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: Text(
                      scheduling
                          ? 'Menjadwalkan…'
                          : 'Aktifkan notifikasi sholat',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: testingAdhan ? null : _testAdhan,
                    icon: const Icon(Icons.volume_up_outlined),
                    label: Text(testingAdhan ? 'Mengirim…' : 'Uji audio adzan'),
                  ),
                  if (!_adhanSetupDone) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.battery_saver_outlined,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  'Agar adzan tidak telat',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: () => reminders
                                      .requestIgnoreBatteryOptimizations(),
                                  icon: const Icon(Icons.bolt_outlined),
                                  label: const Text('Izinkan latar belakang'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    _openedAutoStart = true;
                                    reminders.openAutoStartSettings();
                                  },
                                  icon: const Icon(Icons.restart_alt_outlined),
                                  label: const Text(
                                    'Auto-start (Xiaomi/HyperOS)',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          _openedAutoStart = true;
                          reminders.openAutoStartSettings();
                        },
                        icon: const Icon(Icons.restart_alt_outlined),
                        label: const Text(
                          'Pengaturan latar belakang & auto-start',
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PrayerMoment {
  const PrayerMoment({required this.name, required this.time});

  final String name;
  final DateTime time;
}

PrayerMoment? findNextPrayer(PrayerSchedule schedule, DateTime now) {
  final currentDate = DateTime(now.year, now.month, now.day);
  final scheduleDate = DateTime(
    schedule.date.year,
    schedule.date.month,
    schedule.date.day,
  );
  if (scheduleDate != currentDate) return null;

  for (final name in adhanPrayerNames) {
    final parts = schedule.times[name]!.split(':');
    final target = DateTime(
      now.year,
      now.month,
      now.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
    if (target.isAfter(now)) {
      return PrayerMoment(name: name, time: target);
    }
  }
  return null;
}

String formatPrayerCountdown(Duration remaining) {
  final seconds = remaining.inSeconds.clamp(0, 86399);
  final duration = Duration(seconds: seconds);
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  final secondsText = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$hours jam $minutes menit $secondsText detik';
}

class _PrayerCountdown extends StatelessWidget {
  const _PrayerCountdown({required this.schedule, required this.nowNotifier});

  final PrayerSchedule schedule;
  final ValueNotifier<DateTime> nowNotifier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<DateTime>(
      valueListenable: nowNotifier,
      builder: (context, now, _) {
        final moment = findNextPrayer(schedule, now);
        if (moment == null) {
          return const Card(
            child: ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('Jadwal sholat hari ini selesai'),
            ),
          );
        }
        final countdown = formatPrayerCountdown(moment.time.difference(now));
        return Semantics(
          label:
              'Adzan berikutnya ${PrayerReminderService._displayName(moment.name)} '
              'pukul ${moment.time.hour.toString().padLeft(2, '0')}:'
              '${moment.time.minute.toString().padLeft(2, '0')}',
          child: ExcludeSemantics(
            child: Card(
              color: theme.colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(
                  'Adzan berikutnya: ${PrayerReminderService._displayName(moment.name)}',
                ),
                subtitle: Text(
                  '$countdown • ${moment.time.hour.toString().padLeft(2, '0')}:${moment.time.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PrayerTimeRow extends StatelessWidget {
  const _PrayerTimeRow({
    required this.name,
    required this.time,
    this.isNext = false,
  });

  final String name;
  final String time;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      tileColor: isNext ? scheme.primaryContainer : null,
      leading: Icon(
        isNext ? Icons.notifications_active_outlined : Icons.access_time,
        color: isNext ? scheme.onPrimaryContainer : null,
      ),
      title: Text(PrayerReminderService._displayName(name)),
      subtitle: isNext ? const Text('Berikutnya') : null,
      trailing: Text(
        time,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
