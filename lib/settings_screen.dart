import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kGithubRepo = 'mz2005-cmd/ZIVO-tv';
const String kLatestReleaseApi = 'https://api.github.com/repos/$kGithubRepo/releases/latest';
const String kPortalUrl = 'https://mz2005-cmd.github.io/ZIVO-tv/upgrade.html';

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

// New iMPlayer-style preference keys
const String kPrefBufferSize = 'zivo_buffer_size'; // Low, Medium, High, 4K
const String kPrefAutoReconnect = 'zivo_auto_reconnect';
const String kPrefStreamFormat = 'zivo_stream_format'; // ts, m3u8
const String kPrefUserAgent = 'zivo_user_agent';
const String kPrefParentalEnabled = 'zivo_parental_enabled';
const String kPrefParentalPin = 'zivo_parental_pin';
const String kPrefLockedCategories = 'zivo_locked_categories';
const String kPrefAccentColor = 'zivo_accent_color'; // red, blue, gold, purple, emerald

// Shared keys across Live TV, Movies & Series
const String kSharedCustomPlaylistsKey = 'zivo_custom_playlists';
const String kSharedXtreamServerKey = 'zivo_xtream_vod_server';
const String kSharedXtreamUserKey = 'zivo_xtream_vod_user';
const String kSharedXtreamPassKey = 'zivo_xtream_vod_pass';
const String kSharedXtreamNameKey = 'zivo_xtream_vod_name';

Color resolveZivoAccent(String key) {
  switch (key) {
    case 'blue':
      return const Color(0xFF0091EA);
    case 'gold':
      return const Color(0xFFFFB300);
    case 'purple':
      return const Color(0xFFAB47BC);
    case 'emerald':
      return const Color(0xFF00C853);
    case 'red':
    default:
      return const Color(0xFFE50914);
  }
}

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
  final Future<void> Function(String? selectPlaylistId) onPlaylistsUpdated;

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
    required this.onPlaylistsUpdated,
  });

  @override
  State<ZivoSettingsScreen> createState() => _ZivoSettingsScreenState();
}

class _ZivoSettingsScreenState extends State<ZivoSettingsScreen> {
  String _selectedMenu = 'account';
  final FocusNode _leftSidebarNode = FocusNode();
  final FocusScopeNode _rightPaneScopeNode = FocusScopeNode();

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

  // New iMPlayer-style settings state
  String _bufferSize = 'Medium';
  bool _autoReconnect = true;
  String _streamFormat = 'ts';
  String _userAgent = 'IPTVSmartersPlayer';
  bool _parentalEnabled = false;
  String _parentalPin = '0000';
  Set<String> _lockedCategories = {'Adult'};
  String _accentColorKey = 'red';

  // Unified Xtream & Custom M3U state
  String _xtName = 'My Xtream TV';
  String _xtServer = '';
  String _xtUser = '';
  String _xtPass = '';
  String _m3uName = '';
  String _m3uUrl = '';
  List _savedCustomPlaylists = [];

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

  String? _actionMessage;

  static const List<String> _allLiveCategories = [
    'Kids',
    'Movies',
    'Sports',
    'News',
    'Music',
    'Entertainment',
  ];

  static const List<String> _lockableCategories = [
    'Adult',
    'Movies',
    'Sports',
    'News',
    'Music',
    'Entertainment',
    'Kids',
  ];

  @override
  void initState() {
    super.initState();
    _hwDecoding = widget.useHardwareDecoding;
    _viewMode = widget.viewMode;
    _loadSettingsAndVersion();
  }

  @override
  void dispose() {
    _leftSidebarNode.dispose();
    _rightPaneScopeNode.dispose();
    super.dispose();
  }

