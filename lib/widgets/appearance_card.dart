part of '../main.dart';

class AppearanceSettingsCard extends StatelessWidget {
  const AppearanceSettingsCard({
    super.key,
    required this.appearance,
    required this.onChanged,
    this.todaySeasonal = SeasonalState.none,
  });
  final QuranXAppearance appearance;

  /// Tema hari ini/musim ini untuk label toggle nonaktifkan.
  final SeasonalState todaySeasonal;
  final Future<void> Function(QuranXAppearance) onChanged;

  /// Label selalu di atas field dengan jarak tetap; label melayang di
  /// dalam field bertumpuk dengan nilai dropdown pada tema filled.
  Widget _labeledDropdown<T>(
    BuildContext context, {
    required String label,
    required T initialValue,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        _OptionPicker<T>(
          value: initialValue,
          items: items,
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tampilan & bacaan',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          _labeledDropdown<AppThemePreference>(
            context,
            label: 'Tema',
            initialValue: appearance.themePreference,
            items: const [
              DropdownMenuItem(
                value: AppThemePreference.system,
                child: Text('Sistem'),
              ),
              DropdownMenuItem(
                value: AppThemePreference.light,
                child: Text('Terang'),
              ),
              DropdownMenuItem(
                value: AppThemePreference.dark,
                child: Text('Gelap'),
              ),
            ],
            onChanged: (value) {
              if (value != null) {
                onChanged(appearance.copyWith(themePreference: value));
              }
            },
          ),
          const SizedBox(height: 16),
          _labeledDropdown<String>(
            context,
            label: 'Warna aksen',
            initialValue: appearance.colorPreset,
            items: const [
              DropdownMenuItem(
                value: 'dynamic',
                child: Text('Material You (wallpaper)'),
              ),
              DropdownMenuItem(value: 'emerald', child: Text('Emerald')),
              DropdownMenuItem(value: 'navy', child: Text('Navy')),
              DropdownMenuItem(value: 'amber', child: Text('Amber')),
              DropdownMenuItem(value: 'rose', child: Text('Rose')),
            ],
            onChanged: (value) {
              if (value != null) {
                onChanged(appearance.copyWith(colorPreset: value));
              }
            },
          ),
          const SizedBox(height: 16),
          _labeledDropdown<String>(
            context,
            label: 'Font antarmuka',
            initialValue: appearance.fontFamily,
            items: const [
              DropdownMenuItem(value: 'system', child: Text('System Sans')),
              DropdownMenuItem(value: 'serif', child: Text('Serif')),
              DropdownMenuItem(value: 'mono', child: Text('Monospace')),
            ],
            onChanged: (value) {
              if (value != null) {
                onChanged(appearance.copyWith(fontFamily: value));
              }
            },
          ),
          const SizedBox(height: 16),
          // Slider lokal: geseran hanya mengubah label di kartu
          // ini; app dibangun ulang sekali saat geseran selesai,
          // bukan tiap tick (sebelumnya tiap tick menyimpan 9
          // preferensi + rebuild tema dan semua tab).
          _TextScaleSlider(
            value: appearance.textScale,
            onChanged: (value) =>
                onChanged(appearance.copyWith(textScale: value)),
          ),
          // Toggle persis konsep user: label menyebut tema yang
          // sedang aktif hari ini/musim ini. Switch menyala =
          // tema dinonaktifkan (tampilan biasa); matikan switch
          // untuk menghidupkan lagi secara realtime.
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(todaySeasonal.disableLabel),
            subtitle: Text(
              appearance.seasonalThemeEnabled
                  ? 'Tema ${todaySeasonal.label} sedang aktif'
                  : 'Tema dimatikan, tampilan biasa',
            ),
            value: !appearance.seasonalThemeEnabled,
            onChanged: (disabled) =>
                onChanged(appearance.copyWith(seasonalThemeEnabled: !disabled)),
          ),
          if (appearance.seasonalThemeEnabled) ...[
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              context,
              label: 'Pratinjau tema musiman',
              initialValue: appearance.seasonalPreview,
              items: const [
                DropdownMenuItem(
                  value: 'auto',
                  child: Text('Otomatis (realtime)'),
                ),
                DropdownMenuItem(value: 'friday', child: Text('Jumat')),
                DropdownMenuItem(value: 'ramadan', child: Text('Ramadan')),
                DropdownMenuItem(value: 'eid_fitr', child: Text('Idul Fitri')),
                DropdownMenuItem(value: 'eid_adha', child: Text('Idul Adha')),
                DropdownMenuItem(
                  value: 'christmas',
                  child: Text('Natal (salju)'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  onChanged(appearance.copyWith(seasonalPreview: value));
                }
              },
            ),
            const SizedBox(height: 8),
          ],
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tampilkan transliterasi'),
            value: appearance.showTransliteration,
            onChanged: (value) =>
                onChanged(appearance.copyWith(showTransliteration: value)),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tampilkan terjemahan'),
            value: appearance.showTranslation,
            onChanged: (value) =>
                onChanged(appearance.copyWith(showTranslation: value)),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode tajwid'),
            value: appearance.tajwidMode,
            onChanged: (value) =>
                onChanged(appearance.copyWith(tajwidMode: value)),
          ),
        ],
      ),
    ),
  );
}

