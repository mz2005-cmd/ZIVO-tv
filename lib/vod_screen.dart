import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' hide Video;
import 'zivo_prefs.dart';
import 'plex_service.dart';

const String kVodHistoryKey = 'zivo_vod_history_v1';
const String kVodWatchlistKey = 'zivo_vod_watchlist_v1';
const String kVodProgressPrefix = 'zivo_vod_pos_';
const String kVodDurationPrefix = 'zivo_vod_dur_';
const String kTmdbApiKeyPref = 'zivo_tmdb_api_key';
const String kXtreamVodServerPref = 'zivo_xtream_vod_server';
const String kXtreamVodUserPref = 'zivo_xtream_vod_user';
const String kXtreamVodPassPref = 'zivo_xtream_vod_pass';
const String kVodUserAgentPref = 'zivo_user_agent';

class VodCategory {
  final String id;
  final String name;

  const VodCategory({required this.id, required this.name});
}

class VodEpisode {
  final String id;
  final String season;
  final String title;
  final String url;
  final String thumbUrl;
  final String plot;
  final String duration;
  final int viewOffsetSec;

  const VodEpisode({
    required this.id,
    required this.season,
    required this.title,
    required this.url,
    this.thumbUrl = '',
    this.plot = '',
    this.duration = '',
    this.viewOffsetSec = 0,
  });
}

class VodCastMember {
  final String name;
  final String character;
  final String photoUrl;

  const VodCastMember({
    required this.name,
    required this.character,
    required this.photoUrl,
  });
}

class VodItem {
  final String id;
  final String rawId;
  final String title;
  final String posterUrl;
  final String synopsis;
  final String year;
  final String rating;
  final String mediaType;
  final String sourceType;
  final String streamUrl;
  final String categoryId;
  final int addedTimestamp;
  final int viewOffsetSec;

  const VodItem({
    required this.id,
    this.rawId = '',
    required this.title,
    required this.posterUrl,
    required this.synopsis,
    required this.year,
    required this.rating,
    required this.mediaType,
    required this.sourceType,
    required this.streamUrl,
    this.categoryId = '',
    this.addedTimestamp = 0,
    this.viewOffsetSec = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'rawId': rawId,
        'title': title,
        'posterUrl': posterUrl,
        'synopsis': synopsis,
        'year': year,
        'rating': rating,
        'mediaType': mediaType,
        'sourceType': sourceType,
        'streamUrl': streamUrl,
        'categoryId': categoryId,
        'addedTimestamp': addedTimestamp,
        'viewOffsetSec': viewOffsetSec,
      };

  factory VodItem.fromJson(Map<String, dynamic> j) => VodItem(
        id: j['id'] as String? ?? '',
        rawId: j['rawId'] as String? ?? '',
        title: j['title'] as String? ?? 'Untitled',
        posterUrl: j['posterUrl'] as String? ?? '',
        synopsis: j['synopsis'] as String? ?? '',
        year: j['year'] as String? ?? '',
        rating: j['rating'] as String? ?? '',
        mediaType: j['mediaType'] as String? ?? 'movie',
        sourceType: j['sourceType'] as String? ?? 'plex',
        streamUrl: j['streamUrl'] as String? ?? '',
        categoryId: j['categoryId'] as String? ?? '',
        addedTimestamp: (j['addedTimestamp'] as num?)?.toInt() ?? 0,
        viewOffsetSec: (j['viewOffsetSec'] as num?)?.toInt() ?? 0,
      );
}

class ZivoVodScreen extends StatefulWidget {
  final bool useHardwareDecoding;
  final String initialContentType;
  final bool lockContentType;

  const ZivoVodScreen({
    super.key,
    required this.useHardwareDecoding,
    this.initialContentType = 'movie',
    this.lockContentType = false,
  });

  @override
  State<ZivoVodScreen> createState() => _ZivoVodScreenState();
}

class _ZivoVodScreenState extends State<ZivoVodScreen> {
  String _activeSource = 'none'; // 'plex', 'xtream', 'none'
  String _contentType = 'movie';
  String _searchQuery = '';
  String _selectedCategoryId = 'ALL';

  bool _isLoading = true;
  String? _errorMsg;
  List<VodItem> _items = [];
  List<VodCategory> _categories = [];
  List<VodItem> _watchHistory = [];
  List<VodItem> _watchlist = [];

  bool _hasPlex = false;
  String _plexServerName = '';
  String _tmdbKey = '';
  String _xtreamServer = '';
  String _xtreamUser = '';
  String _xtreamPass = '';
  String _userAgent = 'IPTVSmartersPlayer';

  bool get _hasXtream =>
      _xtreamServer.isNotEmpty && _xtreamUser.isNotEmpty && _xtreamPass.isNotEmpty;

  Map<String, String> get _headers => {
        'User-Agent': _userAgent.isEmpty ? 'IPTVSmartersPlayer' : _userAgent,
        'Accept': '*/*',
      };

  @override
  void initState() {
    super.initState();
    _contentType = widget.initialContentType;
    _loadPrefsAndFetch();
  }

  Future<void> _loadPrefsAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    final plexOk = await PlexService.isConfigured();
    final plexCfg = await PlexService.getSavedConfig();

    _hasPlex = plexOk;
    _plexServerName = plexCfg['serverName'] ?? '';
    _tmdbKey = (prefs.getString(kTmdbApiKeyPref) ?? '').trim();
    _xtreamServer = (prefs.getString(kXtreamVodServerPref) ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    _xtreamUser = (prefs.getString(kXtreamVodUserPref) ?? '').trim();
    _xtreamPass = (prefs.getString(kXtreamVodPassPref) ?? '').trim();
    _userAgent = (prefs.getString(kVodUserAgentPref) ?? 'IPTVSmartersPlayer').trim();

    if (_hasPlex) {
      _activeSource = 'plex';
    } else if (_hasXtream) {
      _activeSource = 'xtream';
    } else {
      _activeSource = 'none';
    }

    await _loadLocalLists();
    await _fetchCatalog();
  }

