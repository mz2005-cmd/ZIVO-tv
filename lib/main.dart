import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';
import 'multiview_screen.dart';

// ============================================================================
// MONETIZATION, AUTH & AUTO-CLEANED PLAYLIST BASE URL
// ============================================================================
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

// All presets point directly to their daily auto-cleaned M3U files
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
  // MediaKit Player
  late Player _player;
  late VideoController _videoController;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  // Scroll & Focus Preservation + Explicit Fullscreen Top Bar Nodes
  final ScrollController _browseScrollController = ScrollController();
  final FocusNode _activeChannelFocusNode = FocusNode();
  // [0: Browse, 1: Prev, 2: Next, 3: Favorite, 4: CC & Tools, 5: Hide]
  final List<FocusNode> _fsTopNodes = List.generate(6, (_) => FocusNode());
  double _savedBrowseOffset = 0.0;
  Timer? _fsAutoHideTimer;
  Timer? _sleepTimer;
  int _sleepMinutesLeft = 0;
  bool _showStreamInfoHud = false;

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
  String _aspectMode = 'Auto';
  bool _useHardwareDecoding = true;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  // App Data & UI State
  List<PlaylistSource> _customPlaylists = [];
  PlaylistSource _activePlaylist = kPresetPlaylists[0];
  List<TvChannel> _allChannels = [];
  Set<String> _favoriteUrls = {};
  List<String> _historyUrls = [];
  Set<String> _hiddenUrls = {};

  Set<String> _hiddenCategories = {};
  double _subtitleFontSize = 24.0;
  bool _enableAnimations = true;

  String _selectedCategory = 'All';
  String _searchQuery = '';
  String _viewMode = 'list';
  bool _sidebarExpanded = false;
  bool _isLoading = true;
  String? _errorMessage;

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

    _playerSubs.add(_player.stream.buffering.listen((b) { if (mounted && _isBuffering != b) setState(() => _isBuffering = b); }));
    _playerSubs.add(_player.stream.width.listen((w) { if (mounted && w != null && w != _videoWidth) setState(() => _videoWidth = w); }));
    _playerSubs.add(_player.stream.height.listen((h) { if (mounted && h != null && h != _videoHeight) setState(() => _videoHeight = h); }));
    _playerSubs.add(_player.stream.tracks.listen((t) { if (mounted) setState(() => _tracks = t); }));
    _playerSubs.add(_player.stream.track.listen((t) { if (mounted) setState(() => _activeTrack = t); }));
    _playerSubs.add(_player.stream.error.listen((err) { if (mounted && err.isNotEmpty) setState(() => _playerError = 'Stream offline or unavailable.'); }));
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
      _subtitleFontSize = prefs.getDouble(kPrefSubSize) ?? 24.0;
      _enableAnimations = prefs.getBool(kPrefAnimations) ?? true;
    });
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
    final defaultHome = prefs.getString(kPrefDefaultHome) ?? 'All';
    final hiddenCats = (prefs.getStringList(kPrefHiddenCategories) ?? []).toSet();
    final subSize = prefs.getDouble(kPrefSubSize) ?? 24.0;
    final animations = prefs.getBool(kPrefAnimations) ?? true;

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
      _selectedCategory = defaultHome;
      _hiddenCategories = hiddenCats;
      _subtitleFontSize = subSize;
      _enableAnimations = animations;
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
        _errorMessage = 'Could not load "${_activePlaylist.name}". Run the Daily Scanner in GitHub Actions or check your internet.';
        _isLoading = false;
      });
    }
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
      if (_selectedCategory != 'All' && _selectedCategory != 'Favorites' && ch.category != _selectedCategory) {
        return false;
      }
      if (query.isNotEmpty && !ch.name.toLowerCase().contains(query)) return false;
      return true;
    }).toList();

    if (_activePlaylist.id == 'preset_global' && query.isEmpty && filtered.length > 600) {
      return filtered.take(600).toList();
    }
    return filtered;
  }

  void _enterFullScreen() {
    if (_browseScrollController.hasClients) {
      _savedBrowseOffset = _browseScrollController.offset;
    }
    setState(() {
      _isFullScreen = true;
      _showFsTopBar = true;
    });
    _resetFsAutoHideTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_fsTopNodes[0].canRequestFocus) _fsTopNodes[0].requestFocus();
    });
  }

  void _exitFullScreen() {
    _fsAutoHideTimer?.cancel();
    setState(() => _isFullScreen = false);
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
      if (mounted && _isFullScreen && _showFsTopBar) setState(() => _showFsTopBar = false);
    });
  }

  Future<void> _onChannelSelected(List<TvChannel> orderedList, int index) async {
    final channel = orderedList[index];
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
    if (_isFullScreen) _resetFsAutoHideTimer();
    await _startChannelPlayback(_playingContextList[nextIdx]);
  }

  void _setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    setState(() => _sleepMinutesLeft = minutes);
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          _player.stop();
          SystemNavigator.pop();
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
              backgroundColor: _sleepMinutesLeft == m ? const Color(0xFFE50914) : const Color(0xFF2B2B33),
              borderRadius: 8,
              onTap: () { _setSleepTimer(m); Navigator.pop(ctx); },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Text(m == 0 ? 'Off' : '$m min', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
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
        ),
      ),
    );
  }

  // ============================================================================
  // FIRESTICK-SAFE INPUT FIELD & EXIT CONFIRMATION
  // ============================================================================
  Widget _tvInputField({
    required TextEditingController controller,
    required String label,
    required FocusNode focusNode,
    FocusNode? prevFocus,
    FocusNode? nextFocus,
    bool obscureText = false,
    bool autofocus = false,
  }) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowDown && nextFocus != null) {
            nextFocus.requestFocus();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp && prevFocus != null) {
            prevFocus.requestFocus();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: obscureText,
        textInputAction: nextFocus != null ? TextInputAction.next : TextInputAction.done,
        onSubmitted: (_) => nextFocus?.requestFocus(),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: const Color(0xFF282830),
          focusedBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: Color(0xFF29B6F6), width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  void _openExitConfirmDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Row(
          children: [
            Icon(Icons.exit_to_app, color: Color(0xFFE50914)),
            SizedBox(width: 10),
            Text('Exit ZIVO?', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text('Are you sure you want to close ZIVO and return to your TV home screen?'),
        actions: [
          TvFocusableCard(
            autofocus: true,
            backgroundColor: const Color(0xFF2B2B33),
            borderRadius: 8,
            onTap: () => Navigator.pop(ctx),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Text('Continue Watching', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(width: 8),
          TvFocusableCard(
            backgroundColor: const Color(0xFFE50914),
            borderRadius: 8,
            onTap: () {
              Navigator.pop(ctx);
              SystemNavigator.pop();
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Text('Exit App', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // STREAM TOOLS, UPGRADE, LOGIN, SEARCH & PLAYLIST DIALOGS
  // ============================================================================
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
                  const Icon(Icons.tune, color: Color(0xFFE50914)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_playingChannel!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toolTile(autofocus: true, icon: isFav ? Icons.star : Icons.star_border, iconColor: const Color(0xFFFFB300), label: isFav ? 'Remove from Favorites' : 'Add to Favorites', onTap: () async { await _toggleFavorite(_playingChannel!); setDialogState(() {}); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.closed_caption, iconColor: Colors.lightBlueAccent, label: 'Closed Captions / Subtitles (${validSubs.length} available)', onTap: () { Navigator.pop(dialogContext); _openSubtitlePicker(validSubs); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.audiotrack, iconColor: Colors.greenAccent, label: 'Audio Track (${validAudios.length} available)', onTap: () { Navigator.pop(dialogContext); _openAudioPicker(validAudios); }),
                      const SizedBox(height: 8),
                      _toolTile(icon: Icons.high_quality, iconColor: Colors.amberAccent, label: 'Video Quality (${_liveResolutionLabel()})', onTap: () { Navigator.pop(dialogContext); _openVideoQualityPicker(validVideos); }),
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
                      const SizedBox(height: 14),
                      const Text('Playback Speed', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((speed) {
                          final active = _playbackSpeed == speed;
                          return TvFocusableCard(
                            enableScale: _enableAnimations,
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2B2B33),
                            borderRadius: 8,
                            onTap: () async { setState(() => _playbackSpeed = speed); await _player.setRate(speed); setDialogState(() {}); },
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('${speed}x', style: const TextStyle(fontWeight: FontWeight.bold))),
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
                            enableScale: _enableAnimations,
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2B2B33),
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
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.closed_caption, iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white, label: label.isEmpty ? 'Track ${t.id}' : label, onTap: () { _player.setSubtitleTrack(t); Navigator.pop(ctx); }),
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
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.audiotrack, iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white, label: label.isEmpty ? 'Audio ${t.id}' : label, onTap: () { _player.setAudioTrack(t); Navigator.pop(ctx); }),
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
                    child: _toolTile(icon: isCurrent ? Icons.check_circle : Icons.high_quality, iconColor: isCurrent ? const Color(0xFFE50914) : Colors.white, label: t.title != null && t.title!.isNotEmpty ? '$res (${t.title})' : res, onTap: () { _player.setVideoTrack(t); Navigator.pop(ctx); }),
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
                    decoration: BoxDecoration(color: const Color(0x33E50914), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE50914))),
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
                        backgroundColor: const Color(0xFFE50914),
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
    final fEmail = FocusNode();
    final fPass = FocusNode();
    final fSignIn = FocusNode();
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
                _tvInputField(controller: emailCtrl, label: 'Email', focusNode: fEmail, nextFocus: fPass, autofocus: true),
                const SizedBox(height: 10),
                _tvInputField(controller: passCtrl, label: 'Password / Activation Key', focusNode: fPass, prevFocus: fEmail, nextFocus: fSignIn, obscureText: true),
                if (statusMsg != null) ...[const SizedBox(height: 10), Text(statusMsg!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13))],
              ],
            ),
          ),
          actions: [
            TvFocusableCard(
              backgroundColor: const Color(0xFF2B2B33),
              borderRadius: 8,
              onTap: () => Navigator.pop(ctx),
              child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Cancel')),
            ),
            const SizedBox(width: 8),
            TvFocusableCard(
              focusNode: fSignIn,
              backgroundColor: const Color(0xFFE50914),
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
          onSubmitted: (val) { setState(() => _searchQuery = val.trim()); Navigator.pop(ctx); },
          decoration: const InputDecoration(hintText: 'Type channel name...', filled: true, fillColor: Color(0xFF282830)),
        ),
        actions: [
          TextButton(onPressed: () { setState(() => _searchQuery = ''); Navigator.pop(ctx); }, child: const Text('Clear')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
            onPressed: () { setState(() => _searchQuery = ctrl.text.trim()); Navigator.pop(ctx); },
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
            title: const Row(children: [Icon(Icons.playlist_play, color: Color(0xFFE50914), size: 28), SizedBox(width: 8), Text('Playlists & Regions', style: TextStyle(fontWeight: FontWeight.bold))]),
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
                            if (!_hasProAccess) { _openUpgradeDialog(highlightFeature: 'Custom M3U Playlists'); } else { _openAddM3uDialog(); }
                          },
                          child: const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_link, size: 18), SizedBox(width: 6), Text('Add M3U URL', style: TextStyle(fontWeight: FontWeight.bold))])),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TvFocusableCard(
                          backgroundColor: const Color(0xFF2B2B33),
                          borderRadius: 10,
                          onTap: () {
                            Navigator.pop(dialogContext);
                            if (!_hasProAccess) { _openUpgradeDialog(highlightFeature: 'Xtream Codes Login'); } else { _openAddXtreamDialog(); }
                          },
                          child: const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.vpn_key, size: 18), SizedBox(width: 6), Text('Add Xtream', style: TextStyle(fontWeight: FontWeight.bold))])),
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
                                blockDown: index == playlists.length - 1,
                                backgroundColor: isActive ? const Color(0xFFE50914) : const Color(0xFF26262E),
                                borderRadius: 10,
                                onTap: () { Navigator.pop(dialogContext); _selectPlaylist(pl); },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  child: Row(
                                    children: [
                                      Icon(isActive ? Icons.check_circle : Icons.verified, size: 18, color: Colors.white),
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

  void _openAddM3uDialog() {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final fName = FocusNode();
    final fUrl = FocusNode();
    final fSave = FocusNode();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Add Custom M3U URL'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _tvInputField(controller: nameCtrl, label: 'Playlist Name', focusNode: fName, nextFocus: fUrl, autofocus: true),
              const SizedBox(height: 12),
              _tvInputField(controller: urlCtrl, label: 'M3U URL (http://...)', focusNode: fUrl, prevFocus: fName, nextFocus: fSave),
            ],
          ),
        ),
        actions: [
          TvFocusableCard(
            backgroundColor: const Color(0xFF2B2B33),
            borderRadius: 8,
            onTap: () => Navigator.pop(ctx),
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Cancel')),
          ),
          const SizedBox(width: 8),
          TvFocusableCard(
            focusNode: fSave,
            backgroundColor: const Color(0xFFE50914),
            borderRadius: 8,
            onTap: () async {
              final url = urlCtrl.text.trim();
              if (url.isEmpty) return;
              final newPl = PlaylistSource(id: 'custom_${DateTime.now().millisecondsSinceEpoch}', name: nameCtrl.text.trim().isEmpty ? 'Custom M3U' : nameCtrl.text.trim(), url: url);
              setState(() => _customPlaylists.add(newPl));
              await _saveCustomPlaylists();
              if (ctx.mounted) Navigator.pop(ctx);
              await _selectPlaylist(newPl);
            },
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Save & Load', style: TextStyle(fontWeight: FontWeight.bold))),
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

    final fName = FocusNode();
    final fServer = FocusNode();
    final fUser = FocusNode();
    final fPass = FocusNode();
    final fSave = FocusNode();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Add Xtream Codes Login'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _tvInputField(controller: nameCtrl, label: 'Playlist Name', focusNode: fName, nextFocus: fServer, autofocus: true),
                const SizedBox(height: 10),
                _tvInputField(controller: serverCtrl, label: 'Server URL (http://host:8080)', focusNode: fServer, prevFocus: fName, nextFocus: fUser),
                const SizedBox(height: 10),
                _tvInputField(controller: userCtrl, label: 'Username', focusNode: fUser, prevFocus: fServer, nextFocus: fPass),
                const SizedBox(height: 10),
                _tvInputField(controller: passCtrl, label: 'Password', focusNode: fPass, prevFocus: fUser, nextFocus: fSave, obscureText: true),
              ],
            ),
          ),
        ),
        actions: [
          TvFocusableCard(
            backgroundColor: const Color(0xFF2B2B33),
            borderRadius: 8,
            onTap: () => Navigator.pop(ctx),
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Cancel')),
          ),
          const SizedBox(width: 8),
          TvFocusableCard(
            focusNode: fSave,
            backgroundColor: const Color(0xFFE50914),
            borderRadius: 8,
            onTap: () async {
              final rawServer = serverCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
              final user = Uri.encodeComponent(userCtrl.text.trim());
              final pass = Uri.encodeComponent(passCtrl.text.trim());
              if (rawServer.isEmpty || user.isEmpty || pass.isEmpty) return;
              final m3uUrl = '$rawServer/get.php?username=$user&password=$pass&type=m3u_plus&output=ts';
              final newPl = PlaylistSource(id: 'xtream_${DateTime.now().millisecondsSinceEpoch}', name: nameCtrl.text.trim().isEmpty ? 'Xtream Playlist' : nameCtrl.text.trim(), url: m3uUrl);
              setState(() => _customPlaylists.add(newPl));
              await _saveCustomPlaylists();
              if (ctx.mounted) Navigator.pop(ctx);
              await _selectPlaylist(newPl);
            },
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('Save & Load', style: TextStyle(fontWeight: FontWeight.bold))),
          ),
        ],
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
              const Icon(Icons.error_outline, color: Color(0xFFE50914), size: 46),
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
          const Center(child: CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4)),
        if (_showStreamInfoHud && _playingChannel != null)
          Positioned(
            bottom: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xBB000000), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white24)),
              child: Text(
                'Res: ${_liveResolutionLabel()}  •  Decoder: ${_useHardwareDecoding ? "HW" : "SW"}  •  Speed: ${_playbackSpeed}x${_sleepMinutesLeft > 0 ? "  •  Sleep: ${_sleepMinutesLeft}m" : ""}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.cyanAccent),
              ),
            ),
          ),
      ],
    );
  }

  // Fullscreen Player with Explicit Left/Right Top Bar Traversal
  Widget _buildFullScreenPlayer() {
    final ch = _playingChannel!;
    final isFav = _favoriteUrls.contains(ch.url);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.channelUp): () => _switchChannel(1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () => _switchChannel(-1),
      },
      child: Focus(
        autofocus: !_showFsTopBar,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
              return KeyEventResult.ignored;
            }
            if (!_showFsTopBar) {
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
                if (_showFsTopBar)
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
                            onTap: () => _switchChannel(-1),
                            child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.skip_previous, size: 20)),
                          ),
                          const SizedBox(width: 6),
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[2],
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
                                  Expanded(child: Text(ch.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
                                  const SizedBox(width: 8),
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)), child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[3],
                            backgroundColor: const Color(0xB3000000),
                            borderRadius: 24,
                            onTap: () { _resetFsAutoHideTimer(); _toggleFavorite(ch); },
                            child: Padding(padding: const EdgeInsets.all(9), child: Icon(isFav ? Icons.star : Icons.star_border, size: 20, color: const Color(0xFFFFB300))),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[4],
                            backgroundColor: const Color(0xB3000000),
                            borderRadius: 24,
                            onTap: _openStreamToolsMenu,
                            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Row(children: [Icon(Icons.tune, size: 18), SizedBox(width: 6), Text('CC & Tools', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))])),
                          ),
                          const SizedBox(width: 8),
                          TvFocusableCard(
                            enableScale: _enableAnimations,
                            focusNode: _fsTopNodes[5],
                            backgroundColor: const Color(0xB3000000),
                            borderRadius: 24,
                            onTap: () { _fsAutoHideTimer?.cancel(); setState(() => _showFsTopBar = false); },
                            child: const Padding(padding: EdgeInsets.all(9), child: Icon(Icons.visibility_off, size: 18, color: Colors.white70)),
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TvFocusableCard(
        enableScale: _enableAnimations,
        blockUp: index == 0,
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
              SizedBox(width: 34, child: Text('${index + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: isPlaying ? const Color(0xFFE50914) : Colors.white38))),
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
                    Text('${ch.category} • ${ch.advertisedQuality}', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                  ],
                ),
              ),
              if (isFav) const Icon(Icons.star, size: 16, color: Color(0xFFFFB300)),
              if (isPlaying) ...[
                const SizedBox(width: 8),
                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)), child: const Text('LIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900))),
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
        if (_isFullScreen) {
          _exitFullScreen();
        } else {
          _openExitConfirmDialog();
        }
      },
      child: _isFullScreen && _playingChannel != null
          ? _buildFullScreenPlayer()
          : Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    // Auto-Hiding Left Sidebar (Boundary-locked at top & bottom)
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
                                      gradient: const LinearGradient(colors: [Color(0xFFFF2A3C), Color(0xFFFF7A00)]),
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
                                  _buildSidebarItem(icon: Icons.search, label: _searchQuery.isEmpty ? 'Search' : 'Search: $_searchQuery', iconColor: _searchQuery.isEmpty ? Colors.white70 : const Color(0xFFE50914), blockUp: !(kEnablePaywall && !_isProAccount), onTap: _openSearchDialog),
                                  _buildSidebarItem(icon: Icons.playlist_play, label: _activePlaylist.name, iconColor: const Color(0xFFE50914), onTap: _openPlaylistManagerDialog),
                                  _buildSidebarItem(icon: _viewMode == 'list' ? Icons.grid_view : Icons.view_sidebar, label: _viewMode == 'list' ? 'Switch to Grid' : 'Switch to Split List', iconColor: Colors.white70, onTap: () => _setViewMode(_viewMode == 'list' ? 'grid' : 'list')),
                                  _buildSidebarItem(icon: Icons.settings, label: 'Profile & Settings', iconColor: const Color(0xFF29B6F6), onTap: _openApolloSettingsScreen),
                                  const Divider(color: Colors.white12, height: 16, indent: 12, endIndent: 12),
                                  _buildSidebarItem(
                                    icon: Icons.movie_filter,
                                    label: 'Movies',
                                    iconColor: const Color(0xFFFF7A00),
                                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ZivoVodScreen(useHardwareDecoding: _useHardwareDecoding, initialContentType: 'movie'))),
                                  ),
                                  _buildSidebarItem(
                                    icon: Icons.live_tv_rounded,
                                    label: 'Series',
                                    iconColor: const Color(0xFFAB47BC),
                                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ZivoVodScreen(useHardwareDecoding: _useHardwareDecoding, initialContentType: 'series'))),
                                  ),
                                  _buildSidebarItem(
                                    icon: Icons.grid_view_rounded,
                                    label: 'Multi-View (2×2)',
                                    iconColor: const Color(0xFF00E676),
                                    onTap: () {
                                      if (!_hasProAccess) {
                                        _openUpgradeDialog(highlightFeature: 'Multi-View (2×2 Screens)');
                                        return;
                                      }
                                      final chMaps = channels.map((c) => {'name': c.name, 'url': c.url}).toList();
                                      Navigator.push(context, MaterialPageRoute(builder: (_) => ZivoMultiViewScreen(channels: chMaps, useHardwareDecoding: _useHardwareDecoding)));
                                    },
                                  ),
                                  const Divider(color: Colors.white12, height: 16, indent: 12, endIndent: 12),
                                  if (_sidebarExpanded)
                                    const Padding(
                                      padding: EdgeInsets.fromLTRB(16, 2, 12, 4),
                                      child: Text('LIVE TV', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white38, letterSpacing: 1.2)),
                                    ),
                                  ...List.generate(visibleSidebarCategories.length, (i) {
                                    final cat = visibleSidebarCategories[i];
                                    return _buildSidebarItem(
                                      icon: cat.icon,
                                      label: cat.title,
                                      iconColor: cat.color,
                                      isSelected: _selectedCategory == cat.id,
                                      blockDown: i == visibleSidebarCategories.length - 1,
                                      onTap: () {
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

                    // Main Content Area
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
                                  TvFocusableCard(backgroundColor: const Color(0xFFE50914), borderRadius: 16, onTap: _openUpgradeDialog, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: Text('Upgrade', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)))),
                                ],
                              ),
                            ),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                            child: Row(
                              children: [
                                Text('${_activePlaylist.name}  •  $_selectedCategory (${channels.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                                if (_searchQuery.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Chip(label: Text('Filter: $_searchQuery'), backgroundColor: const Color(0xFFE50914), deleteIcon: const Icon(Icons.close, size: 16), onDeleted: () => setState(() => _searchQuery = '')),
                                ],
                                const Spacer(),
                                Text(
                                  _viewMode == 'list' ? '1st Click: Preview  •  2nd Click: Fullscreen' : 'Click: Watch  •  Hold Select: Options',
                                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),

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
        child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4), SizedBox(height: 16), Text('Loading ZIVO channels...', style: TextStyle(fontSize: 17))]),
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
            TvFocusableCard(autofocus: true, onTap: _loadPlaylist, backgroundColor: const Color(0xFFE50914), borderRadius: 10, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 11), child: Text('Try Again', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)))),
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

    final isGrouped = _selectedCategory == 'All';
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
                                      Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)), child: Text(_liveResolutionLabel(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text('${_playingChannel!.category}  •  Decoder: ${_useHardwareDecoding ? "Hardware" : "Software"}', style: const TextStyle(fontSize: 12, color: Colors.white60)),
                                  const Spacer(),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      TvFocusableCard(enableScale: _enableAnimations, backgroundColor: const Color(0xFFE50914), borderRadius: 8, onTap: _enterFullScreen, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.fullscreen, size: 18), SizedBox(width: 6), Text('Fullscreen', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))]))),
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
          if (widget.blockDown && event.logicalKey == LogicalKeyboardKey.arrowDown) {
            return KeyEventResult.handled;
          }
          if (widget.blockUp && event.logicalKey == LogicalKeyboardKey.arrowUp) {
            return KeyEventResult.handled;
          }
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
