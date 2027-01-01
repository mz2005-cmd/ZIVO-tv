import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'zivo_prefs.dart';
import 'plex_service.dart';

const String kGithubRepo = 'mz2005-cmd/ZIVO-tv';
const String kLatestReleaseApi = 'https://api.github.com/repos/$kGithubRepo/releases/latest';
const String kPortalUrl = 'https://mz2005-cmd.github.io/ZIVO-tv/upgrade.html';

const String kBakedAppVersion = String.fromEnvironment('ZIVO_APP_VERSION', defaultValue: '');
const String kBakedBuildNumber = String.fromEnvironment('ZIVO_BUILD_NUMBER', defaultValue: '');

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
const String kSharedStalkerPortalKey = 'zivo_stalker_portal';
const String kSharedStalkerMacKey = 'zivo_stalker_mac';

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
  int _selectedTab = 0;

  late bool _hwDecoding;
  late String _viewMode;
  String _defaultHome = 'home';
  bool _autostartLive = false;
  bool _animations = true;
  String _accentColor = 'red';
  String _bufferSize = 'Medium';
  bool _autoReconnect = true;
  String _streamFormat = 'ts';
  String _userAgent = 'IPTVSmartersPlayer';
  String _defaultSub = 'English';
  String _subSize = 'Medium';
  String _defaultAudio = 'English';

  bool _parentalEnabled = false;
  String _parentalPin = '0000';

  String _tmdbApiKey = '';
  String _xtreamName = '';
  String _xtreamServer = '';
  String _xtreamUser = '';
  String _xtreamPass = '';
  String _stalkerPortal = '';
  String _stalkerMac = '';
  String _plexServerName = '';
  String _plexServerUrl = '';

  String _installedVersion = '1.0.0';
  String _installedBuild = '1';
  String _latestVersion = 'Checking...';
  String _latestApkUrl = '';
  bool _updateAvailable = false;
  String _updateStatus = '';
  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  double? _downloadProgress;
  String _downloadDetail = '';

  static const _tabs = [
    (Icons.dashboard_customize, 'General & Home'),
    (Icons.playlist_play, 'Playlists & APIs'),
    (Icons.tune, 'Playback'),
    (Icons.lock, 'Parental'),
    (Icons.storage, 'Storage & Account'),
    (Icons.system_update, 'About & Updates'),
  ];

  @override
  void initState() {
    super.initState();
    _hwDecoding = widget.useHardwareDecoding;
    _viewMode = widget.viewMode;
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final tmdb = await ZivoPrefs.getTmdbApiKey();
    final plexCfg = await PlexService.getSavedConfig();

    String version = kBakedAppVersion;
    String buildNum = kBakedBuildNumber;
    if (version.isEmpty || buildNum.isEmpty) {
      try {
        final info = await PackageInfo.fromPlatform();
        if (version.isEmpty) version = info.version;
        if (buildNum.isEmpty) buildNum = info.buildNumber;
      } catch (_) {}
    }
    if (version.isEmpty) version = '1.0.0';
    if (buildNum.isEmpty) buildNum = '1';

    if (!mounted) return;
    setState(() {
      _defaultHome = prefs.getString(kPrefDefaultHome) ?? 'home';
      _autostartLive = prefs.getBool(kPrefAutostartLive) ?? false;
      _animations = prefs.getBool(kPrefAnimations) ?? true;
      _accentColor = prefs.getString(kPrefAccentColor) ?? 'red';
      _bufferSize = prefs.getString(kPrefBufferSize) ?? 'Medium';
      _autoReconnect = prefs.getBool(kPrefAutoReconnect) ?? true;
      _streamFormat = prefs.getString(kPrefStreamFormat) ?? 'ts';
      _userAgent = prefs.getString(kPrefUserAgent) ?? 'IPTVSmartersPlayer';
      _defaultSub = prefs.getString(kPrefDefaultSub) ?? 'English';
      _subSize = prefs.getString(kPrefSubSize) ?? 'Medium';
      _defaultAudio = prefs.getString(kPrefDefaultAudio) ?? 'English';
      _parentalEnabled = prefs.getBool(kPrefParentalEnabled) ?? false;
      _parentalPin = prefs.getString(kPrefParentalPin) ?? '0000';
      _tmdbApiKey = tmdb;
      _xtreamName = prefs.getString(kSharedXtreamNameKey) ?? '';
      _xtreamServer = prefs.getString(kSharedXtreamServerKey) ?? '';
      _xtreamUser = prefs.getString(kSharedXtreamUserKey) ?? '';
      _xtreamPass = prefs.getString(kSharedXtreamPassKey) ?? '';
      _stalkerPortal = prefs.getString(kSharedStalkerPortalKey) ?? '';
      _stalkerMac = prefs.getString(kSharedStalkerMacKey) ?? '';
      _plexServerName = plexCfg['serverName'] ?? '';
      _plexServerUrl = plexCfg['serverUrl'] ?? '';
      _installedVersion = version;
      _installedBuild = buildNum;
    });

    _checkLatestVersionOnly();
  }

  Future<void> _saveString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
    widget.onSettingsChanged();
  }

  Future<void> _saveBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    widget.onSettingsChanged();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  // ---------------- PLEX MEDIA SERVER (plex.tv/link PIN LOGIN) ----------------

  Future<void> _openPlexDialog() async {
    if (_plexServerUrl.isNotEmpty) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF151C2C),
          title: const Text('Plex Media Server', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Connected Server: ${_plexServerName.isNotEmpty ? _plexServerName : "Plex"}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(_plexServerUrl, style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.amberAccent),
              onPressed: () {
                Navigator.pop(ctx);
                _startPlexPinLogin();
              },
              child: const Text('Switch / Re-link'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: resolveZivoAccent(_accentColor),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await PlexService.clearConfig();
                if (mounted) {
                  setState(() {
                    _plexServerName = '';
                    _plexServerUrl = '';
                  });
                }
                widget.onSettingsChanged();
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('Plex disconnected.');
              },
              child: const Text('Disconnect'),
            ),
          ],
        ),
      );
    } else {
      await _startPlexPinLogin();
    }
  }

  Future<void> _startPlexPinLogin() async {
    String pinCode = '';
    String status = 'Requesting sign-in code from plex.tv...';
    String errorText = '';
    List<PlexServerInfo> discoveredServers = [];
    Timer? pollTimer;
    bool initialized = false;
    bool pollingBusy = false;
    bool dialogClosed = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          if (!initialized) {
            initialized = true;
            PlexService.requestPin().then((pin) {
              if (dialogClosed) return;
              setDlg(() {
                pinCode = pin.code;
                status = 'Waiting for authorization at plex.tv/link...';
              });

              pollTimer = Timer.periodic(const Duration(seconds: 3), (t) async {
                if (dialogClosed || pollingBusy) return;
                pollingBusy = true;
                try {
                  final token = await PlexService.pollPinToken(pin.id);
                  if (token != null && token.isNotEmpty) {
                    t.cancel();
                    if (dialogClosed) return;
                    setDlg(() {
                      status = 'Signed in! Discovering your Plex servers...';
                    });

                    final servers = await PlexService.discoverServers(token);
                    if (dialogClosed) return;

                    if (servers.isEmpty) {
                      setDlg(() {
                        errorText = 'No Plex Media Servers found on this account.';
                        status = '';
                      });
                    } else if (servers.length == 1) {
                      final s = servers.first;
                      await PlexService.saveConfig(
                        token: s.accessToken,
                        serverUrl: s.uri,
                        serverName: s.name,
                      );
                      if (mounted) {
                        setState(() {
                          _plexServerName = s.name;
                          _plexServerUrl = s.uri;
                        });
                      }
                      widget.onSettingsChanged();
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack('Connected to Plex: ${s.name}');
                    } else {
                      setDlg(() {
                        discoveredServers = servers;
                        status = 'Select your Plex Media Server:';
                      });
                    }
                  }
                } catch (e) {
                  if (!dialogClosed) {
                    setDlg(() {
                      errorText = 'Error: $e';
                    });
                  }
                } finally {
                  pollingBusy = false;
                }
              });
            }).catchError((e) {
              if (!dialogClosed) {
                setDlg(() {
                  errorText = 'Could not reach plex.tv: $e';
                  status = '';
                });
              }
            });
          }

          return AlertDialog(
            backgroundColor: const Color(0xFF151C2C),
            title: const Row(
              children: [
                Icon(Icons.video_library, color: Color(0xFFE5A00D)),
                SizedBox(width: 10),
                Text('Sign in to Plex', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (discoveredServers.isEmpty) ...[
                    const Text(
                      '1. Open plex.tv/link on your phone or computer\n2. Sign in to Plex and enter this 4-character code:',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1525),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE5A00D), width: 2),
                      ),
                      child: pinCode.isEmpty
                          ? const SizedBox(
                              width: 26,
                              height: 26,
                              child: CircularProgressIndicator(color: Color(0xFFE5A00D), strokeWidth: 3),
                            )
                          : Text(
                              pinCode,
                              style: const TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 12,
                                color: Colors.white,
                              ),
                            ),
                    ),
                    const SizedBox(height: 14),
                    if (status.isNotEmpty)
                      Text(status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.cyanAccent, fontSize: 13)),
                    if (errorText.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(errorText, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                      ),
                  ] else ...[
                    Text(status, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 220,
                      child: ListView.separated(
                        itemCount: discoveredServers.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final srv = discoveredServers[idx];
                          return _SettingsRow(
                            icon: srv.isLocal ? Icons.home : Icons.cloud,
                            title: srv.name,
                            subtitle: '${srv.isLocal ? "Local" : "Remote"} • ${srv.uri}',
                            onTap: () async {
                              await PlexService.saveConfig(
                                token: srv.accessToken,
                                serverUrl: srv.uri,
                                serverName: srv.name,
                              );
                              if (mounted) {
                                setState(() {
                                  _plexServerName = srv.name;
                                  _plexServerUrl = srv.uri;
                                });
                              }
                              widget.onSettingsChanged();
                              if (ctx.mounted) Navigator.pop(ctx);
                              _showSnack('Connected to Plex: ${srv.name}');
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () {
                  dialogClosed = true;
                  pollTimer?.cancel();
                  Navigator.pop(ctx);
                },
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      dialogClosed = true;
      pollTimer?.cancel();
    });
  }

  // ---------------- CUSTOMIZE HOME DASHBOARD DIALOG ----------------

  Future<void> _openCustomizeHomeDialog() async {
    final sections = await ZivoPrefs.getHomeSections();
    if (!mounted) return;
    final working = List<HomeSectionConfig>.from(sections);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: const Color(0xFF151C2C),
          title: const Text('Customize Home Dashboard', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 480,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: working.length,
              separatorBuilder: (_, __) => const Divider(color: Colors.white12, height: 1),
              itemBuilder: (_, idx) {
                final sec = working[idx];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sec.title,
                          style: TextStyle(
                            color: sec.enabled ? Colors.white : Colors.white38,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Move Up',
                        icon: const Icon(Icons.arrow_upward, color: Colors.white70, size: 20),
                        onPressed: idx == 0
                            ? null
                            : () {
                                setDlg(() {
                                  final item = working.removeAt(idx);
                                  working.insert(idx - 1, item);
                                });
                              },
                      ),
                      IconButton(
                        tooltip: 'Move Down',
                        icon: const Icon(Icons.arrow_downward, color: Colors.white70, size: 20),
                        onPressed: idx == working.length - 1
                            ? null
                            : () {
                                setDlg(() {
                                  final item = working.removeAt(idx);
                                  working.insert(idx + 1, item);
                                });
                              },
                      ),
                      Switch(
                        value: sec.enabled,
                        activeColor: resolveZivoAccent(_accentColor),
                        onChanged: (v) {
                          setDlg(() => working[idx] = sec.copyWith(enabled: v));
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              onPressed: () async {
                await ZivoPrefs.resetHomeSections();
                final def = await ZivoPrefs.getHomeSections();
                setDlg(() {
                  working
                    ..clear()
                    ..addAll(def);
                });
              },
              child: const Text('Reset Default'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: resolveZivoAccent(_accentColor),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await ZivoPrefs.saveHomeSections(working);
                widget.onSettingsChanged();
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('Home Dashboard layout saved.');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- TMDB API KEY DIALOG ----------------

  Future<void> _openTmdbDialog() async {
    final ctrl = TextEditingController(text: _tmdbApiKey);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('TMDB API Key', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Paste your TMDB v3 API key (optional)',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final val = ctrl.text.trim();
              await ZivoPrefs.setTmdbApiKey(val);
              if (mounted) setState(() => _tmdbApiKey = val);
              widget.onSettingsChanged();
              if (ctx.mounted) Navigator.pop(ctx);
              _showSnack(val.isEmpty ? 'TMDB key cleared.' : 'TMDB API key saved.');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------------- XTREAM CODES DIALOG ----------------

  Future<void> _openXtreamDialog() async {
    final nameCtrl = TextEditingController(text: _xtreamName);
    final serverCtrl = TextEditingController(text: _xtreamServer);
    final userCtrl = TextEditingController(text: _xtreamUser);
    final passCtrl = TextEditingController(text: _xtreamPass);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Xtream Codes Login', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Playlist Label', labelStyle: TextStyle(color: Colors.white60)),
                ),
                TextField(
                  controller: serverCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Server URL (http://...)', labelStyle: TextStyle(color: Colors.white60)),
                ),
                TextField(
                  controller: userCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Username', labelStyle: TextStyle(color: Colors.white60)),
                ),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Password', labelStyle: TextStyle(color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              final n = nameCtrl.text.trim();
              final s = serverCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
              final u = userCtrl.text.trim();
              final p = passCtrl.text.trim();
              await prefs.setString(kSharedXtreamNameKey, n);
              await prefs.setString(kSharedXtreamServerKey, s);
              await prefs.setString(kSharedXtreamUserKey, u);
              await prefs.setString(kSharedXtreamPassKey, p);
              if (mounted) {
                setState(() {
                  _xtreamName = n;
                  _xtreamServer = s;
                  _xtreamUser = u;
                  _xtreamPass = p;
                });
              }
              await widget.onPlaylistsUpdated(null);
              widget.onSettingsChanged();
              if (ctx.mounted) Navigator.pop(ctx);
              _showSnack('Xtream Codes credentials saved.');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------------- STALKER / MAG PORTAL DIALOG ----------------

  Future<void> _openStalkerDialog() async {
    final nameCtrl = TextEditingController(text: 'Stalker Portal');
    final portalCtrl = TextEditingController(text: _stalkerPortal);
    final macCtrl = TextEditingController(text: _stalkerMac);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Add Stalker / MAG Portal', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Playlist Label',
                    labelStyle: TextStyle(color: Colors.white60),
                  ),
                ),
                TextField(
                  controller: portalCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Portal URL (http://server:port/c/)',
                    labelStyle: TextStyle(color: Colors.white60),
                  ),
                ),
                TextField(
                  controller: macCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'MAC Address (00:1A:79:XX:XX:XX)',
                    labelStyle: TextStyle(color: Colors.white60),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim().isEmpty ? 'Stalker Portal' : nameCtrl.text.trim();
              final portal = portalCtrl.text.trim();
              final mac = macCtrl.text.trim().toUpperCase();
              if (portal.isEmpty || mac.isEmpty) return;

              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(kSharedStalkerPortalKey, portal);
              await prefs.setString(kSharedStalkerMacKey, mac);

              final raw = prefs.getString(kSharedCustomPlaylistsKey);
              final list = raw != null && raw.isNotEmpty
                  ? List.from(jsonDecode(raw) as List)
                  : [];
              final id = 'stalker_${DateTime.now().millisecondsSinceEpoch}';
              final encodedUrl = 'stalker://${Uri.encodeComponent(portal)}|${Uri.encodeComponent(mac)}';
              list.add({'id': id, 'name': name, 'url': encodedUrl});
              await prefs.setString(kSharedCustomPlaylistsKey, jsonEncode(list));

              if (mounted) {
                setState(() {
                  _stalkerPortal = portal;
                  _stalkerMac = mac;
                });
              }
              await widget.onPlaylistsUpdated(id);
              widget.onSettingsChanged();
              if (ctx.mounted) Navigator.pop(ctx);
              _showSnack('Added Stalker Portal "$name".');
            },
            child: const Text('Add & Load'),
          ),
        ],
      ),
    );
  }

  // ---------------- ADD CUSTOM M3U DIALOG ----------------

  Future<void> _openAddM3uDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Add Custom M3U URL', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'Playlist Name', labelStyle: TextStyle(color: Colors.white60)),
              ),
              TextField(
                controller: urlCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'M3U URL (https://...)', labelStyle: TextStyle(color: Colors.white60)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim();
              final url = urlCtrl.text.trim();
              if (name.isEmpty || url.isEmpty) return;
              final prefs = await SharedPreferences.getInstance();
              final raw = prefs.getString(kSharedCustomPlaylistsKey);
              final list = raw != null && raw.isNotEmpty
                  ? List.from(jsonDecode(raw) as List)
                  : [];
              final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
              list.add({'id': id, 'name': name, 'url': url});
              await prefs.setString(kSharedCustomPlaylistsKey, jsonEncode(list));
              await widget.onPlaylistsUpdated(id);
              if (ctx.mounted) Navigator.pop(ctx);
              _showSnack('Added playlist "$name".');
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  // ---------------- USER-AGENT / PIN DIALOGS ----------------

  Future<void> _openUserAgentDialog() async {
    final ctrl = TextEditingController(text: _userAgent);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Custom User-Agent', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final v = ctrl.text.trim().isEmpty ? 'IPTVSmartersPlayer' : ctrl.text.trim();
              setState(() => _userAgent = v);
              await _saveString(kPrefUserAgent, v);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _openPinDialog() async {
    final ctrl = TextEditingController(text: _parentalPin);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Set Parental PIN (4 digits)', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: resolveZivoAccent(_accentColor),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final v = ctrl.text.trim();
              if (v.length == 4) {
                setState(() => _parentalPin = v);
                await _saveString(kPrefParentalPin, v);
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('Parental PIN updated.');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------------- GITHUB APK SELF-UPDATER (WITH LIVE PROGRESS BAR) ----------------

  bool _isNewerVersion(String latestRaw, String currentRaw) {
    List<int> parseParts(String s) {
      final clean = s.trim().toLowerCase().replaceFirst(RegExp(r'^v'), '').split('+').first.split('-').first;
      return clean.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    }

    final latest = parseParts(latestRaw);
    final current = parseParts(currentRaw);
    final maxLen = latest.length > current.length ? latest.length : current.length;
    for (int i = 0; i < maxLen; i++) {
      final l = i < latest.length ? latest[i] : 0;
      final c = i < current.length ? current[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  Future<void> _checkLatestVersionOnly() async {
    if (!mounted) return;
    setState(() {
      _checkingUpdate = true;
      _latestVersion = 'Checking...';
      _updateStatus = '';
    });
    try {
      final resp = await http.get(Uri.parse(kLatestReleaseApi)).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        if (mounted) {
          setState(() {
            _latestVersion = 'Unavailable (HTTP ${resp.statusCode})';
            _updateAvailable = false;
            _checkingUpdate = false;
          });
        }
        return;
      }
      final data = jsonDecode(resp.body) as Map;
      final tag = (data['tag_name'] ?? '').toString().trim();
      final assets = (data['assets'] as List?) ?? [];
      String apkUrl = '';
      for (final a in assets) {
        if (a is Map && (a['name'] ?? '').toString().endsWith('.apk')) {
          apkUrl = (a['browser_download_url'] ?? '').toString();
          break;
        }
      }

      final hasUpdate = tag.isNotEmpty && _isNewerVersion(tag, _installedVersion) && apkUrl.isNotEmpty;
      if (mounted) {
        setState(() {
          _latestVersion = tag.isEmpty ? 'No release found' : tag;
          _latestApkUrl = apkUrl;
          _updateAvailable = hasUpdate;
          _updateStatus = hasUpdate
              ? 'Newer version $tag is ready to install.'
              : 'You are already on the latest version.';
          _checkingUpdate = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _latestVersion = 'Check failed';
          _updateAvailable = false;
          _updateStatus = 'Could not reach GitHub: $e';
          _checkingUpdate = false;
        });
      }
    }
  }

  Future<void> _downloadAndInstallLatest() async {
    if (!_updateAvailable || _latestApkUrl.isEmpty || _downloadingUpdate) return;
    if (!Platform.isAndroid) {
      setState(() => _updateStatus = 'APK installation is only supported on Android / Firestick / Shield.');
      return;
    }

    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0.0;
      _downloadDetail = 'Connecting to GitHub...';
      _updateStatus = 'Downloading $_latestVersion...';
    });

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', Uri.parse(_latestApkUrl));
      final response = await client.send(request).timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final totalBytes = response.contentLength ?? 0;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/zivo_update.apk');
      if (await file.exists()) await file.delete();
      sink = file.openWrite();

      int receivedBytes = 0;
      int lastUpdateMs = 0;

      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastUpdateMs >= 120 || (totalBytes > 0 && receivedBytes >= totalBytes)) {
          lastUpdateMs = nowMs;
          final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          if (mounted) {
            setState(() {
              if (totalBytes > 0) {
                final ratio = (receivedBytes / totalBytes).clamp(0.0, 1.0);
                final pct = (ratio * 100).round();
                final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
                _downloadProgress = ratio;
                _downloadDetail = '$pct%  •  $mbDone MB / $mbTotal MB';
              } else {
                _downloadProgress = null;
                _downloadDetail = '$mbDone MB downloaded...';
              }
            });
          }
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (mounted) {
        setState(() {
          _downloadProgress = 1.0;
          _downloadDetail = 'Download complete — opening installer...';
          _updateStatus = 'Launching installer for $_latestVersion...';
          _downloadingUpdate = false;
        });
      }
      await OpenFilex.open(file.path);
    } catch (e) {
      if (mounted) {
        setState(() {
          _updateStatus = 'Download failed: $e';
          _downloadDetail = '';
          _downloadProgress = null;
          _downloadingUpdate = false;
        });
      }
    } finally {
      await sink?.close();
      client.close();
    }
  }

  Widget _buildRightPane() {
    final accent = resolveZivoAccent(_accentColor);
    switch (_selectedTab) {
      case 0: // General & Home
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.dashboard_customize,
              title: 'Customize Home Dashboard',
              subtitle: 'Show, hide, and reorder Home rows (Continue Watching, Top 10, VOD)',
              trailing: const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: _openCustomizeHomeDialog,
            ),
            _SettingsRow(
              icon: Icons.home,
              title: 'Default Landing Screen',
              subtitle: _defaultHome.toUpperCase(),
              onTap: () async {
                const opts = ['home', 'live', 'movies', 'series'];
                final next = opts[(opts.indexOf(_defaultHome) + 1) % opts.length];
                setState(() => _defaultHome = next);
                await _saveString(kPrefDefaultHome, next);
              },
            ),
            _SettingsRow(
              icon: Icons.view_quilt,
              title: 'Live TV View Mode',
              subtitle: _viewMode,
              onTap: () async {
                const opts = ['split', 'list', 'grid'];
                final idx = opts.indexOf(_viewMode);
                final next = opts[(idx + 1) % opts.length];
                setState(() => _viewMode = next);
                await widget.onViewModeChanged(next);
              },
            ),
            _SettingsRow(
              icon: Icons.palette,
              title: 'Accent Color',
              subtitle: _accentColor.toUpperCase(),
              trailing: CircleAvatar(radius: 10, backgroundColor: accent),
              onTap: () async {
                const colors = ['red', 'blue', 'gold', 'purple', 'emerald'];
                final next = colors[(colors.indexOf(_accentColor) + 1) % colors.length];
                setState(() => _accentColor = next);
                await _saveString(kPrefAccentColor, next);
              },
            ),
            _SettingsRow(
              icon: Icons.play_circle,
              title: 'Autostart Last Live Channel',
              subtitle: _autostartLive ? 'Enabled' : 'Disabled',
              trailing: Switch(
                value: _autostartLive,
                activeColor: accent,
                onChanged: (v) async {
                  setState(() => _autostartLive = v);
                  await _saveBool(kPrefAutostartLive, v);
                },
              ),
              onTap: () async {
                final v = !_autostartLive;
                setState(() => _autostartLive = v);
                await _saveBool(kPrefAutostartLive, v);
              },
            ),
            _SettingsRow(
              icon: Icons.animation,
              title: 'UI Animations',
              subtitle: _animations ? 'Enabled' : 'Reduced',
              trailing: Switch(
                value: _animations,
                activeColor: accent,
                onChanged: (v) async {
                  setState(() => _animations = v);
                  await _saveBool(kPrefAnimations, v);
                },
              ),
              onTap: () async {
                final v = !_animations;
                setState(() => _animations = v);
                await _saveBool(kPrefAnimations, v);
              },
            ),
          ],
        );

      case 1: // Playlists & APIs
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.video_library,
              title: 'Plex Media Server (Movies & TV Shows)',
              subtitle: _plexServerUrl.isEmpty
                  ? 'Sign in with plex.tv/link 4-character PIN'
                  : 'Connected: ${_plexServerName.isNotEmpty ? _plexServerName : _plexServerUrl}',
              trailing: _plexServerUrl.isNotEmpty
                  ? const Icon(Icons.check_circle, color: Color(0xFFE5A00D))
                  : const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: _openPlexDialog,
            ),
            _SettingsRow(
              icon: Icons.add_link,
              title: 'Add Custom M3U Playlist',
              subtitle: '${widget.playlistsCount} active playlists',
              onTap: _openAddM3uDialog,
            ),
            _SettingsRow(
              icon: Icons.dns,
              title: 'Xtream Codes Account',
              subtitle: _xtreamServer.isEmpty ? 'Not configured' : '$_xtreamName ($_xtreamServer)',
              onTap: _openXtreamDialog,
            ),
            _SettingsRow(
              icon: Icons.router,
              title: 'Add Stalker / MAG Portal',
              subtitle: _stalkerPortal.isEmpty
                  ? 'Connect using Portal URL & MAC address'
                  : 'Last added: $_stalkerPortal ($_stalkerMac)',
              onTap: _openStalkerDialog,
            ),
            _SettingsRow(
              icon: Icons.movie_filter,
              title: 'TMDB API Key (Cast & Ratings)',
              subtitle: _tmdbApiKey.isEmpty ? 'Not set — tap to add v3 key' : 'Configured (••••••••)',
              onTap: _openTmdbDialog,
            ),
          ],
        );

      case 2: // Playback
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.memory,
              title: 'Hardware Video Decoding',
              subtitle: _hwDecoding ? 'Hardware (Recommended)' : 'Software',
              trailing: Switch(
                value: _hwDecoding,
                activeColor: accent,
                onChanged: (v) async {
                  setState(() => _hwDecoding = v);
                  await widget.onDecoderChanged(v);
                },
              ),
              onTap: () async {
                final v = !_hwDecoding;
                setState(() => _hwDecoding = v);
                await widget.onDecoderChanged(v);
              },
            ),
            _SettingsRow(
              icon: Icons.speed,
              title: 'Buffer Size',
              subtitle: _bufferSize,
              onTap: () async {
                const sizes = ['Low', 'Medium', 'High', '4K'];
                final next = sizes[(sizes.indexOf(_bufferSize) + 1) % sizes.length];
                setState(() => _bufferSize = next);
                await _saveString(kPrefBufferSize, next);
              },
            ),
            _SettingsRow(
              icon: Icons.video_settings,
              title: 'Xtream Stream Format',
              subtitle: _streamFormat.toUpperCase(),
              onTap: () async {
                final next = _streamFormat == 'ts' ? 'm3u8' : 'ts';
                setState(() => _streamFormat = next);
                await _saveString(kPrefStreamFormat, next);
              },
            ),
            _SettingsRow(
              icon: Icons.refresh,
              title: 'Auto-Reconnect on Stream Drop',
              subtitle: _autoReconnect ? 'Enabled' : 'Disabled',
              trailing: Switch(
                value: _autoReconnect,
                activeColor: accent,
                onChanged: (v) async {
                  setState(() => _autoReconnect = v);
                  await _saveBool(kPrefAutoReconnect, v);
                },
              ),
              onTap: () async {
                final v = !_autoReconnect;
                setState(() => _autoReconnect = v);
                await _saveBool(kPrefAutoReconnect, v);
              },
            ),
            _SettingsRow(
              icon: Icons.http,
              title: 'HTTP User-Agent',
              subtitle: _userAgent,
              onTap: _openUserAgentDialog,
            ),
            _SettingsRow(
              icon: Icons.subtitles,
              title: 'Default Subtitle Language / Size',
              subtitle: '$_defaultSub • $_subSize',
              onTap: () async {
                const sizes = ['Small', 'Medium', 'Large'];
                final next = sizes[(sizes.indexOf(_subSize) + 1) % sizes.length];
                setState(() => _subSize = next);
                await _saveString(kPrefSubSize, next);
              },
            ),
            _SettingsRow(
              icon: Icons.audiotrack,
              title: 'Default Audio Language',
              subtitle: _defaultAudio,
              onTap: () async {
                const langs = ['English', 'Urdu', 'Arabic', 'Hindi', 'Spanish'];
                final next = langs[(langs.indexOf(_defaultAudio) + 1) % langs.length];
                setState(() => _defaultAudio = next);
                await _saveString(kPrefDefaultAudio, next);
              },
            ),
          ],
        );

      case 3: // Parental
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.lock,
              title: 'Enable Parental Controls',
              subtitle: _parentalEnabled ? 'PIN required for locked categories' : 'Disabled',
              trailing: Switch(
                value: _parentalEnabled,
                activeColor: accent,
                onChanged: (v) async {
                  setState(() => _parentalEnabled = v);
                  await _saveBool(kPrefParentalEnabled, v);
                },
              ),
              onTap: () async {
                final v = !_parentalEnabled;
                setState(() => _parentalEnabled = v);
                await _saveBool(kPrefParentalEnabled, v);
              },
            ),
            _SettingsRow(
              icon: Icons.pin,
              title: 'Change Parental PIN',
              subtitle: 'Current PIN: ****',
              onTap: _openPinDialog,
            ),
          ],
        );

      case 4: // Storage & Account
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.person,
              title: widget.userEmail.isEmpty ? 'Sign In' : widget.userEmail,
              subtitle: widget.isProAccount ? 'ZIVO Pro Active' : 'Standard Account',
              onTap: widget.userEmail.isEmpty ? widget.onOpenLogin : () async => widget.onLogout(),
            ),
            _SettingsRow(
              icon: Icons.visibility,
              title: 'Restore Hidden Channels',
              subtitle: '${widget.hiddenChannelsCount} hidden • ${widget.favoritesCount} favorites',
              onTap: () async {
                await widget.onRestoreHiddenChannels();
                _showSnack('Hidden channels restored.');
              },
            ),
            _SettingsRow(
              icon: Icons.cleaning_services,
              title: 'Clear Playlist & Image Cache',
              subtitle: 'Forces fresh download on next load',
              onTap: () async {
                await widget.onClearCache();
                _showSnack('Cache cleared.');
              },
            ),
            _SettingsRow(
              icon: Icons.history,
              title: 'Clear Search History',
              subtitle: 'Removes saved global search queries',
              onTap: () async {
                await ZivoPrefs.clearSearchHistory();
                await widget.onClearSearchHistory();
                _showSnack('Search history cleared.');
              },
            ),
            _SettingsRow(
              icon: Icons.delete_forever,
              title: 'Reset All User Data',
              subtitle: 'Clears playlists, favorites, and settings',
              onTap: () async {
                await widget.onClearAllUserData();
                _showSnack('All user data reset.');
              },
            ),
          ],
        );

      case 5: // About & Updates
      default:
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _SettingsRow(
              icon: Icons.verified_outlined,
              title: 'Current Installed Version',
              subtitle: 'v$_installedVersion (Build $_installedBuild)  •  $kGithubRepo',
              enabled: false,
              onTap: () {},
            ),
            _SettingsRow(
              icon: Icons.cloud_outlined,
              title: 'Latest Version on GitHub',
              subtitle: _checkingUpdate
                  ? 'Checking GitHub releases...'
                  : '$_latestVersion  •  ${_updateStatus.isEmpty ? "Tap to re-check" : _updateStatus}',
              trailing: const Icon(Icons.refresh, color: Colors.white54),
              onTap: _checkingUpdate || _downloadingUpdate ? () {} : _checkLatestVersionOnly,
            ),
            _SettingsRow(
              icon: _downloadingUpdate ? Icons.downloading : Icons.system_update,
              title: _downloadingUpdate
                  ? 'Downloading $_latestVersion...'
                  : (_updateAvailable ? 'Download & Install $_latestVersion' : 'Download & Install Latest'),
              subtitle: _downloadingUpdate
                  ? (_downloadDetail.isEmpty ? 'Starting download...' : _downloadDetail)
                  : (_updateAvailable
                      ? 'Tap once to download and install the newer APK'
                      : 'Button activates automatically when a newer version is available'),
              enabled: _updateAvailable && !_downloadingUpdate,
              highlightColor: (_updateAvailable || _downloadingUpdate) ? accent : null,
              onTap: _downloadAndInstallLatest,
            ),
            if (_downloadingUpdate)
              Container(
                margin: const EdgeInsets.only(top: 6, bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF151C2C),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Downloading ZIVO $_latestVersion — please wait...',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _downloadProgress,
                        minHeight: 10,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _downloadDetail.isEmpty ? 'Connecting...' : _downloadDetail,
                      style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = resolveZivoAccent(_accentColor);

    return Scaffold(
      backgroundColor: const Color(0xFF0B101D),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: const Color(0xFF0E1525),
              child: Row(
                children: [
                  _SettingsPill(
                    icon: Icons.arrow_back,
                    label: 'Back',
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 16),
                  const Text(
                    'Settings',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  // Left Category Rail
                  Container(
                    width: 240,
                    color: const Color(0xFF0E1525),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _tabs.length,
                      itemBuilder: (_, idx) {
                        final tab = _tabs[idx];
                        final selected = _selectedTab == idx;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _SettingsTabTile(
                            autofocus: idx == 0,
                            icon: tab.$1,
                            label: tab.$2,
                            selected: selected,
                            accent: accent,
                            onTap: () => setState(() => _selectedTab = idx),
                          ),
                        );
                      },
                    ),
                  ),
                  // Right Content Pane
                  Expanded(child: _buildRightPane()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsTabTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool autofocus;
  final Color accent;
  final VoidCallback onTap;

  const _SettingsTabTile({
    required this.icon,
    required this.label,
    required this.selected,
    this.autofocus = false,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_SettingsTabTile> createState() => _SettingsTabTileState();
}

class _SettingsTabTileState extends State<_SettingsTabTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select ||
                e.logicalKey == LogicalKeyboardKey.enter ||
                e.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: widget.selected
                ? widget.accent
                : (_focused ? Colors.white12 : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? Colors.white : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 20, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.label,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsRow extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool enabled;
  final Color? highlightColor;
  final VoidCallback onTap;

  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.enabled = true,
    this.highlightColor,
    required this.onTap,
  });

  @override
  State<_SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<_SettingsRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = !widget.enabled
        ? (widget.highlightColor != null ? widget.highlightColor!.withValues(alpha: 0.45) : const Color(0xFF101521))
        : (widget.highlightColor != null
            ? widget.highlightColor!
            : (_focused ? const Color(0xFF1F2B45) : const Color(0xFF151C2C)));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Focus(
        canRequestFocus: widget.enabled,
        skipTraversal: !widget.enabled,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (_, e) {
          if (widget.enabled &&
              e is KeyDownEvent &&
              (e.logicalKey == LogicalKeyboardKey.select ||
                  e.logicalKey == LogicalKeyboardKey.enter ||
                  e.logicalKey == LogicalKeyboardKey.gameButtonA)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused && widget.enabled ? Colors.white : Colors.white12,
                width: _focused && widget.enabled ? 2 : 1,
              ),
            ),
            child: Opacity(
              opacity: widget.enabled ? 1.0 : 0.65,
              child: Row(
                children: [
                  Icon(widget.icon, color: Colors.white70, size: 22),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  if (widget.trailing != null) ExcludeFocus(child: widget.trailing!),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsPill extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SettingsPill({required this.icon, required this.label, required this.onTap});

  @override
  State<_SettingsPill> createState() => _SettingsPillState();
}

class _SettingsPillState extends State<_SettingsPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select ||
                e.logicalKey == LogicalKeyboardKey.enter ||
                e.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _focused ? Colors.white24 : const Color(0xFF1A2236),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _focused ? Colors.white : Colors.white12,
              width: _focused ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 17, color: Colors.white),
              const SizedBox(width: 6),
              Text(widget.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