  Future<void> _loadLocalLists() async {
    final prefs = await SharedPreferences.getInstance();
    final histRaw = prefs.getString(kVodHistoryKey);
    final listRaw = prefs.getString(kVodWatchlistKey);
    if (mounted) {
      setState(() {
        _watchHistory = _decodeItemList(histRaw);
        _watchlist = _decodeItemList(listRaw);
      });
    }
  }

  List<VodItem> _decodeItemList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.whereType().map((e) => VodItem.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _toggleWatchlist(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    final next = List<VodItem>.from(_watchlist);
    final exists = next.any((e) => e.id == item.id);
    if (exists) {
      next.removeWhere((e) => e.id == item.id);
    } else {
      next.insert(0, item);
    }
    await prefs.setString(kVodWatchlistKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    if (mounted) setState(() => _watchlist = next);
  }

  Future<void> _addToHistory(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    final next = List<VodItem>.from(_watchHistory);
    next.removeWhere((e) => e.id == item.id);
    next.insert(0, item);
    if (next.length > 30) next.removeRange(30, next.length);
    await prefs.setString(kVodHistoryKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    if (mounted) setState(() => _watchHistory = next);
  }

  Future<void> _fetchCatalog() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      if (_activeSource == 'plex' && _hasPlex) {
        await _fetchPlexCatalog();
      } else if (_activeSource == 'xtream' && _hasXtream) {
        await _fetchXtreamCatalog();
      } else {
        if (mounted) {
          setState(() {
            _categories = [];
            _items = [];
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Could not load catalog: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _fetchPlexCatalog() async {
    final plexType = _contentType == 'series' ? 'show' : 'movie';
    final rawItems = await PlexService.fetchLibraryItems(type: plexType, limit: 250);

    final items = rawItems
        .map((m) => VodItem(
              id: 'plex_${_contentType}_${m.ratingKey}',
              rawId: m.ratingKey,
              title: m.title,
              posterUrl: m.posterUrl,
              synopsis: m.synopsis,
              year: m.year,
              rating: m.rating,
              mediaType: _contentType,
              sourceType: 'plex',
              streamUrl: m.streamUrl,
              categoryId: 'ALL',
              addedTimestamp: m.addedAt,
              viewOffsetSec: m.viewOffsetMs ~/ 1000,
            ))
        .toList();

    items.sort((a, b) => b.addedTimestamp.compareTo(a.addedTimestamp));

    if (mounted) {
      setState(() {
        _categories = const [VodCategory(id: 'ALL', name: 'All')];
        _items = items;
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchXtreamCatalog() async {
    final isSeries = _contentType == 'series';
    final catAction = isSeries ? 'get_series_categories' : 'get_vod_categories';
    final streamAction = isSeries ? 'get_series' : 'get_vod_streams';

    final catUrl = Uri.parse('$_xtreamServer/player_api.php?username=$_xtreamUser&password=$_xtreamPass&action=$catAction');
    final streamUrl = Uri.parse('$_xtreamServer/player_api.php?username=$_xtreamUser&password=$_xtreamPass&action=$streamAction');

    final results = await Future.wait([
      http.get(catUrl, headers: _headers).timeout(const Duration(seconds: 15)),
      http.get(streamUrl, headers: _headers).timeout(const Duration(seconds: 20)),
    ]);

    final cats = <VodCategory>[const VodCategory(id: 'ALL', name: 'All Categories')];
    if (results[0].statusCode == 200) {
      final decoded = jsonDecode(results[0].body);
      if (decoded is List) {
        for (final c in decoded) {
          if (c is Map) {
            cats.add(VodCategory(
              id: (c['category_id'] ?? '').toString(),
              name: (c['category_name'] ?? 'General').toString(),
            ));
          }
        }
      }
    }

    final items = <VodItem>[];
    if (results[1].statusCode == 200) {
      final decoded = jsonDecode(results[1].body);
      if (decoded is List) {
        for (final raw in decoded) {
          if (raw is! Map) continue;
          final rawId = (isSeries ? raw['series_id'] : raw['stream_id'])?.toString() ?? '';
          if (rawId.isEmpty) continue;
          final ext = (raw['container_extension'] ?? 'mp4').toString();
          final playUrl = isSeries
              ? ''
              : '$_xtreamServer/movie/$_xtreamUser/$_xtreamPass/$rawId.$ext';
          final added = int.tryParse((raw['added'] ?? raw['last_modified'] ?? '0').toString()) ?? 0;

          items.add(VodItem(
            id: 'xt_${_contentType}_$rawId',
            rawId: rawId,
            title: (raw['name'] ?? raw['title'] ?? 'Untitled').toString().trim(),
            posterUrl: (raw['stream_icon'] ?? raw['cover'] ?? '').toString(),
            synopsis: (raw['plot'] ?? '').toString(),
            year: (raw['releaseDate'] ?? raw['year'] ?? '').toString(),
            rating: (raw['rating'] ?? raw['rating_5based'] ?? '').toString(),
            mediaType: _contentType,
            sourceType: 'xtream',
            streamUrl: playUrl,
            categoryId: (raw['category_id'] ?? '').toString(),
            addedTimestamp: added,
          ));
        }
      }
    }

    items.sort((a, b) => b.addedTimestamp.compareTo(a.addedTimestamp));

    if (mounted) {
      setState(() {
        _categories = cats;
        _items = items;
        _isLoading = false;
      });
    }
  }

  List<VodItem> get _filteredItems {
    return _items.where((item) {
      if (_selectedCategoryId != 'ALL' && item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_searchQuery.isNotEmpty &&
          !item.title.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  void _openDetails(VodItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodDetailsScreen(
          item: item,
          useHardwareDecoding: widget.useHardwareDecoding,
          tmdbKey: _tmdbKey,
          xtreamServer: _xtreamServer,
          xtreamUser: _xtreamUser,
          xtreamPass: _xtreamPass,
          headers: _headers,
          isInWatchlist: _watchlist.any((e) => e.id == item.id),
          onToggleWatchlist: () => _toggleWatchlist(item),
          onPlayed: () => _addToHistory(item),
        ),
      ),
    );
    _loadLocalLists();
  }

  Future<void> _openSearchDialog() async {
    final ctrl = TextEditingController(text: _searchQuery);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: Text(
          _contentType == 'series' ? 'Search TV Shows' : 'Search Movies',
          style: const TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Enter title...',
            hintStyle: TextStyle(color: Colors.white54),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Clear'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE50914),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Search'),
          ),
        ],
      ),
    );
    if (res != null && mounted) {
      setState(() => _searchQuery = res.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;
    final pageTitle = _contentType == 'series' ? 'TV Shows & Series' : 'Movies';
    final hasAnySource = _hasPlex || _hasXtream;

    return Scaffold(
      backgroundColor: const Color(0xFF0B101D),
      body: SafeArea(
        child: Column(
          children: [
            // Top Header Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: const Color(0xFF0E1525),
              child: Row(
                children: [
                  _VodPill(
                    icon: Icons.arrow_back,
                    label: 'Back',
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    pageTitle,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 16),
                  if (!widget.lockContentType) ...[
                    _VodPill(
                      icon: Icons.movie,
                      label: 'Movies',
                      active: _contentType == 'movie',
                      onTap: () {
                        if (_contentType != 'movie') {
                          setState(() {
                            _contentType = 'movie';
                            _selectedCategoryId = 'ALL';
                          });
                          _fetchCatalog();
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    _VodPill(
                      icon: Icons.tv,
                      label: 'Series',
                      active: _contentType == 'series',
                      onTap: () {
                        if (_contentType != 'series') {
                          setState(() {
                            _contentType = 'series';
                            _selectedCategoryId = 'ALL';
                          });
                          _fetchCatalog();
                        }
                      },
                    ),
                  ],
                  const Spacer(),
                  if (_hasPlex && _hasXtream) ...[
                    _VodPill(
                      icon: Icons.swap_horiz,
                      label: _activeSource == 'plex'
                          ? 'Source: ${_plexServerName.isNotEmpty ? _plexServerName : "Plex"}'
                          : 'Source: Xtream',
                      onTap: () {
                        setState(() {
                          _activeSource = _activeSource == 'plex' ? 'xtream' : 'plex';
                          _selectedCategoryId = 'ALL';
                        });
                        _fetchCatalog();
                      },
                    ),
                    const SizedBox(width: 8),
                  ] else if (_hasPlex) ...[
                    _VodPill(
                      icon: Icons.video_library,
                      label: _plexServerName.isNotEmpty ? 'Plex: $_plexServerName' : 'Plex',
                      onTap: _fetchCatalog,
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (hasAnySource)
                    _VodPill(
                      icon: Icons.search,
                      label: _searchQuery.isEmpty ? 'Search' : 'Search: $_searchQuery',
                      active: _searchQuery.isNotEmpty,
                      onTap: _openSearchDialog,
                    ),
                ],
              ),
            ),

            // Category Chips Row
            if (_categories.length > 1)
              SizedBox(
                height: 48,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final cat = _categories[idx];
                    return _VodPill(
                      label: cat.name,
                      active: _selectedCategoryId == cat.id,
                      onTap: () => setState(() => _selectedCategoryId = cat.id),
                    );
                  },
                ),
              ),

            // Main Body
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFE50914)))
                  : !hasAnySource
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(36),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.video_library_outlined, size: 64, color: Colors.white30),
                                const SizedBox(height: 16),
                                const Text(
                                  'No VOD Source Connected',
                                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Open Settings → Playlists & APIs to sign in to Plex (via plex.tv/link) or add an Xtream Codes account to browse Movies and TV Shows.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 15, color: Colors.white60, height: 1.4),
                                ),
                                const SizedBox(height: 22),
                                _VodPill(
                                  autofocus: true,
                                  icon: Icons.arrow_back,
                                  label: 'Go Back',
                                  active: true,
                                  onTap: () => Navigator.pop(context),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _errorMsg != null
                          ? Center(
                              child: Text(_errorMsg!, style: const TextStyle(color: Colors.redAccent)),
                            )
                          : filtered.isEmpty
                              ? const Center(
                                  child: Text('No titles found.', style: TextStyle(color: Colors.white60)),
                                )
                              : GridView.builder(
                                  padding: const EdgeInsets.all(20),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 6,
                                    childAspectRatio: 0.66,
                                    crossAxisSpacing: 14,
                                    mainAxisSpacing: 16,
                                  ),
                                  itemCount: filtered.length,
                                  itemBuilder: (_, idx) {
                                    final item = filtered[idx];
                                    return _VodPosterCard(
                                      item: item,
                                      autofocus: idx == 0,
                                      onTap: () => _openDetails(item),
                                    );
                                  },
                                ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== DETAILS SCREEN ====================

class _VodDetailsScreen extends StatefulWidget {
  final VodItem item;
  final bool useHardwareDecoding;
  final String tmdbKey;
  final String xtreamServer;
  final String xtreamUser;
  final String xtreamPass;
  final Map<String, String> headers;
  final bool isInWatchlist;
  final VoidCallback onToggleWatchlist;
  final VoidCallback onPlayed;

  const _VodDetailsScreen({
    required this.item,
    required this.useHardwareDecoding,
    required this.tmdbKey,
    required this.xtreamServer,
    required this.xtreamUser,
    required this.xtreamPass,
    required this.headers,
    required this.isInWatchlist,
    required this.onToggleWatchlist,
    required this.onPlayed,
  });

  @override
  State<_VodDetailsScreen> createState() => _VodDetailsScreenState();
}

class _VodDetailsScreenState extends State<_VodDetailsScreen> {
  late bool _inWatchlist;
  WatchProgressItem? _savedProgress;
  List<VodEpisode> _episodes = [];
  List<VodCastMember> _cast = [];
  String _tmdbRating = '';
  String _overview = '';
  bool _loadingEpisodes = false;
  bool _loadingTrailer = false;

  @override
  void initState() {
    super.initState();
    _inWatchlist = widget.isInWatchlist;
    _overview = widget.item.synopsis;
    _loadResumeProgress();
    if (widget.item.mediaType == 'series') {
      if (widget.item.sourceType == 'plex') {
        _loadPlexEpisodes();
      } else if (widget.item.sourceType == 'xtream') {
        _loadXtreamEpisodes();
      }
    }
    if (widget.tmdbKey.isNotEmpty) {
      _fetchTmdbMetadata();
    }
  }

  Future<void> _loadResumeProgress() async {
    final prog = await ZivoPrefs.getWatchProgress(widget.item.id);
    if (mounted) setState(() => _savedProgress = prog);
  }

  Future<void> _loadPlexEpisodes() async {
    setState(() => _loadingEpisodes = true);
    try {
      final seasons = await PlexService.fetchChildren(widget.item.rawId);
      final parsed = <VodEpisode>[];
      for (final season in seasons) {
        final eps = await PlexService.fetchChildren(season.ratingKey);
        final seasonLabel = season.index > 0 ? season.index.toString() : season.title;
        for (final ep in eps) {
          if (ep.streamUrl.isEmpty) continue;
          final epTitle = ep.index > 0
              ? 'E${ep.index.toString().padLeft(2, '0')} • ${ep.title}'
              : ep.title;
          parsed.add(VodEpisode(
            id: ep.ratingKey,
            season: seasonLabel,
            title: epTitle,
            url: ep.streamUrl,
            thumbUrl: ep.posterUrl,
            plot: ep.synopsis,
            viewOffsetSec: ep.viewOffsetMs ~/ 1000,
          ));
        }
      }
      if (mounted) setState(() => _episodes = parsed);
    } catch (_) {}
    if (mounted) setState(() => _loadingEpisodes = false);
  }

  Future<void> _loadXtreamEpisodes() async {
    setState(() => _loadingEpisodes = true);
    try {
      final url = Uri.parse(
        '${widget.xtreamServer}/player_api.php?username=${widget.xtreamUser}'
        '&password=${widget.xtreamPass}&action=get_series_info&series_id=${widget.item.rawId}',
      );
      final resp = await http.get(url, headers: widget.headers).timeout(const Duration(seconds: 15));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final epsMap = data['episodes'];
        final parsed = <VodEpisode>[];
        if (epsMap is Map) {
          for (final seasonKey in epsMap.keys) {
            final list = epsMap[seasonKey];
            if (list is! List) continue;
            for (final ep in list) {
              if (ep is! Map) continue;
              final epId = (ep['id'] ?? '').toString();
              final ext = (ep['container_extension'] ?? 'mp4').toString();
              final playUrl =
                  '${widget.xtreamServer}/series/${widget.xtreamUser}/${widget.xtreamPass}/$epId.$ext';
              parsed.add(VodEpisode(
                id: epId,
                season: seasonKey.toString(),
                title: (ep['title'] ?? 'Episode ${ep['episode_num'] ?? ''}').toString(),
                url: playUrl,
                thumbUrl: (ep['info']?['movie_image'] ?? '').toString(),
                plot: (ep['info']?['plot'] ?? '').toString(),
                duration: (ep['info']?['duration'] ?? '').toString(),
              ));
            }
          }
        }
        if (mounted) setState(() => _episodes = parsed);
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingEpisodes = false);
  }

  Future<void> _fetchTmdbMetadata() async {
    try {
      final type = widget.item.mediaType == 'series' ? 'tv' : 'movie';
      final cleanTitle = widget.item.title.replaceAll(RegExp(r'\(\d{4}\)'), '').trim();
      final searchUrl = Uri.parse(
        'https://api.themoviedb.org/3/search/$type?api_key=${widget.tmdbKey}&query=${Uri.encodeQueryComponent(cleanTitle)}',
      );
      final resp = await http.get(searchUrl).timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final results = (jsonDecode(resp.body)['results'] as List?) ?? [];
      if (results.isEmpty) return;

      final first = results.first as Map;
      final tmdbId = first['id'];
      final vote = (first['vote_average'] as num?)?.toDouble() ?? 0.0;
      final desc = (first['overview'] ?? '').toString();

      final creditsUrl = Uri.parse(
        'https://api.themoviedb.org/3/$type/$tmdbId/credits?api_key=${widget.tmdbKey}',
      );
      final creditsResp = await http.get(creditsUrl).timeout(const Duration(seconds: 10));
      final castList = <VodCastMember>[];
      if (creditsResp.statusCode == 200) {
        final castRaw = (jsonDecode(creditsResp.body)['cast'] as List?) ?? [];
        for (final c in castRaw.take(10)) {
          if (c is! Map) continue;
          final path = (c['profile_path'] ?? '').toString();
          castList.add(VodCastMember(
            name: (c['name'] ?? '').toString(),
            character: (c['character'] ?? '').toString(),
            photoUrl: path.isNotEmpty ? 'https://image.tmdb.org/t/p/w185$path' : '',
          ));
        }
      }

      if (mounted) {
        setState(() {
          if (vote > 0) _tmdbRating = '${vote.toStringAsFixed(1)} / 10';
          if (_overview.isEmpty && desc.isNotEmpty) _overview = desc;
          _cast = castList;
        });
      }
    } catch (_) {}
  }

  Future<void> _playTrailer() async {
    setState(() => _loadingTrailer = true);
    try {
      final yt = YoutubeExplode();
      final search = await yt.search.search('${widget.item.title} official trailer');
      if (search.isNotEmpty) {
        final videoId = search.first.id.value;
        final uri = Uri.parse('https://www.youtube.com/watch?v=$videoId');
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      yt.close();
    } catch (_) {}
    if (mounted) setState(() => _loadingTrailer = false);
  }

  Future<void> _launchPlayer({
    required String url,
    required String title,
    int startSec = 0,
    String plexRatingKey = '',
    List<VodEpisode> episodes = const [],
    int episodeIndex = 0,
  }) async {
    widget.onPlayed();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoVodPlayerScreen(
          itemId: widget.item.id,
          mediaType: widget.item.mediaType,
          posterUrl: widget.item.posterUrl,
          title: title,
          streamUrl: url,
          useHardwareDecoding: widget.useHardwareDecoding,
          startPositionSec: startSec,
          plexRatingKey: plexRatingKey,
          episodes: episodes,
          initialEpisodeIndex: episodeIndex,
        ),
      ),
    );
    _loadResumeProgress();
    if (widget.item.mediaType == 'series' && widget.item.sourceType == 'plex') {
      _loadPlexEpisodes();
    }
  }

  @override
  Widget build(BuildContext context) {
    final localSec = _savedProgress?.positionSec ?? 0;
    final plexSec = widget.item.sourceType == 'plex' ? widget.item.viewOffsetSec : 0;
    final effectiveResumeSec = localSec > plexSec ? localSec : plexSec;
    final hasResume = effectiveResumeSec >= 10;
    final resumeLabel = hasResume
        ? 'Resume From ${ZivoPrefs.formatTimestamp(effectiveResumeSec)}'
        : 'Play Now';

    return Scaffold(
      backgroundColor: const Color(0xFF0B101D),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _VodPill(
                icon: Icons.arrow_back,
                label: 'Back',
                onTap: () => Navigator.pop(context),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 210,
                      height: 310,
                      child: widget.item.posterUrl.isNotEmpty
                          ? Image.network(
                              widget.item.posterUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: const Color(0xFF1A2236),
                                child: const Icon(Icons.movie, size: 54, color: Colors.white38),
                              ),
                            )
                          : Container(
                              color: const Color(0xFF1A2236),
                              child: const Icon(Icons.movie, size: 54, color: Colors.white38),
                            ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.item.title,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (widget.item.year.isNotEmpty) _InfoBadge(label: widget.item.year),
                            if (widget.item.rating.isNotEmpty)
                              _InfoBadge(label: '★ ${widget.item.rating}', color: Colors.amber),
                            if (_tmdbRating.isNotEmpty)
                              _InfoBadge(label: 'TMDB $_tmdbRating', color: Colors.cyanAccent),
                            _InfoBadge(label: widget.item.sourceType.toUpperCase()),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _overview.isNotEmpty ? _overview : 'No synopsis available.',
                          style: const TextStyle(fontSize: 15, color: Colors.white70, height: 1.45),
                        ),
                        const SizedBox(height: 22),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            if (widget.item.streamUrl.isNotEmpty)
                              _VodPill(
                                autofocus: true,
                                icon: Icons.play_arrow,
                                label: resumeLabel,
                                active: true,
                                onTap: () => _launchPlayer(
                                  url: widget.item.streamUrl,
                                  title: widget.item.title,
                                  startSec: hasResume ? effectiveResumeSec : 0,
                                  plexRatingKey: widget.item.sourceType == 'plex' ? widget.item.rawId : '',
                                ),
                              ),
                            if (hasResume && widget.item.streamUrl.isNotEmpty)
                              _VodPill(
                                icon: Icons.replay,
                                label: 'Start Over',
                                onTap: () => _launchPlayer(
                                  url: widget.item.streamUrl,
                                  title: widget.item.title,
                                  startSec: 0,
                                  plexRatingKey: widget.item.sourceType == 'plex' ? widget.item.rawId : '',
                                ),
                              ),
                            _VodPill(
                              autofocus: widget.item.streamUrl.isEmpty,
                              icon: _inWatchlist ? Icons.bookmark : Icons.bookmark_border,
                              label: _inWatchlist ? 'In Watchlist' : 'Add to Watchlist',
                              onTap: () {
                                widget.onToggleWatchlist();
                                setState(() => _inWatchlist = !_inWatchlist);
                              },
                            ),
                            _VodPill(
                              icon: Icons.ondemand_video,
                              label: _loadingTrailer ? 'Loading...' : 'Trailer',
                              onTap: _loadingTrailer ? () {} : _playTrailer,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Cast Row (TMDB)
              if (_cast.isNotEmpty) ...[
                const SizedBox(height: 28),
                const Text(
                  'Cast',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 130,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _cast.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (_, i) {
                      final c = _cast[i];
                      return SizedBox(
                        width: 90,
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 34,
                              backgroundColor: const Color(0xFF1A2236),
                              backgroundImage:
                                  c.photoUrl.isNotEmpty ? NetworkImage(c.photoUrl) : null,
                              child: c.photoUrl.isEmpty
                                  ? const Icon(Icons.person, color: Colors.white54)
                                  : null,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              c.name,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: Colors.white),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],

              // Episodes List
              if (widget.item.mediaType == 'series') ...[
                const SizedBox(height: 28),
                const Text(
                  'Episodes',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 12),
                if (_loadingEpisodes)
                  const CircularProgressIndicator(color: Color(0xFFE50914))
                else if (_episodes.isEmpty)
                  const Text('No episodes found.', style: TextStyle(color: Colors.white54))
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _episodes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final ep = _episodes[idx];
                      final resumeSuffix = ep.viewOffsetSec >= 10
                          ? '  (Resume ${ZivoPrefs.formatTimestamp(ep.viewOffsetSec)})'
                          : '';
                      return _VodPill(
                        icon: Icons.play_circle_outline,
                        label: 'S${ep.season} • ${ep.title}$resumeSuffix',
                        onTap: () => _launchPlayer(
                          url: ep.url,
                          title: '${widget.item.title} — ${ep.title}',
                          startSec: ep.viewOffsetSec >= 10 ? ep.viewOffsetSec : 0,
                          plexRatingKey: widget.item.sourceType == 'plex' ? ep.id : '',
                          episodes: _episodes,
                          episodeIndex: idx,
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== FULLSCREEN VOD PLAYER ====================

class ZivoVodPlayerScreen extends StatefulWidget {
  final String itemId;
  final String mediaType;
  final String posterUrl;
  final String title;
  final String streamUrl;
  final bool useHardwareDecoding;
  final int startPositionSec;
  final String plexRatingKey;
  final List<VodEpisode> episodes;
  final int initialEpisodeIndex;

  const ZivoVodPlayerScreen({
    super.key,
    required this.itemId,
    required this.mediaType,
    this.posterUrl = '',
    required this.title,
    required this.streamUrl,
    required this.useHardwareDecoding,
    this.startPositionSec = 0,
    this.plexRatingKey = '',
    this.episodes = const [],
    this.initialEpisodeIndex = 0,
  });

  @override
  State<ZivoVodPlayerScreen> createState() => _ZivoVodPlayerScreenState();
}

class _ZivoVodPlayerScreenState extends State<ZivoVodPlayerScreen> {
  late final Player _player;
  late final VideoController _controller;

  bool _showOverlay = true;
  bool _isPlaying = true;
  bool _isBuffering = true;
  bool _sliderFocused = false;
  late bool _useHwDec;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int _videoWidth = 0;
  int _videoHeight = 0;
  double _playbackSpeed = 1.0;
  int _aspectMode = 0; // 0: Fit, 1: Fill, 2: 16:9

  late String _currentTitle;
  late String _currentUrl;
  late int _episodeIndex;
  late String _currentPlexRatingKey;
  late String _plexSessionId;
  bool _scrobbledCurrent = false;

  Timer? _hideTimer;
  Timer? _saveTimer;
  bool _seekedInitial = false;

  final FocusNode _topBackNode = FocusNode();
  final FocusNode _sliderNode = FocusNode();
  final FocusNode _playPauseNode = FocusNode();

  bool get _hasNextEpisode =>
      widget.episodes.isNotEmpty && _episodeIndex + 1 < widget.episodes.length;

  @override
  void initState() {
    super.initState();
    _useHwDec = widget.useHardwareDecoding;
    _currentTitle = widget.title;
    _currentUrl = widget.streamUrl;
    _episodeIndex = widget.initialEpisodeIndex;
    _plexSessionId = 'zivo-sess-${DateTime.now().millisecondsSinceEpoch}';

    if (widget.plexRatingKey.isNotEmpty) {
      _currentPlexRatingKey = widget.plexRatingKey;
    } else if (widget.itemId.startsWith('plex_movie_')) {
      _currentPlexRatingKey = widget.itemId.substring('plex_movie_'.length);
    } else {
      _currentPlexRatingKey = '';
    }

    _player = Player();
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: _useHwDec,
      ),
    );

    _player.stream.playing.listen((p) {
      if (mounted && _isPlaying != p) {
        setState(() => _isPlaying = p);
        _syncPlexTimeline(p ? 'playing' : 'paused');
      }
    });
    _player.stream.buffering.listen((b) {
      if (mounted) setState(() => _isBuffering = b);
    });
    _player.stream.position.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _player.stream.duration.listen((dur) {
      if (mounted) setState(() => _duration = dur);
      if (!_seekedInitial && widget.startPositionSec > 5 && dur.inSeconds > widget.startPositionSec) {
        _seekedInitial = true;
        _player.seek(Duration(seconds: widget.startPositionSec));
      }
    });
    _player.stream.width.listen((w) {
      if (mounted && w != null) setState(() => _videoWidth = w);
    });
    _player.stream.height.listen((h) {
      if (mounted && h != null) setState(() => _videoHeight = h);
    });

    _player.open(Media(_currentUrl));
    _resetTimer();

    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _persistProgress());
  }

  Future<void> _syncPlexTimeline(String state) async {
    if (_currentPlexRatingKey.isEmpty) return;
    final posMs = _position.inMilliseconds;
    final durMs = _duration.inMilliseconds;

    await PlexService.reportTimeline(
      ratingKey: _currentPlexRatingKey,
      state: state,
      timeMs: posMs,
      durationMs: durMs,
      sessionId: _plexSessionId,
    );

    if (!_scrobbledCurrent && durMs > 60000 && (posMs / durMs) >= 0.90) {
      _scrobbledCurrent = true;
      await PlexService.scrobble(_currentPlexRatingKey);
    }
  }

  Future<void> _persistProgress() async {
    if (_position.inSeconds < 10) return;
    await ZivoPrefs.saveWatchProgress(
      WatchProgressItem(
        id: widget.itemId,
        type: widget.mediaType,
        title: _currentTitle,
        poster: widget.posterUrl,
        streamUrl: _currentUrl,
        positionSec: _position.inSeconds,
        durationSec: _duration.inSeconds,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _syncPlexTimeline(_isPlaying ? 'playing' : 'paused');
  }

  void _resetTimer() {
    _hideTimer?.cancel();
    if (!_showOverlay && mounted) setState(() => _showOverlay = true);
    _hideTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _isPlaying) setState(() => _showOverlay = false);
    });
  }

  void _seekRelative(int seconds) {
    _resetTimer();
    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration ? _duration : target);
    _player.seek(clamped);
  }

  void _playNextEpisode() {
    if (!_hasNextEpisode) return;
    _syncPlexTimeline('stopped');
    _episodeIndex++;
    final next = widget.episodes[_episodeIndex];
    setState(() {
      _currentTitle = next.title;
      _currentUrl = next.url;
      _scrobbledCurrent = false;
      _seekedInitial = true;
      if (_currentPlexRatingKey.isNotEmpty) {
        _currentPlexRatingKey = next.id;
        _plexSessionId = 'zivo-sess-${DateTime.now().millisecondsSinceEpoch}';
      }
    });
    _player.open(Media(_currentUrl));
    _resetTimer();
  }

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String _resBadgeText() {
    if (_videoHeight >= 2100) return '${_videoWidth}×$_videoHeight (4K)';
    if (_videoHeight >= 1000) return '${_videoWidth}×$_videoHeight (FHD)';
    if (_videoHeight >= 700) return '${_videoWidth}×$_videoHeight (HD)';
    if (_videoHeight > 0) return '${_videoWidth}×$_videoHeight (SD)';
    return 'Auto Res';
  }

  BoxFit _resolveFit() => _aspectMode == 1 ? BoxFit.cover : BoxFit.contain;
  double? _resolveAspect() => _aspectMode == 2 ? 16 / 9 : null;

  Future<void> _openSubtitleSearchDialog() async {
    _hideTimer?.cancel();
    final queryCtrl = TextEditingController(
      text: _currentTitle.replaceAll(RegExp(r'\(\d{4}\)'), '').trim(),
    );
    List<dynamic> results = [];
    bool searching = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: const Color(0xFF151C2C),
          title: const Text('Search Subtitles (OpenSubtitles)', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: queryCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'Movie or show title...',
                          hintStyle: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFE50914),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        setDlg(() => searching = true);
                        try {
                          final q = Uri.encodeComponent(queryCtrl.text.trim());
                          final resp = await http.get(
                            Uri.parse('https://rest.opensubtitles.org/search/query-$q/sublanguageid-eng'),
                            headers: {'User-Agent': 'TemporaryUserAgent'},
                          ).timeout(const Duration(seconds: 12));
                          if (resp.statusCode == 200) {
                            final list = jsonDecode(resp.body) as List;
                            results = list.take(10).map((e) {
                              final m = e as Map;
                              return {
                                'name': (m['SubFileName'] ?? 'English Subtitle').toString(),
                                'url': (m['SubDownloadLink'] ?? '').toString().replaceAll('.gz', ''),
                              };
                            }).where((e) => e['url']!.isNotEmpty).toList();
                          }
                        } catch (_) {}
                        setDlg(() => searching = false);
                      },
                      child: const Text('Search'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (searching)
                  const CircularProgressIndicator()
                else if (results.isEmpty)
                  const Text('Search by title to load external subtitles.', style: TextStyle(color: Colors.white54))
                else
                  SizedBox(
                    height: 220,
                    child: ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(results[i]['name']!, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        onTap: () {
                          _player.setSubtitleTrack(SubtitleTrack.uri(results[i]['url']!));
                          Navigator.pop(ctx);
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              onPressed: () {
                _player.setSubtitleTrack(SubtitleTrack.no());
                Navigator.pop(ctx);
              },
              child: const Text('Disable Subtitles'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    _resetTimer();
  }

  Future<void> _openVodToolsMenu() async {
    _hideTimer?.cancel();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Player Tools & CC', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.subtitles, color: Colors.cyanAccent),
              title: const Text('Search Subtitles', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                _openSubtitleSearchDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.speed, color: Colors.amber),
              title: Text('Playback Speed (${_playbackSpeed}x)', style: const TextStyle(color: Colors.white)),
              onTap: () {
                final speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                final next = speeds[(speeds.indexOf(_playbackSpeed) + 1) % speeds.length];
                setState(() => _playbackSpeed = next);
                _player.setRate(next);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.aspect_ratio, color: Colors.white),
              title: Text(
                'Aspect Ratio: ${_aspectMode == 0 ? "Fit" : (_aspectMode == 1 ? "Fill" : "16:9")}',
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () {
                setState(() => _aspectMode = (_aspectMode + 1) % 3);
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
    _resetTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _persistProgress();
    _syncPlexTimeline('stopped');
    _topBackNode.dispose();
    _sliderNode.dispose();
    _playPauseNode.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final curMs = _position.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final showSkipIntro = _position.inSeconds >= 5 && _position.inSeconds <= 120;
    final showNextBanner = _hasNextEpisode &&
        _duration.inSeconds > 60 &&
        (_duration.inSeconds - _position.inSeconds) <= 30;

    return Focus(
      autofocus: !_showOverlay,
      onKeyEvent: (n, e) {
        if (e is KeyDownEvent || e is KeyRepeatEvent) {
          final k = e.logicalKey;
          if (k == LogicalKeyboardKey.goBack ||
              k == LogicalKeyboardKey.escape ||
              k == LogicalKeyboardKey.gameButtonB) {
            return KeyEventResult.ignored;
          }
          if (k == LogicalKeyboardKey.mediaFastForward) {
            _seekRelative(30);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.mediaRewind) {
            _seekRelative(-30);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.mediaPlayPause ||
              k == LogicalKeyboardKey.mediaPlay ||
              k == LogicalKeyboardKey.mediaPause) {
            _resetTimer();
            _player.playOrPause();
            return KeyEventResult.handled;
          }
          if (!_showOverlay) {
            if (k == LogicalKeyboardKey.arrowRight) {
              _seekRelative(15);
              return KeyEventResult.handled;
            }
            if (k == LogicalKeyboardKey.arrowLeft) {
              _seekRelative(-15);
              return KeyEventResult.handled;
            }
            _resetTimer();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_playPauseNode.canRequestFocus) _playPauseNode.requestFocus();
            });
            return KeyEventResult.handled;
          }
          _resetTimer();
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _resetTimer,
          child: Stack(
            children: [
              Positioned.fill(
                child: Video(
                  controller: _controller,
                  controls: NoVideoControls,
                  aspectRatio: _resolveAspect(),
                  fit: _resolveFit(),
                  subtitleViewConfiguration: const SubtitleViewConfiguration(
                    style: TextStyle(
                      height: 1.35,
                      fontSize: 24,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      backgroundColor: Color(0xAA000000),
                    ),
                  ),
                ),
              ),

              if (_isBuffering)
                const Center(child: CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4)),

              // Skip Intro Pill (first 2 minutes)
              if (showSkipIntro)
                Positioned(
                  right: 24,
                  bottom: _showOverlay ? 145 : 34,
                  child: _VodPill(
                    icon: Icons.fast_forward,
                    label: 'Skip Intro (+85s)',
                    active: true,
                    onTap: () => _seekRelative(85),
                  ),
                ),

              // Next Episode Banner
              if (showNextBanner)
                Positioned(
                  right: 24,
                  bottom: 145,
                  child: _VodPill(
                    icon: Icons.skip_next,
                    label: 'Play Next Episode',
                    active: true,
                    onTap: _playNextEpisode,
                  ),
                ),

              // TOP BAR
              if (_showOverlay)
                Positioned(
                  top: 14,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _sliderNode.requestFocus();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Row(
                        children: [
                          _VodPill(
                            focusNode: _topBackNode,
                            icon: Icons.arrow_back,
                            label: 'Back',
                            onTap: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0x99000000),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _currentTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                            ),
                          ),
                          if (_hasNextEpisode) ...[
                            const SizedBox(width: 8),
                            _VodPill(icon: Icons.skip_next, label: 'Next Ep', onTap: _playNextEpisode),
                          ],
                          const SizedBox(width: 8),
                          _VodPill(icon: Icons.tune, label: 'CC & Tools', onTap: _openVodToolsMenu),
                          const SizedBox(width: 8),
                          _VodPill(
                            icon: Icons.visibility_off,
                            label: 'Hide',
                            onTap: () {
                              _hideTimer?.cancel();
                              setState(() => _showOverlay = false);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // BOTTOM TRANSPORT BAR + STREAM BADGES
              if (_showOverlay)
                Positioned(
                  bottom: 16,
                  left: 20,
                  right: 20,
                  child: SafeArea(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0E1016),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              _InfoBadge(label: _resBadgeText(), color: Colors.cyanAccent),
                              const SizedBox(width: 8),
                              _InfoBadge(label: _useHwDec ? 'HW DEC' : 'SW DEC'),
                              const SizedBox(width: 8),
                              _InfoBadge(label: '${_playbackSpeed}x'),
                              if (_currentPlexRatingKey.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                const _InfoBadge(label: 'PLEX SYNC', color: Color(0xFFE5A00D)),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(_fmtDuration(_position), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Focus(
                                  focusNode: _sliderNode,
                                  onFocusChange: (f) => setState(() => _sliderFocused = f),
                                  onKeyEvent: (node, event) {
                                    if (event is KeyDownEvent || event is KeyRepeatEvent) {
                                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                        _seekRelative(15);
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                        _seekRelative(-15);
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                        _topBackNode.requestFocus();
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                                        _playPauseNode.requestFocus();
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.select ||
                                          event.logicalKey == LogicalKeyboardKey.enter ||
                                          event.logicalKey == LogicalKeyboardKey.gameButtonA) {
                                        _resetTimer();
                                        _player.playOrPause();
                                        return KeyEventResult.handled;
                                      }
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _sliderFocused ? Colors.white : Colors.transparent,
                                        width: 2,
                                      ),
                                    ),
                                    child: ExcludeFocus(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor: const Color(0xFFE50914),
                                          inactiveTrackColor: Colors.white24,
                                          thumbColor: _sliderFocused ? Colors.white : const Color(0xFFE50914),
                                          trackHeight: 5,
                                        ),
                                        child: Slider(
                                          value: curMs,
                                          min: 0.0,
                                          max: maxMs,
                                          onChanged: (v) {
                                            _resetTimer();
                                            _player.seek(Duration(milliseconds: v.toInt()));
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(_fmtDuration(_duration), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white70)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Focus(
                            canRequestFocus: false,
                            skipTraversal: true,
                            onKeyEvent: (node, event) {
                              if (event is KeyDownEvent &&
                                  event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                _sliderNode.requestFocus();
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _VodPill(icon: Icons.fast_rewind, label: '-30s', onTap: () => _seekRelative(-30)),
                                const SizedBox(width: 8),
                                _VodPill(icon: Icons.replay_10, label: '-10s', onTap: () => _seekRelative(-10)),
                                const SizedBox(width: 10),
                                _VodPill(
                                  focusNode: _playPauseNode,
                                  autofocus: true,
                                  icon: _isPlaying ? Icons.pause : Icons.play_arrow,
                                  label: _isPlaying ? 'Pause' : 'Play',
                                  active: true,
                                  onTap: () {
                                    _resetTimer();
                                    _player.playOrPause();
                                  },
                                ),
                                const SizedBox(width: 10),
                                _VodPill(icon: Icons.forward_10, label: '+10s', onTap: () => _seekRelative(10)),
                                const SizedBox(width: 8),
                                _VodPill(icon: Icons.fast_forward, label: '+30s', onTap: () => _seekRelative(30)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== SHARED UI HELPERS ====================

class _InfoBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _InfoBadge({required this.label, this.color = Colors.white70});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

class _VodPill extends StatefulWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _VodPill({
    this.icon,
    required this.label,
    this.active = false,
    this.autofocus = false,
    this.focusNode,
    required this.onTap,
  });

  @override
  State<_VodPill> createState() => _VodPillState();
}

class _VodPillState extends State<_VodPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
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
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: widget.active
                ? const Color(0xFFE50914)
                : (_focused ? Colors.white24 : const Color(0xFF1A2236)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _focused ? Colors.white : Colors.white12,
              width: _focused ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 17, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VodPosterCard extends StatefulWidget {
  final VodItem item;
  final bool autofocus;
  final VoidCallback onTap;

  const _VodPosterCard({
    required this.item,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  State<_VodPosterCard> createState() => _VodPosterCardState();
}

class _VodPosterCardState extends State<_VodPosterCard> {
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
        child: AnimatedScale(
          scale: _focused ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused ? Colors.white : Colors.white12,
                width: _focused ? 2.5 : 1,
              ),
              color: const Color(0xFF151C2C),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: widget.item.posterUrl.isNotEmpty
                        ? Image.network(
                            widget.item.posterUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(Icons.movie, size: 36, color: Colors.white30),
                            ),
                          )
                        : const Center(
                            child: Icon(Icons.movie, size: 36, color: Colors.white30),
                          ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(8),
                    color: const Color(0xFF0E1523),
                    child: Text(
                      widget.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
