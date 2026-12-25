part of '../main.dart';

const donateUrl = 'https://sociabuzz.com/xbibzofficial/donate';
const developerBrand = 'Xbibz Official Technology ID';
const githubUsername = 'XbibzOfficial777';

class GithubProfile {
  const GithubProfile({
    required this.login,
    required this.name,
    required this.bio,
    required this.avatarUrl,
    required this.htmlUrl,
    required this.followers,
    required this.following,
    required this.publicRepos,
  });

  final String login;
  final String name;
  final String bio;
  final String avatarUrl;
  final String htmlUrl;
  final int followers;
  final int following;
  final int publicRepos;

  factory GithubProfile.fromJson(Map<String, dynamic> json) => GithubProfile(
    login: json['login'] as String? ?? githubUsername,
    name: json['name'] as String? ?? githubUsername,
    bio: json['bio'] as String? ?? '',
    avatarUrl: json['avatar_url'] as String? ?? '',
    htmlUrl:
        json['html_url'] as String? ?? 'https://github.com/$githubUsername',
    followers: (json['followers'] as num?)?.toInt() ?? 0,
    following: (json['following'] as num?)?.toInt() ?? 0,
    publicRepos: (json['public_repos'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'login': login,
    'name': name,
    'bio': bio,
    'avatar_url': avatarUrl,
    'html_url': htmlUrl,
    'followers': followers,
    'following': following,
    'public_repos': publicRepos,
  };
}

/// Profil GitHub publik real-time dengan cache ETag + TTL 15 menit:
/// sinkron saat online, tetap tampil dari cache saat offline, ringan.
class GithubProfileService {
  GithubProfileService(this.preferences, {http.Client? client})
    : _client = client ?? http.Client();

  final SharedPreferences preferences;
  final http.Client _client;

  static const _cacheKey = 'github_profile_cache_v1';
  static const _etagKey = 'github_profile_etag_v1';
  static const _fetchedAtKey = 'github_profile_fetched_at_v1';
  static const _ttl = Duration(minutes: 15);

  GithubProfile? cached() {
    final raw = preferences.getString(_cacheKey);
    if (raw == null) return null;
    try {
      return GithubProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<GithubProfile?> fetch({bool force = false}) async {
    final fetchedAt = preferences.getInt(_fetchedAtKey) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - fetchedAt;
    if (!force && age < _ttl.inMilliseconds && cached() != null) {
      return cached();
    }
    try {
      final etag = preferences.getString(_etagKey);
      final response = await _client
          .get(
            Uri.parse('https://api.github.com/users/$githubUsername'),
            headers: {
              'accept': 'application/vnd.github+json',
              if (etag != null && etag.isNotEmpty) 'if-none-match': etag,
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 304) {
        await preferences.setInt(
          _fetchedAtKey,
          DateTime.now().millisecondsSinceEpoch,
        );
        return cached();
      }
      if (response.statusCode != 200) return cached();
      final profile = GithubProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map),
      );
      await preferences.setString(_cacheKey, jsonEncode(profile.toJson()));
      final newEtag = response.headers['etag'];
      if (newEtag != null) await preferences.setString(_etagKey, newEtag);
      await preferences.setInt(
        _fetchedAtKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      return profile;
    } catch (_) {
      return cached();
    }
  }
}

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.repository});

  final QuranRepository repository;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  late final GithubProfileService service;
  GithubProfile? profile;
  bool loading = true;
  bool checkingUpdate = false;

  /// Cek update manual: selalu memberi jawaban (ada update /
  /// sudah terbaru / gagal + alasannya), tidak diam seperti
  /// trigger otomatis versi lama.
  Future<void> _checkUpdateManually() async {
    if (checkingUpdate) return;
    setState(() => checkingUpdate = true);
    final preferences = widget.repository.store.preferences;
    final checker = UpdateChecker(preferences: preferences);
    try {
      final update = await checker.check(force: true);
      if (!mounted) return;
      if (update != null) {
        checker.markOffered(update.version);
        final result = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (context) =>
              _UpdateSheet(update: update, preferences: preferences),
        );
        if (result == 'later') await checker.snooze(update.version);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              checker.lastDiagnostic ??
                  'Sudah versi terbaru ($appVersion).',
            ),
          ),
        );
      }
    } finally {
      checker.dispose();
      if (mounted) setState(() => checkingUpdate = false);
    }
  }

  @override
  void initState() {
    super.initState();
    service = GithubProfileService(widget.repository.store.preferences);
    profile = service.cached();
    _refresh();
  }

  Future<void> _refresh() async {
    final fresh = await service.fetch();
    if (!mounted) return;
    setState(() {
      profile = fresh ?? profile;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Tentang')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const _MosqueBanner(),
              const SizedBox(height: 20),
              Text('QuranX', style: Theme.of(context).textTheme.headlineMedium),
              Text(
                'Versi $appVersion • dikembangkan oleh $developerBrand',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final narrow = constraints.maxWidth < 360;
                      final avatar = CircleAvatar(
                        radius: 36,
                        backgroundColor: scheme.primaryContainer,
                        backgroundImage:
                            value != null && value.avatarUrl.isNotEmpty
                            ? ResizeImage(
                                NetworkImage(value.avatarUrl),
                                width: 160,
                              )
                            : null,
                        child: value == null || value.avatarUrl.isEmpty
                            ? const Icon(Icons.person_outline, size: 36)
                            : null,
                      );
                      final details = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value?.name ?? githubUsername,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            '@${value?.login ?? githubUsername} • GitHub',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                          if (value != null && value.bio.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(value.bio),
                          ],
                          const SizedBox(height: 12),
                          if (value != null)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Chip(
                                  avatar: const Icon(
                                    Icons.people_outline,
                                    size: 18,
                                  ),
                                  label: Text('${value.followers} pengikut'),
                                ),
                                Chip(
                                  avatar: const Icon(
                                    Icons.person_add_alt_outlined,
                                    size: 18,
                                  ),
                                  label: Text('${value.following} mengikuti'),
                                ),
                                Chip(
                                  avatar: const Icon(
                                    Icons.folder_outlined,
                                    size: 18,
                                  ),
                                  label: Text('${value.publicRepos} repo'),
                                ),
                              ],
                            )
                          else if (loading)
                            const WavyLinearProgress()
                          else
                            const Text(
                              'Profil GitHub belum dapat dimuat. '
                              'Periksa koneksi lalu tarik untuk memuat ulang.',
                            ),
                        ],
                      );
                      if (narrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            avatar,
                            const SizedBox(height: 12),
                            details,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          avatar,
                          const SizedBox(width: 16),
                          Expanded(child: details),
                        ],
                      );
                    },
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DonateScreen()),
                ),
                icon: const Icon(Icons.volunteer_activism_outlined),
                label: const Text('Donasi via Sociabuzz'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: checkingUpdate ? null : _checkUpdateManually,
                icon: const Icon(Icons.system_update_outlined),
                label: Text(
                  checkingUpdate ? 'Mengecek update…' : 'Cek update',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(
                    value?.htmlUrl ?? 'https://github.com/$githubUsername',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.code_outlined),
                label: const Text('Profil GitHub developer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Donate Sociabuzz di WebView in-app (bukan browser eksternal).
/// Redirect http(s) diikuti di dalam WebView; deep link pembayaran
/// (dana://, intent://, e-wallet/bank) diteruskan ke aplikasi tujuan.
class DonateScreen extends StatefulWidget {
  const DonateScreen({super.key});

  @override
  State<DonateScreen> createState() => _DonateScreenState();
}

class _DonateScreenState extends State<DonateScreen> {
  late final WebViewController controller;
  int progress = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted) setState(() => progress = value);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => loading = true);
          },
          onPageFinished: (_) {
            if (mounted) {
              setState(() {
                loading = false;
                progress = 100;
              });
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => loading = false);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Halaman donasi gagal dimuat. Periksa koneksi lalu '
                    'ketuk muat ulang.',
                  ),
                ),
              );
            }
          },
          onNavigationRequest: (request) async {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme == 'http' || uri.scheme == 'https') {
              return NavigationDecision.navigate;
            }
            // Deep link pembayaran: dana://, ovo://, gopay://,
            // intent://, market://, tel:, mailto:, dsb.
            var target = uri;
            if (uri.scheme == 'intent') {
              final fallback = uri.queryParameters['S.browser_fallback_url'];
              if (fallback != null) {
                target = Uri.parse(fallback);
              }
            }
            final launched = await launchUrl(
              target,
              mode: LaunchMode.externalApplication,
            );
            if (!launched && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Aplikasi pembayaran tidak terpasang di perangkat '
                    'ini. Pilih metode pembayaran lain di halaman donasi.',
                  ),
                ),
              );
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(donateUrl));
  }

  Future<void> _handleBack() async {
    if (await controller.canGoBack()) {
      await controller.goBack();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBack());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Donasi'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _handleBack,
          ),
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              icon: const Icon(Icons.refresh),
              onPressed: () => controller.reload(),
            ),
          ],
          bottom: loading
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(12),
                  child: WavyLinearProgress(
                    value: progress == 0 ? null : progress / 100,
                  ),
                )
              : null,
        ),
        body: WebViewWidget(controller: controller),
      ),
    );
  }
}
