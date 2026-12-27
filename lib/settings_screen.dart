import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kGithubRepo = 'mz2005-cmd/ZIVO-tv';
const String kLatestReleaseApi = 'https://api.github.com/repos/$kGithubRepo/releases/latest';
const String kPortalUrl = 'https://mz2005-cmd.github.io/ZIVO-tv/upgrade.html';

// SharedPreferences keys for Apollo-style settings
const String kPrefAppLang = 'zivo_app_lang';
const String kPrefSaveLogin = 'zivo_save_login';
const String kPrefAnimations = 'zivo_animations';
const String kPrefTimeZone = 'zivo_timezone';
const String kPrefHiddenCategories = 'zivo_hidden_categories';
const String kPrefDefaultHome = 'zivo_default_home';
const String kPrefAutostartLive = 'zivo_autostart_live';
const String kPrefDefaultSub = 'zivo_default_sub';
const String kPrefSubSize = 'zivo_sub_size';
const String kPrefDefaultAudio = 'zivo_default_audio';
const String kPrefUseAudioFilter = 'zivo_use_audio_filter';

class ZivoSettingsScreen extends StatefulWidget {
  final bool useHardwareDecoding;
  final String viewMode;
  final int hiddenChannelsCount;
  final int favoritesCount;
  final int playlistsCount;
  final String userEmail;
  final bool isProAccount;
  final bool paywallEnabled;
  final Future<void> Function(bool) onDecoderChanged;
  final Future<void> Function(String) onViewModeChanged;
  final Future<void> Function() onRestoreHiddenChannels;
  final Future<void> Function() onClearCache;
  final Future<void> Function() onClearSearchHistory;
  final Future<void> Function() onClearAllUserData;
  final Future<void> Function() onLogout;
  final VoidCallback onOpenLogin;
  final VoidCallback onSettingsChanged;

  const ZivoSettingsScreen({
    super.key,
    required this.useHardwareDecoding,
    required this.viewMode,
    required this.hiddenChannelsCount,
    required this.favoritesCount,
    required this.playlistsCount,
    required this.userEmail,
    required this.isProAccount,
    required this.paywallEnabled,
    required this.onDecoderChanged,
    required this.onViewModeChanged,
    required this.onRestoreHiddenChannels,
    required this.onClearCache,
    required this.onClearSearchHistory,
    required this.onClearAllUserData,
    required this.onLogout,
    required this.onOpenLogin,
    required this.onSettingsChanged,
  });

  @override
  State<ZivoSettingsScreen> createState() => _ZivoSettingsScreenState();
}

class _ZivoSettingsScreenState extends State<ZivoSettingsScreen> {
  // Active left-menu selection
  String _selectedMenu = 'update';

  // Persisted settings
  String _appLanguage = 'System default';
  bool _saveLogin = true;
  bool _appAnimations = true;
  String _timeZone = 'EST (GMT-05:00)';
  Set<String> _hiddenCategories = {};
  String _defaultHome = 'All';
  late bool _hwDecoding;
  late String _viewMode;
  bool _autostartLive = false;
  String _defaultSubtitles = 'None';
  double _subtitleSize = 24;
  String _defaultAudio = 'English';
  bool _useAudioFilter = false;

  // Updater state
  String _currentVersion = '2.0.0';
  int _currentBuild = 1;
  String _currentApkSizeText = 'Checking...';
  bool _checkingUpdate = false;
  bool _updateAvailable = false;
  String? _latestTag;
  String? _latestApkUrl;
  String? _latestApkSizeText;
  String? _updateStatusMsg;
  bool _downloadingUpdate = false;
  double _downloadProgress = 0.0;
  String _downloadProgressLabel = '';

  // Speed test state
  bool _runningSpeedTest = false;
  String _speedMbps = '--';
  String _pingMs = '--';
  String _speedStatus = 'Press Run Speed Test to check your TV connection.';

  // Action feedback
  String? _actionMessage;

  static const List<String> _allLiveCategories = [
    'Kids',
    'Movies',
    'Sports',
    'News',
    'Music',
    'Entertainment',
  ];

