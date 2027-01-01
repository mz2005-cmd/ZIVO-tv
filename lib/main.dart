import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';
import 'multiview_screen.dart';
import 'zivo_prefs.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'epg_guide_screen.dart';
import 'stalker_service.dart';

const bool kEnablePaywall = false;
const int kFreeFavoriteLimit = 5;
const String kUpgradeWebUrl = 'https://mz2005-cmd.github.io/ZIVO-tv/upgrade.html';
const String kCleanPlaylistBase = 'https://mz2005-cmd.github.io/ZIVO-tv/playlists';
const String kAuthApiUrl = 'https://auth.yourdomain.com';

const String kFavoritesPrefsKey = 'zivo_favorite_urls';
const String kHistoryPrefsKey = 'zivo_history_urls';
const String kHiddenPrefsKey = 'zivo_hidden_urls';
const String kCustomPlaylistsPrefsKey = 'zivo_custom_playlists';
const String kActivePlaylistIdPrefsKey = 'zivo_active_playlist_id';
const String kHwDecPrefsKey = 'zivo_hw_decoding';
const String kViewModePrefsKey = 'zivo_view_mode';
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

final GlobalKey<NavigatorState> kZivoNavKey = GlobalKey<NavigatorState>();

class ZivoApp extends StatelessWidget {
  const ZivoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
        LogicalKeySet(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.gameButtonB): () {
            kZivoNavKey.currentState?.maybePop();
          },
        },
        child: MaterialApp(
          navigatorKey: kZivoNavKey,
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
  PlaylistSource(id: 'preset_global', name: 'Global (All)', url: '$kCleanPlaylistBase/global.m3u', isPreset: true),
  PlaylistSource(id: 'preset_english', name: 'English only', url: '$kCleanPlaylistBase/eng.m3u', isPreset: true),
  PlaylistSource(id: 'preset_urdu', name: 'Urdu only', url: '$kCleanPlaylistBase/urd.m3u', isPreset: true),
  PlaylistSource(id: 'preset_arabic', name: 'Arabic only', url: '$kCleanPlaylistBase/ara.m3u', isPreset: true),
  PlaylistSource(id: 'preset_us', name: 'United States', url: '$kCleanPlaylistBase/us.m3u', isPreset: true),
  PlaylistSource(id: 'preset_uk', name: 'United Kingdom', url: '$kCleanPlaylistBase/uk.m3u', isPreset: true),
  PlaylistSource(id: 'preset_in', name: 'India', url: '$kCleanPlaylistBase/in.m3u', isPreset: true),
  PlaylistSource(id: 'preset_pk', name: 'Pakistan', url: '$kCleanPlaylistBase/pk.m3u', isPreset: true),
  PlaylistSource(id: 'preset_sa', name: 'Saudi Arabia', url: '$kCleanPlaylistBase/sa.m3u', isPreset: true),
  PlaylistSource(id: 'preset_eg', name: 'Egypt', url: '$kCleanPlaylistBase/eg.m3u', isPreset: true),
  PlaylistSource(id: 'preset_tr', name: 'Turkey', url: '$kCleanPlaylistBase/tr.m3u', isPreset: true),
];

class TvChannel {
  final String name;
  final String url;
  final String logo;
  final String tvgId;
  final String category;
  final String groupTitle;
  final String countryCode;
  final String language;
  final String advertisedQuality;

  const TvChannel({
    required this.name,
    required this.url,
    required this.logo,
    this.tvgId = '',
    required this.category,
    required this.groupTitle,
    required this.countryCode,
    required this.language,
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

const List<CategoryInfo> kContentCategories = [
  CategoryInfo(id: 'Kids', title: 'Kids', icon: Icons.child_care, color: Color(0xFFFF9800)),
  CategoryInfo(id: 'Movies', title: 'Movies', icon: Icons.movie, color: Color(0xFFE50914)),
  CategoryInfo(id: 'Sports', title: 'Sports', icon: Icons.sports_soccer, color: Color(0xFF4CAF50)),
  CategoryInfo(id: 'News', title: 'News', icon: Icons.newspaper, color: Color(0xFF2196F3)),
  CategoryInfo(id: 'Music', title: 'Music', icon: Icons.music_note, color: Color(0xFF9C27B0)),
  CategoryInfo(id: 'Entertainment', title: 'Entertainment', icon: Icons.tv, color: Color(0xFF00BCD4)),
];

const List<CategoryInfo> kSidebarCategories = [
  CategoryInfo(id: 'All', title: 'All Channels', icon: Icons.apps, color: Color(0xFF78909C)),
  CategoryInfo(id: 'Favorites', title: 'Favorites', icon: Icons.star, color: Color(0xFFFFB300)),
  CategoryInfo(id: 'Recent', title: 'Recently Watched', icon: Icons.history, color: Color(0xFF8BC34A)),
  ...kContentCategories,
];

String _inferCountry(String name, String group, String fallback) {
  final s = '${group.toUpperCase()} ${name.toUpperCase()}';
  if (s.contains('US|') || s.contains('USA') || s.contains('US:') || s.startsWith('US ')) return 'US';
  if (s.contains('UK|') || s.contains('UK:') || s.startsWith('UK ')) return 'UK';
  if (s.contains('CA|') || s.contains('CANADA') || s.contains('CA:')) return 'CA';
  if (s.contains('PK|') || s.contains('PAKISTAN') || s.contains('PK:')) return 'PK';
  if (s.contains('IN|') || s.contains('INDIA') || s.contains('IN:')) return 'IN';
  if (s.contains('AR|') || s.contains('ARAB') || s.contains('SA|') || s.contains('UAE')) return 'AR';
  if (s.contains('TR|') || s.contains('TURK')) return 'TR';
  if (s.contains('ES|') || s.contains('SPAIN') || s.contains('LATINO')) return 'ES';
  if (s.contains('FR|') || s.contains('FRANCE')) return 'FR';
  if (s.contains('DE|') || s.contains('GERMAN')) return 'DE';
  return fallback.isNotEmpty ? fallback : 'OTHER';
}

String _inferLanguage(String name, String group, String country) {
  final s = '${group.toLowerCase()} ${name.toLowerCase()}';
  if (s.contains('urdu') || country == 'PK') return 'Urdu';
  if (s.contains('arab') || country == 'AR') return 'Arabic';
  if (s.contains('hindi') || s.contains('punjabi') || country == 'IN') return 'Hindi';
  if (s.contains('spanish') || s.contains('latino') || country == 'ES') return 'Spanish';
  if (s.contains('french') || country == 'FR') return 'French';
  if (s.contains('turk') || country == 'TR') return 'Turkish';
  if (s.contains('eng') || country == 'US' || country == 'UK' || country == 'CA') return 'English';
  return 'Other';
}

String _inferResolution(String name) {
  final u = name.toUpperCase();
  if (u.contains('4K') || u.contains('UHD') || u.contains('2160')) return '4K';
  if (u.contains('FHD') || u.contains('1080')) return '1080p';
  if (u.contains('HD') || u.contains('720')) return 'HD';
  if (u.contains('SD') || u.contains('480')) return 'SD';
  return 'Auto';
}

String _mapGroupToCategory(String rawGroup) {
  final g = rawGroup.toLowerCase();
  if (g.contains('kid') || g.contains('animation') || g.contains('cartoon')) return 'Kids';
  if (g.contains('movie') || g.contains('cinema') || g.contains('film') || g.contains('vod')) return 'Movies';
  if (g.contains('sport') || g.contains('cricket') || g.contains('football') || g.contains('nfl') || g.contains('nba') || g.contains('ppv')) return 'Sports';
  if (g.contains('news')) return 'News';
  if (g.contains('music')) return 'Music';
  return 'Entertainment';
}

List<TvChannel> parseM3uPlaylist(String rawText) {
  final List<TvChannel> channels = [];
  final lines = rawText.split('\n');

  final logoRegex = RegExp(r'tvg-logo="([^"]*)"');
  final tvgIdRegex = RegExp(r'tvg-id="([^"]*)"');
  final groupRegex = RegExp(r'group-title="([^"]*)"');
  final countryAttrRegex = RegExp(r'tvg-country="([^"]*)"');
  final idCountryRegex = RegExp(r'tvg-id="[^"]*\.([a-zA-Z]{2})(?:@|")');

  String? currentName;
  String currentLogo = '';
  String currentTvgId = '';
  String currentGroup = '';
  String currentCountry = 'OTHER';

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      currentLogo = logoRegex.firstMatch(line)?.group(1) ?? '';
      currentTvgId = (tvgIdRegex.firstMatch(line)?.group(1) ?? '').trim();
      currentGroup = (groupRegex.firstMatch(line)?.group(1) ?? '').trim();

      final attrCountry = countryAttrRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      final idCountry = idCountryRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      final rawCountry = (attrCountry != null && attrCountry.isNotEmpty)
          ? attrCountry
          : (idCountry != null && idCountry.isNotEmpty ? idCountry : '');

      final commaIndex = line.lastIndexOf(',');
      currentName = commaIndex != -1 ? line.substring(commaIndex + 1).trim() : 'Unknown Channel';
      currentCountry = _inferCountry(currentName, currentGroup, rawCountry);
    } else if (!line.startsWith('#') && currentName != null) {
      channels.add(
        TvChannel(
          name: currentName,
          url: line,
          logo: currentLogo,
          tvgId: currentTvgId,
          category: _mapGroupToCategory(currentGroup),
          groupTitle: currentGroup.isEmpty ? 'General' : currentGroup,
          countryCode: currentCountry,
          language: _inferLanguage(currentName, currentGroup, currentCountry),
          advertisedQuality: _inferResolution(currentName),
        ),
      );
      currentName = null;
    }
  }
  return channels;
}

class _ChannelSection {
  final CategoryInfo category;
  final List<TvChannel> channels;
  final int startIndex;

