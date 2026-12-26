part of '../main.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.repository,
    required this.number,
    required this.initialAyah,
    required this.appearance,
    required this.audio,
  });
  final QuranRepository repository;
  final int number;
  final int initialAyah;
  final QuranXAppearance appearance;
  final AudioController audio;
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  Surah? surah;
  Object? error;
  bool loading = true;
  final scrollController = ScrollController();
  int? tajwidAyah;

  /// Markup tajwid Uthmani per ayat (AlQuran Cloud, dicache
  /// offline). Null selagi memuat / bila tidak tersedia:
  /// reader memakai teks Arab biasa.
  Map<int, String>? tajwidMarkup;
  late bool tajwidMode;

  /// Mode mushaf (per halaman, geser seperti membuka kertas)
  /// atau mode daftar ayat. Pilihan tersimpan.
  late bool mushafMode;

  @override
  void initState() {
    super.initState();
    mushafMode =
        widget.repository.store.preferences.getBool('reader_mushaf_mode') ??
        true;
    tajwidMode = widget.appearance.tajwidMode;
    _load();
    _loadTajwidMarkup();
  }

  Future<void> _loadTajwidMarkup() async {
    final markup = await TajwidMarkupService(
      widget.repository.store.preferences,
    ).markupForSurah(widget.number);
    if (mounted && markup != null) {
      setState(() => tajwidMarkup = markup);
    }
  }

  Future<void> _setTajwidMode(bool value) async {
    setState(() => tajwidMode = value);
    final store = widget.repository.store;
    await store.saveAppearance(store.appearance().copyWith(tajwidMode: value));
  }

  /// Span teks satu ayat: berwarna per hukum tajwid bila
  /// Mode tajwid aktif dan markup tersedia; teks Uthmani
  /// polos bila markup ada tapi mode mati; teks Arab sumber
  /// app bila markup belum/tidak tersedia.
  List<InlineSpan> ayahSpans(
    Ayah ayah, {
    required TextStyle baseStyle,
    TapGestureRecognizer? recognizer,
  }) {
    final markup = tajwidMarkup?[ayah.number];
    final segments = markup == null
        ? [TajwidSegment(null, mushafDisplayText(ayah.arabic))]
        : parseTajwidMarkup(markup);
    final brightness = Theme.of(context).brightness;
    final spans = <InlineSpan>[];
    for (final segment in segments) {
      final style = tajwidMode && segment.code != null
          ? baseStyle.copyWith(
              color: tajwidRuleColor(segment.code!, brightness),
            )
          : baseStyle;
      // Tanda waqf/anotasi (jim ۚ, laa, qaf-laa, tiga titik,
      // saktah, dst) dirender 0,66x: glyph Amiri Quran untuk
      // tanda itu dasarnya 1,3em di atas baseline sehingga
      // pada ukuran penuh melayang di sela antarbaris. Lebih
      // kecil membuatnya duduk tepat di atas harakat kata
      // yang ditandai, konsisten di semua surah. Huruf dan
      // harakatnya sendiri tidak pernah dipecah dari cluster.
      final buffer = StringBuffer();
      var bufferIsMark = false;
      void flush() {
        if (buffer.isEmpty) return;
        spans.add(
          TextSpan(
            text: buffer.toString(),
            recognizer: recognizer,
            style: bufferIsMark
                ? style.copyWith(fontSize: (style.fontSize ?? 24) * 0.66)
                : style,
          ),
        );
        buffer.clear();
      }

      for (final rune in segment.text.runes) {
        final isMark = isWaqfAnnotationMark(rune);
        if (buffer.isNotEmpty && isMark != bufferIsMark) flush();
        bufferIsMark = isMark;
        buffer.writeCharCode(rune);
      }
      flush();
    }
    spans.add(TextSpan(text: ' ', style: baseStyle, recognizer: recognizer));
    return spans;
  }

  Future<void> _setMushafMode(bool value) async {
    setState(() => mushafMode = value);
    await widget.repository.store.preferences.setBool(
      'reader_mushaf_mode',
      value,
    );
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final value = await widget.repository.getSurah(widget.number);
      if (mounted) {
        setState(() {
          surah = value;
          loading = false;
        });
      }
    } catch (value, stack) {
      final detail = DiagnosticLog.record(
        value,
        stack,
        context: 'reader.load.${widget.number}',
      );
      if (mounted) {
        setState(() {
          error = detail;
          loading = false;
        });
      }
    }
  }

  Future<void> _toggleBookmark(Ayah ayah) async {
    final key = '${widget.number}:${ayah.number}';
    final values = widget.repository.store.bookmarks();
    values.contains(key) ? values.remove(key) : values.add(key);
    await widget.repository.store.setBookmarks(values);
    if (mounted) setState(() {});
  }

  /// Tombol audio satu ayat: putar, jeda, lanjutkan. Hanya ayat
  /// yang sedang diputar yang tombolnya berubah.
  Future<void> _toggleAyah(Ayah ayah) async {
    final key = '${widget.number}:${ayah.number}';
    if (widget.audio.currentId == key) {
      if (widget.audio.playing) {
        await widget.audio.pause();
      } else {
        await widget.audio.resume();
      }
      return;
    }
    try {
      final localPath = widget.repository.store.preferences.getString(
        'audio_path_${widget.number}',
      );
      if (localPath != null && await File(localPath).exists()) {
        await widget.audio.playFile(File(localPath), id: key);
      } else if (ayah.audioUrl != null) {
        await widget.audio.playUrl(ayah.audioUrl!, id: key);
      } else {
        throw const FormatException('Audio ayat belum tersedia');
      }
    } catch (error, stack) {
      final detail = DiagnosticLog.record(
        error,
        stack,
        context: 'reader.play.${widget.number}.${ayah.number}',
      );
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Audio tidak dapat diputar'),
            content: SizedBox(
              width: 420,
              height: 500,
              child: ErrorDetailsView(
                title: 'Audio tidak tersedia',
                detail: detail,
                onRetry: () => Navigator.pop(dialogContext),
                onLogConsumed: () => DiagnosticLog.deleteForDetail(detail),
              ),
            ),
          ),
        );
      }
    }
  }

  /// Putar audio surah penuh dari mode mushaf; tombolnya berubah
  /// state sama seperti tombol ayat.
  Future<void> _toggleSurahAudio(Surah data) async {
    final id = 'surah-${data.number}';
    if (widget.audio.currentId == id) {
      if (widget.audio.playing) {
        await widget.audio.pause();
      } else {
        await widget.audio.resume();
      }
      return;
    }
    try {
      final localPath = widget.repository.store.preferences.getString(
        'audio_path_${data.number}',
      );
      if (localPath != null && await File(localPath).exists()) {
        await widget.audio.playFile(File(localPath), id: id);
      } else if (data.fullAudioUrl != null) {
        await widget.audio.playUrl(data.fullAudioUrl!, id: id);
      } else if (data.ayahs.first.audioUrl != null) {
        await widget.audio.playUrl(data.ayahs.first.audioUrl!, id: id);
      } else {
        throw const FormatException('Audio surah belum tersedia');
      }
    } catch (error, stack) {
      DiagnosticLog.record(
        error,
        stack,
        context: 'reader.playSurah.${data.number}',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Audio surah tidak dapat diputar.')),
        );
      }
    }
  }

  Future<void> _copyAyah(Ayah ayah) async {
    await Clipboard.setData(
      ClipboardData(
        text:
            '${ayah.arabic}\n\n${ayah.translation}\n(QS. ${widget.number}:${ayah.number})',
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ayat disalin.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: WavyCircularProgress()),
      );
    }
    if (error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Surah belum termuat')),
        body: ErrorDetailsView(
          title: 'Surah belum tersedia',
          detail: error.toString(),
          onLogConsumed: () => DiagnosticLog.deleteForDetail(error.toString()),
          onRetry: () => setState(() {
            error = null;
            loading = true;
            _load();
          }),
        ),
      );
    }
    final data = surah!;
    return Scaffold(
      appBar: AppBar(
        title: Text(data.nameLatin),
        actions: [
          IconButton(
            tooltip: tajwidMode ? 'Matikan warna tajwid' : 'Mode tajwid',
            onPressed: () => _setTajwidMode(!tajwidMode),
            icon: Icon(
              Icons.palette_outlined,
              color: tajwidMode ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: mushafMode ? 'Mode daftar ayat' : 'Mode mushaf',
            onPressed: () => _setMushafMode(!mushafMode),
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: Icon(
                mushafMode ? Icons.view_list_outlined : Icons.menu_book,
                key: ValueKey(mushafMode),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (tajwidMode) const _TajwidLegend(),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: mushafMode
                  ? _MushafView(
                      key: const ValueKey('mushaf'),
                      surah: data,
                      initialAyah: widget.initialAyah,
                      audio: widget.audio,
                      onToggleSurah: () => _toggleSurahAudio(data),
                      onAyahTap: _showAyahSheet,
                      onPageAyah: (ayah) => widget.repository.store
                          .saveLastRead(widget.number, ayah),
                      ayahSpans: ayahSpans,
                    )
                  : ListView.builder(
                      key: const ValueKey('list'),
                      controller: scrollController,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      itemCount: data.ayahs.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) return _header(data);
                        return _ayahCard(data.ayahs[index - 1]);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Ketuk ayat di mode mushaf: terjemahan, audio, bookmark, dan
  /// tandai terakhir dibaca tetap tersedia tanpa keluar halaman.
  void _showAyahSheet(Ayah ayah) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final key = '${widget.number}:${ayah.number}';
        final marked = widget.repository.store.bookmarks().contains(key);
        // Ayat panjang: teks Arab + terjemahan scroll di area fleksibel,
        // tombol aksi sticky di bawah sheet dan selalu terlihat.
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.85;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'QS. ${widget.number}:${ayah.number}',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      key: const ValueKey('ayah-sheet-scroll'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text.rich(
                            TextSpan(
                              children: ayahSpans(
                                ayah,
                                baseStyle: mushafArabicTextStyle(
                                  fontSize: 25,
                                  color: Theme.of(sheetContext)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                            ),
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.right,
                            strutStyle: mushafStrutStyle(fontSize: 25),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            ayah.translation,
                            style: const TextStyle(fontSize: 16, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ListenableBuilder(
                        listenable: widget.audio,
                        builder: (context, _) {
                          final state = ayahAudioButtonState(
                            currentId: widget.audio.currentId,
                            playing: widget.audio.playing,
                            loading: widget.audio.loading,
                            ayahKey: key,
                          );
                          final (icon, label) = switch (state) {
                            AyahAudioButtonState.play => (
                              Icons.play_arrow,
                              'Putar audio',
                            ),
                            AyahAudioButtonState.loading => (
                              Icons.hourglass_top,
                              'Memuat',
                            ),
                            AyahAudioButtonState.pause => (Icons.pause, 'Jeda'),
                            AyahAudioButtonState.resume => (
                              Icons.play_arrow,
                              'Lanjutkan',
                            ),
                          };
                          return FilledButton.tonalIcon(
                            onPressed: state == AyahAudioButtonState.loading
                                ? null
                                : () => _toggleAyah(ayah),
                            icon: state == AyahAudioButtonState.loading
                                ? const WavyCircularProgress(size: 18)
                                : Icon(icon),
                            label: Text(label),
                          );
                        },
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await _toggleBookmark(ayah);
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                        },
                        icon: Icon(
                          marked ? Icons.bookmark : Icons.bookmark_border,
                        ),
                        label: Text(marked ? 'Hapus bookmark' : 'Bookmark'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await widget.repository.store.saveLastRead(
                            widget.number,
                            ayah.number,
                          );
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                        },
                        child: const Text('Tandai terakhir dibaca'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(Surah data) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data.nameArabic,
          textDirection: TextDirection.rtl,
          style: const TextStyle(
            fontFamily: arabicFontFamily,
            fontSize: 34,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${data.revelationType} • ${data.ayahs.length} ayat',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          data.meaning,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          data.description,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ],
    ),
  );

  Widget _ayahCard(Ayah ayah) {
    final key = '${widget.number}:${ayah.number}';
    final marked = widget.repository.store.bookmarks().contains(key);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  child: Text(
                    '${ayah.number}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Bookmark',
                  onPressed: () => _toggleBookmark(ayah),
                  icon: Icon(
                    marked ? Icons.bookmark : Icons.bookmark_border,
                    color: marked
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                ),
                IconButton(
                  tooltip: 'Salin',
                  onPressed: () => _copyAyah(ayah),
                  icon: const Icon(Icons.copy_outlined),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Tombol mengikuti state pemutar secara realtime:
                // diputar jadi Jeda, dijeda jadi Lanjutkan, selesai
                // atau ganti ayat kembali Putar audio. Hanya ayat
                // yang sedang diputar yang berubah.
                ListenableBuilder(
                  listenable: widget.audio,
                  builder: (context, _) {
                    final state = ayahAudioButtonState(
                      currentId: widget.audio.currentId,
                      playing: widget.audio.playing,
                      loading: widget.audio.loading,
                      ayahKey: key,
                    );
                    final (icon, label) = switch (state) {
                      AyahAudioButtonState.play => (
                        Icons.play_arrow,
                        'Putar audio',
                      ),
                      AyahAudioButtonState.loading => (
                        Icons.hourglass_top,
                        'Memuat',
                      ),
                      AyahAudioButtonState.pause => (Icons.pause, 'Jeda'),
                      AyahAudioButtonState.resume => (
                        Icons.play_arrow,
                        'Lanjutkan',
                      ),
                    };
                    return FilledButton.tonalIcon(
                      onPressed: state == AyahAudioButtonState.loading
                          ? null
                          : () => _toggleAyah(ayah),
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: animation,
                            child: child,
                          ),
                        ),
                        child: state == AyahAudioButtonState.loading
                            ? WavyCircularProgress(
                                key: ValueKey(state),
                                size: 18,
                              )
                            : Icon(icon, key: ValueKey(state)),
                      ),
                      label: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Text(label, key: ValueKey(label)),
                      ),
                    );
                  },
                ),
                if (tajwidMode)
                  IconButton(
                    tooltip: 'Analisis Tajwid',
                    onPressed: () => setState(
                      () => tajwidAyah = tajwidAyah == ayah.number
                          ? null
                          : ayah.number,
                    ),
                    icon: Icon(
                      tajwidAyah == ayah.number
                          ? Icons.visibility
                          : Icons.auto_awesome,
                    ),
                  ),
              ],
            ),
            Text.rich(
              TextSpan(
                children: ayahSpans(
                  ayah,
                  baseStyle: mushafArabicTextStyle(
                    fontSize: 26,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              strutStyle: mushafStrutStyle(fontSize: 26),
            ),
            if (tajwidAyah == ayah.number) TajwidPanel(text: ayah.arabic),
            if (widget.appearance.showTransliteration) ...[
              const SizedBox(height: 8),
              Text(
                ayah.transliteration,
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (widget.appearance.showTranslation) ...[
              const SizedBox(height: 8),
              Text(
                ayah.translation,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await widget.repository.store.saveLastRead(
                    widget.number,
                    ayah.number,
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Posisi baca disimpan.')),
                    );
                  }
                },
                child: const Text('Tandai terakhir dibaca'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pembagian halaman mode mushaf dari data ayat yang ada.
/// Sumber data app tidak menyediakan pembagian halaman mushaf
/// standar 604, jadi halaman di sini adalah halaman tampilan
/// (dikelompokkan menurut panjang teks Arab), bukan nomor
/// halaman mushaf cetak. Fungsi murni agar bisa diuji.
List<List<Ayah>> mushafPages(
  List<Ayah> ayahs, {
  int maxChars = 1050,
  int maxAyahs = 10,
}) {
  final pages = <List<Ayah>>[];
  var current = <Ayah>[];
  var chars = 0;
  for (final ayah in ayahs) {
    final length = ayah.arabic.length + 8;
    if (current.isNotEmpty &&
        (chars + length > maxChars || current.length >= maxAyahs)) {
      pages.add(current);
      current = <Ayah>[];
      chars = 0;
    }
    current.add(ayah);
    chars += length;
  }
  if (current.isNotEmpty) pages.add(current);
  return pages;
}

/// Mode baca mushaf: per halaman seperti Al-Quran pada umumnya,
/// geser mengikuti jari dengan animasi kertas dibuka (rotasi
/// perspektif di tepi jilid + bayangan gradien), hanya
/// transform/opacity, ringan. Arah geser RTL seperti mushaf:
/// halaman berikutnya digeser dari kiri. Terang/gelap mengikuti
/// tema dengan kontras aman.
class _MushafView extends StatefulWidget {
  const _MushafView({
    super.key,
    required this.surah,
    required this.initialAyah,
    required this.audio,
    required this.onToggleSurah,
    required this.onAyahTap,
    required this.onPageAyah,
    required this.ayahSpans,
  });

  final Surah surah;
  final int initialAyah;
  final AudioController audio;
  final VoidCallback onToggleSurah;
  final ValueChanged<Ayah> onAyahTap;

  /// Ayat pertama halaman yang sedang dibuka (posisi terakhir).
  final ValueChanged<int> onPageAyah;

  /// Pembangun span teks ayat (berwarna tajwid bila aktif).
  final List<InlineSpan> Function(
    Ayah ayah, {
    required TextStyle baseStyle,
    TapGestureRecognizer? recognizer,
  })
  ayahSpans;

  @override
  State<_MushafView> createState() => _MushafViewState();
}

class _MushafViewState extends State<_MushafView> {
  late final List<List<Ayah>> _pages;
  late final PageTurnController _controller;
  late int _page;

  @override
  void initState() {
    super.initState();
    _pages = mushafPages(widget.surah.ayahs);
    _page = _pages.indexWhere(
      (page) => page.any((ayah) => ayah.number == widget.initialAyah),
    );
    if (_page < 0) _page = 0;
    _controller = PageTurnController(initialPage: _page);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    if (page < 0 || page >= _pages.length) return;
    if (_controller.isAttached) _controller.animateToPage(page);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    // Kertas mushaf: terang hangat di mode terang, permukaan
    // gelap lembut di mode gelap; teks selalu onSurface.
    final paper = dark ? scheme.surfaceContainerLow : const Color(0xfffffbf2);
    return Column(
      children: [
        Expanded(
          // Page curl asli ala FlipHTML5 (package
          // page_turn_animation, MIT): halaman melengkung
          // membalik dari tepi jilid kanan (RTL mushaf)
          // mengikuti jari, sisi belakang kertas dan bayangan
          // lipatan bergerak, snap/fling natural. Segments
          // dibatasi agar ringan di HP kelas menengah.
          child: ClipRect(
            child: PageTurnView.builder(
              controller: _controller,
              edge: PageTurnEdge.right,
              itemCount: _pages.length,
              preloadPages: 1,
              duration: const Duration(milliseconds: 650),
              style: PageTurnStyle(
                backgroundColor: paper,
                shadowOpacity: 0.85,
                curlIntensity: 1.15,
                segments: 60,
              ),
              onPageChanged: (page) {
                setState(() => _page = page);
                widget.onPageAyah(_pages[page].first.number);
              },
              itemBuilder: (context, index) =>
                  _pageContent(context, index, paper),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ListenableBuilder(
            listenable: widget.audio,
            builder: (context, _) {
              final state = ayahAudioButtonState(
                currentId: widget.audio.currentId,
                playing: widget.audio.playing,
                loading: widget.audio.loading,
                ayahKey: 'surah-${widget.surah.number}',
              );
              final (icon, label) = switch (state) {
                AyahAudioButtonState.play => (Icons.play_arrow, 'Putar surah'),
                AyahAudioButtonState.loading => (Icons.hourglass_top, 'Memuat'),
                AyahAudioButtonState.pause => (Icons.pause, 'Jeda'),
                AyahAudioButtonState.resume => (Icons.play_arrow, 'Lanjutkan'),
              };
              return FilledButton.tonalIcon(
                onPressed: state == AyahAudioButtonState.loading
                    ? null
                    : widget.onToggleSurah,
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: state == AyahAudioButtonState.loading
                      ? WavyCircularProgress(key: ValueKey(state), size: 18)
                      : Icon(icon, key: ValueKey(state)),
                ),
                label: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(label, key: ValueKey(label)),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Halaman sebelumnya',
                onPressed: _page > 0 ? () => _goTo(_page - 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        'Halaman ${_page + 1} dari ${_pages.length}',
                        key: ValueKey(_page),
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: _pages.isEmpty ? 0 : (_page + 1) / _pages.length,
                        minHeight: 4,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Halaman berikutnya',
                onPressed: _page < _pages.length - 1
                    ? () => _goTo(_page + 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pageContent(BuildContext context, int index, Color paper) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ayahs = _pages[index];
    final juz = ayahs.first.juz;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${juz == null ? '' : 'Juz $juz • '}'
                      'Halaman ${index + 1}/${_pages.length}',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      widget.surah.nameArabic,
                      textDirection: TextDirection.rtl,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: arabicFontFamily,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, indent: 20, endIndent: 20),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (index == 0) ...[
                      Text(
                        widget.surah.nameLatin,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${surahRevelationTypes[widget.surah.number - 1]} • '
                        '${widget.surah.ayahs.length} ayat',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    // Satu aliran teks menyambung seperti mushaf:
                    // ayat tidak lagi paragraf sendiri-sendiri yang
                    // di-justify satu per satu (itu yang membuat
                    // spasi antar kata melar tidak rata dan baris
                    // terlihat acak-acakan). Justify berlaku untuk
                    // seluruh halaman, penanda ayat menyatu di
                    // aliran teks, ketuk ayat tetap membuka sheet.
                    _MushafPageText(
                      ayahs: ayahs,
                      onAyahTap: widget.onAyahTap,
                      ayahSpans: widget.ayahSpans,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gaya teks Arab mushaf yang konsisten di semua permukaan.
/// Font Amiri Quran (khusus mushaf): harakat menempel rapi.
/// letterSpacing/wordSpacing wajib 0: spasi huruf tambahan
/// merusak shaping Arab. Ukuran 24 (bukan 27) agar satu baris
/// memuat cukup kata: justify tidak lagi melar spasi antar
/// kata berlebihan seperti screenshot An-Nisa' v1.8.26.
TextStyle mushafArabicTextStyle({double fontSize = 24, Color? color}) =>
    TextStyle(
      fontFamily: mushafFontFamily,
      fontSize: fontSize,
      height: 1.9,
      letterSpacing: 0,
      wordSpacing: 0,
      color: color,
    );

/// Strut memaksa tinggi tiap baris sama persis, jadi baseline
/// antar baris rata seperti mushaf cetak walau satu baris
/// harakatnya lebih tinggi dari baris lain.
StrutStyle mushafStrutStyle({double fontSize = 24}) => StrutStyle(
  fontFamily: mushafFontFamily,
  fontSize: fontSize,
  height: 1.9,
  forceStrutHeight: true,
);

/// Rapikan whitespace tampilan saja (isi ayat tidak diubah):
/// spasi ganda/awal/akhir dari sumber membuat justify melar
/// tidak rata, jadi disatukan jadi satu spasi.
String mushafDisplayText(String arabic) =>
    arabic.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Angka ayat Arab-Indic untuk penanda mushaf.
String arabicIndicNumber(int number) => number
    .toString()
    .split('')
    .map((digit) => String.fromCharCode(0x0660 + int.parse(digit)))
    .join();

/// Teks satu halaman mushaf sebagai satu aliran menyambung.
/// Ketuk ayat mana pun membuka sheet ayat itu lewat recognizer
/// per span; recognizer dibuang saat widget dibuang.
class _MushafPageText extends StatefulWidget {
  const _MushafPageText({
    required this.ayahs,
    required this.onAyahTap,
    required this.ayahSpans,
  });

  final List<Ayah> ayahs;
  final ValueChanged<Ayah> onAyahTap;
  final List<InlineSpan> Function(
    Ayah ayah, {
    required TextStyle baseStyle,
    TapGestureRecognizer? recognizer,
  })
  ayahSpans;

  @override
  State<_MushafPageText> createState() => _MushafPageTextState();
}

class _MushafPageTextState extends State<_MushafPageText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    final spans = <InlineSpan>[];
    for (final ayah in widget.ayahs) {
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onAyahTap(ayah);
      _recognizers.add(recognizer);
      spans.addAll(
        widget.ayahSpans(
          ayah,
          baseStyle: mushafArabicTextStyle(color: scheme.onSurface),
          recognizer: recognizer,
        ),
      );
      spans.add(
        TextSpan(
          text: '﴿${arabicIndicNumber(ayah.number)}﴾ ',
          recognizer: recognizer,
          style: TextStyle(
            fontFamily: mushafFontFamily,
            fontSize: 19,
            height: 1.9,
            letterSpacing: 0,
            wordSpacing: 0,
            color: scheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    // Font sistem besar dibatasi untuk teks mushaf agar halaman
    // tetap rapi dan tidak overflow; halaman tetap bisa scroll.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      // Ketukan ditangani di level halaman lalu dipetakan ke
      // ayat di posisi itu: recognizer span saja kalah arena
      // gestur dari page-curl, ketuk ayat jadi tidak membuka
      // sheet. Geser halaman tetap milik page-curl.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          final paragraph = _findParagraph(box);
          if (paragraph == null) {
            widget.onAyahTap(widget.ayahs.first);
            return;
          }
          final local = paragraph.globalToLocal(details.globalPosition);
          final position = paragraph.getPositionForOffset(local);
          final span = paragraph.text.getSpanForPosition(position);
          if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
            (span.recognizer! as TapGestureRecognizer).onTap?.call();
          } else {
            widget.onAyahTap(widget.ayahs.first);
          }
        },
        child: Text.rich(
          TextSpan(children: spans),
          key: const ValueKey('mushaf-page-text'),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.justify,
          textScaler: scaler,
          strutStyle: mushafStrutStyle(),
          style: mushafArabicTextStyle(color: scheme.onSurface),
        ),
      ),
    );
  }

  RenderParagraph? _findParagraph(RenderObject root) {
    RenderParagraph? found;
    void visit(RenderObject node) {
      if (found != null) return;
      if (node is RenderParagraph) {
        found = node;
        return;
      }
      node.visitChildren(visit);
    }

    visit(root);
    return found;
  }
}

/// Legenda warna tajwid, satu baris geser horizontal di atas
/// reader saat Mode tajwid aktif.
class _TajwidLegend extends StatelessWidget {
  const _TajwidLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: tajwidLegend.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final (label, code) = tajwidLegend[index];
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: tajwidRuleColor(code, theme.brightness),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(label, style: theme.textTheme.labelMedium),
            ],
          );
        },
      ),
    );
  }
}
