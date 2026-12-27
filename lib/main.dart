import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// MONETIZATION & AUTH CONTROLS (Flip kEnablePaywall to true when ready!)
// ============================================================================
const bool kEnablePaywall = false;
const int kFreeFavoriteLimit = 5;
const String kUpgradeWebUrl = 'https://mz2005-cmd.github.io/ZIVO-tv/upgrade.html';
const String kAuthApiUrl = 'https://auth.yourdomain.com'; // Future Docker FastAPI + Cloudflare Tunnel

// Local storage keys
const String kFavoritesPrefsKey = 'zivo_favorite_urls';
const String kHistoryPrefsKey = 'zivo_history_urls';
const String kHiddenPrefsKey = 'zivo_hidden_urls';
const String kCustomPlaylistsPrefsKey = 'zivo_custom_playlists';
const String kActivePlaylistIdPrefsKey = 'zivo_active_playlist_id';
const String kHwDecPrefsKey = 'zivo_hw_decoding';
const String kViewModePrefsKey = 'zivo_view_mode'; // 'list' or 'grid'
const String kProStatusPrefsKey = 'zivo_is_pro';
const String kUserEmailPrefsKey = 'zivo_user_email';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
    DeviceOrientation.portraitUp,
  ]);
  runApp(const ZivoApp());
}

class ZivoApp extends StatelessWidget {
  const ZivoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
      },
      child: MaterialApp(
        title: 'ZIVO',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF101014),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFE50914),
            secondary: Color(0xFFFF7A00),
          ),
          useMaterial3: true,
        ),
        home: const HomeScreen(),
      ),
    );
  }
}

class PlaylistSource {
  final String id;
  final String name;
  final String url;
  final bool isPreset;

  const PlaylistSource({
    required this.id,
    required this.name,
    required this.url,
    this.isPreset = false,
  });

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'url': url};

  factory PlaylistSource.fromJson(Map<String, dynamic> json) => PlaylistSource(
        id: json['id'] as String,
        name: json['name'] as String,
        url: json['url'] as String,
        isPreset: false,
      );
}

const List<PlaylistSource> kPresetPlaylists = [
  PlaylistSource(id: 'preset_global', name: 'Global (All)', url: 'https://iptv-org.github.io/iptv/index.m3u', isPreset: true),
  PlaylistSource(id: 'preset_english', name: 'English only', url: 'https://iptv-org.github.io/iptv/languages/eng.m3u', isPreset: true),
  PlaylistSource(id: 'preset_urdu', name: 'Urdu only', url: 'https://iptv-org.github.io/iptv/languages/urd.m3u', isPreset: true),
  PlaylistSource(id: 'preset_arabic', name: 'Arabic only', url: 'https://iptv-org.github.io/iptv/languages/ara.m3u', isPreset: true),
  PlaylistSource(id: 'preset_us', name: 'United States', url: 'https://iptv-org.github.io/iptv/countries/us.m3u', isPreset: true),
  PlaylistSource(id: 'preset_uk', name: 'United Kingdom', url: 'https://iptv-org.github.io/iptv/countries/uk.m3u', isPreset: true),
  PlaylistSource(id: 'preset_in', name: 'India', url: 'https://iptv-org.github.io/iptv/countries/in.m3u', isPreset: true),
  PlaylistSource(id: 'preset_pk', name: 'Pakistan', url: 'https://iptv-org.github.io/iptv/countries/pk.m3u', isPreset: true),
  PlaylistSource(id: 'preset_sa', name: 'Saudi Arabia', url: 'https://iptv-org.github.io/iptv/countries/sa.m3u', isPreset: true),
  PlaylistSource(id: 'preset_eg', name: 'Egypt', url: 'https://iptv-org.github.io/iptv/countries/eg.m3u', isPreset: true),
  PlaylistSource(id: 'preset_tr', name: 'Turkey', url: 'https://iptv-org.github.io/iptv/countries/tr.m3u', isPreset: true),
];

class TvChannel {
  final String name;
  final String url;
  final String logo;
  final String category;
  final String countryCode;
  final String advertisedQuality;

  const TvChannel({
    required this.name,
    required this.url,
    required this.logo,
    required this.category,
    required this.countryCode,
    required this.advertisedQuality,
  });
}

class CategoryInfo {
  final String id;
  final String title;
  final IconData icon;
  final Color color;

  const CategoryInfo({
    required this.id,
    required this.title,
    required this.icon,
    required this.color,
  });
}

const List<CategoryInfo> kCategories = [
  CategoryInfo(id: 'All', title: 'All Channels', icon: Icons.apps, color: Color(0xFF78909C)),
  CategoryInfo(id: 'Favorites', title: 'Favorites', icon: Icons.star, color: Color(0xFFFFB300)),
  CategoryInfo(id: 'Recent', title: 'Recently Watched', icon: Icons.history, color: Color(0xFF8BC34A)),
  CategoryInfo(id: 'Kids', title: 'Kids', icon: Icons.child_care, color: Color(0xFFFF9800)),
  CategoryInfo(id: 'Movies', title: 'Movies', icon: Icons.movie, color: Color(0xFFE50914)),
  CategoryInfo(id: 'Sports', title: 'Sports', icon: Icons.sports_soccer, color: Color(0xFF4CAF50)),
  CategoryInfo(id: 'News', title: 'News', icon: Icons.newspaper, color: Color(0xFF2196F3)),
  CategoryInfo(id: 'Music', title: 'Music', icon: Icons.music_note, color: Color(0xFF9C27B0)),
  CategoryInfo(id: 'Entertainment', title: 'Entertainment', icon: Icons.tv, color: Color(0xFF00BCD4)),
];