  const _ChannelSection({
    required this.category,
    required this.channels,
    required this.startIndex,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Player _player;
  late VideoController _videoController;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  final ScrollController _browseScrollController = ScrollController();
  final FocusNode _activeChannelFocusNode = FocusNode();
  // [0: Browse, 1: Guide, 2: Prev, 3: Next, 4: Favorite, 5: CC & Tools, 6: Hide]
  final List<FocusNode> _fsTopNodes = List.generate(7, (_) => FocusNode());
  double _savedBrowseOffset = 0.0;
  Timer? _fsAutoHideTimer;
  Timer? _sleepTimer;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  int _sleepMinutesLeft = 0;
  bool _showStreamInfoHud = false;
  bool _showMiniGuide = false;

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
  String _aspectMode = 'Auto';
  bool _useHardwareDecoding = true;
  int _audioDelayMs = 0;
  int _subDelayMs = 0;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  // Preferences synced with Settings
  List<PlaylistSource> _customPlaylists = [];
  PlaylistSource _activePlaylist = kPresetPlaylists[0];
  List<TvChannel> _allChannels = [];
  Map _epgSchedule = {};
  Set<String> _favoriteUrls = {};
  List<String> _historyUrls = [];
  Set<String> _hiddenUrls = {};

  Set<String> _hiddenCategories = {};
  double _subtitleFontSize = 24.0;
  bool _enableAnimations = true;
  bool _autoReconnect = true;
  String _streamFormat = 'ts';
  String _userAgent = 'IPTVSmartersPlayer';
  bool _parentalEnabled = false;
  String _parentalPin = '0000';
  Set<String> _lockedCategories = {'Adult'};
  Color _accentColor = const Color(0xFFE50914);

  // Multi-Filter state for All Channels / Search
  String _selectedCategory = 'All';
  String _searchQuery = '';
  String _filterGroup = 'All';
  String _filterCountry = 'All';
  String _filterLanguage = 'All';
  String _filterResolution = 'All';

  String _viewMode = 'list';
  bool _sidebarExpanded = false;
  bool _isLoading = true;
  String? _errorMessage;

  bool _isProAccount = false;
  String _userEmail = '';

  bool get _hasProAccess => !kEnablePaywall || _isProAccount;
  List<PlaylistSource> get _allPlaylists => [...kPresetPlaylists, ..._customPlaylists];
  bool get _hasActiveFilters =>
      _filterGroup != 'All' || _filterCountry != 'All' || _filterLanguage != 'All' || _filterResolution != 'All';

  double _parseSubFontSize(SharedPreferences prefs) {
    final raw = prefs.get(kPrefSubSize);
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) {
      if (raw == 'Small') return 18.0;
      if (raw == 'Large') return 32.0;
    }
    return 24.0;
  }

  @override
  void initState() {
    super.initState();
    _initPlayerEngine(hardwareAcceleration: true);
    _initAppData();
  }

  Future<void> _shutdownApp() async {
    _fsAutoHideTimer?.cancel();
    _sleepTimer?.cancel();
    _reconnectTimer?.cancel();
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _player.dispose();
    } catch (_) {}
    exit(0);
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

    _playerSubs.add(_player.stream.buffering.listen((b) {
      if (mounted && _isBuffering != b) setState(() => _isBuffering = b);
    }));
    _playerSubs.add(_player.stream.width.listen((w) {
      if (mounted && w != null && w != _videoWidth) setState(() => _videoWidth = w);
    }));
    _playerSubs.add(_player.stream.height.listen((h) {
      if (mounted && h != null && h != _videoHeight) setState(() => _videoHeight = h);
    }));
    _playerSubs.add(_player.stream.tracks.listen((t) {
      if (mounted) setState(() => _tracks = t);
    }));
    _playerSubs.add(_player.stream.track.listen((t) {
      if (mounted) setState(() => _activeTrack = t);
    }));
    _playerSubs.add(_player.stream.error.listen((err) {
      if (!mounted || err.isEmpty) return;
      if (_autoReconnect && _playingChannel != null && _reconnectAttempts < 3) {
        _reconnectAttempts++;
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(const Duration(seconds: 2), () {
          if (mounted && _playingChannel != null) {
            _startChannelPlayback(_playingChannel!);
          }
        });
      } else {
        setState(() => _playerError = 'Stream offline or unavailable.');
      }
    }));
  }

  Future<void> _applyMpvDelay(String prop, int ms) async {
    try {
      await (_player.platform as dynamic).setProperty(prop, (ms / 1000.0).toStringAsFixed(2));
    } catch (_) {}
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

    if (resumeChannel != null) await _startChannelPlayback(resumeChannel);
  }

