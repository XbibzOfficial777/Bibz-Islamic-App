part of '../main.dart';

/// State tombol audio satu ayat, diturunkan dari state pemutar.
/// Dipisah sebagai fungsi murni agar bisa diuji tanpa pemutar.
enum AyahAudioButtonState { play, loading, pause, resume }

AyahAudioButtonState ayahAudioButtonState({
  required String? currentId,
  required bool playing,
  required bool loading,
  required String ayahKey,
}) {
  if (currentId != ayahKey) return AyahAudioButtonState.play;
  if (loading) return AyahAudioButtonState.loading;
  return playing ? AyahAudioButtonState.pause : AyahAudioButtonState.resume;
}

class AudioController extends ChangeNotifier {
  AudioController() {
    _player.playerStateStream.listen((state) {
      _playing = state.playing;
      _processingState = state.processingState;
      if (state.processingState == ProcessingState.completed) {
        // Selesai: tombol ayat itu kembali ke "Putar audio".
        currentId = null;
        currentSource = null;
        _playing = false;
      }
      notifyListeners();
    });
  }

  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  bool _loading = false;
  ProcessingState _processingState = ProcessingState.idle;

  /// Identitas yang sedang diputar (mis. kunci ayat "3:1"), agar
  /// hanya tombol ayat itu yang berubah jadi Jeda/Lanjutkan.
  String? currentId;
  String? currentSource;
  String? lastError;

  bool get playing => _playing;
  bool get loading => _loading;
  ProcessingState get processingState => _processingState;

  Future<void> playUrl(String url, {String? id}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') {
      throw const FormatException('Sumber audio tidak aman atau tidak valid');
    }
    if (_loading) return;
    _loading = true;
    try {
      lastError = null;
      currentSource = url;
      currentId = id;
      // Beri tahu UI sekarang juga: tombol langsung berubah,
      // tidak menunggu pemutaran selesai.
      notifyListeners();
      await _player.stop();
      await _player.setUrl(url);
      _playWithoutBlocking();
    } catch (error) {
      lastError = error.toString();
      currentId = null;
      currentSource = null;
      notifyListeners();
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> playFile(File file, {String? id}) async {
    if (!await file.exists()) {
      throw const FileSystemException('File audio offline tidak ditemukan');
    }
    if (_loading) return;
    _loading = true;
    try {
      lastError = null;
      currentSource = file.path;
      currentId = id;
      notifyListeners();
      await _player.stop();
      await _player.setFilePath(file.path);
      _playWithoutBlocking();
    } catch (error) {
      lastError = error.toString();
      currentId = null;
      currentSource = null;
      notifyListeners();
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Future play() just_audio baru selesai saat pemutaran berakhir
  /// atau dijeda; menunggunya membuat tombol stuck di "Putar audio"
  /// selama audio berbunyi. State nyata datang dari
  /// playerStateStream.
  void _playWithoutBlocking() {
    unawaited(
      _player.play().catchError((Object error) {
        lastError = error.toString();
        currentId = null;
        currentSource = null;
        notifyListeners();
      }),
    );
  }

  Future<void> resume() async {
    _playWithoutBlocking();
  }

  Future<void> pause() => _player.pause();

  Future<void> stop() async {
    currentId = null;
    currentSource = null;
    await _player.stop();
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    await _player.dispose();
    super.dispose();
  }
}
