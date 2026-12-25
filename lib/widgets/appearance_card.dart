part of '../main.dart';

class AppearanceSettingsCard extends StatelessWidget {
  const AppearanceSettingsCard({
    super.key,
    required this.appearance,
    required this.onChanged,
  });
  final QuranXAppearance appearance;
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
        DropdownButtonFormField<T>(
          initialValue: initialValue,
          isExpanded: true,
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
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
          Text(
            'Ukuran teks: ${(appearance.textScale * 100).round()}%',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          Slider(
            value: appearance.textScale,
            min: 0.85,
            max: 1.45,
            divisions: 12,
            label: '${(appearance.textScale * 100).round()}%',
            onChanged: (value) =>
                onChanged(appearance.copyWith(textScale: value)),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tema musiman otomatis'),
            subtitle: const Text(
              'Jumat, Ramadan, Idul Fitri, Idul Adha, dan Natal bersalju',
            ),
            value: appearance.seasonalThemeEnabled,
            onChanged: (value) =>
                onChanged(appearance.copyWith(seasonalThemeEnabled: value)),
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
                DropdownMenuItem(
                  value: 'eid_fitr',
                  child: Text('Idul Fitri'),
                ),
                DropdownMenuItem(
                  value: 'eid_adha',
                  child: Text('Idul Adha'),
                ),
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