  Future<void> _loadSettingsAndVersion() async {
    final prefs = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    List customList = [];
    final rawCustom = prefs.getString(kSharedCustomPlaylistsKey);
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        customList = jsonDecode(rawCustom) as List;
      } catch (_) {}
    }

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

      _bufferSize = prefs.getString(kPrefBufferSize) ?? 'Medium';
      _autoReconnect = prefs.getBool(kPrefAutoReconnect) ?? true;
      _streamFormat = prefs.getString(kPrefStreamFormat) ?? 'ts';
      _userAgent = prefs.getString(kPrefUserAgent) ?? 'IPTVSmartersPlayer';
      _parentalEnabled = prefs.getBool(kPrefParentalEnabled) ?? false;
      _parentalPin = prefs.getString(kPrefParentalPin) ?? '0000';
      _lockedCategories = (prefs.getStringList(kPrefLockedCategories) ?? ['Adult']).toSet();
      _accentColorKey = prefs.getString(kPrefAccentColor) ?? 'red';

      _xtName = prefs.getString(kSharedXtreamNameKey) ?? 'My Xtream TV';
      _xtServer = prefs.getString(kSharedXtreamServerKey) ?? '';
      _xtUser = prefs.getString(kSharedXtreamUserKey) ?? '';
      _xtPass = prefs.getString(kSharedXtreamPassKey) ?? '';
      _savedCustomPlaylists = customList;
    });
    _checkForUpdates();
  }

  Future<void> _savePref(Future<void> Function(SharedPreferences) writer) async {
    final prefs = await SharedPreferences.getInstance();
    await writer(prefs);
    widget.onSettingsChanged();
  }

  Future<void> _editSingleField({
    required String title,
    required String initialValue,
    required String hint,
    bool obscure = false,
    required void Function(String) onSaved,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF172235),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            obscureText: obscure,
            textInputAction: TextInputAction.done,
            onSubmitted: (val) => Navigator.pop(ctx, val.trim()),
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: const Color(0xFF0E1523),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ),
        actions: [
          _ApolloButton(label: 'Cancel', compact: true, onTap: () => Navigator.pop(ctx)),
          const SizedBox(width: 8),
          _ApolloButton(label: 'OK', compact: true, primary: true, onTap: () => Navigator.pop(ctx, ctrl.text.trim())),
        ],
      ),
    );
    if (result != null && mounted) {
      setState(() => onSaved(result));
    }
  }

  Future<void> _saveUnifiedXtream() async {
    final srv = _xtServer.trim().replaceAll(RegExp(r'/+$'), '');
    final user = _xtUser.trim();
    final pass = _xtPass.trim();
    final name = _xtName.trim().isEmpty ? 'My Xtream TV' : _xtName.trim();

    if (srv.isEmpty || user.isEmpty || pass.isEmpty) {
      setState(() => _actionMessage = 'Please fill in Server URL, Username, and Password first.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kSharedXtreamNameKey, name);
    await prefs.setString(kSharedXtreamServerKey, srv);
    await prefs.setString(kSharedXtreamUserKey, user);
    await prefs.setString(kSharedXtreamPassKey, pass);
    await prefs.setString(kPrefStreamFormat, _streamFormat);
    await prefs.setString(kPrefUserAgent, _userAgent.trim().isEmpty ? 'IPTVSmartersPlayer' : _userAgent.trim());

    final m3uUrl = '$srv/get.php?username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}&type=m3u_plus&output=$_streamFormat';
    const xtId = 'xtream_unified_primary';

    final updated = List.from(_savedCustomPlaylists);
    updated.removeWhere((p) => p['id'] == xtId);
    updated.insert(0, {'id': xtId, 'name': name, 'url': m3uUrl});

    await prefs.setString(kSharedCustomPlaylistsKey, jsonEncode(updated));
    if (mounted) {
      setState(() {
        _savedCustomPlaylists = updated;
        _actionMessage = 'Saved "$name"! Applied to Live TV, Movies & Series.';
      });
    }
    widget.onSettingsChanged();
    await widget.onPlaylistsUpdated(xtId);
  }

  Future<void> _saveCustomM3u() async {
    final url = _m3uUrl.trim();
    final name = _m3uName.trim().isEmpty ? 'Custom M3U' : _m3uName.trim();
    if (url.isEmpty) {
      setState(() => _actionMessage = 'Please enter an M3U URL first.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final updated = List.from(_savedCustomPlaylists);
    updated.add({'id': id, 'name': name, 'url': url});
    await prefs.setString(kSharedCustomPlaylistsKey, jsonEncode(updated));

    if (mounted) {
      setState(() {
        _savedCustomPlaylists = updated;
        _m3uName = '';
        _m3uUrl = '';
        _actionMessage = 'Added "$name" to Live TV Playlists.';
      });
    }
    await widget.onPlaylistsUpdated(id);
  }

  Future<void> _deleteCustomPlaylist(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = List.from(_savedCustomPlaylists);
    updated.removeWhere((p) => p['id'] == id);
    await prefs.setString(kSharedCustomPlaylistsKey, jsonEncode(updated));
    if (mounted) {
      setState(() {
        _savedCustomPlaylists = updated;
        _actionMessage = 'Playlist removed.';
      });
    }
    await widget.onPlaylistsUpdated(null);
  }

  Future<void> _exportBackup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final backup = {
        'xt_name': prefs.getString(kSharedXtreamNameKey) ?? '',
        'xt_server': prefs.getString(kSharedXtreamServerKey) ?? '',
        'xt_user': prefs.getString(kSharedXtreamUserKey) ?? '',
        'xt_pass': prefs.getString(kSharedXtreamPassKey) ?? '',
        'custom_playlists': prefs.getString(kSharedCustomPlaylistsKey) ?? '[]',
        'favorites': prefs.getStringList('zivo_favorite_urls') ?? [],
        'stream_format': _streamFormat,
        'user_agent': _userAgent,
        'buffer_size': _bufferSize,
        'auto_reconnect': _autoReconnect,
        'accent_color': _accentColorKey,
      };
      final encoded = jsonEncode(backup);
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/zivo_backup.json');
      await file.writeAsString(encoded);
      await Clipboard.setData(ClipboardData(text: encoded));
      if (mounted) {
        setState(() => _actionMessage = 'Backup saved to ${file.path} and copied to clipboard!');
      }
    } catch (e) {
      if (mounted) setState(() => _actionMessage = 'Export failed: $e');
    }
  }

  Future<void> _importBackupFromFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/zivo_backup.json');
      if (!await file.exists()) {
        setState(() => _actionMessage = 'No local backup file found at ${file.path}.');
        return;
      }
      final raw = await file.readAsString();
      await _applyBackupJson(raw);
    } catch (e) {
      if (mounted) setState(() => _actionMessage = 'Restore failed: $e');
    }
  }

  Future<void> _applyBackupJson(String raw) async {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final prefs = await SharedPreferences.getInstance();
      if (data['xt_name'] != null) await prefs.setString(kSharedXtreamNameKey, data['xt_name'].toString());
      if (data['xt_server'] != null) await prefs.setString(kSharedXtreamServerKey, data['xt_server'].toString());
      if (data['xt_user'] != null) await prefs.setString(kSharedXtreamUserKey, data['xt_user'].toString());
      if (data['xt_pass'] != null) await prefs.setString(kSharedXtreamPassKey, data['xt_pass'].toString());
      if (data['custom_playlists'] != null) await prefs.setString(kSharedCustomPlaylistsKey, data['custom_playlists'].toString());
      if (data['favorites'] is List) {
        await prefs.setStringList('zivo_favorite_urls', (data['favorites'] as List).map((e) => e.toString()).toList());
      }
      if (data['stream_format'] != null) await prefs.setString(kPrefStreamFormat, data['stream_format'].toString());
      if (data['user_agent'] != null) await prefs.setString(kPrefUserAgent, data['user_agent'].toString());
      if (data['buffer_size'] != null) await prefs.setString(kPrefBufferSize, data['buffer_size'].toString());
      if (data['auto_reconnect'] is bool) await prefs.setBool(kPrefAutoReconnect, data['auto_reconnect'] as bool);
      if (data['accent_color'] != null) await prefs.setString(kPrefAccentColor, data['accent_color'].toString());

      await _loadSettingsAndVersion();
      widget.onSettingsChanged();
      await widget.onPlaylistsUpdated(null);
      if (mounted) setState(() => _actionMessage = 'Backup restored successfully!');
    } catch (e) {
      if (mounted) setState(() => _actionMessage = 'Invalid backup JSON: $e');
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return 'Unknown';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _checkForUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _updateStatusMsg = 'Checking GitHub Releases for $kGithubRepo...';
    });

    try {
      final currentTagUrl = 'https://api.github.com/repos/$kGithubRepo/releases/tags/v2.0.$_currentBuild';
      final curRes = await http.get(Uri.parse(currentTagUrl)).timeout(const Duration(seconds: 10));
      if (curRes.statusCode == 200) {
        final curJson = jsonDecode(curRes.body) as Map<String, dynamic>;
        for (final a in (curJson['assets'] as List<dynamic>? ?? [])) {
          if ((a['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
            _currentApkSizeText = _formatBytes((a['size'] as num?)?.toInt() ?? 0);
            break;
          }
        }
      } else {
        _currentApkSizeText = 'Local Build #$_currentBuild';
      }

      final res = await http.get(Uri.parse(kLatestReleaseApi)).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] as String? ?? '').trim();

      String? apkUrl;
      int apkSize = 0;
      for (final asset in (data['assets'] as List<dynamic>? ?? [])) {
        if ((asset['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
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
    } catch (_) {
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
      final response = await client.send(http.Request('GET', Uri.parse(_latestApkUrl!)));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');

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

      final result = await OpenFilex.open(apkFile.path, type: 'application/vnd.android.package-archive');
      if (mounted && result.type != ResultType.done) {
        setState(() {
          _updateStatusMsg = 'Installer prompt: ${result.message}. Allow "Install unknown apps" for ZIVO in TV Settings.';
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

      final dlWatch = Stopwatch()..start();
      final res = await http.get(Uri.parse('https://speed.cloudflare.com/__down?bytes=5000000')).timeout(const Duration(seconds: 20));
      dlWatch.stop();

      final seconds = dlWatch.elapsedMilliseconds / 1000.0;
      final mbps = seconds > 0 ? ((res.bodyBytes.length * 8) / seconds) / 1000000.0 : 0.0;

      if (!mounted) return;
      setState(() {
        _runningSpeedTest = false;
        _pingMs = '${pingWatch.elapsedMilliseconds} ms';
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
    return '$hour12:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C121E),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 24, 10),
              decoration: const BoxDecoration(
                color: Color(0xFF0F1726),
                border: Border(bottom: BorderSide(color: Colors.white10)),
              ),
              child: Row(
                children: [
                  _ApolloButton(icon: Icons.arrow_back, label: 'Back', compact: true, onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 16),
                  const Text('Profile & Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                  const Spacer(),
                  if (_updateAvailable)
                    Container(
                      margin: const EdgeInsets.only(right: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFF00A8E8), borderRadius: BorderRadius.circular(14)),
                      child: Text('Update $_latestTag Available', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFF1A253A), borderRadius: BorderRadius.circular(16)),
                    child: Text(_currentClockText(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white70)),
                  ),
                ],
              ),
            ),

            Expanded(
              child: Row(
                children: [
                  Focus(
                    focusNode: _leftSidebarNode,
                    canRequestFocus: false,
                    skipTraversal: true,
                    child: Container(
                      width: 320,
                      color: const Color(0xFF0E1523),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
                        children: [
                          _leftNavRow(id: 'account', icon: Icons.account_circle, label: 'Account & Subscription', autofocus: true, blockUp: true),
                          _leftNavRow(id: 'playlists', icon: Icons.playlist_add, label: 'Playlists & Xtream Codes'),
                          _leftNavRow(id: 'parental', icon: Icons.lock, label: 'Parental Controls (PIN)', subtitle: _parentalEnabled ? 'ON' : 'OFF'),
                          _leftNavRow(id: 'appearance', icon: Icons.palette, label: 'Theme & Accent Color'),
                          _leftNavRow(id: 'player', icon: Icons.play_circle_outline, label: 'Player & Buffer Settings'),
                          _leftNavRow(id: 'content', icon: Icons.video_library, label: 'Content Settings'),
                          _leftNavRow(id: 'audio', icon: Icons.audiotrack, label: 'Audio Settings'),
                          _leftNavRow(id: 'backup', icon: Icons.backup, label: 'Backup & Restore'),
                          _leftNavRow(id: 'language', icon: Icons.language, label: 'App Language', subtitle: _appLanguage),
                          _leftNavRow(id: 'save_login', icon: Icons.login, label: 'Save Log In'),
                          _leftNavRow(id: 'animations', icon: Icons.animation, label: 'App Animations'),
                          _leftNavRow(id: 'datetime', icon: Icons.schedule, label: 'Date & Time', subtitle: _timeZone),
                          const SizedBox(height: 8),
                          _leftActionPill(id: 'update', icon: Icons.system_update, label: _updateAvailable ? 'App Update (New!)' : 'App Update & Version'),
                          _leftActionPill(id: 'devices', icon: Icons.devices, label: 'My Devices'),
                          _leftActionPill(id: 'diagnostic', icon: Icons.speed, label: 'Diagnostic & Speed Test'),
                          const SizedBox(height: 6),
                          _leftNavRow(id: 'clear_cache', icon: Icons.cached, label: 'Clear Cache'),
                          _leftNavRow(id: 'clear_search', icon: Icons.history_toggle_off, label: 'Clear All Search History'),
                          _leftNavRow(id: 'clear_data', icon: Icons.delete_sweep, label: 'Clear All User Data'),
                          _leftNavRow(id: 'logout', icon: Icons.logout, label: 'Log Out', blockDown: true),
                        ],
                      ),
                    ),
                  ),

                  Container(width: 1, color: Colors.white10),

                  Expanded(
                    child: Container(
                      color: const Color(0xFF121B2B),
                      padding: const EdgeInsets.all(24),
                      child: FocusScope(
                        node: _rightPaneScopeNode,
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent || event is KeyRepeatEvent) {
                            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                              final movedLeft = FocusManager.instance.primaryFocus
                                      ?.focusInDirection(TraversalDirection.left) ??
                                  false;
                              if (!movedLeft) {
                                _leftSidebarNode.requestFocus();
                              }
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        child: _buildRightPane(),
                      ),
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
    bool autofocus = false,
    bool blockUp = false,
    bool blockDown = false,
  }) {
    final isSelected = _selectedMenu == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _ApolloFocusItem(
        autofocus: autofocus,
        blockUp: blockUp,
        blockDown: blockDown,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 19, color: isSelected ? const Color(0xFF29B6F6) : Colors.white70),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: isSelected ? FontWeight.bold : FontWeight.w500, color: Colors.white))),
              if (subtitle != null) Text(subtitle.split(' ').first, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _leftActionPill({required String id, required IconData icon, required String label}) {
    final isSelected = _selectedMenu == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _ApolloFocusItem(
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 19, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightPane() {
    switch (_selectedMenu) {
      case 'account':
        return _buildAccountSubscriptionPane();
      case 'playlists':
        return _buildPlaylistsSetupPane();
      case 'parental':
        return _buildParentalPane();
      case 'appearance':
        return _buildAppearancePane();
      case 'backup':
        return _buildBackupPane();
      case 'update':
        return _buildUpdatePane();
      case 'language':
        return _buildRadioPane(
          title: 'App Language',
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
      case 'content':
        return _buildContentSettingsPane();
      case 'player':
        return _buildPlayerSettingsPane();
      case 'audio':
        return _buildAudioSettingsPane();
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
          description: 'Signs out of your ZIVO account on this device.',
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

  Widget _fieldButtonRow({
    required String label,
    required String value,
    required VoidCallback onTap,
    bool maskValue = false,
  }) {
    final display = value.isEmpty ? 'Tap to enter...' : (maskValue ? '•' * value.length : value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _ApolloFocusItem(
        backgroundColor: const Color(0xFF1A253A),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              SizedBox(width: 135, child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6)))),
              Expanded(child: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: value.isEmpty ? Colors.white38 : Colors.white))),
              const Icon(Icons.edit, size: 16, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistsSetupPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Playlists & Xtream Codes', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
            'Enter your Xtream Codes login once here — it automatically applies to Live TV, Movies, and Series.',
            style: TextStyle(fontSize: 13, color: Colors.white60),
          ),
          const SizedBox(height: 14),
          const Text('XTREAM CODES ACCOUNT (LIVE TV + MOVIES + SERIES)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFFFB300), letterSpacing: 1)),
          const SizedBox(height: 8),
          _fieldButtonRow(label: 'Playlist Name', value: _xtName, onTap: () => _editSingleField(title: 'Xtream Playlist Name', initialValue: _xtName, hint: 'e.g. Static IPTV', onSaved: (v) => _xtName = v)),
          _fieldButtonRow(label: 'Server URL', value: _xtServer, onTap: () => _editSingleField(title: 'Xtream Server URL', initialValue: _xtServer, hint: 'http://server.com:8080', onSaved: (v) => _xtServer = v)),
          _fieldButtonRow(label: 'Username', value: _xtUser, onTap: () => _editSingleField(title: 'Xtream Username', initialValue: _xtUser, hint: 'Username', onSaved: (v) => _xtUser = v)),
          _fieldButtonRow(label: 'Password', value: _xtPass, maskValue: true, onTap: () => _editSingleField(title: 'Xtream Password', initialValue: _xtPass, hint: 'Password', obscure: true, onSaved: (v) => _xtPass = v)),
          _fieldButtonRow(
            label: 'User-Agent',
            value: _userAgent,
            onTap: () => _editSingleField(
              title: 'Custom Player User-Agent',
              initialValue: _userAgent,
              hint: 'IPTVSmartersPlayer',
              onSaved: (v) async {
                _userAgent = v.isEmpty ? 'IPTVSmartersPlayer' : v;
                await _savePref((p) => p.setString(kPrefUserAgent, _userAgent));
              },
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('Stream Format:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
              const SizedBox(width: 12),
              _ApolloButton(
                label: 'MPEG-TS (.ts)',
                compact: true,
                primary: _streamFormat == 'ts',
                onTap: () async {
                  setState(() => _streamFormat = 'ts');
                  await _savePref((p) => p.setString(kPrefStreamFormat, 'ts'));
                },
              ),
              const SizedBox(width: 8),
              _ApolloButton(
                label: 'HLS (.m3u8)',
                compact: true,
                primary: _streamFormat == 'm3u8',
                onTap: () async {
                  setState(() => _streamFormat = 'm3u8');
                  await _savePref((p) => p.setString(kPrefStreamFormat, 'm3u8'));
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ApolloButton(icon: Icons.save, label: 'Save & Apply to Live TV + Movies + Series', primary: true, onTap: _saveUnifiedXtream),

          if (_actionMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0x2200E676), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFF00E676))),
              child: Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ],

          const SizedBox(height: 20),
          const Divider(color: Colors.white12),
          const SizedBox(height: 12),

          const Text('ADD CUSTOM M3U URL (LIVE TV)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6), letterSpacing: 1)),
          const SizedBox(height: 8),
          _fieldButtonRow(label: 'M3U Name', value: _m3uName, onTap: () => _editSingleField(title: 'Custom M3U Name', initialValue: _m3uName, hint: 'My M3U List', onSaved: (v) => _m3uName = v)),
          _fieldButtonRow(label: 'M3U URL', value: _m3uUrl, onTap: () => _editSingleField(title: 'M3U Playlist URL', initialValue: _m3uUrl, hint: 'http://.../playlist.m3u', onSaved: (v) => _m3uUrl = v)),
          const SizedBox(height: 6),
          _ApolloButton(icon: Icons.add_link, label: 'Add M3U Playlist', compact: true, onTap: _saveCustomM3u),

          if (_savedCustomPlaylists.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text('SAVED CUSTOM PLAYLISTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white54, letterSpacing: 1)),
            const SizedBox(height: 8),
            ..._savedCustomPlaylists.map((pl) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(color: const Color(0xFF172235), borderRadius: BorderRadius.circular(8)),
                        child: Text((pl['name'] ?? 'Playlist').toString(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _ApolloButton(icon: Icons.delete, label: 'Remove', compact: true, danger: true, onTap: () => _deleteCustomPlaylist((pl['id'] ?? '').toString())),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildParentalPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Parental Controls (PIN)', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Require a 4-digit PIN before opening locked categories or Adult channels.', style: TextStyle(fontSize: 13, color: Colors.white60)),
          const SizedBox(height: 14),
          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            onTap: () async {
              setState(() => _parentalEnabled = !_parentalEnabled);
              await _savePref((p) => p.setBool(kPrefParentalEnabled, _parentalEnabled));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Expanded(child: Text('Enable Parental PIN Lock', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
                  Switch(value: _parentalEnabled, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _fieldButtonRow(
            label: '4-Digit PIN',
            value: _parentalPin,
            maskValue: true,
            onTap: () => _editSingleField(
              title: 'Set 4-Digit Parental PIN',
              initialValue: _parentalPin,
              hint: '0000',
              obscure: true,
              onSaved: (v) async {
                if (v.isNotEmpty) {
                  _parentalPin = v;
                  await _savePref((p) => p.setString(kPrefParentalPin, v));
                }
              },
            ),
          ),
          const SizedBox(height: 14),
          const Text('LOCKED CATEGORIES', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6), letterSpacing: 1)),
          const SizedBox(height: 8),
          ..._lockableCategories.map((cat) {
            final isLocked = _lockedCategories.contains(cat);
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _ApolloFocusItem(
                backgroundColor: const Color(0xFF1A253A),
                onTap: () async {
                  setState(() {
                    if (isLocked) { _lockedCategories.remove(cat); } else { _lockedCategories.add(cat); }
                  });
                  await _savePref((p) => p.setStringList(kPrefLockedCategories, _lockedCategories.toList()));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(isLocked ? Icons.lock : Icons.lock_open, size: 18, color: isLocked ? const Color(0xFFE50914) : Colors.white54),
                      const SizedBox(width: 10),
                      Text(cat, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAppearancePane() {
    const colors = [
      {'key': 'red', 'label': 'ZIVO Red', 'color': Color(0xFFE50914)},
      {'key': 'blue', 'label': 'Electric Blue', 'color': Color(0xFF0091EA)},
      {'key': 'gold', 'label': 'Gold', 'color': Color(0xFFFFB300)},
      {'key': 'purple', 'label': 'Royal Purple', 'color': Color(0xFFAB47BC)},
      {'key': 'emerald', 'label': 'Emerald Green', 'color': Color(0xFF00C853)},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Theme & Accent Color', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Choose the highlight color used across ZIVO menus and buttons.', style: TextStyle(fontSize: 13, color: Colors.white60)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: colors.map((c) {
            final k = c['key'] as String;
            final active = _accentColorKey == k;
            return _ApolloFocusItem(
              backgroundColor: active ? (c['color'] as Color) : const Color(0xFF1A253A),
              onTap: () async {
                setState(() => _accentColorKey = k);
                await _savePref((p) => p.setString(kPrefAccentColor, k));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: c['color'] as Color,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(c['label'] as String, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildBackupPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Backup & Restore', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Save your Xtream logins, custom playlists, favorites, and settings to mirror across your Firestick and NVIDIA Shield.', style: TextStyle(fontSize: 13, color: Colors.white60)),
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _ApolloButton(icon: Icons.upload, label: 'Export Backup (File + Clipboard)', primary: true, onTap: _exportBackup),
            _ApolloButton(icon: Icons.download, label: 'Restore from Local Backup File', onTap: _importBackupFromFile),
            _ApolloButton(
              icon: Icons.paste,
              label: 'Paste Backup JSON',
              onTap: () => _editSingleField(
                title: 'Paste ZIVO Backup JSON',
                initialValue: '',
                hint: '{"xt_name":...}',
                onSaved: (v) {
                  if (v.isNotEmpty) _applyBackupJson(v);
                },
              ),
            ),
          ],
        ),
        if (_actionMessage != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0x2200E676), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFF00E676))),
            child: Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ],
    );
  }

  Widget _buildAccountSubscriptionPane() {
    final tierTitle = !widget.paywallEnabled
        ? 'Open Beta (All Pro Features Unlocked)'
        : (widget.isProAccount ? 'ZIVO Pro Active' : 'ZIVO Free');
    final tierColor = (!widget.paywallEnabled || widget.isProAccount)
        ? const Color(0xFF00E676)
        : const Color(0xFFFFB300);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Account & Subscription', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _statCard(label: 'CURRENT SUBSCRIPTION', value: tierTitle, subvalue: widget.paywallEnabled ? 'Managed via ZIVO Portal' : 'Paywall disabled for beta', accent: tierColor)),
              const SizedBox(width: 12),
              Expanded(child: _statCard(label: 'SIGNED IN ACCOUNT', value: widget.userEmail.isEmpty ? 'Not Signed In' : widget.userEmail, subvalue: 'ZIVO v$_currentVersion (Build $_currentBuild)', accent: const Color(0xFF29B6F6))),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF172235), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white10)),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ZIVO PRO INCLUDES:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFFFB300), letterSpacing: 1)),
                SizedBox(height: 6),
                Text('• Split-Screen Live Preview & Multi-View (2×2 + Fullscreen Expand)', style: TextStyle(fontSize: 13)),
                Text('• Unified Xtream Codes & Custom M3U (Live TV + VOD)', style: TextStyle(fontSize: 13)),
                Text('• Closed Captions (CC), Multi-Audio, Sync & External Player', style: TextStyle(fontSize: 13)),
                SizedBox(height: 10),
                Text('Sign up or manage plan on phone/PC:', style: TextStyle(fontSize: 11, color: Colors.white54)),
                SizedBox(height: 2),
                Text(kPortalUrl, style: TextStyle(fontSize: 13, color: Color(0xFF29B6F6), fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _ApolloButton(icon: Icons.workspace_premium, label: widget.userEmail.isEmpty ? 'Sign In / Activate Pro' : 'Switch Account / Refresh Tier', primary: true, blockDown: true, onTap: widget.onOpenLogin),
        ],
      ),
    );
  }

  Widget _buildUpdatePane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('App Update & Version', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Compare installed vs. latest APK size and update directly inside ZIVO.', style: TextStyle(fontSize: 13, color: Colors.white60)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _statCard(label: 'INSTALLED VERSION', value: 'v$_currentVersion (Build $_currentBuild)', subvalue: 'APK Size: $_currentApkSizeText', accent: const Color(0xFF29B6F6))),
              const SizedBox(width: 12),
              Expanded(child: _statCard(label: 'LATEST ON GITHUB', value: _latestTag ?? 'Not checked', subvalue: 'APK Size: ${_latestApkSizeText ?? "--"}', accent: _updateAvailable ? const Color(0xFF00E676) : Colors.white70)),
            ],
          ),
          const SizedBox(height: 14),
          if (_updateStatusMsg != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: _updateAvailable ? const Color(0x2200E676) : const Color(0xFF1A253A), borderRadius: BorderRadius.circular(10), border: Border.all(color: _updateAvailable ? const Color(0xFF00E676) : Colors.white12)),
              child: Text(_updateStatusMsg!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          if (_downloadingUpdate) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _downloadProgress > 0 ? _downloadProgress : null, minHeight: 8, backgroundColor: Colors.white12, color: const Color(0xFF29B6F6), borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 6),
            Text(_downloadProgressLabel, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _ApolloButton(icon: Icons.refresh, label: _checkingUpdate ? 'Checking...' : 'Check for Updates', onTap: _checkingUpdate ? () {} : _checkForUpdates),
              if (_latestApkUrl != null)
                _ApolloButton(icon: Icons.download, label: _updateAvailable ? 'Download & Install $_latestTag' : 'Reinstall Latest ($_latestTag)', primary: _updateAvailable, onTap: _downloadingUpdate ? () {} : _downloadAndInstallUpdate),
            ],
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
          const Text('Content Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          const Text('Browse Layout', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            children: [
              _ApolloButton(icon: Icons.view_sidebar, label: 'Split List + Live Preview', compact: true, primary: _viewMode == 'list', onTap: () async { setState(() => _viewMode = 'list'); await widget.onViewModeChanged('list'); }),
              _ApolloButton(icon: Icons.grid_view, label: 'Grid View', compact: true, primary: _viewMode == 'grid', onTap: () async { setState(() => _viewMode = 'grid'); await widget.onViewModeChanged('grid'); }),
            ],
          ),
          const SizedBox(height: 14),
          const Text('Live TV Categories (Show / Hide)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          ...List.generate(_allLiveCategories.length, (i) {
            final cat = _allLiveCategories[i];
            final isVisible = !_hiddenCategories.contains(cat);
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _ApolloFocusItem(
                backgroundColor: const Color(0xFF1A253A),
                onTap: () async {
                  setState(() {
                    if (isVisible) { _hiddenCategories.add(cat); } else { _hiddenCategories.remove(cat); }
                  });
                  await _savePref((p) => p.setStringList(kPrefHiddenCategories, _hiddenCategories.toList()));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    children: [
                      Icon(isVisible ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: isVisible ? const Color(0xFF29B6F6) : Colors.white54),
                      const SizedBox(width: 10),
                      Text(cat, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          const Text('Default Home Page', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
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
            const SizedBox(height: 14),
            _ApolloButton(
              icon: Icons.restore,
              compact: true,
              label: 'Restore Hidden Dead Channels (${widget.hiddenChannelsCount})',
              blockDown: true,
              onTap: () async {
                await widget.onRestoreHiddenChannels();
                if (mounted) setState(() => _actionMessage = 'All hidden channels restored.');
              },
            ),
          ],
          if (_actionMessage != null) ...[
            const SizedBox(height: 10),
            Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 13)),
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
          const Text('Player & Buffer Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          const Text('Live TV Decoder Engine', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            children: [
              _ApolloButton(icon: Icons.memory, compact: true, label: 'Hardware (Fast)', primary: _hwDecoding, onTap: () async { setState(() => _hwDecoding = true); await widget.onDecoderChanged(true); }),
              _ApolloButton(icon: Icons.build_circle, compact: true, label: 'Software (Color Fix)', primary: !_hwDecoding, onTap: () async { setState(() => _hwDecoding = false); await widget.onDecoderChanged(false); }),
            ],
          ),
          const SizedBox(height: 14),
          const Text('Stream Buffer Size', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: ['Low', 'Medium', 'High', '4K'].map((sz) {
              return _ApolloButton(
                label: sz,
                compact: true,
                primary: _bufferSize == sz,
                onTap: () async {
                  setState(() => _bufferSize = sz);
                  await _savePref((p) => p.setString(kPrefBufferSize, sz));
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            onTap: () async {
              setState(() => _autoReconnect = !_autoReconnect);
              await _savePref((p) => p.setBool(kPrefAutoReconnect, _autoReconnect));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Expanded(child: Text('Auto-Reconnect on Stream Drop', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  Switch(value: _autoReconnect, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            onTap: () async {
              setState(() => _autostartLive = !_autostartLive);
              await _savePref((p) => p.setBool(kPrefAutostartLive, _autostartLive));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Expanded(child: Text('Autostart Last Live Channel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  Switch(value: _autostartLive, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Default Subtitles / Closed Captions', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['None', 'Auto', 'English', 'Urdu', 'Arabic', 'Spanish'].map((sub) {
              return _ApolloButton(label: sub, compact: true, primary: _defaultSubtitles == sub, onTap: () async { setState(() => _defaultSubtitles = sub); await _savePref((p) => p.setString(kPrefDefaultSub, sub)); });
            }).toList(),
          ),
          const SizedBox(height: 14),
          Text('Subtitle Text Size: ${_subtitleSize.toInt()}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [18.0, 22.0, 26.0, 30.0, 34.0].map((sz) {
              return _ApolloButton(label: '${sz.toInt()}', compact: true, primary: _subtitleSize == sz, blockDown: true, onTap: () async { setState(() => _subtitleSize = sz); await _savePref((p) => p.setDouble(kPrefSubSize, sz)); });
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
          const Text('Audio Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          const Text('Default Audio Track', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['Auto', 'English', 'Urdu', 'Arabic', 'Hindi', 'Spanish'].map((lang) {
              return _ApolloButton(label: lang, compact: true, primary: _defaultAudio == lang, onTap: () async { setState(() => _defaultAudio = lang); await _savePref((p) => p.setString(kPrefDefaultAudio, lang)); });
            }).toList(),
          ),
          const SizedBox(height: 16),
          _ApolloFocusItem(
            backgroundColor: const Color(0xFF1A253A),
            blockDown: true,
            onTap: () async {
              setState(() => _useAudioFilter = !_useAudioFilter);
              await _savePref((p) => p.setBool(kPrefUseAudioFilter, _useAudioFilter));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Use Language Filter', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        SizedBox(height: 2),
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

  Widget _buildDevicesPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('My Devices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Devices authorized on your ZIVO profile.', style: TextStyle(color: Colors.white60, fontSize: 13)),
        const SizedBox(height: 16),
        _statCard(label: 'CURRENT DEVICE (ACTIVE)', value: Platform.isAndroid ? 'Android TV / Firestick' : Platform.operatingSystem.toUpperCase(), subvalue: 'ZIVO v$_currentVersion (Build $_currentBuild)', accent: const Color(0xFF00E676)),
      ],
    );
  }

  Widget _buildDiagnosticPane() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Diagnostic & Speed Test', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _statCard(label: 'APP INFO', value: 'ZIVO v$_currentVersion', subvalue: 'Build #$_currentBuild • ${_hwDecoding ? "HW Decode" : "SW Decode"}', accent: const Color(0xFF29B6F6))),
              const SizedBox(width: 12),
              Expanded(child: _statCard(label: 'LIBRARY STATS', value: '${widget.playlistsCount} Playlists', subvalue: '${widget.favoritesCount} Favorites • ${widget.hiddenChannelsCount} Hidden', accent: const Color(0xFFFFB300))),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statCard(label: 'DOWNLOAD SPEED', value: _speedMbps, subvalue: 'Cloudflare Edge', accent: const Color(0xFF00E676))),
              const SizedBox(width: 12),
              Expanded(child: _statCard(label: 'LATENCY (PING)', value: _pingMs, subvalue: 'Response Time', accent: const Color(0xFF29B6F6))),
            ],
          ),
          const SizedBox(height: 12),
          Text(_speedStatus, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 14),
          _ApolloButton(icon: Icons.speed, label: _runningSpeedTest ? 'Running Speed Test...' : 'Run Speed Test', primary: true, blockDown: true, onTap: _runningSpeedTest ? () {} : _runSpeedTest),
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
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: options.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, index) {
              final opt = options[index];
              final selected = opt == currentValue;
              return _ApolloFocusItem(
                blockUp: index == 0,
                blockDown: index == options.length - 1,
                backgroundColor: selected ? const Color(0xFF1C3557) : const Color(0xFF172235),
                onTap: () => onSelected(opt),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: selected ? const Color(0xFF29B6F6) : Colors.white54),
                      const SizedBox(width: 10),
                      Text(opt, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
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
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        _ApolloFocusItem(
          blockUp: true,
          blockDown: true,
          backgroundColor: const Color(0xFF1A253A),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
                Switch(value: value, activeThumbColor: const Color(0xFF29B6F6), onChanged: null),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(subtitle, style: const TextStyle(fontSize: 13, color: Colors.white60)),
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
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: isDanger ? Colors.redAccent : const Color(0xFF29B6F6)),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(description, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Colors.white70, height: 1.45)),
            const SizedBox(height: 18),
            _ApolloButton(icon: icon, label: buttonLabel, primary: !isDanger, danger: isDanger, blockUp: true, blockDown: true, onTap: onPressed),
            if (_actionMessage != null) ...[
              const SizedBox(height: 12),
              Text(_actionMessage!, style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statCard({required String label, required String value, required String subvalue, required Color accent}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFF172235), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white54, letterSpacing: 1)),
          const SizedBox(height: 5),
          Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: accent)),
          const SizedBox(height: 3),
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
  final bool autofocus;
  final bool blockUp;
  final bool blockDown;

  const _ApolloFocusItem({
    required this.child,
    required this.onTap,
    this.onFocus,
    this.backgroundColor = Colors.transparent,
    this.autofocus = false,
    this.blockUp = false,
    this.blockDown = false,
  });

  @override
  State<_ApolloFocusItem> createState() => _ApolloFocusItemState();
}

class _ApolloFocusItemState extends State<_ApolloFocusItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (widget.blockDown && event.logicalKey == LogicalKeyboardKey.arrowDown) return KeyEventResult.handled;
          if (widget.blockUp && event.logicalKey == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(9),
          onFocusChange: (f) {
            setState(() => _focused = f);
            if (f && widget.onFocus != null) widget.onFocus!();
          },
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: _focused ? const Color(0xFF4FC3F7) : Colors.transparent, width: 2.5),
            ),
            child: widget.child,
          ),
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
  final bool blockUp;
  final bool blockDown;

  const _ApolloButton({
    this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.danger = false,
    this.compact = false,
    this.blockUp = false,
    this.blockDown = false,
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

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (widget.blockDown && event.logicalKey == LogicalKeyboardKey.arrowDown) return KeyEventResult.handled;
          if (widget.blockUp && event.logicalKey == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onFocusChange: (f) => setState(() => _focused = f),
          onTap: widget.onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 12 : 16, vertical: widget.compact ? 7 : 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 17, color: Colors.white),
                  const SizedBox(width: 7),
                ],
                Text(widget.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