List<TvChannel> parseM3uPlaylist(String rawText) {
  final List<TvChannel> channels = [];
  final lines = rawText.split('\n');

  final logoRegex = RegExp(r'tvg-logo="([^"]*)"');
  final groupRegex = RegExp(r'group-title="([^"]*)"');
  final countryAttrRegex = RegExp(r'tvg-country="([^"]*)"');
  final idCountryRegex = RegExp(r'tvg-id="[^"]*\.([a-zA-Z]{2})(?:@|")');
  final qualityRegex = RegExp(r'\((\d{3,4}p)\)', caseSensitive: false);

  String? currentName;
  String currentLogo = '';
  String currentGroup = '';
  String currentCountry = 'OTHER';
  String currentQuality = 'Auto';

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      currentLogo = logoRegex.firstMatch(line)?.group(1) ?? '';
      currentGroup = (groupRegex.firstMatch(line)?.group(1) ?? '').toLowerCase();

      final attrCountry = countryAttrRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      final idCountry = idCountryRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      currentCountry = (attrCountry != null && attrCountry.isNotEmpty)
          ? attrCountry
          : (idCountry != null && idCountry.isNotEmpty ? idCountry : 'OTHER');

      final commaIndex = line.lastIndexOf(',');
      currentName = commaIndex != -1 ? line.substring(commaIndex + 1).trim() : 'Unknown Channel';
      currentQuality = qualityRegex.firstMatch(currentName)?.group(1) ?? 'Auto';
    } else if (!line.startsWith('#') && currentName != null) {
      channels.add(
        TvChannel(
          name: currentName,
          url: line,
          logo: currentLogo,
          category: _mapGroupToCategory(currentGroup),
          countryCode: currentCountry,
          advertisedQuality: currentQuality,
        ),
      );
      currentName = null;
    }
  }
  return channels;
}

