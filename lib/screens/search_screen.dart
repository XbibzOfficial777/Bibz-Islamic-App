part of '../main.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.repository, this.network});
  final QuranRepository repository;
  final NetworkMonitor? network;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final controller = TextEditingController();

  bool get networkIsAvailable => widget.network?.online ?? true;
  late final AudioController audio;
  Timer? _debounce;
  int _queryGeneration = 0;
  String mode = 'surah';
  List<Map<String, dynamic>> results = <Map<String, dynamic>>[];
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    audio = AudioController();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    controller.dispose();
    audio.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final generation = ++_queryGeneration;
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        results = <Map<String, dynamic>>[];
        error = null;
        loading = false;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 280), () {
      _search(query: query, generation: generation);
    });
  }

  Future<void> _search({String? query, int? generation}) async {
    final normalized = (query ?? controller.text).trim();
    final requestGeneration = generation ?? ++_queryGeneration;
    if (normalized.isEmpty) {
      if (!mounted || requestGeneration != _queryGeneration) return;
      setState(() {
        results = <Map<String, dynamic>>[];
        error = null;
        loading = false;
      });
      return;
    }
    if (mounted && requestGeneration == _queryGeneration) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      var nextResults = <Map<String, dynamic>>[];
      String? nextError;
      if (mode == 'juz') {
        final juz = int.tryParse(normalized);
        if (juz == null || juz < 1 || juz > 30) {
          throw const FormatException('Nomor Juz harus 1 sampai 30.');
        }
        nextResults = widget.repository.searchJuz(juz);
        if (nextResults.isEmpty) {
          nextError = 'Metadata Juz belum tersedia pada data yang tersimpan.';
        }
      } else {
        nextResults = widget.repository.searchSurah(normalized);
        if (nextResults.isEmpty && networkIsAvailable) {
          nextResults = await widget.repository.api.search(normalized);
        }
        if (nextResults.isEmpty) nextError = 'Surah tidak ditemukan.';
      }
      if (!mounted || requestGeneration != _queryGeneration) return;
      setState(() {
        results = nextResults;
        error = nextError;
        loading = false;
      });
    } catch (value, stack) {
      if (!mounted || requestGeneration != _queryGeneration) return;
      setState(() {
        DiagnosticLog.record(value, stack, context: 'search.$mode');
        error = friendlyErrorMessage(value);
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cari Quran')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'surah',
                label: Text('Surah'),
                icon: Icon(Icons.menu_book),
              ),
              ButtonSegment(
                value: 'juz',
                label: Text('Juz'),
                icon: Icon(Icons.bookmarks),
              ),
            ],
            selected: {mode},
            onSelectionChanged: (value) {
              setState(() {
                mode = value.first;
                results = <Map<String, dynamic>>[];
                error = null;
              });
              _onQueryChanged(controller.text);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onChanged: _onQueryChanged,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: mode == 'juz'
                  ? 'Nomor Juz (1–30)'
                  : 'Nama atau nomor surah',
              suffixIcon: IconButton(
                onPressed: _search,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: WavyCircularProgress(size: 28),
            ),
          Expanded(
            child: results.isEmpty
                ? _emptyState(context)
                : ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final item = results[index];
                      final number = item['surahNumber'] as int? ?? 1;
                      final ayah = item['ayahNumber'] as int? ?? 1;
                      // Judul selalu nyata: dari normalisasi API,
                      // atau dibangun dari nomor surah:ayat. Tidak
                      // pernah label generik berulang.
                      final title =
                          item['title'] as String? ?? 'QS. $number:$ayah';
                      final subtitle =
                          item['subtitle'] as String? ??
                          item['translationId'] as String? ??
                          '';
                      return _Entrance(
                        index: index,
                        enabled: index < 8,
                        child: Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .secondaryContainer,
                              child: Text('$number'),
                            ),
                            title: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: subtitle.isEmpty
                                ? null
                                : Text(
                                    subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ReaderScreen(
                                  repository: widget.repository,
                                  number: number,
                                  initialAyah: ayah,
                                  appearance: widget.repository.store
                                      .appearance(),
                                  audio: audio,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
  Widget _emptyState(BuildContext context) {
    final query = controller.text.trim();
    final message =
        error ??
        (query.isEmpty
            ? (mode == 'juz'
                  ? 'Ketik nomor Juz 1 sampai 30.'
                  : 'Ketik nama atau nomor surah, atau kata kunci ayat.')
            : 'Tidak ditemukan untuk "$query".');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_outlined,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