  @override
  void initState() {
    super.initState();
    _hwDecoding = widget.useHardwareDecoding;
    _viewMode = widget.viewMode;
    _loadSettingsAndVersion();
  }

  Future<void> _loadSettingsAndVersion() async {
    final prefs = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _currentVersion = info.version;
      _currentBuild = int.tryParse(info.buildNumber) ?? 1;
      _appLanguage = prefs.getString(kPrefAppLang) ?? 'System default';
      _saveLogin = prefs.getBool(kPrefSaveLogin) ?? true;
      _appAnimations = prefs.getBool(kPrefAnimations) ?? true;
      _timeZone = prefs.getString(kPrefTimeZone) ?? 'EST (GMT-05:00)';
      _hiddenCategories = (prefs.getStringList(kPrefHiddenCategories) ?? []).toSet();
      _defaultHome = prefs.getString(kPrefDefaultHome) ?? 'All';
      _autostartLive = prefs.getBool(kPrefAutostartLive) ?? false;
      _defaultSubtitles = prefs.getString(kPrefDefaultSub) ?? 'None';
      _subtitleSize = prefs.getDouble(kPrefSubSize) ?? 24;
      _defaultAudio = prefs.getString(kPrefDefaultAudio) ?? 'English';
      _useAudioFilter = prefs.getBool(kPrefUseAudioFilter) ?? false;
    });
    _checkForUpdates();
  }

  Future<void> _savePref(Future<void> Function(SharedPreferences) writer) async {
    final prefs = await SharedPreferences.getInstance();
    await writer(prefs);
    widget.onSettingsChanged();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return 'Unknown';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> _checkForUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _updateStatusMsg = 'Checking GitHub Releases for $kGithubRepo...';
    });

    try {
      // 1. Check current installed build's release size if tagged on GitHub
      final currentTagUrl = 'https://api.github.com/repos/$kGithubRepo/releases/tags/v2.0.$_currentBuild';
      final curRes = await http.get(Uri.parse(currentTagUrl)).timeout(const Duration(seconds: 10));
      if (curRes.statusCode == 200) {
        final curJson = jsonDecode(curRes.body) as Map<String, dynamic>;
        final curAssets = (curJson['assets'] as List<dynamic>? ?? []);
        for (final a in curAssets) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          if (name.endsWith('.apk')) {
            _currentApkSizeText = _formatBytes((a['size'] as num?)?.toInt() ?? 0);
            break;
          }
        }
      } else {
        _currentApkSizeText = 'Local Build #$_currentBuild';
      }

      // 2. Fetch latest release from GitHub
      final res = await http.get(Uri.parse(kLatestReleaseApi)).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('GitHub API returned HTTP ${res.statusCode}');
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] as String? ?? '').trim();
      final assets = (data['assets'] as List<dynamic>? ?? []);

      String? apkUrl;
      int apkSize = 0;
      for (final asset in assets) {
        final name = (asset['name'] as String? ?? '').toLowerCase();
        if (name.endsWith('.apk')) {
          apkUrl = asset['browser_download_url'] as String?;
          apkSize = (asset['size'] as num?)?.toInt() ?? 0;
          break;
        }
      }

      final latestBuild = int.tryParse(tagName.split('.').last) ?? 0;
      final hasNewer = latestBuild > _currentBuild && apkUrl != null;

      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _latestTag = tagName.isEmpty ? 'Unknown' : tagName;
        _latestApkUrl = apkUrl;
        _latestApkSizeText = _formatBytes(apkSize);
        _updateAvailable = hasNewer;
        _updateStatusMsg = hasNewer
            ? 'New update available! ($tagName • $_latestApkSizeText)'
            : 'ZIVO is up to date (v$_currentVersion • Build $_currentBuild).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _updateStatusMsg = 'Could not check for updates. Verify internet connection.';
      });
    }
  }

  Future<void> _downloadAndInstallUpdate() async {
    if (_latestApkUrl == null || _downloadingUpdate) return;

    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0.0;
      _downloadProgressLabel = 'Connecting...';
      _updateStatusMsg = 'Downloading $_latestTag...';
    });

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(_latestApkUrl!));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception('Download failed (HTTP ${response.statusCode})');
      }

      final totalBytes = response.contentLength ?? 0;
      final tempDir = await getTemporaryDirectory();
      final apkFile = File('${tempDir.path}/zivo_update.apk');
      final sink = apkFile.openWrite();

      int received = 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted) {
          setState(() {
            _downloadProgress = totalBytes > 0 ? received / totalBytes : 0.0;
            _downloadProgressLabel = totalBytes > 0
                ? '${_formatBytes(received)} / ${_formatBytes(totalBytes)} (${(_downloadProgress * 100).toStringAsFixed(0)}%)'
                : _formatBytes(received);
          });
        }
      }
      await sink.flush();
      await sink.close();

      if (!mounted) return;
      setState(() {
        _downloadingUpdate = false;
        _downloadProgress = 1.0;
        _updateStatusMsg = 'Download complete! Launching Android installer...';
      });

      final result = await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
      if (mounted && result.type != ResultType.done) {
        setState(() {
          _updateStatusMsg =
              'Installer prompt: ${result.message}. Ensure "Install unknown apps" is enabled for ZIVO in TV Settings.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _updateStatusMsg = 'Update download failed: $e';
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _runSpeedTest() async {
    if (_runningSpeedTest) return;
    setState(() {
      _runningSpeedTest = true;
      _speedMbps = '...';
      _pingMs = '...';
      _speedStatus = 'Measuring latency & downloading 5 MB test from Cloudflare...';
    });

    try {
      final pingWatch = Stopwatch()..start();
      await http.head(Uri.parse('https://speed.cloudflare.com/__down?bytes=1')).timeout(const Duration(seconds: 8));
      pingWatch.stop();
      final ping = pingWatch.elapsedMilliseconds;

      final dlWatch = Stopwatch()..start();
      final res = await http
          .get(Uri.parse('https://speed.cloudflare.com/__down?bytes=5000000'))
          .timeout(const Duration(seconds: 20));
      dlWatch.stop();

      final seconds = dlWatch.elapsedMilliseconds / 1000.0;
      final bits = res.bodyBytes.length * 8;
      final mbps = seconds > 0 ? (bits / seconds) / 1000000.0 : 0.0;

      if (!mounted) return;
      setState(() {
        _runningSpeedTest = false;
        _pingMs = '$ping ms';
        _speedMbps = '${mbps.toStringAsFixed(1)} Mbps';
        _speedStatus = mbps >= 25
            ? 'Excellent — Ready for 4K / UHD streams.'
            : mbps >= 10
                ? 'Good — Ready for 1080p HD streams.'
                : 'Moderate — Recommended for 720p streams.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _runningSpeedTest = false;
        _speedMbps = 'Err';
        _pingMs = 'Err';
        _speedStatus = 'Speed test failed. Check your network connection.';
      });
    }
  }

  String _currentClockText() {
    final now = DateTime.now();
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final min = now.minute.toString().padLeft(2, '0');
    final amPm = now.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $amPm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C121E),
      body: SafeArea(
        child: Column(
          children: [
            // Top Apollo-style Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 24, 12),
              decoration: const BoxDecoration(
                color: Color(0xFF0F1726),
                border: Border(bottom: BorderSide(color: Colors.white10)),
              ),
              child: Row(
                children: [
                  _ApolloButton(
                    icon: Icons.arrow_back,
                    label: 'Back',
                    compact: true,
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 16),
                  const Text(
                    'Profile & Settings',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                  const Spacer(),
                  if (_updateAvailable)
                    Container(
                      margin: const EdgeInsets.only(right: 14),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00A8E8),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        'Update $_latestTag Available',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A253A),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      _currentClockText(),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ),

            // 2-Pane Split Body (Left Menu + Right Live Detail Pane)
            Expanded(
              child: Row(
                children: [
                  // LEFT PANE
                  Container(
                    width: 340,
                    color: const Color(0xFF0E1523),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        _leftNavRow(id: 'language', icon: Icons.language, label: 'App Language', subtitle: _appLanguage),
                        _leftNavRow(id: 'save_login', icon: Icons.login, label: 'Save Log In'),
                        _leftNavRow(id: 'animations', icon: Icons.animation, label: 'App Animations'),
                        _leftNavRow(id: 'datetime', icon: Icons.schedule, label: 'Date & Time', subtitle: _timeZone),
                        _leftNavRow(id: 'account', icon: Icons.account_circle, label: 'Account'),
                        _leftNavRow(id: 'content', icon: Icons.video_library, label: 'Content Settings'),
                        _leftNavRow(id: 'player', icon: Icons.play_circle_outline, label: 'Player Settings'),
                        _leftNavRow(id: 'audio', icon: Icons.audiotrack, label: 'Audio Settings'),
                        const SizedBox(height: 10),
                        _leftActionPill(
                          id: 'update',
                          icon: Icons.system_update,
                          label: _updateAvailable ? 'App Update (New!)' : 'App Update & Version',
                          autofocus: true,
                        ),
                        _leftActionPill(id: 'portal', icon: Icons.web, label: 'Portal'),
                        _leftActionPill(id: 'devices', icon: Icons.devices, label: 'My Devices'),
                        _leftActionPill(id: 'diagnostic', icon: Icons.speed, label: 'Diagnostic & Speed Test'),
                        const SizedBox(height: 8),
                        _leftNavRow(id: 'clear_cache', icon: Icons.cached, label: 'Clear Cache'),
                        _leftNavRow(id: 'clear_search', icon: Icons.history_toggle_off, label: 'Clear All Search History'),
                        _leftNavRow(id: 'clear_data', icon: Icons.delete_sweep, label: 'Clear All User Data'),
                        _leftNavRow(id: 'logout', icon: Icons.logout, label: 'Log Out'),
                      ],
                    ),
                  ),

                  // Vertical Divider
                  Container(width: 1, color: Colors.white10),

                  // RIGHT PANE
                  Expanded(
                    child: Container(
                      color: const Color(0xFF121B2B),
                      padding: const EdgeInsets.all(28),
                      child: _buildRightPane(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _leftNavRow({
    required String id,
    required IconData icon,
    required String label,
    String? subtitle,
  }) {
    final isSelected = _selectedMenu == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _ApolloFocusItem(
        isSelected: isSelected,
        backgroundColor: isSelected ? const Color(0xFF1B2B45) : Colors.transparent,
        onFocus: () => setState(() {
          _selectedMenu = id;
          _actionMessage = null;
        }),
        onTap: () => setState(() {
          _selectedMenu = id;
          _actionMessage = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 21, color: isSelected ? const Color(0xFF29B6F6) : Colors.white70),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle.split(' ').first,
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _leftActionPill({
    required String id,
    required IconData icon,
    required String label,
    bool autofocus = false,
  }) {
    final isSelected = _selectedMenu == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _ApolloFocusItem(
        autofocus: autofocus,
        isSelected: isSelected,
        backgroundColor: isSelected ? const Color(0xFF0091EA) : const Color(0xFF1A4B7C),
        onFocus: () => setState(() {
          _selectedMenu = id;
          _actionMessage = null;
        }),
        onTap: () => setState(() {
          _selectedMenu = id;
          _actionMessage = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 20, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightPane() {
    switch (_selectedMenu) {
      case 'update':
        return _buildUpdatePane();
      case 'language':
        return _buildRadioPane(
          title: 'Language',
          options: const ['System default', 'English', 'Español', 'Français', 'العربية', 'اردو'],
          currentValue: _appLanguage,
          onSelected: (val) async {
            setState(() => _appLanguage = val);
            await _savePref((p) => p.setString(kPrefAppLang, val));
          },
        );
      case 'save_login':
        return _buildTogglePane(
          title: 'Save Log In',
          subtitle: 'Keep your ZIVO account signed in on this TV across restarts.',
          value: _saveLogin,
          onChanged: (val) async {
            setState(() => _saveLogin = val);
            await _savePref((p) => p.setBool(kPrefSaveLogin, val));
          },
        );
      case 'animations':
        return _buildTogglePane(
          title: 'App Animations',
          subtitle: 'Enable smooth card zoom and sidebar transitions (turn off on older Firesticks for extra speed).',
          value: _appAnimations,
          onChanged: (val) async {
            setState(() => _appAnimations = val);
            await _savePref((p) => p.setBool(kPrefAnimations, val));
          },
        );
      case 'datetime':
        return _buildRadioPane(
          title: 'Date & Time Zone',
          options: const [
            'System Default',
            'EST (GMT-05:00)',
            'CST (GMT-06:00)',
            'MST (GMT-07:00)',
            'PST (GMT-08:00)',
            'GMT (UTC+00:00)',
            'PKT (GMT+05:00)',
            'IST (GMT+05:30)',
          ],
          currentValue: _timeZone,
          onSelected: (val) async {
            setState(() => _timeZone = val);
            await _savePref((p) => p.setString(kPrefTimeZone, val));
          },
        );
      case 'account':
        return _buildAccountPane();
      case 'content':
        return _buildContentSettingsPane();
      case 'player':
        return _buildPlayerSettingsPane();
      case 'audio':
        return _buildAudioSettingsPane();
      case 'portal':
        return _buildInfoActionPane(
          icon: Icons.web,
          title: 'ZIVO Portal & Pro Plans',
          description: 'Manage your subscription, compare Free vs. ZIVO Pro, or register on your phone/computer:\n\n$kPortalUrl',
          buttonLabel: 'Sign In / Activate Account',
          onPressed: widget.onOpenLogin,
        );
      case 'devices':
        return _buildDevicesPane();
      case 'diagnostic':
        return _buildDiagnosticPane();
      case 'clear_cache':
        return _buildInfoActionPane(
          icon: Icons.cached,
          title: 'Clear Cache',
          description: 'Clears cached channel logos and reloads your active playlist. Your favorites and playlists stay safe.',
          buttonLabel: 'Clear Cache Now',
          onPressed: () async {
            await widget.onClearCache();
            if (mounted) setState(() => _actionMessage = 'Cache cleared and playlist reloaded.');
          },
        );
      case 'clear_search':
        return _buildInfoActionPane(
          icon: Icons.history_toggle_off,
          title: 'Clear All Search History',
          description: 'Removes your active search filter and clears your Recently Watched channel history.',
          buttonLabel: 'Clear Search & Watch History',
          onPressed: () async {
            await widget.onClearSearchHistory();
            if (mounted) setState(() => _actionMessage = 'Search and watch history cleared.');
          },
        );
      case 'clear_data':
        return _buildInfoActionPane(
          icon: Icons.delete_sweep,
          title: 'Clear All User Data',
          description: 'Resets saved favorites, hidden dead channels, and custom playlists back to factory defaults.',
          buttonLabel: 'Reset All User Data',
          isDanger: true,
          onPressed: () async {
            await widget.onClearAllUserData();
            if (mounted) setState(() => _actionMessage = 'All local user data has been reset.');
          },
        );
      case 'logout':
        return _buildInfoActionPane(
          icon: Icons.logout,
          title: 'Log Out',
          description: 'Signs out of your ZIVO account on this device. Make sure you have your login details ready to sign back in.',
          buttonLabel: 'Log Out Now',
          isDanger: true,
          onPressed: () async {
            await widget.onLogout();
            if (mounted) setState(() => _actionMessage = 'Signed out of ZIVO account.');
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // ============================================================================
  // IN-APP UPDATER PANE (Current Version/Size + Latest GitHub APK + Direct Install)
  // ============================================================================
  Widget _buildUpdatePane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('App Update & Version', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'Check your current ZIVO version, compare APK file sizes, and install updates directly without Downloader.',
            style: TextStyle(fontSize: 14, color: Colors.white60),
          ),
          const SizedBox(height: 22),

          // Version & File Size Cards
          Row(
            children: [
              Expanded(
                child: _statCard(
                  label: 'INSTALLED VERSION',
                  value: 'v$_currentVersion (Build $_currentBuild)',
                  subvalue: 'APK Size: $_currentApkSizeText',
                  accent: const Color(0xFF29B6F6),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _statCard(
                  label: 'LATEST ON GITHUB',
                  value: _latestTag ?? 'Not checked',
                  subvalue: 'APK Size: ${_latestApkSizeText ?? "--"}',
                  accent: _updateAvailable ? const Color(0xFF00E676) : Colors.white70,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (_updateStatusMsg != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _updateAvailable ? const Color(0x2200E676) : const Color(0xFF1A253A),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _updateAvailable ? const Color(0xFF00E676) : Colors.white12,
                ),
              ),
              child: Text(
                _updateStatusMsg!,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),

          if (_downloadingUpdate) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: _downloadProgress > 0 ? _downloadProgress : null,
              minHeight: 10,
              backgroundColor: Colors.white12,
              color: const Color(0xFF29B6F6),
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 8),
            Text(_downloadProgressLabel, style: const TextStyle(fontSize: 13, color: Colors.white70)),
          ],

          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ApolloButton(
                icon: Icons.refresh,
                label: _checkingUpdate ? 'Checking...' : 'Check for Updates',
                onTap: _checkingUpdate ? () {} : _checkForUpdates,
              ),
              if (_latestApkUrl != null)
                _ApolloButton(
                  icon: Icons.download,
                  label: _updateAvailable
                      ? 'Download & Install $_latestTag'
                      : 'Reinstall Latest ($_latestTag)',
                  primary: _updateAvailable,
                  onTap: _downloadingUpdate ? () {} : _downloadAndInstallUpdate,
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Tip: The first time you update inside ZIVO, Android/Firestick will ask you to allow "Install unknown apps" for ZIVO once.',
            style: TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ],
      ),
    );
  }

  Widget _buildContentSettingsPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Content Settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),

          const Text('Browse Layout', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              _ApolloButton(
                icon: Icons.view_sidebar,
                label: 'Split List + Live Preview',
                primary: _viewMode == 'list',
                onTap: () async {
                  setState(() => _viewMode = 'list');
                  await widget.onViewModeChanged('list');
                },
              ),
              _ApolloButton(
                icon: Icons.grid_view,
                label: 'Grid View',
                primary: _viewMode == 'grid',
                onTap: () async {
                  setState(() => _viewMode = 'grid');
                  await widget.onViewModeChanged('grid');
                },
              ),
            ],
          ),
          const SizedBox(height: 20),

          const Text('Live TV Categories (Show / Hide in Lineup)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          ..._allLiveCategories.map((cat) {
            final isVisible = !_hiddenCategories.contains(cat);
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ApolloFocusItem(
                backgroundColor: const Color(0xFF1A253A),
                onTap: () async {
                  setState(() {
                    if (isVisible) {
                      _hiddenCategories.add(cat);
                    } else {
                      _hiddenCategories.remove(cat);
                    }
                  });
                  await _savePref((p) => p.setStringList(kPrefHiddenCategories, _hiddenCategories.toList()));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        isVisible ? Icons.check_box : Icons.check_box_outline_blank,
                        color: isVisible ? const Color(0xFF29B6F6) : Colors.white54,
                      ),
                      const SizedBox(width: 12),
                      Text(cat, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 16),

          const Text('Default Home Page', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['All', 'Favorites', 'Recent', 'Kids', 'Movies', 'Sports', 'News'].map((page) {
              return _ApolloButton(
                label: page,
                compact: true,
                primary: _defaultHome == page,
                onTap: () async {
                  setState(() => _defaultHome = page);
                  await _savePref((p) => p.setString(kPrefDefaultHome, page));
                },
              );
            }).toList(),
          ),
          if (widget.hiddenChannelsCount > 0) ...[
            const SizedBox(height: 20),
            _ApolloButton(
              icon: Icons.restore,
              label: 'Restore Hidden Dead Channels (${widget.hiddenChannelsCount})',
              onTap: () async {
                await widget.onRestoreHiddenChannels();
                if (mounted) setState(() => _actionMessage = 'All hidden channels restored.');
              },
            ),
          ],
          if (_actionMessage != null) ...[
            const SizedBox(height: 12),
            Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold)),
          ],
        ],
      ),
    );
  }

  Widget _buildPlayerSettingsPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Player Settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 18),

          const Text('Live TV Decoder Engine', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              _ApolloButton(
                icon: Icons.memory,
                label: 'Hardware (Fast)',
                primary: _hwDecoding,
                onTap: () async {
                  setState(() => _hwDecoding = true);
                  await widget.onDecoderChanged(true);
                },
              ),
              _ApolloButton(
                icon: Icons.build_circle,
                label: 'Software (Color Fix)',
                primary: !_hwDecoding,
                onTap: () async {
                  setState(() => _hwDecoding = false);
                  await widget.onDecoderChanged(false);
                },
              ),
            ],
          ),
          const SizedBox(height: 18),

          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            onTap: () async {
              setState(() => _autostartLive = !_autostartLive);
              await _savePref((p) => p.setBool(kPrefAutostartLive, _autostartLive));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Expanded(child: Text('Autostart Last Live Channel', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  Switch(value: _autostartLive, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          const Text('Default Subtitles / Closed Captions', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['None', 'Auto', 'English', 'Urdu', 'Arabic', 'Spanish'].map((sub) {
              return _ApolloButton(
                label: sub,
                compact: true,
                primary: _defaultSubtitles == sub,
                onTap: () async {
                  setState(() => _defaultSubtitles = sub);
                  await _savePref((p) => p.setString(kPrefDefaultSub, sub));
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          Text('Subtitle Text Size: ${_subtitleSize.toInt()}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [18.0, 22.0, 26.0, 30.0, 34.0].map((sz) {
              return _ApolloButton(
                label: '${sz.toInt()}',
                compact: true,
                primary: _subtitleSize == sz,
                onTap: () async {
                  setState(() => _subtitleSize = sz);
                  await _savePref((p) => p.setDouble(kPrefSubSize, sz));
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAudioSettingsPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Audio Settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          const Text('Default Audio Track', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['Auto', 'English', 'Urdu', 'Arabic', 'Hindi', 'Spanish'].map((lang) {
              return _ApolloButton(
                label: lang,
                compact: true,
                primary: _defaultAudio == lang,
                onTap: () async {
                  setState(() => _defaultAudio = lang);
                  await _savePref((p) => p.setString(kPrefDefaultAudio, lang));
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            onTap: () async {
              setState(() => _useAudioFilter = !_useAudioFilter);
              await _savePref((p) => p.setBool(kPrefUseAudioFilter, _useAudioFilter));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Use Language Filter', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                        SizedBox(height: 3),
                        Text('Automatically prefer channels matching your default audio language.', style: TextStyle(fontSize: 12, color: Colors.white60)),
                      ],
                    ),
                  ),
                  Switch(value: _useAudioFilter, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Account Information', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 18),
        _statCard(
          label: 'SIGNED IN AS',
          value: widget.userEmail.isEmpty ? 'Guest (Open Beta)' : widget.userEmail,
          subvalue: widget.paywallEnabled
              ? (widget.isProAccount ? 'Tier: ZIVO Pro Active' : 'Tier: ZIVO Free')
              : 'Tier: All Pro Features Unlocked (Beta)',
          accent: const Color(0xFF29B6F6),
        ),
        const SizedBox(height: 20),
        _ApolloButton(
          icon: Icons.login,
          label: widget.userEmail.isEmpty ? 'Sign In / Activate Account' : 'Switch Account',
          primary: true,
          onTap: widget.onOpenLogin,
        ),
      ],
    );
  }

  Widget _buildDevicesPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('My Devices', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Devices authorized on your ZIVO profile.', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 18),
        _statCard(
          label: 'CURRENT DEVICE (ACTIVE)',
          value: Platform.isAndroid ? 'Android TV / Firestick' : Platform.operatingSystem.toUpperCase(),
          subvalue: 'ZIVO v$_currentVersion (Build $_currentBuild)',
          accent: const Color(0xFF00E676),
        ),
        const SizedBox(height: 14),
        const Text(
          'Multi-device tracking will automatically sync here once your ZIVO Docker Auth server is connected.',
          style: TextStyle(fontSize: 13, color: Colors.white54),
        ),
      ],
    );
  }

  Widget _buildDiagnosticPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Diagnostic & Speed Test', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _statCard(
                  label: 'APP INFO',
                  value: 'ZIVO v$_currentVersion',
                  subvalue: 'Build #$_currentBuild • ${_hwDecoding ? "HW Decode" : "SW Decode"}',
                  accent: const Color(0xFF29B6F6),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statCard(
                  label: 'LIBRARY STATS',
                  value: '${widget.playlistsCount} Playlists',
                  subvalue: '${widget.favoritesCount} Favorites • ${widget.hiddenChannelsCount} Hidden',
                  accent: const Color(0xFFFFB300),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _statCard(
                  label: 'DOWNLOAD SPEED',
                  value: _speedMbps,
                  subvalue: 'Cloudflare Edge',
                  accent: const Color(0xFF00E676),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statCard(
                  label: 'LATENCY (PING)',
                  value: _pingMs,
                  subvalue: 'Response Time',
                  accent: const Color(0xFF29B6F6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(_speedStatus, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 18),
          _ApolloButton(
            icon: Icons.speed,
            label: _runningSpeedTest ? 'Running Speed Test...' : 'Run Speed Test',
            primary: true,
            onTap: _runningSpeedTest ? () {} : _runSpeedTest,
          ),
        ],
      ),
    );
  }

  Widget _buildRadioPane({
    required String title,
    required List<String> options,
    required String currentValue,
    required Future<void> Function(String) onSelected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        Expanded(
          child: ListView.separated(
            itemCount: options.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final opt = options[index];
              final selected = opt == currentValue;
              return _ApolloFocusItem(
                backgroundColor: selected ? const Color(0xFF1C3557) : const Color(0xFF172235),
                onTap: () => onSelected(opt),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(
                        selected ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: selected ? const Color(0xFF29B6F6) : Colors.white54,
                      ),
                      const SizedBox(width: 12),
                      Text(opt, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTogglePane({
    required String title,
    required String subtitle,
    required bool value,
    required Future<void> Function(bool) onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        _ApolloFocusItem(
          backgroundColor: const Color(0xFF1A253A),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                Switch(value: value, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(subtitle, style: const TextStyle(fontSize: 14, color: Colors.white60)),
      ],
    );
  }

  Widget _buildInfoActionPane({
    required IconData icon,
    required String title,
    required String description,
    required String buttonLabel,
    required VoidCallback onPressed,
    bool isDanger = false,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 74, color: isDanger ? Colors.redAccent : const Color(0xFF29B6F6)),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Colors.white70, height: 1.45)),
            const SizedBox(height: 22),
            _ApolloButton(
              icon: icon,
              label: buttonLabel,
              primary: !isDanger,
              danger: isDanger,
              onTap: onPressed,
            ),
            if (_actionMessage != null) ...[
              const SizedBox(height: 14),
              Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statCard({
    required String label,
    required String value,
    required String subvalue,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF172235),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white54, letterSpacing: 1)),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: accent)),
          const SizedBox(height: 4),
          Text(subvalue, style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ],
      ),
    );
  }
}

class _ApolloFocusItem extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onFocus;
  final Color backgroundColor;
  final bool isSelected;
  final bool autofocus;

  const _ApolloFocusItem({
    required this.child,
    required this.onTap,
    this.onFocus,
    this.backgroundColor = Colors.transparent,
    this.isSelected = false,
    this.autofocus = false,
  });

  @override
  State<_ApolloFocusItem> createState() => _ApolloFocusItemState();
}

class _ApolloFocusItemState extends State<_ApolloFocusItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: widget.backgroundColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        autofocus: widget.autofocus,
        borderRadius: BorderRadius.circular(10),
        onFocusChange: (f) {
          setState(() => _focused = f);
          if (f && widget.onFocus != null) widget.onFocus!();
        },
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? const Color(0xFF4FC3F7) : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _ApolloButton extends StatefulWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool danger;
  final bool compact;

  const _ApolloButton({
    this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.danger = false,
    this.compact = false,
  });

  @override
  State<_ApolloButton> createState() => _ApolloButtonState();
}

class _ApolloButtonState extends State<_ApolloButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.danger
        ? const Color(0xFFC62828)
        : widget.primary
            ? const Color(0xFF0091EA)
            : const Color(0xFF1F2E47);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 14 : 18,
            vertical: widget.compact ? 8 : 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 18, color: Colors.white),
                const SizedBox(width: 8),
              ],
              Text(widget.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