/// Slider ukuran teks dengan state lokal selama digeser.
class _TextScaleSlider extends StatefulWidget {
  const _TextScaleSlider({required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_TextScaleSlider> createState() => _TextScaleSliderState();
}

class _TextScaleSliderState extends State<_TextScaleSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final value = _dragging ?? widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ukuran teks: ${(value * 100).round()}%',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Slider(
          value: value,
          min: 0.85,
          max: 1.45,
          divisions: 12,
          label: '${(value * 100).round()}%',
          onChanged: (next) => setState(() => _dragging = next),
          onChangeEnd: (next) {
            setState(() => _dragging = null);
            widget.onChanged(next);
          },
        ),
      ],
    );
  }
}

/// Pemilih opsi gaya Material 3 dengan animasi buka/tutup yang
/// terasa nyata: menu memudar + membesar + bergeser dari field,
/// item masuk bertingkat ringan, chevron berputar. MenuAnchor
/// bawaan animasinya nyaris tidak terasa, jadi transisinya
/// custom lewat OverlayEntry + AnimationController, tetap
/// ringan (opacity/transform saja) dan hormati reduce-motion.
/// Mengganti DropdownButtonFormField yang menunya kotak lebar
/// penuh dengan gaya berbeda dari field-nya dan muncul kaku.
class _OptionPicker<T> extends StatefulWidget {
  const _OptionPicker({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  State<_OptionPicker<T>> createState() => _OptionPickerState<T>();
}

class _OptionPickerState<T> extends State<_OptionPicker<T>>
    with SingleTickerProviderStateMixin {
  final _fieldKey = GlobalKey();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 200),
  );
  OverlayEntry? _entry;
  bool _open = false;

  @override
  void dispose() {
    _entry?.remove();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggle() => _open ? _close() : _show();

  Future<void> _close() async {
    if (!_open) return;
    setState(() => _open = false);
    await _controller.reverse();
    _entry?.remove();
    _entry = null;
  }

  void _show() {
    final box = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context);
    final fieldTopLeft = box.localToGlobal(Offset.zero);
    final fieldSize = box.size;
    final screen = MediaQuery.sizeOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _controller.duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 280);
    _controller.reverseDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    // Menu di bawah field; bila ruang bawah sempit, membuka ke atas.
    final menuHeight = widget.items.length * 52.0 + 16;
    final below = fieldTopLeft.dy + fieldSize.height + 6;
    final opensUp = below + menuHeight > screen.height - 16;
    final top = opensUp ? fieldTopLeft.dy - menuHeight - 6 : below;
    setState(() => _open = true);
    _entry = OverlayEntry(
      builder: (context) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final curved = CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
            Positioned(
              left: fieldTopLeft.dx,
              top: top,
              width: fieldSize.width,
              child: AnimatedBuilder(
                animation: curved,
                builder: (context, child) {
                  final t = curved.value;
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (opensUp ? 10 : -10) * (1 - t)),
                      child: Transform.scale(
                        scale: 0.92 + 0.08 * t,
                        alignment: opensUp
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Material(
                  color: scheme.surfaceContainer,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < widget.items.length; i++)
                          _menuItem(context, widget.items[i], i),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_entry!);
    _controller.forward(from: 0);
  }

  Widget _menuItem(
    BuildContext context,
    DropdownMenuItem<T> item,
    int index,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final selected = item.value == widget.value;
    // Item masuk bertingkat: jeda kecil per item, tetap ringan.
    final start = (index * 0.07).clamp(0.0, 0.5);
    final animation = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Opacity(
        opacity: animation.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - animation.value)),
          child: child,
        ),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        tileColor: selected ? scheme.secondaryContainer : null,
        leading: selected
            ? Icon(Icons.check, color: scheme.primary)
            : const SizedBox(width: 24),
        title: DefaultTextStyle(
          style: Theme.of(context).textTheme.bodyLarge!.copyWith(
            color: selected
                ? scheme.onSecondaryContainer
                : scheme.onSurface,
          ),
          child: item.child,
        ),
        onTap: () async {
          await _close();
          widget.onChanged(item.value);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.items.firstWhere(
      (item) => item.value == widget.value,
      orElse: () => widget.items.first,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return InkWell(
      key: _fieldKey,
      borderRadius: BorderRadius.circular(28),
      onTap: _toggle,
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(
            alpha: _open ? 0.85 : 0.55,
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: _open ? scheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: DefaultTextStyle(
                style: theme.textTheme.bodyLarge!,
                child: selected.child,
              ),
            ),
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: Icon(
                Icons.expand_more,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