String _mapGroupToCategory(String rawGroup) {
  if (rawGroup.contains('kid') || rawGroup.contains('animation') || rawGroup.contains('cartoon')) {
    return 'Kids';
  }
  if (rawGroup.contains('movie') || rawGroup.contains('cinema') || rawGroup.contains('film') || rawGroup.contains('vod')) {
    return 'Movies';
  }
  if (rawGroup.contains('sport') || rawGroup.contains('cricket') || rawGroup.contains('football')) {
    return 'Sports';
  }
  if (rawGroup.contains('news')) {
    return 'News';
  }
  if (rawGroup.contains('music')) {
    return 'Music';
  }
  return 'Entertainment';
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // MediaKit Player (shared seamlessly between Split Preview and Fullscreen!)
  late Player _player;
  late VideoController _videoController;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  // Player live state
  TvChannel? _playingChannel;
  List<TvChannel> _playingContextList = [];
  int _playingIndex = -1;
  bool _isFullScreen = false;
  bool _showFsTopBar = true;
  bool _isBuffering = false;
  String? _playerError;
  int _videoWidth = 0;
  int _videoHeight = 0;
  double _playbackSpeed = 1.0;
  bool _isMuted = false;
  String _aspectMode = 'Auto'; // Auto, 16:9, 4:3, Fill
  bool _useHardwareDecoding = true;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  // App Data & UI State
  List<PlaylistSource> _customPlaylists = [];
  PlaylistSource _activePlaylist = kPresetPlaylists.first;
  List<TvChannel> _allChannels = [];
  Set<String> _favoriteUrls = {};
  List<String> _historyUrls = [];
  Set<String> _hiddenUrls = {};

  String _selectedCategory = 'All';
  String _searchQuery = '';
  String _viewMode = 'list'; // 'list' (Jadoo Split) or 'grid' (Apollo)
  bool _sidebarExpanded = false;
  bool _isLoading = true;
  String? _errorMessage;

  // Free vs Pro state
  bool _isProAccount = false;
  String _userEmail = '';

  bool get _hasProAccess => !kEnablePaywall || _isProAccount;
  List<PlaylistSource> get _allPlaylists => [...kPresetPlaylists, ..._customPlaylists];

  @override
  void initState() {
    super.initState();
    _initPlayerEngine(hardwareAcceleration: true);
    _initAppData();
  }

  void _initPlayerEngine({required bool hardwareAcceleration}) {
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();

    _player = Player();
    _videoController = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hardwareAcceleration,
      ),
    );

    _playerSubs.add(
      _player.stream.buffering.listen((buffering) {
        if (mounted && _isBuffering != buffering) {
          setState(() => _isBuffering = buffering);
        }
      }),
    );
    _playerSubs.add(
      _player.stream.width.listen((w) {
        if (mounted && w != null && w != _videoWidth) {
          setState(() => _videoWidth = w);
        }
      }),
    );
    _playerSubs.add(
      _player.stream.height.listen((h) {
        if (mounted && h != null && h != _videoHeight) {
          setState(() => _videoHeight = h);
        }
      }),
    );
    _playerSubs.add(
      _player.stream.tracks.listen((tracks) {
        if (mounted) setState(() => _tracks = tracks);
      }),
    );
    _playerSubs.add(
      _player.stream.track.listen((track) {
        if (mounted) setState(() => _activeTrack = track);
      }),
    );
    _playerSubs.add(
      _player.stream.error.listen((err) {
        if (mounted && err.isNotEmpty) {
          setState(() => _playerError = 'Stream offline or unavailable.');
        }
      }),
    );
  }

  Future<void> _switchDecoderMode(bool useHardware) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kHwDecPrefsKey, useHardware);

    final resumeChannel = _playingChannel;
    await _player.dispose();

    setState(() {
      _useHardwareDecoding = useHardware;
      _initPlayerEngine(hardwareAcceleration: useHardware);
    });

    if (resumeChannel != null) {
      await _startChannelPlayback(resumeChannel);
    }
  }

  @override
  void dispose() {
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _initAppData() async {
    final prefs = await SharedPreferences.getInstance();

    final savedFavs = prefs.getStringList(kFavoritesPrefsKey) ?? [];
    final savedHistory = prefs.getStringList(kHistoryPrefsKey) ?? [];
    final savedHidden = prefs.getStringList(kHiddenPrefsKey) ?? [];
    final savedHwDec = prefs.getBool(kHwDecPrefsKey) ?? true;
    final savedViewMode = prefs.getString(kViewModePrefsKey) ?? 'list';
    final savedPro = prefs.getBool(kProStatusPrefsKey) ?? false;
    final savedEmail = prefs.getString(kUserEmailPrefsKey) ?? '';

    final rawCustom = prefs.getString(kCustomPlaylistsPrefsKey);
    List<PlaylistSource> loadedCustom = [];
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom) as List<dynamic>;
        loadedCustom = decoded.map((e) => PlaylistSource.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }

    final savedActiveId = prefs.getString(kActivePlaylistIdPrefsKey);
    final combined = [...kPresetPlaylists, ...loadedCustom];
    final active = combined.firstWhere((p) => p.id == savedActiveId, orElse: () => kPresetPlaylists.first);

    if (savedHwDec != _useHardwareDecoding) {
      await _player.dispose();
      _initPlayerEngine(hardwareAcceleration: savedHwDec);
    }

    if (!mounted) return;
    setState(() {
      _favoriteUrls = savedFavs.toSet();
      _historyUrls = savedHistory;
      _hiddenUrls = savedHidden.toSet();
      _customPlaylists = loadedCustom;
      _activePlaylist = active;
      _useHardwareDecoding = savedHwDec;
      _viewMode = savedViewMode;
      _isProAccount = savedPro;
      _userEmail = savedEmail;
    });

    await _loadPlaylist();
  }

  Future<void> _saveCustomPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCustomPlaylistsPrefsKey, jsonEncode(_customPlaylists.map((p) => p.toJson()).toList()));
  }

  Future<void> _selectPlaylist(PlaylistSource playlist) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActivePlaylistIdPrefsKey, playlist.id);
    setState(() {
      _activePlaylist = playlist;
      _selectedCategory = 'All';
      _searchQuery = '';
    });
    await _loadPlaylist();
  }

  Future<void> _setViewMode(String mode) async {
    if (mode == 'list' && !_hasProAccess) {
      _openUpgradeDialog(highlightFeature: 'Split-Screen Live Preview');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kViewModePrefsKey, mode);
    setState(() => _viewMode = mode);
  }

  Future<void> _toggleFavorite(TvChannel channel) async {
    final alreadyFav = _favoriteUrls.contains(channel.url);
    if (!alreadyFav && !_hasProAccess && _favoriteUrls.length >= kFreeFavoriteLimit) {
      _openUpgradeDialog(highlightFeature: 'Unlimited Favorites');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (alreadyFav) {
        _favoriteUrls.remove(channel.url);
      } else {
        _favoriteUrls.add(channel.url);
      }
    });
    await prefs.setStringList(kFavoritesPrefsKey, _favoriteUrls.toList());
  }

  Future<void> _recordWatched(TvChannel channel) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _historyUrls.remove(channel.url);
      _historyUrls.insert(0, channel.url);
      if (_historyUrls.length > 15) _historyUrls = _historyUrls.sublist(0, 15);
    });
    await prefs.setStringList(kHistoryPrefsKey, _historyUrls);
  }

  Future<void> _hideChannel(TvChannel channel) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _hiddenUrls.add(channel.url);
      if (_playingChannel?.url == channel.url) {
        _isFullScreen = false;
        _playingChannel = null;
        _player.stop();
      }
    });
    await prefs.setStringList(kHiddenPrefsKey, _hiddenUrls.toList());
  }

  Future<void> _restoreHiddenChannels() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() => _hiddenUrls.clear());
    await prefs.remove(kHiddenPrefsKey);
  }

  Future<void> _loadPlaylist() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(Uri.parse(_activePlaylist.url)).timeout(const Duration(seconds: 35));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final parsed = await compute(parseM3uPlaylist, response.body);
      if (!mounted) return;
      setState(() {
        _allChannels = parsed;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not load "${_activePlaylist.name}". Check your internet connection or playlist URL.';
        _isLoading = false;
      });
    }
  }

  List<TvChannel> _getFilteredChannels() {
    final query = _searchQuery.trim().toLowerCase();

    if (_selectedCategory == 'Recent') {
      final Map<String, TvChannel> byUrl = {
        for (final ch in _allChannels)
          if (!_hiddenUrls.contains(ch.url)) ch.url: ch,
      };
      final recent = <TvChannel>[];
      for (final url in _historyUrls) {
        final ch = byUrl[url];
        if (ch != null && (query.isEmpty || ch.name.toLowerCase().contains(query))) {
          recent.add(ch);
        }
      }
      return recent;
    }

    final filtered = _allChannels.where((ch) {
      if (_hiddenUrls.contains(ch.url)) return false;
      if (_selectedCategory == 'Favorites' && !_favoriteUrls.contains(ch.url)) return false;
      if (_selectedCategory != 'All' && _selectedCategory != 'Favorites' && ch.category != _selectedCategory) {
        return false;
      }
      if (query.isNotEmpty && !ch.name.toLowerCase().contains(query)) return false;
      return true;
    }).toList();

    if (_activePlaylist.id == 'preset_global' && query.isEmpty && filtered.length > 500) {
      return filtered.take(500).toList();
    }
    return filtered;
  }

  // Jadoo 2-click logic (List mode) & 1-click logic (Grid mode)
  Future<void> _onChannelSelected(List<TvChannel> list, int index) async {
    final channel = list[index];
    final isAlreadyPlaying = _playingChannel?.url == channel.url;

    if (_viewMode == 'list' && _hasProAccess) {
      if (isAlreadyPlaying) {
        // 2nd click -> Expand smoothly to Fullscreen with ZERO rebuffering!
        setState(() {
          _isFullScreen = true;
          _showFsTopBar = true;
        });
      } else {
        // 1st click -> Play in right-side Live Preview pane
        _playingContextList = list;
        _playingIndex = index;
        await _startChannelPlayback(channel);
      }
    } else {
      // Grid mode -> Open Fullscreen immediately
      _playingContextList = list;
      _playingIndex = index;
      setState(() {
        _isFullScreen = true;
        _showFsTopBar = true;
      });
      await _startChannelPlayback(channel);
    }
  }

  Future<void> _startChannelPlayback(TvChannel channel) async {
    setState(() {
      _playingChannel = channel;
      _playerError = null;
      _isBuffering = true;
      _videoWidth = 0;
      _videoHeight = 0;
    });
    _recordWatched(channel);
    await _player.open(Media(channel.url));
    await _player.setVolume(_isMuted ? 0.0 : 100.0);
    await _player.setRate(_playbackSpeed);
  }

  Future<void> _switchChannel(int delta) async {
    if (_playingContextList.length <= 1 || _playingIndex < 0) return;
    final nextIdx = (_playingIndex + delta + _playingContextList.length) % _playingContextList.length;
    _playingIndex = nextIdx;
    await _startChannelPlayback(_playingContextList[nextIdx]);
  }

  String _liveResolutionLabel() {
    if (_videoWidth > 0 && _videoHeight > 0) {
      return '${_videoWidth}×$_videoHeight';
    }
    return _playingChannel?.advertisedQuality ?? 'Auto';
  }

  double? _resolveAspectRatio() {
    if (_aspectMode == '16:9') return 16 / 9;
    if (_aspectMode == '4:3') return 4 / 3;
    return null;
  }

  BoxFit _resolveBoxFit() {
    if (_aspectMode == 'Fill') return BoxFit.cover;
    return BoxFit.contain;
  }

  // ============================================================================
  // STREAM TOOLS (CC, Audio Tracks, Quality, Speed, Aspect, HW/SW Decoder)
  // ============================================================================
  void _openStreamToolsMenu() {
    if (_playingChannel == null) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isFav = _favoriteUrls.contains(_playingChannel!.url);
            final validSubs = _tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
            final validAudios = _tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
            final validVideos = _tracks.video.where((t) => t.id != 'auto' && t.id != 'no').toList();

            return AlertDialog(
              backgroundColor: const Color(0xFF1A1A20),
              title: Row(
                children: [
                  const Icon(Icons.tune, color: Color(0xFFE50914)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _playingChannel!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toolTile(
                        autofocus: true,
                        icon: isFav ? Icons.star : Icons.star_border,
                        iconColor: const Color(0xFFFFB300),
                        label: isFav ? 'Remove from Favorites' : 'Add to Favorites',
                        onTap: () async {
                          await _toggleFavorite(_playingChannel!);
                          setDialogState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.closed_caption,
                        iconColor: Colors.lightBlueAccent,
                        label: 'Closed Captions / Subtitles (${validSubs.length} available)',
                        onTap: () {
                          if (!_hasProAccess) {
                            Navigator.pop(dialogContext);
                            _openUpgradeDialog(highlightFeature: 'Closed Captions & Multi-Audio');
                            return;
                          }
                          Navigator.pop(dialogContext);
                          _openSubtitlePicker(validSubs);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.audiotrack,
                        iconColor: Colors.greenAccent,
                        label: 'Audio Track (${validAudios.length} available)',
                        onTap: () {
                          if (!_hasProAccess) {
                            Navigator.pop(dialogContext);
                            _openUpgradeDialog(highlightFeature: 'Closed Captions & Multi-Audio');
                            return;
                          }
                          Navigator.pop(dialogContext);
                          _openAudioPicker(validAudios);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.high_quality,
                        iconColor: Colors.amberAccent,
                        label: 'Video Quality (${_liveResolutionLabel()})',
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _openVideoQualityPicker(validVideos);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                        label: _isMuted ? 'Unmute Audio' : 'Mute Audio',
                        onTap: () async {
                          setState(() => _isMuted = !_isMuted);
                          await _player.setVolume(_isMuted ? 0.0 : 100.0);
                          setDialogState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.memory,
                        label: 'Video Decoder: ${_useHardwareDecoding ? "Hardware (Fast)" : "Software (Color Fix)"}',
                        onTap: () async {
                          Navigator.pop(dialogContext);
                          await _switchDecoderMode(!_useHardwareDecoding);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.refresh,
                        label: 'Reload Stream',
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _startChannelPlayback(_playingChannel!);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.visibility_off,
                        iconColor: Colors.redAccent,
                        label: 'Hide Dead Channel',
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _hideChannel(_playingChannel!);
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text('Playback Speed', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((speed) {
                          final active = _playbackSpeed == speed;
                          return TvFocusableCard(
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2B2B33),
                            borderRadius: 8,
                            onTap: () async {
                              setState(() => _playbackSpeed = speed);
                              await _player.setRate(speed);
                              setDialogState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Text('${speed}x', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      const Text('Screen Aspect Ratio', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Auto', '16:9', '4:3', 'Fill'].map((mode) {
                          final active = _aspectMode == mode;
                          return TvFocusableCard(
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2B2B33),
                            borderRadius: 8,
                            onTap: () {
                              setState(() => _aspectMode = mode);
                              setDialogState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Text(mode, style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openSubtitlePicker(List<SubtitleTrack> subs) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Closed Captions / Subtitles'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolTile(
                  autofocus: true,
                  icon: Icons.subtitles_off,
                  label: 'Off',
                  onTap: () {
                    _player.setSubtitleTrack(SubtitleTrack.no());
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 6),
                _toolTile(
                  icon: Icons.auto_awesome,
                  label: 'Auto',
                  onTap: () {
                    _player.setSubtitleTrack(SubtitleTrack.auto());
                    Navigator.pop(ctx);
                  },
                ),
                if (subs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Text(
                      'No embedded caption tracks broadcast on this channel.',
                      style: TextStyle(color: Colors.white60, fontSize: 13),
                    ),
                  ),
                ...subs.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final isCurrent = _activeTrack.subtitle.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(
                      icon: isCurrent ? Icons.check_circle : Icons.closed_caption,
                      iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white,
                      label: label.isEmpty ? 'Track ${t.id}' : label,
                      onTap: () {
                        _player.setSubtitleTrack(t);
                        Navigator.pop(ctx);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAudioPicker(List<AudioTrack> audios) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Audio Tracks'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolTile(
                  autofocus: true,
                  icon: Icons.auto_awesome,
                  label: 'Auto (Default)',
                  onTap: () {
                    _player.setAudioTrack(AudioTrack.auto());
                    Navigator.pop(ctx);
                  },
                ),
                ...audios.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final isCurrent = _activeTrack.audio.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(
                      icon: isCurrent ? Icons.check_circle : Icons.audiotrack,
                      iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white,
                      label: label.isEmpty ? 'Audio ${t.id}' : label,
                      onTap: () {
                        _player.setAudioTrack(t);
                        Navigator.pop(ctx);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openVideoQualityPicker(List<VideoTrack> videos) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Video Quality'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolTile(
                  autofocus: true,
                  icon: Icons.auto_awesome,
                  label: 'Auto (Best Available)',
                  onTap: () {
                    _player.setVideoTrack(VideoTrack.auto());
                    Navigator.pop(ctx);
                  },
                ),
                ...videos.map((t) {
                  final res = (t.w != null && t.h != null) ? '${t.w}×${t.h}' : 'Track ${t.id}';
                  final isCurrent = _activeTrack.video.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(
                      icon: isCurrent ? Icons.check_circle : Icons.high_quality,
                      iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white,
                      label: t.title != null && t.title!.isNotEmpty ? '$res (${t.title})' : res,
                      onTap: () {
                        _player.setVideoTrack(t);
                        Navigator.pop(ctx);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================================
  // UPGRADE / FREE VS PRO / DOCKER AUTH DIALOGS (Dormant when kEnablePaywall=false)
  // ============================================================================
  void _openUpgradeDialog({String? highlightFeature}) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161C),
        title: const Row(
          children: [
            Icon(Icons.workspace_premium, color: Color(0xFFFFB300), size: 28),
            SizedBox(width: 10),
            Text('Upgrade to ZIVO Pro', style: TextStyle(fontWeight: FontWeight.w900)),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (highlightFeature != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0x33E50914),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE50914)),
                    ),
                    child: Text(
                      '"$highlightFeature" is a ZIVO Pro feature.',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF22222A),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('FREE TIER', style: TextStyle(fontSize: 12, color: Colors.white54, fontWeight: FontWeight.bold)),
                      SizedBox(height: 4),
                      Text('• Public legal playlists (Global, English, Urdu, Arabic, Countries)', style: TextStyle(fontSize: 13)),
                      Text('• Grid view playback & up to 5 Favorites', style: TextStyle(fontSize: 13)),
                      SizedBox(height: 12),
                      Text('ZIVO PRO', style: TextStyle(fontSize: 12, color: Color(0xFFFFB300), fontWeight: FontWeight.bold)),
                      SizedBox(height: 4),
                      Text('• Unlimited Custom M3U & Xtream Codes playlists', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('• Jadoo-style Split-Screen Live Preview (Zero Rebuffering)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('• Closed Captions (CC), Multi-Audio & Quality Selector', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('• Unlimited Favorites & Multi-Device Account Sync', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101014),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sign up on your phone or computer:', style: TextStyle(fontSize: 12, color: Colors.white60)),
                      const SizedBox(height: 4),
                      Text(
                        kUpgradeWebUrl,
                        style: const TextStyle(fontSize: 14, color: Color(0xFFFF7A00), fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TvFocusableCard(
                        autofocus: true,
                        backgroundColor: const Color(0xFFE50914),
                        borderRadius: 10,
                        onTap: () {
                          Navigator.pop(ctx);
                          _openAccountLoginDialog();
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: Text('Sign In / Activate Pro', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TvFocusableCard(
                      backgroundColor: const Color(0xFF2B2B33),
                      borderRadius: 10,
                      onTap: () => Navigator.pop(ctx),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: Text('Not Now'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAccountLoginDialog() {
    final emailCtrl = TextEditingController(text: _userEmail);
    final passCtrl = TextEditingController();
    String? statusMsg;
    bool busy = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A20),
          title: const Text('ZIVO Account Sign In'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    filled: true,
                    fillColor: Color(0xFF282830),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password / Activation Key',
                    filled: true,
                    fillColor: Color(0xFF282830),
                  ),
                ),
                if (statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(statusMsg!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        statusMsg = 'Connecting to ZIVO Auth...';
                      });
                      try {
                        final res = await http
                            .post(
                              Uri.parse('$kAuthApiUrl/api/login'),
                              headers: {'Content-Type': 'application/json'},
                              body: jsonEncode({
                                'email': emailCtrl.text.trim(),
                                'password': passCtrl.text.trim(),
                              }),
                            )
                            .timeout(const Duration(seconds: 12));
                        if (res.statusCode == 200) {
                          final data = jsonDecode(res.body) as Map<String, dynamic>;
                          final isPro = data['is_pro'] == true;
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setBool(kProStatusPrefsKey, isPro);
                          await prefs.setString(kUserEmailPrefsKey, emailCtrl.text.trim());
                          if (mounted) {
                            setState(() {
                              _isProAccount = isPro;
                              _userEmail = emailCtrl.text.trim();
                            });
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } else {
                          setDialogState(() {
                            busy = false;
                            statusMsg = 'Invalid credentials (HTTP ${res.statusCode}).';
                          });
                        }
                      } catch (_) {
                        setDialogState(() {
                          busy = false;
                          statusMsg = 'Auth server not connected yet. Configure kAuthApiUrl when Docker auth is live.';
                        });
                      }
                    },
              child: const Text('Sign In', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================================
  // SEARCH, PLAYLIST MANAGER & SETTINGS DIALOGS
  // ============================================================================
  void _openSearchDialog() {
    final ctrl = TextEditingController(text: _searchQuery);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Search Channels'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (val) {
            setState(() => _searchQuery = val.trim());
            Navigator.pop(ctx);
          },
          decoration: const InputDecoration(
            hintText: 'Type channel name...',
            filled: true,
            fillColor: Color(0xFF282830),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _searchQuery = '');
              Navigator.pop(ctx);
            },
            child: const Text('Clear'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
            onPressed: () {
              setState(() => _searchQuery = ctrl.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Search', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _openPlaylistManagerDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final playlists = _allPlaylists;
          return AlertDialog(
            backgroundColor: const Color(0xFF1A1A20),
            title: const Row(
              children: [
                Icon(Icons.playlist_play, color: Color(0xFFE50914), size: 28),
                SizedBox(width: 8),
                Text('Playlists & Regions', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 440,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TvFocusableCard(
                          autofocus: true,
                          backgroundColor: const Color(0xFFE50914),
                          borderRadius: 10,
                          onTap: () {
                            Navigator.pop(dialogContext);
                            if (!_hasProAccess) {
                              _openUpgradeDialog(highlightFeature: 'Custom M3U Playlists');
                            } else {
                              _openAddM3uDialog();
                            }
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_link, size: 18, color: Colors.white),
                                SizedBox(width: 6),
                                Text('Add M3U URL', style: TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TvFocusableCard(
                          backgroundColor: const Color(0xFF2B2B33),
                          borderRadius: 10,
                          onTap: () {
                            Navigator.pop(dialogContext);
                            if (!_hasProAccess) {
                              _openUpgradeDialog(highlightFeature: 'Xtream Codes Login');
                            } else {
                              _openAddXtreamDialog();
                            }
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.vpn_key, size: 18, color: Colors.white),
                                SizedBox(width: 6),
                                Text('Add Xtream', style: TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: ListView.separated(
                      itemCount: playlists.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final pl = playlists[index];
                        final isActive = pl.id == _activePlaylist.id;
                        return Row(
                          children: [
                            Expanded(
                              child: TvFocusableCard(
                                backgroundColor: isActive ? const Color(0xFFE50914) : const Color(0xFF26262E),
                                borderRadius: 10,
                                onTap: () {
                                  Navigator.pop(dialogContext);
                                  _selectPlaylist(pl);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  child: Row(
                                    children: [
                                      Icon(isActive ? Icons.check_circle : Icons.public, size: 18, color: Colors.white),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          pl.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (!pl.isPreset) ...[
                              const SizedBox(width: 8),
                              TvFocusableCard(
                                backgroundColor: const Color(0xFF3A1F1F),
                                borderRadius: 10,
                                onTap: () async {
                                  setState(() => _customPlaylists.removeWhere((p) => p.id == pl.id));
                                  await _saveCustomPlaylists();
                                  if (_activePlaylist.id == pl.id) await _selectPlaylist(kPresetPlaylists.first);
                                  setDialogState(() {});
                                },
                                child: const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: Icon(Icons.delete, size: 18, color: Colors.redAccent),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openAddM3uDialog() {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Add Custom M3U URL'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Playlist Name', filled: true, fillColor: Color(0xFF282830)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(labelText: 'M3U URL (http://...)', filled: true, fillColor: Color(0xFF282830)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
            onPressed: () async {
              final url = urlCtrl.text.trim();
              if (url.isEmpty) return;
              final newPl = PlaylistSource(
                id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                name: nameCtrl.text.trim().isEmpty ? 'Custom M3U' : nameCtrl.text.trim(),
                url: url,
              );
              setState(() => _customPlaylists.add(newPl));
              await _saveCustomPlaylists();
              if (ctx.mounted) Navigator.pop(ctx);
              await _selectPlaylist(newPl);
            },
            child: const Text('Save & Load', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _openAddXtreamDialog() {
    final nameCtrl = TextEditingController();
    final serverCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Add Xtream Codes Login'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Playlist Name', filled: true, fillColor: Color(0xFF282830))),
                const SizedBox(height: 10),
                TextField(controller: serverCtrl, decoration: const InputDecoration(labelText: 'Server URL (http://host:8080)', filled: true, fillColor: Color(0xFF282830))),
                const SizedBox(height: 10),
                TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'Username', filled: true, fillColor: Color(0xFF282830))),
                const SizedBox(height: 10),
                TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password', filled: true, fillColor: Color(0xFF282830))),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
            onPressed: () async {
              final rawServer = serverCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
              final user = Uri.encodeComponent(userCtrl.text.trim());
              final pass = Uri.encodeComponent(passCtrl.text.trim());
              if (rawServer.isEmpty || user.isEmpty || pass.isEmpty) return;
              final m3uUrl = '$rawServer/get.php?username=$user&password=$pass&type=m3u_plus&output=ts';
              final newPl = PlaylistSource(
                id: 'xtream_${DateTime.now().millisecondsSinceEpoch}',
                name: nameCtrl.text.trim().isEmpty ? 'Xtream Playlist' : nameCtrl.text.trim(),
                url: m3uUrl,
              );
              setState(() => _customPlaylists.add(newPl));
              await _saveCustomPlaylists();
              if (ctx.mounted) Navigator.pop(ctx);
              await _selectPlaylist(newPl);
            },
            child: const Text('Save & Load', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _openSettingsDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A20),
          title: const Row(
            children: [
              Icon(Icons.settings, color: Color(0xFFE50914)),
              SizedBox(width: 10),
              Text('ZIVO Settings'),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolTile(
                  autofocus: true,
                  icon: Icons.memory,
                  label: 'Decoder: ${_useHardwareDecoding ? "Hardware (Default)" : "Software (Color Fix)"}',
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _switchDecoderMode(!_useHardwareDecoding);
                  },
                ),
                const SizedBox(height: 8),
                _toolTile(
                  icon: _viewMode == 'list' ? Icons.view_sidebar : Icons.grid_view,
                  label: 'Browse Layout: ${_viewMode == "list" ? "Split List + Live Preview" : "Grid View"}',
                  onTap: () async {
                    await _setViewMode(_viewMode == 'list' ? 'grid' : 'list');
                    setDialogState(() {});
                  },
                ),
                if (_hiddenUrls.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _toolTile(
                    icon: Icons.restore,
                    iconColor: Colors.amber,
                    label: 'Restore Hidden Channels (${_hiddenUrls.length})',
                    onTap: () async {
                      await _restoreHiddenChannels();
                      setDialogState(() {});
                    },
                  ),
                ],
                if (kEnablePaywall) ...[
                  const SizedBox(height: 8),
                  _toolTile(
                    icon: Icons.workspace_premium,
                    iconColor: const Color(0xFFFFB300),
                    label: _isProAccount ? 'Account: $_userEmail (Pro)' : 'Upgrade / Sign In to ZIVO Pro',
                    onTap: () {
                      Navigator.pop(ctx);
                      _openUpgradeDialog();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openChannelOptionsDialog(TvChannel channel) {
    final isFav = _favoriteUrls.contains(channel.url);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Text(channel.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _toolTile(
                autofocus: true,
                icon: isFav ? Icons.star : Icons.star_border,
                iconColor: const Color(0xFFFFB300),
                label: isFav ? 'Remove from Favorites' : 'Add to Favorites',
                onTap: () async {
                  await _toggleFavorite(channel);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 10),
              _toolTile(
                icon: Icons.visibility_off,
                iconColor: Colors.redAccent,
                label: 'Hide Dead Channel',
                onTap: () async {
                  await _hideChannel(channel);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
    bool autofocus = false,
  }) {
    return TvFocusableCard(
      autofocus: autofocus,
      backgroundColor: const Color(0xFF26262E),
      borderRadius: 10,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 21),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isSelected = false,
    Color iconColor = Colors.white,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: TvFocusableCard(
        backgroundColor: isSelected ? const Color(0xFFE50914) : Colors.transparent,
        borderRadius: 10,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 22, color: isSelected ? Colors.white : iconColor),
              if (_sidebarExpanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Reusable Video Surface (mounted ONCE at a time for zero-rebuffering transitions)
  Widget _buildVideoSurface() {
    if (_playerError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Color(0xFFE50914), size: 46),
              const SizedBox(height: 10),
              Text(_playerError!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  TvFocusableCard(
                    backgroundColor: const Color(0xFF2B2B33),
                    onTap: () => _switchChannel(1),
                    child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Next Channel')),
                  ),
                  TvFocusableCard(
                    backgroundColor: const Color(0xFF4A1C1C),
                    onTap: () {
                      if (_playingChannel != null) _hideChannel(_playingChannel!);
                    },
                    child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Hide Channel')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: Video(
            controller: _videoController,
            controls: NoVideoControls,
            aspectRatio: _resolveAspectRatio(),
            fit: _resolveBoxFit(),
            subtitleViewConfiguration: const SubtitleViewConfiguration(
              style: TextStyle(
                height: 1.35,
                fontSize: 26,
                color: Colors.white,
                fontWeight: FontWeight.bold,
                backgroundColor: Color(0xAA000000),
              ),
            ),
          ),
        ),
        if (_isBuffering)
          const Center(child: CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4)),
      ],
    );
  }

  // Fullscreen Player View
  Widget _buildFullScreenPlayer() {
    final ch = _playingChannel!;
    final isFav = _favoriteUrls.contains(ch.url);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.channelUp): () => _switchChannel(1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () => _switchChannel(-1),
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(child: _buildVideoSurface()),
            if (_showFsTopBar)
              Positioned(
                top: 14,
                left: 16,
                right: 16,
                child: SafeArea(
                  child: Row(
                    children: [
                      TvFocusableCard(
                        autofocus: true,
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: () => setState(() => _isFullScreen = false),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(
                            children: [
                              Icon(Icons.arrow_back, size: 18, color: Colors.white),
                              SizedBox(width: 4),
                              Text('Browse', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TvFocusableCard(
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: () => _switchChannel(-1),
                        child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.skip_previous, size: 20)),
                      ),
                      const SizedBox(width: 6),
                      TvFocusableCard(
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: () => _switchChannel(1),
                        child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.skip_next, size: 20)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ch.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                                child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TvFocusableCard(
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: () => _toggleFavorite(ch),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Icon(isFav ? Icons.star : Icons.star_border, size: 20, color: const Color(0xFFFFB300)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TvFocusableCard(
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: _openStreamToolsMenu,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Row(
                            children: [
                              Icon(Icons.tune, size: 18),
                              SizedBox(width: 6),
                              Text('CC & Tools', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TvFocusableCard(
                        backgroundColor: const Color(0xB3000000),
                        borderRadius: 24,
                        onTap: () => setState(() => _showFsTopBar = false),
                        child: const Padding(padding: EdgeInsets.all(9), child: Icon(Icons.visibility_off, size: 18, color: Colors.white70)),
                      ),
                    ],
                  ),
                ),
              )
            else
              Positioned(
                top: 14,
                right: 16,
                child: SafeArea(
                  child: TvFocusableCard(
                    backgroundColor: const Color(0x88000000),
                    borderRadius: 20,
                    onTap: () => setState(() => _showFsTopBar = true),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        children: [
                          Icon(Icons.tune, size: 16),
                          SizedBox(width: 6),
                          Text('Controls', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final channels = _getFilteredChannels();

    return PopScope(
      canPop: !_isFullScreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isFullScreen) {
          setState(() => _isFullScreen = false);
        }
      },
      child: _isFullScreen && _playingChannel != null
          ? _buildFullScreenPlayer()
          : Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    // 1. Pluto-Style Auto-Hiding Left Sidebar (D-pad safe Focus wrapper)
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onFocusChange: (hasFocus) {
                        if (_sidebarExpanded != hasFocus) {
                          setState(() => _sidebarExpanded = hasFocus);
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        width: _sidebarExpanded ? 232 : 66,
                        color: const Color(0xFF17171D),
                        child: Column(
                          children: [
                            // ZIVO Brand Logo
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(colors: [Color(0xFFFF2A3C), Color(0xFFFF7A00)]),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Center(
                                      child: Text('Z', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white)),
                                    ),
                                  ),
                                  if (_sidebarExpanded) ...[
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        'ZIVO',
                                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 2.2),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView(
                                children: [
                                  if (kEnablePaywall && !_isProAccount)
                                    _buildSidebarItem(
                                      icon: Icons.workspace_premium,
                                      label: 'Upgrade to Pro',
                                      iconColor: const Color(0xFFFFB300),
                                      onTap: _openUpgradeDialog,
                                    ),
                                  _buildSidebarItem(
                                    icon: Icons.search,
                                    label: _searchQuery.isEmpty ? 'Search' : 'Search: $_searchQuery',
                                    iconColor: _searchQuery.isEmpty ? Colors.white70 : const Color(0xFFE50914),
                                    onTap: _openSearchDialog,
                                  ),
                                  _buildSidebarItem(
                                    icon: Icons.playlist_play,
                                    label: _activePlaylist.name,
                                    iconColor: const Color(0xFFE50914),
                                    onTap: _openPlaylistManagerDialog,
                                  ),
                                  _buildSidebarItem(
                                    icon: _viewMode == 'list' ? Icons.grid_view : Icons.view_sidebar,
                                    label: _viewMode == 'list' ? 'Switch to Grid' : 'Switch to Split List',
                                    iconColor: Colors.white70,
                                    onTap: () => _setViewMode(_viewMode == 'list' ? 'grid' : 'list'),
                                  ),
                                  _buildSidebarItem(
                                    icon: Icons.settings,
                                    label: 'Settings',
                                    iconColor: Colors.white70,
                                    onTap: _openSettingsDialog,
                                  ),
                                  const Divider(color: Colors.white12, height: 16, indent: 12, endIndent: 12),
                                  ...kCategories.map(
                                    (cat) => _buildSidebarItem(
                                      icon: cat.icon,
                                      label: cat.title,
                                      iconColor: cat.color,
                                      isSelected: _selectedCategory == cat.id,
                                      onTap: () => setState(() => _selectedCategory = cat.id),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 2. Main Content Area (Header + Split List or Grid)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Optional Upgrade Promo Banner (only visible when kEnablePaywall = true)
                          if (kEnablePaywall && !_isProAccount)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                              color: const Color(0xFF28181A),
                              child: Row(
                                children: [
                                  const Icon(Icons.workspace_premium, color: Color(0xFFFFB300), size: 18),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'ZIVO Free: Unlock Split-Screen Live Preview, Custom Playlists & Closed Captions with ZIVO Pro.',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, color: Colors.white),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  TvFocusableCard(
                                    backgroundColor: const Color(0xFFE50914),
                                    borderRadius: 16,
                                    onTap: _openUpgradeDialog,
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                      child: Text('Upgrade', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Top Status Header
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                            child: Row(
                              children: [
                                Text(
                                  '${_activePlaylist.name}  •  $_selectedCategory (${channels.length})',
                                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                                ),
                                if (_searchQuery.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Chip(
                                    label: Text('Filter: $_searchQuery'),
                                    backgroundColor: const Color(0xFFE50914),
                                    deleteIcon: const Icon(Icons.close, size: 16),
                                    onDeleted: () => setState(() => _searchQuery = ''),
                                  ),
                                ],
                                const Spacer(),
                                Text(
                                  _viewMode == 'list'
                                      ? '1st Click: Preview  •  2nd Click: Fullscreen'
                                      : 'Click: Watch  •  Hold Select: Options',
                                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),

                          // Channel Browser + Live Preview
                          Expanded(child: _buildMainContent(channels)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildMainContent(List<TvChannel> channels) {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4),
            SizedBox(height: 16),
            Text('Loading ZIVO channels...', style: TextStyle(fontSize: 17)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 48, color: Colors.white54),
            const SizedBox(height: 12),
            Text(_errorMessage!, style: const TextStyle(fontSize: 16), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TvFocusableCard(
              autofocus: true,
              onTap: _loadPlaylist,
              backgroundColor: const Color(0xFFE50914),
              borderRadius: 10,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                child: Text('Try Again', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      );
    }

    if (channels.isEmpty) {
      return Center(
        child: Text(
          _selectedCategory == 'Favorites'
              ? 'No favorite channels yet.\nStar a channel in the preview or player.'
              : _selectedCategory == 'Recent'
                  ? 'No recently watched channels yet.'
                  : 'No channels found.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: Colors.white70),
        ),
      );
    }

    // Jadoo-Style 3-Pane Split Screen (List + Right Live Preview)
    if (_viewMode == 'list' && _hasProAccess) {
      return Row(
        children: [
          // Middle Pane: Scannable Channel Table/List
          Expanded(
            flex: 5,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 20),
              itemCount: channels.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final ch = channels[index];
                final isPlaying = _playingChannel?.url == ch.url;
                final isFav = _favoriteUrls.contains(ch.url);

                return TvFocusableCard(
                  autofocus: index == 0,
                  backgroundColor: isPlaying ? const Color(0xFF2F181B) : const Color(0xFF1B1B22),
                  borderRadius: 10,
                  onTap: () => _onChannelSelected(channels, index),
                  onLongPress: () => _openChannelOptionsDialog(ch),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 34,
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isPlaying ? const Color(0xFFE50914) : Colors.white38,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 42,
                          height: 28,
                          child: ch.logo.isNotEmpty
                              ? Image.network(
                                  ch.logo,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.tv, size: 22, color: Colors.white38),
                                )
                              : const Icon(Icons.tv, size: 22, color: Colors.white38),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ch.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                              Text(
                                '${ch.category} • ${ch.advertisedQuality}',
                                style: const TextStyle(fontSize: 11, color: Colors.white54),
                              ),
                            ],
                          ),
                        ),
                        if (isFav) const Icon(Icons.star, size: 16, color: Color(0xFFFFB300)),
                        if (isPlaying) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                            child: const Text('LIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Right Pane: Live Video Preview + Channel Details
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 18, 20),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF17171D),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Half: Live Video Window
                    Expanded(
                      flex: 6,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                        child: Container(
                          color: Colors.black,
                          child: _playingChannel != null
                              ? _buildVideoSurface()
                              : const Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.live_tv, size: 52, color: Colors.white24),
                                      SizedBox(height: 10),
                                      Text('Select a channel to preview live', style: TextStyle(color: Colors.white54, fontSize: 15)),
                                      SizedBox(height: 4),
                                      Text('Click it again to go Fullscreen', style: TextStyle(color: Colors.white38, fontSize: 12)),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),

                    // Bottom Half: Channel Info & Quick Actions
                    Expanded(
                      flex: 4,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: _playingChannel == null
                            ? const Center(child: Text('ZIVO Ready', style: TextStyle(color: Colors.white38)))
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _playingChannel!.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                                        child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_playingChannel!.category}  •  Decoder: ${_useHardwareDecoding ? "Hardware" : "Software"}',
                                    style: const TextStyle(fontSize: 12, color: Colors.white60),
                                  ),
                                  const Spacer(),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      TvFocusableCard(
                                        backgroundColor: const Color(0xFFE50914),
                                        borderRadius: 8,
                                        onTap: () => setState(() {
                                          _isFullScreen = true;
                                          _showFsTopBar = true;
                                        }),
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.fullscreen, size: 18),
                                              SizedBox(width: 6),
                                              Text('Fullscreen', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                      ),
                                      TvFocusableCard(
                                        backgroundColor: const Color(0xFF282832),
                                        borderRadius: 8,
                                        onTap: () => _toggleFavorite(_playingChannel!),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                _favoriteUrls.contains(_playingChannel!.url) ? Icons.star : Icons.star_border,
                                                size: 18,
                                                color: const Color(0xFFFFB300),
                                              ),
                                              const SizedBox(width: 5),
                                              const Text('Favorite', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                      ),
                                      TvFocusableCard(
                                        backgroundColor: const Color(0xFF282832),
                                        borderRadius: 8,
                                        onTap: _openStreamToolsMenu,
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.tune, size: 18),
                                              SizedBox(width: 5),
                                              Text('CC & Tools', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    // Apollo-Style Grid View
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        childAspectRatio: 1.18,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: channels.length,
      itemBuilder: (context, index) {
        final ch = channels[index];
        final isFav = _favoriteUrls.contains(ch.url);
        return TvFocusableCard(
          autofocus: index == 0,
          backgroundColor: const Color(0xFF1B1B22),
          borderRadius: 12,
          onTap: () => _onChannelSelected(channels, index),
          onLongPress: () => _openChannelOptionsDialog(ch),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: ch.logo.isNotEmpty
                          ? Image.network(
                              ch.logo,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(Icons.tv, size: 34, color: Colors.white38),
                            )
                          : const Icon(Icons.tv, size: 34, color: Colors.white38),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      ch.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ],
                ),
              ),
              if (isFav)
                const Positioned(
                  top: 6,
                  left: 6,
                  child: Icon(Icons.star, size: 16, color: Color(0xFFFFB300)),
                ),
            ],
          ),
        );
      },
    );
  }
}

class TvFocusableCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color backgroundColor;
  final double borderRadius;
  final bool autofocus;

  const TvFocusableCard({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.backgroundColor = const Color(0xFF26262E),
    this.borderRadius = 12,
    this.autofocus = false,
  });

  @override
  State<TvFocusableCard> createState() => _TvFocusableCardState();
}

class _TvFocusableCardState extends State<TvFocusableCard> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _isFocused ? 1.04 : 1.0,
      duration: const Duration(milliseconds: 110),
      child: Material(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        elevation: _isFocused ? 10 : 0,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onFocusChange: (focused) => setState(() => _isFocused = focused),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(color: _isFocused ? Colors.white : Colors.transparent, width: 3),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
