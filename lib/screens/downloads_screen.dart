part of '../main.dart';

/// Unduhan offline: status Quran dan Audio per surah dipisah jelas
/// dengan badge, aksi per jenis di lembar detail, dan mode pilih
/// untuk unduh/hapus banyak sekaligus.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({
    super.key,
    required this.repository,
    required this.audio,
    required this.downloads,
  });
  final QuranRepository repository;
  final AudioController audio;
  final BackgroundDownloadCoordinator downloads;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final BackgroundDownloadCoordinator manager;
  final Set<int> selected = <int>{};
  bool busy = false;
  Map<int, int> quranSizes = const {};
  Map<int, int> audioSizes = const {};
  Timer? _sizesTimer;
  bool _loadingSizes = false;

  /// Cache ukuran Quran per panjang string mentah, agar
  /// utf8.encode surah besar tidak diulang tiap refresh.
  final _quranSizeCache = <int, (int, int)>{};
  bool get selecting => selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    manager = widget.downloads..addListener(_refresh);
    _loadSizes();
  }

  @override
  void dispose() {
    _sizesTimer?.cancel();
    manager.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    // Progress unduhan memberi tahu sangat sering; menghitung
    // ukuran 114 surah tiap notifikasi adalah pemakan resource.
    // Debounce: hitung sekali setelah notifikasi mereda.
    _sizesTimer?.cancel();
    _sizesTimer = Timer(const Duration(milliseconds: 700), _loadSizes);
  }

  Future<void> _loadSizes() async {
    if (_loadingSizes) return;
    _loadingSizes = true;
    try {
      await _loadSizesNow();
    } finally {
      _loadingSizes = false;
    }
  }

  Future<void> _loadSizesNow() async {
    final prefs = widget.repository.store.preferences;
    final quran = <int, int>{};
    final audio = <int, int>{};
    for (final summary in surahCatalog) {
      final raw = prefs.getString('surah_${summary.number}');
      if (raw != null) {
        final cached = _quranSizeCache[summary.number];
        if (cached != null && cached.$1 == raw.length) {
          quran[summary.number] = cached.$2;
        } else {
          final bytes = utf8.encode(raw).length;
          _quranSizeCache[summary.number] = (raw.length, bytes);
          quran[summary.number] = bytes;
        }
      }
      final file = manager.audioFile(summary.number);
      if (file != null) {
        try {
          audio[summary.number] = await file.length();
        } catch (_) {}
      }
    }
    if (mounted) {
      setState(() {
        quranSizes = quran;
        audioSizes = audio;
      });
    }
  }

  int get _totalBytes =>
      quranSizes.values.fold(0, (a, b) => a + b) +
      audioSizes.values.fold(0, (a, b) => a + b);

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<Surah?> _getSurah(int number) async {
    try {
      return await widget.repository.getSurah(number);
    } catch (error, stack) {
      DiagnosticLog.record(error, stack, context: 'downloads.load.$number');
      _snack('Gagal memuat surah $number. Periksa koneksi lalu coba lagi.');
      return null;
    }
  }

  Future<void> _download(int number, {required bool audio}) async {
    final surah = await _getSurah(number);
    if (surah == null) return;
    try {
      if (audio) {
        await manager.downloadAudio(surah);
      } else {
        await manager.downloadSurah(surah);
      }
    } catch (error, stack) {
      DiagnosticLog.record(
        error,
        stack,
        context: 'downloads.${audio ? 'audio' : 'quran'}.$number',
      );
      _snack('Unduhan gagal dimulai. Coba lagi.');
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _delete(int number, {required bool audio}) async {
    final label = audio ? 'audio' : 'data Quran';
    final bytes = audio ? audioSizes[number] : quranSizes[number];
    if (!await _confirm(
      'Hapus $label?',
      '${bytes == null ? '' : '${formatBytes(bytes)} akan dibebaskan. '}'
          'Bisa diunduh lagi nanti.',
    )) {
      return;
    }
    if (audio) {
      await manager.removeAudio(number);
    } else {
      await manager.removeSurah(number);
    }
    _snack('$label surah $number dihapus.');
  }

  Future<void> _batchDownload({required bool audio}) async {
    final targets =
        selected
            .where((n) => audio ? !manager.hasAudio(n) : !manager.hasSurah(n))
            .toList()
          ..sort();
    if (targets.isEmpty) {
      _snack(
        audio
            ? 'Audio surah terpilih sudah terunduh semua.'
            : 'Data Quran surah terpilih sudah terunduh semua.',
      );
      return;
    }
    setState(() => busy = true);
    for (final number in targets) {
      await _download(number, audio: audio);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      selected.clear();
    });
    _snack('${targets.length} unduhan dimulai.');
  }

  Future<void> _batchDelete() async {
    var count = 0;
    var bytes = 0;
    for (final number in selected) {
      if (manager.hasSurah(number)) {
        count++;
        bytes += quranSizes[number] ?? 0;
      }
      if (manager.hasAudio(number)) {
        count++;
        bytes += audioSizes[number] ?? 0;
      }
    }
    if (count == 0) {
      _snack('Surah terpilih belum ada yang terunduh.');
      return;
    }
    if (!await _confirm(
      'Hapus $count unduhan?',
      '${formatBytes(bytes)} akan dibebaskan. Bisa diunduh lagi nanti.',
    )) {
      return;
    }
    setState(() => busy = true);
    for (final number in selected.toList()) {
      if (manager.hasSurah(number)) await manager.removeSurah(number);
      if (manager.hasAudio(number)) await manager.removeAudio(number);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      selected.clear();
    });
    _snack('$count unduhan dihapus, ${formatBytes(bytes)} dibebaskan.');
  }

  void _openDetail(SurahSummary summary) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => AnimatedBuilder(
        animation: manager,
        builder: (context, _) {
          final quranReady = manager.hasSurah(summary.number);
          final audioReady = manager.hasAudio(summary.number);
          final quranProgress = manager.progress['quran:${summary.number}'];
          final audioProgress = manager.progress['audio:${summary.number}'];
          Widget actionRow({
            required IconData icon,
            required String title,
            required bool ready,
            required double? progress,
            required int? bytes,
            required VoidCallback onDownload,
            required VoidCallback onDelete,
            required VoidCallback onCancel,
          }) {
            final running = progress != null && progress < 1;
            return ListTile(
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(
                running
                    ? 'Mengunduh ${(progress * 100).round()}%'
                    : ready
                    ? 'Terunduh${bytes == null ? '' : ' • ${formatBytes(bytes)}'}'
                    : 'Belum diunduh',
              ),
              trailing: running
                  ? TextButton(
                      onPressed: onCancel,
                      child: const Text('Batalkan'),
                    )
                  : ready
                  ? IconButton(
                      tooltip: 'Hapus $title',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        onDelete();
                      },
                    )
                  : FilledButton.tonal(
                      onPressed: onDownload,
                      child: const Text('Unduh'),
                    ),
            );
          }

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    '${summary.number}. ${summary.name}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                actionRow(
                  icon: Icons.menu_book_outlined,
                  title: 'Data Quran',
                  ready: quranReady,
                  progress: quranProgress,
                  bytes: quranSizes[summary.number],
                  onDownload: () => _download(summary.number, audio: false),
                  onDelete: () => _delete(summary.number, audio: false),
                  onCancel: () => manager.cancel(summary.number, audio: false),
                ),
                actionRow(
                  icon: Icons.headphones_outlined,
                  title: 'Audio surah',
                  ready: audioReady,
                  progress: audioProgress,
                  bytes: audioSizes[summary.number],
                  onDownload: () => _download(summary.number, audio: true),
                  onDelete: () => _delete(summary.number, audio: true),
                  onCancel: () => manager.cancel(summary.number, audio: true),
                ),
                const SizedBox(height: 12),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _badge(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool ready,
    required double? progress,
    required bool failed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final running = progress != null && progress < 1;
    final (bg, fg, text) = failed
        ? (scheme.errorContainer, scheme.onErrorContainer, '$label gagal')
        : running
        ? (
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
            '$label ${(progress * 100).round()}%',
          )
        : ready
        ? (scheme.primaryContainer, scheme.onPrimaryContainer, '$label ✓')
        : (scheme.surfaceContainerHighest, scheme.onSurfaceVariant, label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            text,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quranCount = quranSizes.length;
    final audioCount = audioSizes.length;
    return Scaffold(
      appBar: AppBar(
        title: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            selecting ? '${selected.length} surah terpilih' : 'Unduhan offline',
            key: ValueKey(selecting),
          ),
        ),
        leading: selecting
            ? IconButton(
                tooltip: 'Batal pilih',
                icon: const Icon(Icons.close),
                onPressed: () => setState(selected.clear),
              )
            : null,
        actions: [
          if (selecting) ...[
            IconButton(
              tooltip: 'Pilih semua',
              icon: const Icon(Icons.select_all),
              onPressed: () => setState(() {
                selected
                  ..clear()
                  ..addAll(surahCatalog.map((s) => s.number));
              }),
            ),
            IconButton(
              tooltip: 'Unduh data Quran terpilih',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: busy ? null : () => _batchDownload(audio: false),
            ),
            IconButton(
              tooltip: 'Unduh audio terpilih',
              icon: const Icon(Icons.headphones_outlined),
              onPressed: busy ? null : () => _batchDownload(audio: true),
            ),
            IconButton(
              tooltip: 'Hapus unduhan terpilih',
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : _batchDelete,
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$quranCount Quran • $audioCount audio • '
                    '${formatBytes(_totalBytes)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!selecting)
                  Text(
                    'Ketuk surah untuk kelola',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              scrollCacheExtent: const ScrollCacheExtent.pixels(400),
              itemCount: surahCatalog.length,
              itemBuilder: (context, index) {
                final summary = surahCatalog[index];
                final quranReady = manager.hasSurah(summary.number);
                final audioReady = manager.hasAudio(summary.number);
                final quranProgress =
                    manager.progress['quran:${summary.number}'];
                final audioProgress =
                    manager.progress['audio:${summary.number}'];
                final quranFailed =
                    manager.errors.containsKey('quran:${summary.number}') &&
                    !quranReady;
                final audioFailed =
                    manager.errors.containsKey('audio:${summary.number}') &&
                    !audioReady;
                final running =
                    (quranProgress != null && quranProgress < 1) ||
                    (audioProgress != null && audioProgress < 1);
                return ListTile(
                  leading: selecting
                      ? Checkbox(
                          value: selected.contains(summary.number),
                          onChanged: (value) => setState(() {
                            value == true
                                ? selected.add(summary.number)
                                : selected.remove(summary.number);
                          }),
                        )
                      : CircleAvatar(
                          child: Text(
                            '${summary.number}',
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                  title: Text(summary.name),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _badge(
                          context,
                          icon: Icons.menu_book_outlined,
                          label: 'Quran',
                          ready: quranReady,
                          progress: quranProgress,
                          failed: quranFailed,
                        ),
                        _badge(
                          context,
                          icon: Icons.headphones_outlined,
                          label: 'Audio',
                          ready: audioReady,
                          progress: audioProgress,
                          failed: audioFailed,
                        ),
                        if (quranFailed || audioFailed)
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 28),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _download(
                              summary.number,
                              audio: audioFailed && !quranFailed,
                            ),
                            child: const Text('Coba lagi'),
                          ),
                      ],
                    ),
                  ),
                  trailing: running
                      ? SizedBox(
                          width: 64,
                          child: WavyLinearProgress(
                            value: (quranProgress != null && quranProgress < 1)
                                ? quranProgress
                                : audioProgress,
                          ),
                        )
                      : null,
                  onTap: selecting
                      ? () => setState(() {
                          selected.contains(summary.number)
                              ? selected.remove(summary.number)
                              : selected.add(summary.number);
                        })
                      : () => _openDetail(summary),
                  onLongPress: () =>
                      setState(() => selected.add(summary.number)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
