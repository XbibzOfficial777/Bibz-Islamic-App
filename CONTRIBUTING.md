# Kontribusi ke QuranX

Terima kasih sudah mau berkontribusi. Dokumen ini menjelaskan cara
melaporkan bug, mengusulkan fitur, dan mengirim perubahan kode.

## Melaporkan bug

Gunakan template **Bug report** di
[Issues](https://github.com/XbibzOfficial777/QuranX/issues/new/choose).
Sertakan versi QuranX, model HP dan versi Android, langkah
mereproduksi, hasil yang diharapkan, dan hasil yang terjadi.
Screenshot atau rekaman layar sangat membantu untuk masalah tampilan.

## Mengusulkan fitur

Gunakan template **Feature request**, atau mulai diskusi di
[Discussions](https://github.com/XbibzOfficial777/QuranX/discussions)
bila usulannya masih perlu dibahas.

## Mengirim perubahan kode

1. Fork repo ini dan buat branch dari `main`.
2. Lakukan perubahan dengan cakupan sekecil mungkin.
3. Pastikan format, analisis, dan test lolos:

   ```bash
   dart format lib test
   flutter analyze
   flutter test
   ```

4. Tambahkan atau sesuaikan test untuk perilaku yang diubah.
5. Buka pull request dengan template yang tersedia; jelaskan apa yang
   diubah, kenapa, dan bagaimana memverifikasinya.

## Pedoman kode

- Antarmuka Bahasa Indonesia yang jelas dan fungsional; hindari teks
  dekoratif yang tidak memberi informasi.
- Animasi halus dan ringan: transform dan opacity saja, tanpa blur
  realtime, berhenti saat tidak terlihat.
- Lokasi ditentukan dari koordinat, bukan pencocokan nama tempat.
- Jangan mengubah berkas aset yang disediakan pemilik proyek.
- Jangan commit secret, keystore, atau token apa pun.

## Lisensi kontribusi

Kontribusi yang dikirim tunduk pada [lisensi MIT](LICENSE) proyek ini.
