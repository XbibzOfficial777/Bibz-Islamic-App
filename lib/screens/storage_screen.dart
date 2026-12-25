part of '../main.dart';

/// Pengaturan > Penyimpanan: ringkasan total, cache management, dan
/// media management (Quran offline, audio surah, nada adzan) dengan
/// batch delete.
class StorageScreen extends StatefulWidget {
  const StorageScreen({
    super.key,
    required this.repository,
    required this.downloads,
  });
  final QuranRepository repository;
  final BackgroundDownloadCoordinator downloads;

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  late final StorageManager manager = StorageManager(
    repository: widget.repository,
    downloads: widget.downloads,
  );
  StorageReport? report;
  bool busy = false;
  StorageKind? filter;
  bool sortBySize = true;
  final Set<String> selected = <String>{};
  bool get selecting => selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await manager.scan();
    if (mounted) setState(() => report = result);
  }

  List<StorageEntry> get _visibleMedia {
    final items = (report?.media ?? const <StorageEntry>[])
        .where((e) => filter == null || e.kind == filter)
        .toList();
    if (sortBySize) {
      items.sort((a, b) => b.bytes.compareTo(a.bytes));
    } else {
      items.sort((a, b) => a.label.compareTo(b.label));
    }
    return items;
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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

  Future<void> _clearCache(StorageEntry entry) async {
    if (!await _confirm(
      'Hapus ${entry.label.toLowerCase()}?',
      '${formatBytes(entry.bytes)} akan dibebaskan. Bookmark, lokasi, '
          'pengaturan, dan unduhan tidak terpengaruh.',
    )) {
      return;
    }
    setState(() => busy = true);
    final freed = await manager.clearCache(entry.id);
    if (!mounted) return;
    setState(() => busy = false);
    _snack('Cache dihapus, ${formatBytes(freed)} dibebaskan.');
    await _load();
  }

  Future<void> _clearAllCache() async {
    final total = report?.cacheBytes ?? 0;
    if (!await _confirm(
      'Hapus semua cache?',
      '${formatBytes(total)} akan dibebaskan. Bookmark, lokasi, '
          'pengaturan, dan unduhan tidak terpengaruh.',
    )) {
      return;
    }
    setState(() => busy = true);
    final freed = await manager.clearAllCache();
    if (!mounted) return;
    setState(() => busy = false);
    _snack('Semua cache dihapus, ${formatBytes(freed)} dibebaskan.');
    await _load();
  }

  Future<void> _deleteSelected() async {
    final entries = _visibleMedia
        .where((e) => selected.contains(e.id) && !e.protected)
        .toList();
    if (entries.isEmpty) return;
    final total = entries.fold(0, (sum, e) => sum + e.bytes);
    if (!await _confirm(
      'Hapus ${entries.length} item?',
      '${formatBytes(total)} akan dibebaskan. Item yang dihapus bisa '
          'diunduh lagi nanti.',
    )) {
      return;
    }
    setState(() => busy = true);
    final freed = await manager.deleteMedia(entries);
    if (!mounted) return;
    setState(() {
      busy = false;
      selected.clear();
    });
    _snack('${entries.length} item dihapus, ${formatBytes(freed)} dibebaskan.');
    await _load();
  }

  Future<void> _deleteOne(StorageEntry entry) async {
    final extra = entry.protected ? ' Nada adzan kembali ke bawaan.' : '';
    if (!await _confirm(
      'Hapus ${entry.label}?',
      '${formatBytes(entry.bytes)} akan dibebaskan.$extra',
    )) {
      return;
    }
    setState(() => busy = true);
    final freed = await manager.deleteMediaItem(entry);
    if (!mounted) return;
    setState(() => busy = false);
    _snack('Dihapus, ${formatBytes(freed)} dibebaskan.');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = report;
    return Scaffold(
      appBar: AppBar(
        title: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            selecting ? '${selected.length} terpilih' : 'Penyimpanan',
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
                  ..addAll(
                    _visibleMedia.where((e) => !e.protected).map((e) => e.id),
                  );
              }),
            ),
            IconButton(
              tooltip: 'Hapus terpilih',
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : _deleteSelected,
            ),
          ],
        ],
      ),
      body: data == null
          ? const Center(child: WavyCircularProgress())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total terpakai ${formatBytes(data.totalBytes)}',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Media ${formatBytes(data.mediaBytes)} • '
                          'Cache ${formatBytes(data.cacheBytes)}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text('Cache', style: theme.textTheme.titleMedium),
                    ),
                    TextButton(
                      onPressed: busy || data.cacheBytes == 0
                          ? null
                          : _clearAllCache,
                      child: const Text('Hapus semua'),
                    ),
                  ],
                ),
                Card(
                  child: Column(
                    children: [
                      for (final entry in data.cache)
                        ListTile(
                          leading: const Icon(Icons.cached_outlined),
                          title: Text(entry.label),
                          subtitle: entry.detail == null
                              ? null
                              : Text(entry.detail!),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(formatBytes(entry.bytes)),
                              IconButton(
                                tooltip: 'Hapus ${entry.label}',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: busy || entry.bytes == 0
                                    ? null
                                    : () => _clearCache(entry),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Media terunduh',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    PopupMenuButton<bool>(
                      tooltip: 'Urutkan',
                      initialValue: sortBySize,
                      offset: const Offset(0, 8),
                      popUpAnimationStyle: const AnimationStyle(
                        duration: Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        reverseDuration: Duration(milliseconds: 200),
                        reverseCurve: Curves.easeInCubic,
                      ),
                      onSelected: (value) => setState(() => sortBySize = value),
                      itemBuilder: (context) => [
                        CheckedPopupMenuItem(
                          value: true,
                          checked: sortBySize,
                          child: const Text('Terbesar dulu'),
                        ),
                        CheckedPopupMenuItem(
                          value: false,
                          checked: !sortBySize,
                          child: const Text('Nama'),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.sort),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, kind) in <(String, StorageKind?)>[
                      ('Semua', null),
                      ('Quran', StorageKind.quran),
                      ('Audio', StorageKind.audio),
                      ('Adzan', StorageKind.adhan),
                    ])
                      FilterChip(
                        label: Text(label),
                        selected: filter == kind,
                        onSelected: (_) => setState(() {
                          filter = kind;
                          selected.clear();
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_visibleMedia.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Belum ada media terunduh.'),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (final entry in _visibleMedia)
                          ListTile(
                            leading: selecting
                                ? Checkbox(
                                    value: selected.contains(entry.id),
                                    onChanged: entry.protected
                                        ? null
                                        : (value) => setState(() {
                                            value == true
                                                ? selected.add(entry.id)
                                                : selected.remove(entry.id);
                                          }),
                                  )
                                : Icon(switch (entry.kind) {
                                    StorageKind.quran =>
                                      Icons.menu_book_outlined,
                                    StorageKind.audio =>
                                      Icons.headphones_outlined,
                                    StorageKind.adhan =>
                                      Icons.notifications_outlined,
                                    StorageKind.cache => Icons.cached_outlined,
                                  }),
                            title: Text(entry.label),
                            subtitle: Text(
                              '${entry.detail ?? ''} • ${formatBytes(entry.bytes)}',
                            ),
                            trailing: selecting
                                ? null
                                : IconButton(
                                    tooltip: 'Hapus ${entry.label}',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: busy
                                        ? null
                                        : () => _deleteOne(entry),
                                  ),
                            onTap: selecting
                                ? (entry.protected
                                      ? null
                                      : () => setState(() {
                                          selected.contains(entry.id)
                                              ? selected.remove(entry.id)
                                              : selected.add(entry.id);
                                        }))
                                : null,
                            onLongPress: entry.protected
                                ? null
                                : () => setState(() => selected.add(entry.id)),
                          ),
                      ],
                    ),
                  ),
                if (!selecting && _visibleMedia.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Tekan lama item untuk memilih banyak sekaligus.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