  @override
  void dispose() {
    _fsAutoHideTimer?.cancel();
    _sleepTimer?.cancel();
    _reconnectTimer?.cancel();
    _browseScrollController.dispose();
    _activeChannelFocusNode.dispose();
    for (final node in _fsTopNodes) {
      node.dispose();
    }
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _reloadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _hiddenCategories = (prefs.getStringList(kPrefHiddenCategories) ?? []).toSet();
      _subtitleFontSize = _parseSubFontSize(prefs);
      _enableAnimations = prefs.getBool(kPrefAnimations) ?? true;
      _autoReconnect = prefs.getBool(kPrefAutoReconnect) ?? true;
      _streamFormat = prefs.getString(kPrefStreamFormat) ?? 'ts';
      _userAgent = prefs.getString(kPrefUserAgent) ?? 'IPTVSmartersPlayer';
      _parentalEnabled = prefs.getBool(kPrefParentalEnabled) ?? false;
      _parentalPin = prefs.getString(kPrefParentalPin) ?? '0000';
      _lockedCategories = (prefs.getStringList(kPrefLockedCategories) ?? ['Adult']).toSet();
      _accentColor = resolveZivoAccent(prefs.getString(kPrefAccentColor) ?? 'red');
    });
  }

  Future<void> _reloadCustomPlaylistsFromSettings(String? selectPlaylistId) async {
    final prefs = await SharedPreferences.getInstance();
    final rawCustom = prefs.getString(kCustomPlaylistsPrefsKey);
    List<PlaylistSource> loadedCustom = [];
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom) as List<dynamic>;
        loadedCustom = decoded.map((e) => PlaylistSource.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() => _customPlaylists = loadedCustom);

    if (selectPlaylistId != null) {
      final combined = [...kPresetPlaylists, ...loadedCustom];
      final target = combined.firstWhere((p) => p.id == selectPlaylistId, orElse: () => _activePlaylist);
      await _selectPlaylist(target);
    } else if (!_allPlaylists.any((p) => p.id == _activePlaylist.id)) {
      await _selectPlaylist(kPresetPlaylists[0]);
    }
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
    final defaultHome = prefs.getString(kPrefDefaultHome) ?? 'home';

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
    final active = combined.firstWhere((p) => p.id == savedActiveId, orElse: () => kPresetPlaylists[0]);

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
      _selectedCategory = kSidebarCategories.any((c) => c.id == defaultHome) ? defaultHome : 'All';
      _hiddenCategories = (prefs.getStringList(kPrefHiddenCategories) ?? []).toSet();
      _subtitleFontSize = _parseSubFontSize(prefs);
      _enableAnimations = prefs.getBool(kPrefAnimations) ?? true;
      _autoReconnect = prefs.getBool(kPrefAutoReconnect) ?? true;
      _streamFormat = prefs.getString(kPrefStreamFormat) ?? 'ts';
      _userAgent = prefs.getString(kPrefUserAgent) ?? 'IPTVSmartersPlayer';
      _parentalEnabled = prefs.getBool(kPrefParentalEnabled) ?? false;
      _parentalPin = prefs.getString(kPrefParentalPin) ?? '0000';
      _lockedCategories = (prefs.getStringList(kPrefLockedCategories) ?? ['Adult']).toSet();
      _accentColor = resolveZivoAccent(prefs.getString(kPrefAccentColor) ?? 'red');
    });

    _loadEpgData();
    await _loadPlaylist();

    if (mounted && defaultHome == 'home') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openHomeDashboard();
      });
    }
  }

  Future<void> _saveCustomPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCustomPlaylistsPrefsKey, jsonEncode(_customPlaylists.map((p) => p.toJson()).toList()));
  }

  void _clearAllFilters() {
    setState(() {
      _filterGroup = 'All';
      _filterCountry = 'All';
      _filterLanguage = 'All';
      _filterResolution = 'All';
    });
  }

  Future<void> _selectPlaylist(PlaylistSource playlist) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActivePlaylistIdPrefsKey, playlist.id);
    setState(() {
      _activePlaylist = playlist;
      _selectedCategory = 'All';
      _searchQuery = '';
      _filterGroup = 'All';
      _filterCountry = 'All';
      _filterLanguage = 'All';
      _filterResolution = 'All';
      _savedBrowseOffset = 0.0;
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
    await ZivoPrefs.recordChannelWatch(
      name: channel.name,
      url: channel.url,
      logo: channel.logo,
      group: channel.groupTitle,
    );
  }

  Future<void> _hideChannel(TvChannel channel) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _hiddenUrls.add(channel.url);
      if (_playingChannel?.url == channel.url) {
        _fsAutoHideTimer?.cancel();
        _isFullScreen = false;
        _playingChannel = null;
        _playingIndex = -1;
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

  Future<void> _clearCache() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await _loadPlaylist();
  }

  Future<void> _clearSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kHistoryPrefsKey);
    await ZivoPrefs.clearSearchHistory();
    if (mounted) {
      setState(() {
        _searchQuery = '';
        _historyUrls.clear();
      });
    }
  }

  Future<void> _clearAllUserData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kFavoritesPrefsKey);
    await prefs.remove(kHistoryPrefsKey);
    await prefs.remove(kHiddenPrefsKey);
    await prefs.remove(kCustomPlaylistsPrefsKey);
    await ZivoPrefs.clearSearchHistory();
    if (mounted) {
      setState(() {
        _favoriteUrls.clear();
        _historyUrls.clear();
        _hiddenUrls.clear();
        _customPlaylists.clear();
      });
    }
  }

  Future<void> _logoutAccount() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kProStatusPrefsKey);
    await prefs.remove(kUserEmailPrefsKey);
    if (mounted) {
      setState(() {
        _isProAccount = false;
        _userEmail = '';
      });
    }
  }

  Future<void> _loadEpgData() async {
    try {
      final resp = await http
          .get(Uri.parse('$kCleanPlaylistBase/epg.json'))
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200 && mounted) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map) {
          setState(() => _epgSchedule = decoded);
        }
      }
    } catch (_) {}
  }

  String _getCurrentProgram(TvChannel ch) {
    if (ch.tvgId.isEmpty || _epgSchedule.isEmpty) return '';
    final list = _epgSchedule[ch.tvgId] ?? _epgSchedule[ch.tvgId.split('@').first];
    if (list is! List) return '';
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final entry in list) {
      if (entry is List && entry.length >= 3) {
        final start = (entry[0] as num?)?.toInt() ?? 0;
        final stop = (entry[1] as num?)?.toInt() ?? 0;
        if (nowSec >= start && nowSec < stop) {
          return (entry[2] ?? '').toString();
        }
      }
    }
    return '';
  }

  Future<void> _loadPlaylist() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final headers = {
      'User-Agent': _userAgent.isEmpty ? 'IPTVSmartersPlayer' : _userAgent,
      'Accept': '*/*',
    };

    try {
      final url = _activePlaylist.url;

      // 1. Stalker / MAG Portal playlist
      if (url.startsWith('stalker://')) {
        final payload = url.substring('stalker://'.length);
        final parts = payload.split('|');
        if (parts.length < 2) throw Exception('Invalid Stalker Portal configuration.');
        final portal = Uri.decodeComponent(parts[0]);
        final mac = Uri.decodeComponent(parts[1]);

        final stalkerChannels = await StalkerPortalService.fetchChannels(portal, mac);
        final parsed = stalkerChannels.map((sc) {
          final country = _inferCountry(sc.name, sc.groupTitle, '');
          final cmdUri = 'stalker_cmd://${Uri.encodeComponent(portal)}|${Uri.encodeComponent(mac)}|${Uri.encodeComponent(sc.cmd)}';
          return TvChannel(
            name: sc.name,
            url: cmdUri,
            logo: sc.logo,
            category: _mapGroupToCategory(sc.groupTitle),
            groupTitle: sc.groupTitle,
            countryCode: country,
            language: _inferLanguage(sc.name, sc.groupTitle, country),
            advertisedQuality: _inferResolution(sc.name),
          );
        }).toList();

        if (!mounted) return;
        setState(() {
          _allChannels = parsed;
          _isLoading = false;
        });
        return;
      }

      // 2. Xtream Codes playlist
      if (url.contains('/get.php?')) {
        final uri = Uri.parse(url);
        final user = uri.queryParameters['username'] ?? '';
        final pass = uri.queryParameters['password'] ?? '';
        final base = url.split('/get.php').first;

        if (user.isNotEmpty && pass.isNotEmpty) {
          final u = Uri.encodeComponent(user);
          final p = Uri.encodeComponent(pass);

          final results = await Future.wait([
            http.get(Uri.parse('$base/player_api.php?username=$u&password=$p&action=get_live_categories'), headers: headers).timeout(const Duration(seconds: 30)),
            http.get(Uri.parse('$base/player_api.php?username=$u&password=$p&action=get_live_streams'), headers: headers).timeout(const Duration(seconds: 45)),
          ]);

          final catRes = results[0];
          final streamRes = results[1];
          if (streamRes.statusCode != 200) throw Exception('Xtream Live HTTP ${streamRes.statusCode}');

          final catNames = {};
          if (catRes.statusCode == 200) {
            final rawCats = jsonDecode(catRes.body);
            if (rawCats is List) {
              for (final c in rawCats) {
                if (c is Map) {
                  catNames[(c['category_id'] ?? '').toString()] = (c['category_name'] ?? '').toString().trim();
                }
              }
            }
          }

          final rawStreams = jsonDecode(streamRes.body);
          if (rawStreams is! List) throw Exception('Unexpected response from Xtream server.');

          final ext = _streamFormat == 'm3u8' ? 'm3u8' : 'ts';
          final parsed = <TvChannel>[];
          for (final s in rawStreams) {
            if (s is! Map) continue;
            final streamId = (s['stream_id'] ?? '').toString();
            if (streamId.isEmpty) continue;

            final name = (s['name'] ?? 'Unknown Channel').toString();
            final logo = (s['stream_icon'] ?? '').toString();
            final tvgId = (s['epg_channel_id'] ?? '').toString();
            final catId = (s['category_id'] ?? '').toString();
            final rawGroup = (catNames[catId] ?? 'General').toString();
            final country = _inferCountry(name, rawGroup, '');

            parsed.add(
              TvChannel(
                name: name,
                url: '$base/live/$u/$p/$streamId.$ext',
                logo: logo,
                tvgId: tvgId,
                category: _mapGroupToCategory(rawGroup),
                groupTitle: rawGroup.isEmpty ? 'General' : rawGroup,
                countryCode: country,
                language: _inferLanguage(name, rawGroup, country),
                advertisedQuality: _inferResolution(name),
              ),
            );
          }

          if (!mounted) return;
          setState(() {
            _allChannels = parsed;
            _isLoading = false;
          });
          return;
        }
      }

      // 3. Standard M3U playlist
      final response = await http.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 45));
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
        _errorMessage = 'Could not load "${_activePlaylist.name}": $e';
        _isLoading = false;
      });
    }
  }

  // ---------------- TV GUIDE & CATCH-UP ----------------

  void _openTvGuideScreen() {
    _player.pause();
    final guideChannels = _allChannels
        .where((c) => !_hiddenUrls.contains(c.url))
        .map((c) => EpgGuideChannel(
              name: c.name,
              url: c.url,
              logo: c.logo,
              tvgId: c.tvgId,
              groupTitle: c.groupTitle,
              supportsCatchup: c.url.contains('/live/'),
            ))
        .toList();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EpgGuideScreen(
          channels: guideChannels,
          epgSchedule: _epgSchedule,
          accentColor: _accentColor,
          onPlayLive: (gCh) {
            Navigator.pop(context);
            final found = _allChannels.firstWhere(
              (c) => c.url == gCh.url,
              orElse: () => TvChannel(
                name: gCh.name,
                url: gCh.url,
                logo: gCh.logo,
                tvgId: gCh.tvgId,
                category: _mapGroupToCategory(gCh.groupTitle),
                groupTitle: gCh.groupTitle,
                countryCode: 'OTHER',
                language: 'Other',
                advertisedQuality: _inferResolution(gCh.name),
              ),
            );
            _playChannelDirectly(found);
          },
          onPlayCatchup: (gCh, catchupUrl, programTitle) {
            Navigator.pop(context);
            final catchupChannel = TvChannel(
              name: '${gCh.name} • $programTitle (Catch-Up)',
              url: catchupUrl,
              logo: gCh.logo,
              tvgId: gCh.tvgId,
              category: _mapGroupToCategory(gCh.groupTitle),
              groupTitle: gCh.groupTitle,
              countryCode: 'OTHER',
              language: 'Other',
              advertisedQuality: 'Catch-Up',
            );
            _playChannelDirectly(catchupChannel);
          },
        ),
      ),
    );
  }

  // ---------------- HOME DASHBOARD & GLOBAL SEARCH ----------------

  void _openMoviesPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoVodScreen(
          useHardwareDecoding: _useHardwareDecoding,
          initialContentType: 'movie',
          lockContentType: true,
        ),
      ),
    );
  }

  void _openSeriesPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoVodScreen(
          useHardwareDecoding: _useHardwareDecoding,
          initialContentType: 'series',
          lockContentType: true,
        ),
      ),
    );
  }

  void _playChannelDirectly(TvChannel ch) {
    _playingContextList = [ch];
    _playingIndex = 0;
    _enterFullScreen();
    _startChannelPlayback(ch);
  }

  void _openGlobalSearchScreen() {
    final searchable = _allChannels
        .where((c) => !_hiddenUrls.contains(c.url))
        .map((c) => SearchableChannel(
              name: c.name,
              url: c.url,
              group: c.groupTitle,
              logo: c.logo,
              playlistName: _activePlaylist.name,
            ))
        .toList();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoGlobalSearchScreen(
          channels: searchable,
          useHardwareDecoding: _useHardwareDecoding,
          onPlayChannel: (sc) {
            Navigator.pop(context);
            final found = _allChannels.firstWhere(
              (c) => c.url == sc.url,
              orElse: () => TvChannel(
                name: sc.name,
                url: sc.url,
                logo: sc.logo,
                category: _mapGroupToCategory(sc.group),
                groupTitle: sc.group,
                countryCode: 'OTHER',
                language: 'Other',
                advertisedQuality: _inferResolution(sc.name),
              ),
            );
            _playChannelDirectly(found);
          },
        ),
      ),
    );
  }

  void _openHomeDashboard() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoHomeScreen(
          useHardwareDecoding: _useHardwareDecoding,
          onPlayLiveChannel: (stat) {
            Navigator.pop(context);
            final ch = TvChannel(
              name: stat.name,
              url: stat.url,
              logo: stat.logo,
              category: _mapGroupToCategory(stat.group),
              groupTitle: stat.group,
              countryCode: 'OTHER',
              language: 'Other',
              advertisedQuality: _inferResolution(stat.name),
            );
            _playChannelDirectly(ch);
          },
          onOpenLiveTv: () => Navigator.pop(context),
          onOpenMovies: _openMoviesPage,
          onOpenSeries: _openSeriesPage,
          onOpenSearch: _openGlobalSearchScreen,
          onOpenSettings: _openApolloSettingsScreen,
          onExitApp: _shutdownApp,
        ),
      ),
    );
  }

  Future<bool> _verifyParentalPin(String label) async {
    if (!_parentalEnabled) return true;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Row(children: [Icon(Icons.lock, color: _accentColor), const SizedBox(width: 8), Text('PIN Required: $label')]),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim() == _parentalPin),
          decoration: const InputDecoration(hintText: 'Enter 4-digit PIN', filled: true, fillColor: Color(0xFF282830)),
        ),
        actions: [
          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () => Navigator.pop(ctx, false), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Cancel'))),
          const SizedBox(width: 8),
          TvFocusableCard(backgroundColor: _accentColor, borderRadius: 8, onTap: () => Navigator.pop(ctx, ctrl.text.trim() == _parentalPin), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Unlock', style: TextStyle(fontWeight: FontWeight.bold)))),
        ],
      ),
    );
    return ok == true;
  }

  bool _isChannelParentalLocked(TvChannel ch) {
    if (!_parentalEnabled) return false;
    if (_lockedCategories.contains(ch.category)) return true;
    if (_lockedCategories.contains('Adult')) {
      final g = '${ch.groupTitle} ${ch.name}'.toLowerCase();
      if (g.contains('adult') || g.contains('xxx') || g.contains('18+')) return true;
    }
    return false;
  }

  List<_ChannelSection> _buildGroupedSections(List<TvChannel> flatChannels) {
    final sections = <_ChannelSection>[];
    int runningIndex = 0;

    for (final cat in kContentCategories) {
      if (_hiddenCategories.contains(cat.id)) continue;
      final matches = flatChannels.where((c) => c.category == cat.id).toList();
      if (matches.isNotEmpty) {
        sections.add(_ChannelSection(category: cat, channels: matches, startIndex: runningIndex));
        runningIndex += matches.length;
      }
    }
    return sections;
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
      if (_selectedCategory == 'All' && _hiddenCategories.contains(ch.category)) return false;
      if (_selectedCategory == 'Favorites' && !_favoriteUrls.contains(ch.url)) return false;
      if (_selectedCategory != 'All' && _selectedCategory != 'Favorites' && ch.category != _selectedCategory) return false;

      if (_filterGroup != 'All' && ch.groupTitle != _filterGroup) return false;
      if (_filterCountry != 'All' && ch.countryCode != _filterCountry) return false;
      if (_filterLanguage != 'All' && ch.language != _filterLanguage) return false;
      if (_filterResolution != 'All' && ch.advertisedQuality != _filterResolution) return false;

      if (query.isNotEmpty && !ch.name.toLowerCase().contains(query) && !ch.groupTitle.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    if (_activePlaylist.id == 'preset_global' && query.isEmpty && !_hasActiveFilters && filtered.length > 600) {
      return filtered.take(600).toList();
    }
    return filtered;
  }

  void _openFilterPicker({
    required String title,
    required List<String> options,
    required String currentValue,
    required void Function(String) onSelect,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 400,
          height: 360,
          child: ListView.separated(
            itemCount: options.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, i) {
              final opt = options[i];
              final selected = opt == currentValue;
              return TvFocusableCard(
                autofocus: i == 0,
                backgroundColor: selected ? _accentColor : const Color(0xFF26262E),
                borderRadius: 8,
                onTap: () {
                  onSelect(opt);
                  Navigator.pop(ctx);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(opt, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLiveFilterBar() {
    final groups = <String>{'All', ..._allChannels.map((c) => c.groupTitle)}.toList()..sort();
    groups.remove('All');
    groups.insert(0, 'All');

    final countries = <String>{'All', ..._allChannels.map((c) => c.countryCode)}.toList()..sort();
    countries.remove('All');
    countries.insert(0, 'All');

    final languages = <String>{'All', ..._allChannels.map((c) => c.language)}.toList()..sort();
    languages.remove('All');
    languages.insert(0, 'All');

    const resolutions = ['All', '4K', '1080p', 'HD', 'SD', 'Auto'];

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filterPill(
              icon: Icons.folder_open,
              label: _filterGroup == 'All' ? 'Group: All' : 'Group: $_filterGroup',
              active: _filterGroup != 'All',
              onTap: () => _openFilterPicker(
                title: 'Filter by Provider Group',
                options: groups,
                currentValue: _filterGroup,
                onSelect: (v) => setState(() => _filterGroup = v),
              ),
            ),
            const SizedBox(width: 8),
            _filterPill(
              icon: Icons.public,
              label: _filterCountry == 'All' ? 'Country: All' : 'Country: $_filterCountry',
              active: _filterCountry != 'All',
              onTap: () => _openFilterPicker(
                title: 'Filter by Country',
                options: countries,
                currentValue: _filterCountry,
                onSelect: (v) => setState(() => _filterCountry = v),
              ),
            ),
            const SizedBox(width: 8),
            _filterPill(
              icon: Icons.translate,
              label: _filterLanguage == 'All' ? 'Lang: All' : 'Lang: $_filterLanguage',
              active: _filterLanguage != 'All',
              onTap: () => _openFilterPicker(
                title: 'Filter by Language',
                options: languages,
                currentValue: _filterLanguage,
                onSelect: (v) => setState(() => _filterLanguage = v),
              ),
            ),
            const SizedBox(width: 8),
            _filterPill(
              icon: Icons.hd,
              label: _filterResolution == 'All' ? 'Res: All' : 'Res: $_filterResolution',
              active: _filterResolution != 'All',
              onTap: () => _openFilterPicker(
                title: 'Filter by Resolution',
                options: resolutions,
                currentValue: _filterResolution,
                onSelect: (v) => setState(() => _filterResolution = v),
              ),
            ),
            if (_hasActiveFilters) ...[
              const SizedBox(width: 8),
              _filterPill(icon: Icons.clear, label: 'Reset Filters', active: true, onTap: _clearAllFilters),
            ],
          ],
        ),
      ),
    );
  }

  Widget _filterPill({required IconData icon, required String label, required bool active, required VoidCallback onTap}) {
    return TvFocusableCard(
      enableScale: _enableAnimations,
      backgroundColor: active ? _accentColor : const Color(0xFF22222A),
      borderRadius: 18,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  void _openMultiViewScreen() {
    if (!_hasProAccess) {
      _openUpgradeDialog(highlightFeature: 'Multi-View (2×2 Screens)');
      return;
    }
    _player.pause();
    final chMaps = _allChannels
        .where((c) => !_hiddenUrls.contains(c.url))
        .map((c) => {'name': c.name, 'url': c.url, 'category': c.category})
        .toList();
    final plMaps = _allPlaylists.map((p) => {'id': p.id, 'name': p.name, 'url': p.url}).toList();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoMultiViewScreen(
          initialChannels: chMaps,
          favoriteUrls: _favoriteUrls,
          playlists: plMaps,
          activePlaylistId: _activePlaylist.id,
          useHardwareDecoding: _useHardwareDecoding,
          startChannelUrl: _playingChannel?.url,
          startChannelName: _playingChannel?.name,
        ),
      ),
    );
  }

  void _enterFullScreen() {
    if (_browseScrollController.hasClients) {
      _savedBrowseOffset = _browseScrollController.offset;
    }
    setState(() {
      _isFullScreen = true;
      _showFsTopBar = true;
      _showMiniGuide = false;
    });
    _resetFsAutoHideTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_fsTopNodes[0].canRequestFocus) _fsTopNodes[0].requestFocus();
    });
  }

  void _exitFullScreen() {
    _fsAutoHideTimer?.cancel();
    setState(() {
      _isFullScreen = false;
      _showMiniGuide = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_browseScrollController.hasClients && _savedBrowseOffset > 0) {
        final maxExtent = _browseScrollController.position.maxScrollExtent;
        _browseScrollController.jumpTo(_savedBrowseOffset.clamp(0.0, maxExtent));
      }
      Future.delayed(const Duration(milliseconds: 60), () {
        if (mounted && !_isFullScreen && _activeChannelFocusNode.canRequestFocus) {
          _activeChannelFocusNode.requestFocus();
        }
      });
    });
  }

  void _resetFsAutoHideTimer({bool focusBarIfHidden = false}) {
    final wasHidden = !_showFsTopBar;
    if (wasHidden && mounted) {
      setState(() => _showFsTopBar = true);
      if (focusBarIfHidden) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_fsTopNodes[0].canRequestFocus) _fsTopNodes[0].requestFocus();
        });
      }
    }
    _fsAutoHideTimer?.cancel();
    _fsAutoHideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _isFullScreen && _showFsTopBar && !_showMiniGuide) {
        setState(() => _showFsTopBar = false);
      }
    });
  }

  Future<void> _onChannelSelected(List<TvChannel> orderedList, int index) async {
    final channel = orderedList[index];
    if (_isChannelParentalLocked(channel)) {
      final unlocked = await _verifyParentalPin(channel.name);
      if (!unlocked) return;
    }

    final isAlreadyPlaying = _playingChannel?.url == channel.url;

    if (_viewMode == 'list' && _hasProAccess) {
      if (isAlreadyPlaying) {
        _playingContextList = orderedList;
        _playingIndex = index;
        _enterFullScreen();
      } else {
        _playingContextList = orderedList;
        _playingIndex = index;
        await _startChannelPlayback(channel);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isFullScreen && _activeChannelFocusNode.canRequestFocus) {
            _activeChannelFocusNode.requestFocus();
          }
        });
      }
    } else {
      _playingContextList = orderedList;
      _playingIndex = index;
      _enterFullScreen();
      await _startChannelPlayback(channel);
    }
  }

  Future<void> _startChannelPlayback(TvChannel channel) async {
    _reconnectTimer?.cancel();
    _reconnectAttempts = 0;
    setState(() {
      _playingChannel = channel;
      _playerError = null;
      _isBuffering = true;
      _videoWidth = 0;
      _videoHeight = 0;
    });
    _recordWatched(channel);

    String playableUrl = channel.url;
    if (playableUrl.startsWith('stalker_cmd://')) {
      try {
        final payload = playableUrl.substring('stalker_cmd://'.length);
        final parts = payload.split('|');
        if (parts.length >= 3) {
          final portal = Uri.decodeComponent(parts[0]);
          final mac = Uri.decodeComponent(parts[1]);
          final cmd = Uri.decodeComponent(parts[2]);
          playableUrl = await StalkerPortalService.resolveStreamUrl(portal, mac, cmd);
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _isBuffering = false;
            _playerError = 'Stalker link failed: $e';
          });
        }
        return;
      }
    }

    await _player.open(Media(playableUrl));
    await _player.setVolume(_isMuted ? 0.0 : 100.0);
    await _player.setRate(_playbackSpeed);
  }

  Future<void> _switchChannel(int delta) async {
    if (_playingContextList.length <= 1 || _playingIndex < 0) return;
    final nextIdx = (_playingIndex + delta + _playingContextList.length) % _playingContextList.length;
    _playingIndex = nextIdx;
    if (_isFullScreen) _resetFsAutoHideTimer();
    await _startChannelPlayback(_playingContextList[nextIdx]);
  }

  void _setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    setState(() => _sleepMinutesLeft = minutes);
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          _shutdownApp();
        }
      });
    }
  }

  void _openSleepTimerDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Sleep Timer'),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [0, 15, 30, 60, 90].map((m) {
            return TvFocusableCard(
              autofocus: m == 0,
              backgroundColor: _sleepMinutesLeft == m ? _accentColor : const Color(0xFF2B2B33),
              borderRadius: 8,
              onTap: () { _setSleepTimer(m); Navigator.pop(ctx); },
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Text(m == 0 ? 'Off' : '$m min', style: const TextStyle(fontWeight: FontWeight.bold))),
            );
          }).toList(),
        ),
      ),
    );
  }

  String _liveResolutionLabel() {
    if (_videoWidth > 0 && _videoHeight > 0) return '${_videoWidth}×$_videoHeight';
    return _playingChannel?.advertisedQuality ?? 'Auto';
  }

  double? _resolveAspectRatio() {
    if (_aspectMode == '16:9') return 16 / 9;
    if (_aspectMode == '4:3') return 4 / 3;
    return null;
  }

  BoxFit _resolveBoxFit() => _aspectMode == 'Fill' ? BoxFit.cover : BoxFit.contain;

  void _openApolloSettingsScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoSettingsScreen(
          useHardwareDecoding: _useHardwareDecoding,
          viewMode: _viewMode,
          hiddenChannelsCount: _hiddenUrls.length,
          favoritesCount: _favoriteUrls.length,
          playlistsCount: _allPlaylists.length,
          userEmail: _userEmail,
          isProAccount: _isProAccount,
          paywallEnabled: kEnablePaywall,
          onDecoderChanged: _switchDecoderMode,
          onViewModeChanged: _setViewMode,
          onRestoreHiddenChannels: _restoreHiddenChannels,
          onClearCache: _clearCache,
          onClearSearchHistory: _clearSearchHistory,
          onClearAllUserData: _clearAllUserData,
          onLogout: _logoutAccount,
          onOpenLogin: _openAccountLoginDialog,
          onSettingsChanged: _reloadPreferences,
          onPlaylistsUpdated: _reloadCustomPlaylistsFromSettings,
        ),
      ),
    );
  }

  void _openStreamToolsMenu() {
    if (_playingChannel == null) return;
    _fsAutoHideTimer?.cancel();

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
                  Icon(Icons.tune, color: _accentColor),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_playingChannel!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                ],
              ),
              content: SizedBox(
                width: 450,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toolTile(autofocus: true, icon: isFav ? Icons.star : Icons.star_border, iconColor: const Color(0xFFFFB300), label: isFav ? 'Remove from Favorites' : 'Add to Favorites', onTap: () async { await _toggleFavorite(_playingChannel!); setDialogState(() {}); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.calendar_view_day, iconColor: Colors.cyanAccent, label: 'Open TV Guide & Catch-Up', onTap: () { Navigator.pop(dialogContext); _openTvGuideScreen(); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.grid_view_rounded, iconColor: const Color(0xFF00E676), label: 'Open Multi-View (2 or 4 Streams)', onTap: () { Navigator.pop(dialogContext); _openMultiViewScreen(); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.closed_caption, iconColor: Colors.lightBlueAccent, label: 'Closed Captions / Subtitles (${validSubs.length} available)', onTap: () { Navigator.pop(dialogContext); _openSubtitlePicker(validSubs); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.audiotrack, iconColor: Colors.greenAccent, label: 'Audio Track (${validAudios.length} available)', onTap: () { Navigator.pop(dialogContext); _openAudioPicker(validAudios); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.high_quality, iconColor: Colors.amberAccent, label: 'Video Quality (${_liveResolutionLabel()})', onTap: () { Navigator.pop(dialogContext); _openVideoQualityPicker(validVideos); }),
                      const SizedBox(height: 8),
                      _toolTile(
                        icon: Icons.open_in_new,
                        iconColor: Colors.orangeAccent,
                        label: 'Open in External Player (VLC / MX)',
                        onTap: () async {
                          Navigator.pop(dialogContext);
                          await _player.pause();
                          await launchUrl(Uri.parse(_playingChannel!.url), mode: LaunchMode.externalApplication);
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolTile(icon: _isMuted ? Icons.volume_off : Icons.volume_up, label: _isMuted ? 'Unmute Audio' : 'Mute Audio', onTap: () async { setState(() => _isMuted = !_isMuted); await _player.setVolume(_isMuted ? 0.0 : 100.0); setDialogState(() {}); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.memory, label: 'Video Decoder: ${_useHardwareDecoding ? "Hardware (Fast)" : "Software (Color Fix)"}', onTap: () async { Navigator.pop(dialogContext); await _switchDecoderMode(!_useHardwareDecoding); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.refresh, label: 'Reload Stream', onTap: () { Navigator.pop(dialogContext); _startChannelPlayback(_playingChannel!); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.visibility_off, iconColor: Colors.redAccent, label: 'Hide Dead Channel', onTap: () { Navigator.pop(dialogContext); _hideChannel(_playingChannel!); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.bedtime, iconColor: Colors.purpleAccent, label: _sleepMinutesLeft > 0 ? 'Sleep Timer ($_sleepMinutesLeft min)' : 'Sleep Timer (Off)', onTap: () { Navigator.pop(dialogContext); _openSleepTimerDialog(); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.analytics_outlined, iconColor: Colors.cyanAccent, label: _showStreamInfoHud ? 'Hide Stream Info HUD' : 'Show Stream Info HUD', onTap: () { setState(() => _showStreamInfoHud = !_showStreamInfoHud); setDialogState(() {}); }),
                      const SizedBox(height: 12),
                      Text('Audio Sync Delay: ${_audioDelayMs}ms', style: const TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _audioDelayMs -= 100; await _applyMpvDelay('audio-delay', _audioDelayMs); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('-100ms'))),
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _audioDelayMs = 0; await _applyMpvDelay('audio-delay', 0); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('Reset'))),
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _audioDelayMs += 100; await _applyMpvDelay('audio-delay', _audioDelayMs); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('+100ms'))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('Subtitle Timing Offset: ${_subDelayMs}ms', style: const TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _subDelayMs -= 500; await _applyMpvDelay('sub-delay', _subDelayMs); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('-500ms'))),
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _subDelayMs = 0; await _applyMpvDelay('sub-delay', 0); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('Reset'))),
                          TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () async { _subDelayMs += 500; await _applyMpvDelay('sub-delay', _subDelayMs); setDialogState(() {}); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: Text('+500ms'))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text('Playback Speed', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((speed) {
                          final active = _playbackSpeed == speed;
                          return TvFocusableCard(
                            enableScale: _enableAnimations,
                            backgroundColor: active ? _accentColor : const Color(0xFF2B2B33),
                            borderRadius: 8,
                            onTap: () async { setState(() => _playbackSpeed = speed); await _player.setRate(speed); setDialogState(() {}); },
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('${speed}x', style: const TextStyle(fontWeight: FontWeight.bold))),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      const Text('Screen Aspect Ratio', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Auto', '16:9', '4:3', 'Fill'].map((mode) {
                          final active = _aspectMode == mode;
                          return TvFocusableCard(
                            enableScale: _enableAnimations,
                            backgroundColor: active ? _accentColor : const Color(0xFF2B2B33),
                            borderRadius: 8,
                            onTap: () { setState(() => _aspectMode = mode); setDialogState(() {}); },
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text(mode, style: const TextStyle(fontWeight: FontWeight.bold))),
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
    ).then((_) {
      if (_isFullScreen) _resetFsAutoHideTimer();
    });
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
                _toolTile(autofocus: true, icon: Icons.subtitles_off, label: 'Off', onTap: () { _player.setSubtitleTrack(SubtitleTrack.no()); Navigator.pop(ctx); }),
                const SizedBox(height: 6),
                _toolTile(icon: Icons.auto_awesome, label: 'Auto', onTap: () { _player.setSubtitleTrack(SubtitleTrack.auto()); Navigator.pop(ctx); }),
                if (subs.isEmpty)
                  const Padding(padding: EdgeInsets.only(top: 14), child: Text('No embedded caption tracks broadcast on this channel.', style: TextStyle(color: Colors.white60, fontSize: 13))),
                ...subs.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final isCurrent = _activeTrack.subtitle.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.closed_caption, iconColor: isCurrent ? _accentColor : Colors.white, label: label.isEmpty ? 'Track ${t.id}' : label, onTap: () { _player.setSubtitleTrack(t); Navigator.pop(ctx); }),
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
                _toolTile(autofocus: true, icon: Icons.auto_awesome, label: 'Auto (Default)', onTap: () { _player.setAudioTrack(AudioTrack.auto()); Navigator.pop(ctx); }),
                ...audios.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final isCurrent = _activeTrack.audio.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.audiotrack, iconColor: isCurrent ? _accentColor : Colors.white, label: label.isEmpty ? 'Audio ${t.id}' : label, onTap: () { _player.setAudioTrack(t); Navigator.pop(ctx); }),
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
                _toolTile(autofocus: true, icon: Icons.auto_awesome, label: 'Auto (Best Available)', onTap: () { _player.setVideoTrack(VideoTrack.auto()); Navigator.pop(ctx); }),
                ...videos.map((t) {
                  final res = (t.w != null && t.h != null) ? '${t.w}×${t.h}' : 'Track ${t.id}';
                  final isCurrent = _activeTrack.video.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.high_quality, iconColor: isCurrent ? _accentColor : Colors.white, label: t.title != null && t.title!.isNotEmpty ? '$res (${t.title})' : res, onTap: () { _player.setVideoTrack(t); Navigator.pop(ctx); }),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openUpgradeDialog({String? highlightFeature}) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161C),
        title: const Row(children: [Icon(Icons.workspace_premium, color: Color(0xFFFFB300), size: 28), SizedBox(width: 10), Text('Upgrade to ZIVO Pro', style: TextStyle(fontWeight: FontWeight.w900))]),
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
                    decoration: BoxDecoration(color: const Color(0x33E50914), borderRadius: BorderRadius.circular(8), border: Border.all(color: _accentColor)),
                    child: Text('"$highlightFeature" is a ZIVO Pro feature.', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                const Text('Sign up on your phone or computer:', style: TextStyle(fontSize: 12, color: Colors.white60)),
                const SizedBox(height: 4),
                const Text(kUpgradeWebUrl, style: TextStyle(fontSize: 14, color: Color(0xFFFF7A00), fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TvFocusableCard(
                        autofocus: true,
                        backgroundColor: _accentColor,
                        borderRadius: 10,
                        onTap: () { Navigator.pop(ctx); _openAccountLoginDialog(); },
                        child: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: Text('Sign In / Activate Pro', style: TextStyle(fontWeight: FontWeight.bold)))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 10, onTap: () => Navigator.pop(ctx), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12), child: Text('Not Now'))),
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
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email', filled: true, fillColor: Color(0xFF282830))),
                const SizedBox(height: 10),
                TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password / Activation Key', filled: true, fillColor: Color(0xFF282830))),
                if (statusMsg != null) ...[const SizedBox(height: 10), Text(statusMsg!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13))],
              ],
            ),
          ),
          actions: [
            TvFocusableCard(backgroundColor: const Color(0xFF2B2B33), borderRadius: 8, onTap: () => Navigator.pop(ctx), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Cancel'))),
            const SizedBox(width: 8),
            TvFocusableCard(
              backgroundColor: _accentColor,
              borderRadius: 8,
              onTap: busy
                  ? () {}
                  : () async {
                      setDialogState(() { busy = true; statusMsg = 'Connecting to ZIVO Auth...'; });
                      try {
                        final res = await http.post(
                          Uri.parse('$kAuthApiUrl/api/login'),
                          headers: {'Content-Type': 'application/json'},
                          body: jsonEncode({'email': emailCtrl.text.trim(), 'password': passCtrl.text.trim()}),
                        ).timeout(const Duration(seconds: 12));
                        if (res.statusCode == 200) {
                          final data = jsonDecode(res.body) as Map<String, dynamic>;
                          final isPro = data['is_pro'] == true;
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setBool(kProStatusPrefsKey, isPro);
                          await prefs.setString(kUserEmailPrefsKey, emailCtrl.text.trim());
                          if (mounted) setState(() { _isProAccount = isPro; _userEmail = emailCtrl.text.trim(); });
                          if (ctx.mounted) Navigator.pop(ctx);
                        } else {
                          setDialogState(() { busy = false; statusMsg = 'Invalid credentials (HTTP ${res.statusCode}).'; });
                        }
                      } catch (_) {
                        setDialogState(() { busy = false; statusMsg = 'Auth server not connected yet.'; });
                      }
                    },
              child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Sign In', style: TextStyle(fontWeight: FontWeight.bold))),
            ),
          ],
        ),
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
            title: Row(children: [Icon(Icons.playlist_play, color: _accentColor, size: 28), const SizedBox(width: 8), const Text('Playlists & Regions', style: TextStyle(fontWeight: FontWeight.bold))]),
            content: SizedBox(
              width: 440,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TvFocusableCard(
                    autofocus: true,
                    backgroundColor: const Color(0xFF0091EA),
                    borderRadius: 10,
                    onTap: () { Navigator.pop(dialogContext); _openApolloSettingsScreen(); },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.settings, size: 18), SizedBox(width: 8), Text('Manage Xtream, Stalker & M3U', style: TextStyle(fontWeight: FontWeight.bold))]),
                    ),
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
                                blockDown: index == playlists.length - 1,
                                backgroundColor: isActive ? _accentColor : const Color(0xFF26262E),
                                borderRadius: 10,
                                onTap: () { Navigator.pop(dialogContext); _selectPlaylist(pl); },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  child: Row(
                                    children: [
                                      Icon(isActive ? Icons.check_circle : (pl.isPreset ? Icons.verified : (pl.url.startsWith('stalker://') ? Icons.router : Icons.vpn_key)), size: 18, color: Colors.white),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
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
                                  if (_activePlaylist.id == pl.id) await _selectPlaylist(kPresetPlaylists[0]);
                                  setDialogState(() {});
                                },
                                child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.delete, size: 18, color: Colors.redAccent)),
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
              _toolTile(autofocus: true, icon: isFav ? Icons.star : Icons.star_border, iconColor: const Color(0xFFFFB300), label: isFav ? 'Remove from Favorites' : 'Add to Favorites', onTap: () async { await _toggleFavorite(channel); if (ctx.mounted) Navigator.pop(ctx); }),
              const SizedBox(height: 10),
              _toolTile(icon: Icons.visibility_off, iconColor: Colors.redAccent, label: 'Hide Dead Channel', onTap: () async { await _hideChannel(channel); if (ctx.mounted) Navigator.pop(ctx); }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolTile({required IconData icon, required String label, required VoidCallback onTap, Color iconColor = Colors.white, bool autofocus = false}) {
    return TvFocusableCard(
      enableScale: _enableAnimations,
      autofocus: autofocus,
      backgroundColor: const Color(0xFF26262E),
      borderRadius: 10,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [Icon(icon, color: iconColor, size: 21), const SizedBox(width: 12), Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)))]),
      ),
    );
  }

  Widget _buildSidebarItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isSelected = false,
    Color iconColor = Colors.white,
    bool blockUp = false,
    bool blockDown = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: TvFocusableCard(
        enableScale: _enableAnimations,
        blockUp: blockUp,
        blockDown: blockDown,
        backgroundColor: isSelected ? _accentColor : Colors.transparent,
        borderRadius: 10,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 22, color: isSelected ? Colors.white : iconColor),
              if (_sidebarExpanded) ...[
                const SizedBox(width: 12),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white))),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoSurface() {
    if (_playerError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: _accentColor, size: 46),
              const SizedBox(height: 10),
              Text(_playerError!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  TvFocusableCard(enableScale: _enableAnimations, backgroundColor: const Color(0xFF2B2B33), onTap: () => _switchChannel(1), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Next Channel'))),
                  TvFocusableCard(enableScale: _enableAnimations, backgroundColor: const Color(0xFF4A1C1C), onTap: () { if (_playingChannel != null) _hideChannel(_playingChannel!); }, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text('Hide Channel'))),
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
            subtitleViewConfiguration: SubtitleViewConfiguration(
              style: TextStyle(height: 1.35, fontSize: _subtitleFontSize, color: Colors.white, fontWeight: FontWeight.bold, backgroundColor: const Color(0xAA000000)),
            ),
          ),
        ),
        if (_isBuffering)
          Center(child: CircularProgressIndicator(color: _accentColor, strokeWidth: 4)),
        if (_showStreamInfoHud && _playingChannel != null)
          Positioned(
            bottom: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xBB000000), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white24)),
              child: Text(
                'Res: ${_liveResolutionLabel()}  •  Decoder: ${_useHardwareDecoding ? "HW" : "SW"}  •  Sync: ${_audioDelayMs}ms  •  Speed: ${_playbackSpeed}x${_sleepMinutesLeft > 0 ? "  •  Sleep: ${_sleepMinutesLeft}m" : ""}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.cyanAccent),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFullScreenPlayer() {
    final ch = _playingChannel!;
    final isFav = _favoriteUrls.contains(ch.url);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.channelUp): () => _switchChannel(1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () => _switchChannel(-1),
      },
      child: Focus(
        autofocus: !_showFsTopBar && !_showMiniGuide,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.gameButtonB) return KeyEventResult.ignored;

            if (_showMiniGuide) {
              if (key == LogicalKeyboardKey.arrowRight) {
                setState(() => _showMiniGuide = false);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            }

            if (!_showFsTopBar) {
              if (key == LogicalKeyboardKey.arrowUp) {
                _switchChannel(-1);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowDown) {
                _switchChannel(1);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowLeft) {
                setState(() {
                  _showMiniGuide = true;
                  _showFsTopBar = false;
                });
                return KeyEventResult.handled;
              }
              _resetFsAutoHideTimer(focusBarIfHidden: true);
              return KeyEventResult.handled;
            }

            final currentIdx = _fsTopNodes.indexWhere((n) => n.hasFocus);
            if (key == LogicalKeyboardKey.arrowRight) {
              _resetFsAutoHideTimer();
              if (currentIdx >= 0 && currentIdx < _fsTopNodes.length - 1) {
                _fsTopNodes[currentIdx + 1].requestFocus();
              } else if (currentIdx == -1) {
                _fsTopNodes[0].requestFocus();
              }
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowLeft) {
              _resetFsAutoHideTimer();
              if (currentIdx > 0) {
                _fsTopNodes[currentIdx - 1].requestFocus();
              } else if (currentIdx == -1) {
                _fsTopNodes[0].requestFocus();
              }
              return KeyEventResult.handled;
            }
            _resetFsAutoHideTimer();
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _resetFsAutoHideTimer(focusBarIfHidden: true),
            child: Stack(
              children: [
                Positioned.fill(child: _buildVideoSurface()),

                if (_showMiniGuide)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 0,
                    width: 310,
                    child: Container(
                      color: const Color(0xDD0E1016),
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                      child: SafeArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text('Mini-Guide', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                                const Spacer(),
                                TvFocusableCard(
                                  backgroundColor: const Color(0xFF282832),
                                  borderRadius: 16,
                                  onTap: () => setState(() => _showMiniGuide = false),
                                  child: const Padding(padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5), child: Text('Close', style: TextStyle(fontSize: 12))),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: ListView.separated(
                                itemCount: _playingContextList.length > 200 ? 200 : _playingContextList.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 5),
                                itemBuilder: (context, idx) {
                                  final item = _playingContextList[idx];
                                  final active = idx == _playingIndex;
                                  return TvFocusableCard(
                                    autofocus: active || idx == 0,
                                    backgroundColor: active ? _accentColor : const Color(0xFF1D202A),
                                    borderRadius: 8,
                                    onTap: () {
                                      setState(() {
                                        _playingIndex = idx;
                                        _showMiniGuide = false;
                                      });
                                      _startChannelPlayback(item);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      child: Text('${idx + 1}. ${item.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                if (_showFsTopBar && !_showMiniGuide)
                  Positioned(
                    top: 14,
                    left: 16,
                    right: 16,
                    child: SafeArea(
                      child: Row(
                        children: [
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[0],
                            autofocus: true,
                            backgroundColor: const Color(0xB3000000),
                            borderRadius: 24,
                            onTap: _exitFullScreen,
                            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(children: [Icon(Icons.arrow_back, size: 18), SizedBox(width: 4), Text('Browse', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))])),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[1],
                            backgroundColor: const Color(0xB3000000),
                            borderRadius: 24,
                            onTap: () => setState(() { _showMiniGuide = true; _showFsTopBar = false; }),
                            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(children: [Icon(Icons.list, size: 18), SizedBox(width: 4), Text('Guide', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))])),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(enableScale: _enableAnimations, focusNode: _fsTopNodes[2], backgroundColor: const Color(0xB3000000), borderRadius: 24, onTap: () => _switchChannel(-1), child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.skip_previous, size: 20))),
                          const SizedBox(width: 6),
                          TvFocusableCard(enableScale: _enableAnimations, focusNode: _fsTopNodes[3], backgroundColor: const Color(0xB3000000), borderRadius: 24, onTap: () => _switchChannel(1), child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.skip_next, size: 20))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(ch.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                        if (_getCurrentProgram(ch).isNotEmpty)
                                          Text('Now: ${_getCurrentProgram(ch)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.cyanAccent)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: _accentColor, borderRadius: BorderRadius.circular(6)), child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(enableScale: _enableAnimations, focusNode: _fsTopNodes[4], backgroundColor: const Color(0xB3000000), borderRadius: 24, onTap: () { _resetFsAutoHideTimer(); _toggleFavorite(ch); }, child: Padding(padding: const EdgeInsets.all(9), child: Icon(isFav ? Icons.star : Icons.star_border, size: 20, color: const Color(0xFFFFB300)))),
                          const SizedBox(width: 8),
                          TvFocusableCard(enableScale: _enableAnimations, focusNode: _fsTopNodes[5], backgroundColor: const Color(0xB3000000), borderRadius: 24, onTap: _openStreamToolsMenu, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Row(children: [Icon(Icons.tune, size: 18), SizedBox(width: 6), Text('CC & Tools', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))]))),
                          const SizedBox(width: 8),
                          TvFocusableCard(enableScale: _enableAnimations, focusNode: _fsTopNodes[6], backgroundColor: const Color(0xB3000000), borderRadius: 24, onTap: () { _fsAutoHideTimer?.cancel(); setState(() => _showFsTopBar = false); }, child: const Padding(padding: EdgeInsets.all(9), child: Icon(Icons.visibility_off, size: 18, color: Colors.white70))),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(CategoryInfo cat, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Row(
        children: [
          Container(width: 4, height: 18, decoration: BoxDecoration(color: cat.color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Icon(cat.icon, size: 18, color: cat.color),
          const SizedBox(width: 8),
          Text('${cat.title} ($count)', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
        ],
      ),
    );
  }

  Widget _buildListRow(List<TvChannel> orderedList, int index) {
    final ch = orderedList[index];
    final isPlaying = _playingChannel?.url == ch.url && _playingIndex == index;
    final isFav = _favoriteUrls.contains(ch.url);
    final nowTitle = _getCurrentProgram(ch);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TvFocusableCard(
        enableScale: _enableAnimations,
        blockDown: index == orderedList.length - 1,
        focusNode: isPlaying ? _activeChannelFocusNode : null,
        autofocus: _playingChannel == null && index == 0,
        backgroundColor: isPlaying ? const Color(0xFF2F181B) : const Color(0xFF1B1B22),
        borderRadius: 10,
        onTap: () => _onChannelSelected(orderedList, index),
        onLongPress: () => _openChannelOptionsDialog(ch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              SizedBox(width: 34, child: Text('${index + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: isPlaying ? _accentColor : Colors.white38))),
              SizedBox(
                width: 42,
                height: 28,
                child: ch.logo.isNotEmpty
                    ? Image.network(ch.logo, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.tv, size: 22, color: Colors.white38))
                    : const Icon(Icons.tv, size: 22, color: Colors.white38),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ch.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                    Text(
                      nowTitle.isNotEmpty ? 'Now: $nowTitle' : '${ch.groupTitle} • ${ch.advertisedQuality}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: nowTitle.isNotEmpty ? Colors.cyanAccent : Colors.white54),
                    ),
                  ],
                ),
              ),
              if (isFav) const Icon(Icons.star, size: 16, color: Color(0xFFFFB300)),
              if (isPlaying) ...[
                const SizedBox(width: 8),
                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: _accentColor, borderRadius: BorderRadius.circular(6)), child: const Text('LIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900))),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGridCard(List<TvChannel> orderedList, int index) {
    final ch = orderedList[index];
    final isPlaying = _playingChannel?.url == ch.url && _playingIndex == index;
    final isFav = _favoriteUrls.contains(ch.url);

    return TvFocusableCard(
      enableScale: _enableAnimations,
      blockDown: index == orderedList.length - 1,
      focusNode: isPlaying ? _activeChannelFocusNode : null,
      autofocus: _playingChannel == null && index == 0,
      backgroundColor: isPlaying ? const Color(0xFF2F181B) : const Color(0xFF1B1B22),
      borderRadius: 12,
      onTap: () => _onChannelSelected(orderedList, index),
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
                      ? Image.network(ch.logo, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.tv, size: 34, color: Colors.white38))
                      : const Icon(Icons.tv, size: 34, color: Colors.white38),
                ),
                const SizedBox(height: 8),
                Text(ch.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
              ],
            ),
          ),
          if (isFav) const Positioned(top: 6, left: 6, child: Icon(Icons.star, size: 16, color: Color(0xFFFFB300))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final channels = _getFilteredChannels();
    final visibleSidebarCategories = kSidebarCategories.where((c) => !_hiddenCategories.contains(c.id)).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_showMiniGuide) {
          setState(() => _showMiniGuide = false);
        } else if (_isFullScreen) {
          _exitFullScreen();
        } else {
          _player.pause();
          _openHomeDashboard();
        }
      },
      child: _isFullScreen && _playingChannel != null
          ? _buildFullScreenPlayer()
          : Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onFocusChange: (hasFocus) {
                        if (_sidebarExpanded != hasFocus) setState(() => _sidebarExpanded = hasFocus);
                      },
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: _enableAnimations ? 180 : 0),
                        curve: Curves.easeOut,
                        width: _sidebarExpanded ? 232 : 66,
                        color: const Color(0xFF17171D),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(colors: [_accentColor, const Color(0xFFFF7A00)]),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Center(child: Text('Z', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white))),
                                  ),
                                  if (_sidebarExpanded) ...[
                                    const SizedBox(width: 10),
                                    const Expanded(child: Text('ZIVO', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 2.2))),
                                  ],
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView(
                                children: [
                                  if (kEnablePaywall && !_isProAccount)
                                    _buildSidebarItem(icon: Icons.workspace_premium, label: 'Upgrade to Pro', iconColor: const Color(0xFFFFB300), blockUp: true, onTap: _openUpgradeDialog),
                                  _buildSidebarItem(icon: Icons.home, label: 'Home Dashboard', iconColor: _accentColor, blockUp: !(kEnablePaywall && !_isProAccount), onTap: _openHomeDashboard),
                                  _buildSidebarItem(icon: Icons.search, label: 'Global Search', iconColor: Colors.white70, onTap: _openGlobalSearchScreen),
                                  _buildSidebarItem(icon: Icons.playlist_play, label: _activePlaylist.name, iconColor: _accentColor, onTap: _openPlaylistManagerDialog),
                                  _buildSidebarItem(icon: _viewMode == 'list' ? Icons.grid_view : Icons.view_sidebar, label: _viewMode == 'list' ? 'Switch to Grid' : 'Switch to Split List', iconColor: Colors.white70, onTap: () => _setViewMode(_viewMode == 'list' ? 'grid' : 'list')),
                                  _buildSidebarItem(icon: Icons.settings, label: 'Profile & Settings', iconColor: const Color(0xFF29B6F6), onTap: _openApolloSettingsScreen),
                                  const Divider(color: Colors.white12, height: 16, indent: 12, endIndent: 12),
                                  _buildSidebarItem(
                                    icon: Icons.movie_filter,
                                    label: 'Movies',
                                    iconColor: const Color(0xFFFF7A00),
                                    onTap: _openMoviesPage,
                                  ),
                                  _buildSidebarItem(
                                    icon: Icons.live_tv_rounded,
                                    label: 'TV Shows & Series',
                                    iconColor: const Color(0xFFAB47BC),
                                    onTap: _openSeriesPage,
                                  ),
                                  const Divider(color: Colors.white12, height: 16, indent: 12, endIndent: 12),
                                  if (_sidebarExpanded)
                                    const Padding(
                                      padding: EdgeInsets.fromLTRB(16, 2, 12, 4),
                                      child: Text('LIVE TV', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white38, letterSpacing: 1.2)),
                                    ),
                                  _buildSidebarItem(icon: Icons.grid_view_rounded, label: 'Multi-View (2×2)', iconColor: const Color(0xFF00E676), onTap: _openMultiViewScreen),
                                  _buildSidebarItem(icon: Icons.calendar_view_day, label: 'TV Guide & Catch-Up', iconColor: Colors.cyanAccent, onTap: _openTvGuideScreen),
                                  ...List.generate(visibleSidebarCategories.length, (i) {
                                    final cat = visibleSidebarCategories[i];
                                    return _buildSidebarItem(
                                      icon: cat.icon,
                                      label: cat.title,
                                      iconColor: cat.color,
                                      isSelected: _selectedCategory == cat.id,
                                      blockDown: i == visibleSidebarCategories.length - 1,
                                      onTap: () async {
                                        if (_parentalEnabled && _lockedCategories.contains(cat.id)) {
                                          final ok = await _verifyParentalPin(cat.title);
                                          if (!ok) return;
                                        }
                                        setState(() {
                                          _selectedCategory = cat.id;
                                          _savedBrowseOffset = 0.0;
                                        });
                                        if (_browseScrollController.hasClients) _browseScrollController.jumpTo(0);
                                      },
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (kEnablePaywall && !_isProAccount)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                              color: const Color(0xFF28181A),
                              child: Row(
                                children: [
                                  const Icon(Icons.workspace_premium, color: Color(0xFFFFB300), size: 18),
                                  const SizedBox(width: 8),
                                  const Expanded(child: Text('ZIVO Free: Unlock Split-Screen Live Preview, Custom Playlists & Closed Captions with ZIVO Pro.', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13))),
                                  const SizedBox(width: 10),
                                  TvFocusableCard(backgroundColor: _accentColor, borderRadius: 16, onTap: _openUpgradeDialog, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: Text('Upgrade', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)))),
                                ],
                              ),
                            ),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                            child: Row(
                              children: [
                                Text('${_activePlaylist.name}  •  $_selectedCategory (${channels.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                                if (_searchQuery.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Chip(label: Text('Search: $_searchQuery'), backgroundColor: _accentColor, deleteIcon: const Icon(Icons.close, size: 16), onDeleted: () => setState(() => _searchQuery = '')),
                                ],
                                const Spacer(),
                                Text(
                                  _viewMode == 'list' ? '1st Click: Preview  •  2nd Click: Fullscreen' : 'Click: Watch  •  Hold Select: Options',
                                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),

                          if (!_isLoading && _allChannels.isNotEmpty) _buildLiveFilterBar(),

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
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(color: _accentColor, strokeWidth: 4), const SizedBox(height: 16), const Text('Loading ZIVO channels...', style: TextStyle(fontSize: 17))]),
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
            TvFocusableCard(autofocus: true, onTap: _loadPlaylist, backgroundColor: _accentColor, borderRadius: 10, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 11), child: Text('Try Again', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)))),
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
                  : 'No channels match your current filters.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: Colors.white70),
        ),
      );
    }

    final isGrouped = _selectedCategory == 'All' && !_hasActiveFilters && _searchQuery.isEmpty;
    final sections = isGrouped ? _buildGroupedSections(channels) : <_ChannelSection>[];
    final orderedList = isGrouped ? [for (final s in sections) ...s.channels] : channels;

    if (_viewMode == 'list' && _hasProAccess) {
      return Row(
        children: [
          Expanded(
            flex: 5,
            child: CustomScrollView(
              controller: _browseScrollController,
              slivers: [
                if (isGrouped)
                  for (final sec in sections) ...[
                    SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverToBoxAdapter(child: _buildSectionHeader(sec.category, sec.channels.length))),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
                      sliver: SliverList(delegate: SliverChildBuilderDelegate((context, i) => _buildListRow(orderedList, sec.startIndex + i), childCount: sec.channels.length)),
                    ),
                  ]
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 20),
                    sliver: SliverList(delegate: SliverChildBuilderDelegate((context, i) => _buildListRow(orderedList, i), childCount: orderedList.length)),
                  ),
              ],
            ),
          ),

          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 18, 20),
              child: Container(
                decoration: BoxDecoration(color: const Color(0xFF17171D), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                                      Expanded(child: Text(_playingChannel!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                                      Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: _accentColor, borderRadius: BorderRadius.circular(6)), child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  if (_getCurrentProgram(_playingChannel!).isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 3),
                                      child: Text(
                                        'Now Playing: ${_getCurrentProgram(_playingChannel!)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.cyanAccent),
                                      ),
                                    ),
                                  Text('${_playingChannel!.groupTitle}  •  Decoder: ${_useHardwareDecoding ? "Hardware" : "Software"}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                                  const Spacer(),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      TvFocusableCard(enableScale: _enableAnimations, backgroundColor: _accentColor, borderRadius: 8, onTap: _enterFullScreen, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.fullscreen, size: 18), SizedBox(width: 6), Text('Fullscreen', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))]))),
                                      TvFocusableCard(enableScale: _enableAnimations, backgroundColor: const Color(0xFF282832), borderRadius: 8, onTap: _openMultiViewScreen, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.grid_view_rounded, size: 18, color: Color(0xFF00E676)), SizedBox(width: 5), Text('Multi-View', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))]))),
                                      TvFocusableCard(
                                        enableScale: _enableAnimations,
                                        backgroundColor: const Color(0xFF282832),
                                        borderRadius: 8,
                                        onTap: () => _toggleFavorite(_playingChannel!),
                                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(_favoriteUrls.contains(_playingChannel!.url) ? Icons.star : Icons.star_border, size: 18, color: const Color(0xFFFFB300)), const SizedBox(width: 5), const Text('Favorite', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))])),
                                      ),
                                      TvFocusableCard(enableScale: _enableAnimations, backgroundColor: const Color(0xFF282832), borderRadius: 8, onTap: _openStreamToolsMenu, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.tune, size: 18), SizedBox(width: 5), Text('CC & Tools', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))]))),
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

    return CustomScrollView(
      controller: _browseScrollController,
      slivers: [
        if (isGrouped)
          for (final sec in sections) ...[
            SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 18), sliver: SliverToBoxAdapter(child: _buildSectionHeader(sec.category, sec.channels.length))),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, childAspectRatio: 1.18, crossAxisSpacing: 12, mainAxisSpacing: 12),
                delegate: SliverChildBuilderDelegate((context, i) => _buildGridCard(orderedList, sec.startIndex + i), childCount: sec.channels.length),
              ),
            ),
          ]
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, childAspectRatio: 1.18, crossAxisSpacing: 12, mainAxisSpacing: 12),
              delegate: SliverChildBuilderDelegate((context, i) => _buildGridCard(orderedList, i), childCount: orderedList.length),
            ),
          ),
      ],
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
  final FocusNode? focusNode;
  final bool enableScale;
  final bool blockUp;
  final bool blockDown;

  const TvFocusableCard({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.backgroundColor = const Color(0xFF26262E),
    this.borderRadius = 12,
    this.autofocus = false,
    this.focusNode,
    this.enableScale = true,
    this.blockUp = false,
    this.blockDown = false,
  });

  @override
  State<TvFocusableCard> createState() => _TvFocusableCardState();
}

class _TvFocusableCardState extends State<TvFocusableCard> {
  bool _isFocused = false;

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
      child: AnimatedScale(
        scale: (_isFocused && widget.enableScale) ? 1.04 : 1.0,
        duration: Duration(milliseconds: widget.enableScale ? 110 : 0),
        child: Material(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          elevation: _isFocused ? 10 : 0,
          child: InkWell(
            focusNode: widget.focusNode,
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
      ),
    );
  }
}
