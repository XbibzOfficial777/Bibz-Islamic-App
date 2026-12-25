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

/// Pemilih opsi gaya Material 3: field pill membulat dan menu
/// terbukanya satu gaya (membulat, warna permukaan selaras),
/// membuka dengan animasi bawaan MenuAnchor, chevron berputar
/// halus, pilihan terpilih ter-highlight + centang. Mengganti
/// DropdownButtonFormField yang menunya kotak lebar penuh dengan
/// gaya berbeda dari field-nya dan muncul kaku.
class _OptionPicker<T> extends StatelessWidget {
  const _OptionPicker({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = items.firstWhere(
      (item) => item.value == value,
      orElse: () => items.first,
    );
    return LayoutBuilder(
      builder: (context, constraints) => MenuAnchor(
        style: MenuStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          ),
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
          elevation: const WidgetStatePropertyAll(3),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
        ),
        alignmentOffset: const Offset(0, 6),
        builder: (context, controller, child) {
          final open = controller.isOpen;
          return InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () => open ? controller.close() : controller.open(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(
                  alpha: open ? 0.85 : 0.55,
                ),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: open ? scheme.primary : Colors.transparent,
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
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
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
        },
        menuChildren: [
          for (final item in items)
            MenuItemButton(
              onPressed: () => onChanged(item.value),
              leadingIcon: item.value == value
                  ? Icon(Icons.check, color: scheme.primary)
                  : const SizedBox(width: 24),
              style: ButtonStyle(
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                backgroundColor: item.value == value
                    ? WidgetStatePropertyAll(scheme.secondaryContainer)
                    : null,
                foregroundColor: WidgetStatePropertyAll(
                  item.value == value
                      ? scheme.onSecondaryContainer
                      : scheme.onSurface,
                ),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              child: SizedBox(
                // Lebar menu mengikuti lebar field, bukan kotak
                // selebar layar dengan gaya sendiri.
                width: (constraints.maxWidth - 88).clamp(120, 640),
                child: item.child,
              ),
            ),
        ],
      ),
    );
  }
}
