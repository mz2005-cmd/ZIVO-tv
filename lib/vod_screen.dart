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

  const VodEpisode({
    required this.id,
    required this.season,
    required this.title,
    required this.url,
    this.thumbUrl = '',
    this.plot = '',
    this.duration = '',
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
        sourceType: j['sourceType'] as String? ?? 'archive',
        streamUrl: j['streamUrl'] as String? ?? '',
        categoryId: j['categoryId'] as String? ?? '',
        addedTimestamp: (j['addedTimestamp'] as num?)?.toInt() ?? 0,
      );
}

class ZivoVodScreen extends StatefulWidget {
  final bool useHardwareDecoding;
  final String initialContentType;

  const ZivoVodScreen({
    super.key,
    required this.useHardwareDecoding,
    this.initialContentType = 'movie',
  });

  @override
  State<ZivoVodScreen> createState() => _ZivoVodScreenState();
}

class _ZivoVodScreenState extends State<ZivoVodScreen> {
  String _activeSource = 'archive';
  String _contentType = 'movie';
  String _searchQuery = '';
  String _selectedCategoryId = 'ALL';

  bool _isLoading = true;
  String? _errorMsg;
  List<VodItem> _items = [];
  List<VodCategory> _categories = [];
  List<VodItem> _watchHistory = [];
  List<VodItem> _watchlist = [];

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
    List<VodItem> parseSaved(String key) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return [];
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded.map((e) => VodItem.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {
        return [];
      }
    }

    final srv = prefs.getString(kXtreamVodServerPref) ?? '';
    final usr = prefs.getString(kXtreamVodUserPref) ?? '';
    final pwd = prefs.getString(kXtreamVodPassPref) ?? '';

    if (!mounted) return;
    setState(() {
      _watchHistory = parseSaved(kVodHistoryKey);
      _watchlist = parseSaved(kVodWatchlistKey);
      _tmdbKey = prefs.getString(kTmdbApiKeyPref) ?? '';
      _xtreamServer = srv;
      _xtreamUser = usr;
      _xtreamPass = pwd;
      _userAgent = prefs.getString(kVodUserAgentPref) ?? 'IPTVSmartersPlayer';
      _activeSource = (srv.isNotEmpty && usr.isNotEmpty && pwd.isNotEmpty) ? 'xtream' : 'archive';
    });

    await _fetchActiveSource();
  }

  Future<void> _addToHistory(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _watchHistory.removeWhere((x) => x.id == item.id && x.sourceType == item.sourceType);
      _watchHistory.insert(0, item);
      if (_watchHistory.length > 30) _watchHistory = _watchHistory.sublist(0, 30);
    });
    await prefs.setString(kVodHistoryKey, jsonEncode(_watchHistory.map((e) => e.toJson()).toList()));
  }

  Future<void> _removeFromHistory(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _watchHistory.removeWhere((x) => x.id == item.id && x.sourceType == item.sourceType);
    });
    await prefs.setString(kVodHistoryKey, jsonEncode(_watchHistory.map((e) => e.toJson()).toList()));
    await prefs.remove('$kVodProgressPrefix${item.id}');
    await prefs.remove('$kVodDurationPrefix${item.id}');
  }

  Future<void> _toggleWatchlist(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    final exists = _watchlist.any((x) => x.id == item.id && x.sourceType == item.sourceType);
    setState(() {
      if (exists) {
        _watchlist.removeWhere((x) => x.id == item.id && x.sourceType == item.sourceType);
      } else {
        _watchlist.insert(0, item);
      }
    });
    await prefs.setString(kVodWatchlistKey, jsonEncode(_watchlist.map((e) => e.toJson()).toList()));
  }

  Future<void> _fetchActiveSource() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
      _items = [];
      _categories = [];
      _selectedCategoryId = 'ALL';
    });

    try {
      if (_activeSource == 'xtream') {
        await _fetchXtreamVod();
      } else if (_activeSource == 'archive') {
        await _fetchArchiveMovies();
      } else if (_activeSource == 'deeplink') {
        await _fetchDeepLinkCatalog();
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

  Future<void> _fetchXtreamVod() async {
    if (!_hasXtream) {
      setState(() {
        _items = [];
        _categories = [];
        _isLoading = false;
      });
      return;
    }

    final cleanServer = _xtreamServer.replaceAll(RegExp(r'/+$'), '');
    final u = Uri.encodeComponent(_xtreamUser);
    final p = Uri.encodeComponent(_xtreamPass);

    final catAction = _contentType == 'movie' ? 'get_vod_categories' : 'get_series_categories';
    final streamAction = _contentType == 'movie' ? 'get_vod_streams' : 'get_series';

    final catUri = Uri.parse('$cleanServer/player_api.php?username=$u&password=$p&action=$catAction');
    final listUri = Uri.parse('$cleanServer/player_api.php?username=$u&password=$p&action=$streamAction');

    final results = await Future.wait([
      http.get(catUri, headers: _headers).timeout(const Duration(seconds: 30)),
      http.get(listUri, headers: _headers).timeout(const Duration(seconds: 45)),
    ]);

    final catRes = results[0];
    final listRes = results[1];

    if (listRes.statusCode != 200) throw Exception('Xtream HTTP ${listRes.statusCode}');

    final loadedCats = <VodCategory>[const VodCategory(id: 'ALL', name: 'All Categories')];
    if (catRes.statusCode == 200) {
      try {
        final rawCats = jsonDecode(catRes.body);
        if (rawCats is List) {
          for (final c in rawCats) {
            if (c is Map) {
              final cid = (c['category_id'] ?? '').toString();
              final cname = (c['category_name'] ?? '').toString().trim();
              if (cid.isNotEmpty && cname.isNotEmpty) {
                loadedCats.add(VodCategory(id: cid, name: cname));
              }
            }
          }
        }
      } catch (_) {}
    }

    final rawList = jsonDecode(listRes.body);
    if (rawList is! List) throw Exception('Unexpected response from Xtream server.');

    final loaded = <VodItem>[];
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final catId = (raw['category_id'] ?? '').toString();
      if (_contentType == 'movie') {
        final streamId = (raw['stream_id'] ?? '').toString();
        if (streamId.isEmpty) continue;
        final ext = (raw['container_extension'] ?? 'mp4').toString();
        final added = int.tryParse((raw['added'] ?? '0').toString()) ?? 0;
        final rawRating = (raw['rating'] ?? raw['rating_5based'] ?? '').toString();

        loaded.add(
          VodItem(
            id: 'xt_m_$streamId',
            rawId: streamId,
            title: (raw['name'] ?? 'Movie').toString(),
            posterUrl: (raw['stream_icon'] ?? '').toString(),
            synopsis: '',
            year: '',
            rating: rawRating,
            mediaType: 'movie',
            sourceType: 'xtream',
            streamUrl: '$cleanServer/movie/$_xtreamUser/$_xtreamPass/$streamId.$ext',
            categoryId: catId,
            addedTimestamp: added,
          ),
        );
      } else {
        final seriesId = (raw['series_id'] ?? '').toString();
        if (seriesId.isEmpty) continue;
        final lastMod = int.tryParse((raw['last_modified'] ?? '0').toString()) ?? 0;
        final rel = (raw['releaseDate'] ?? '').toString();
        final yr = rel.length >= 4 ? rel.substring(0, 4) : rel;

        loaded.add(
          VodItem(
            id: 'xt_s_$seriesId',
            rawId: seriesId,
            title: (raw['name'] ?? 'Series').toString(),
            posterUrl: (raw['cover'] ?? '').toString(),
            synopsis: (raw['plot'] ?? '').toString(),
            year: yr,
            rating: (raw['rating'] ?? '').toString(),
            mediaType: 'series',
            sourceType: 'xtream',
            streamUrl: seriesId,
            categoryId: catId,
            addedTimestamp: lastMod,
          ),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _categories = loadedCats;
      _items = loaded;
      _isLoading = false;
    });
  }

  Future<void> _fetchArchiveMovies() async {
    final collection = _contentType == 'movie' ? 'feature_films' : 'classic_tv';
    final uri = Uri.parse(
      'https://archive.org/advancedsearch.php'
      '?q=mediatype:movies+AND+collection:($collection)+AND+format:MPEG4'
      '&fl[]=identifier,title,description,year,downloads'
      '&sort[]=downloads+desc&rows=80&page=1&output=json',
    );

    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final docs = (data['response']?['docs'] as List<dynamic>? ?? []);

    final loaded = <VodItem>[];
    for (final doc in docs) {
      final id = (doc['identifier'] ?? '').toString();
      if (id.isEmpty) continue;
      final title = (doc['title'] ?? id).toString();
      final rawDesc = doc['description'];
      final desc = rawDesc is List ? rawDesc.join(' ') : (rawDesc ?? 'Public domain classic available for free streaming.').toString();
      final year = (doc['year'] ?? '').toString();

      loaded.add(
        VodItem(
          id: id,
          rawId: id,
          title: title,
          posterUrl: 'https://archive.org/services/img/$id',
          synopsis: desc.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
          year: year,
          rating: 'FREE',
          mediaType: _contentType,
          sourceType: 'archive',
          streamUrl: id,
          categoryId: 'CLASSICS',
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _categories = const [VodCategory(id: 'ALL', name: 'All Classics')];
      _items = loaded;
      _isLoading = false;
    });
  }

  Future<void> _fetchDeepLinkCatalog() async {
    if (_tmdbKey.isEmpty) {
      setState(() {
        _categories = const [
          VodCategory(id: 'ALL', name: 'All'),
          VodCategory(id: 'Action', name: 'Action'),
          VodCategory(id: 'Sci-Fi', name: 'Sci-Fi'),
          VodCategory(id: 'Drama', name: 'Drama'),
          VodCategory(id: 'Crime', name: 'Crime & Reality'),
        ];
        _items = _contentType == 'movie' ? _curatedFreeMovies : _curatedFreeSeries;
        _isLoading = false;
      });
      return;
    }

    final endpoint = _contentType == 'movie' ? 'trending/movie/week' : 'trending/tv/week';
    final uri = Uri.parse('https://api.themoviedb.org/3/$endpoint?api_key=$_tmdbKey');
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('TMDB HTTP ${res.statusCode} (Check API Key)');

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final results = (data['results'] as List<dynamic>? ?? []);

    final loaded = results.map((r) {
      final poster = r['poster_path'] != null ? 'https://image.tmdb.org/t/p/w500${r['poster_path']}' : '';
      final dateStr = (r['release_date'] ?? r['first_air_date'] ?? '').toString();
      final year = dateStr.length >= 4 ? dateStr.substring(0, 4) : '';
      final vote = (r['vote_average'] as num?)?.toStringAsFixed(1) ?? '';

      return VodItem(
        id: 'tmdb_${r['id']}',
        rawId: '${r['id']}',
        title: (r['title'] ?? r['name'] ?? 'Untitled').toString(),
        posterUrl: poster,
        synopsis: (r['overview'] ?? '').toString(),
        year: year,
        rating: vote.isNotEmpty ? '★ $vote' : 'TRENDING',
        mediaType: _contentType,
        sourceType: 'deeplink',
        streamUrl: '',
        categoryId: 'ALL',
      );
    }).toList();

    if (!mounted) return;
    setState(() {
      _categories = const [VodCategory(id: 'ALL', name: 'Trending This Week')];
      _items = loaded;
      _isLoading = false;
    });
  }

  void _openTmdbSetupDialog() {
    final tmdbCtrl = TextEditingController(text: _tmdbKey);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF171C28),
        title: const Text('TMDB Trending Key (Optional)'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Add a free TMDB v3 API key to pull live weekly Trending posters for the Tubi / Pluto / Plex Hub.\n\nNote: Your Xtream Codes login is managed in Profile & Settings > Playlists & Xtream Codes.',
                style: TextStyle(fontSize: 13, color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: tmdbCtrl,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: 'TMDB v3 API Key', filled: true, fillColor: Color(0xFF222A3A)),
              ),
            ],
          ),
        ),
        actions: [
          _VodPill(label: 'Cancel', onTap: () => Navigator.pop(ctx)),
          const SizedBox(width: 8),
          _VodPill(
            label: 'Save Key',
            active: true,
            onTap: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(kTmdbApiKeyPref, tmdbCtrl.text.trim());
              if (mounted) setState(() => _tmdbKey = tmdbCtrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              if (_activeSource == 'deeplink') await _fetchActiveSource();
            },
          ),
        ],
      ),
    );
  }

  void _openSearchDialog() {
    final ctrl = TextEditingController(text: _searchQuery);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF171C28),
        title: const Text('Search Movies & Series'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (v) { setState(() => _searchQuery = v.trim()); Navigator.pop(ctx); },
          decoration: const InputDecoration(hintText: 'Title...', filled: true, fillColor: Color(0xFF222A3A)),
        ),
        actions: [
          _VodPill(label: 'Clear', onTap: () { setState(() => _searchQuery = ''); Navigator.pop(ctx); }),
          const SizedBox(width: 8),
          _VodPill(label: 'Search', active: true, onTap: () { setState(() => _searchQuery = ctrl.text.trim()); Navigator.pop(ctx); }),
        ],
      ),
    );
  }

  void _openDetails(VodItem item) {
    final inWatchlist = _watchlist.any((x) => x.id == item.id && x.sourceType == item.sourceType);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodDetailsScreen(
          item: item,
          useHardwareDecoding: widget.useHardwareDecoding,
          xtreamServer: _xtreamServer,
          xtreamUser: _xtreamUser,
          xtreamPass: _xtreamPass,
          headers: _headers,
          inWatchlist: inWatchlist,
          onPlayed: () => _addToHistory(item),
          onToggleWatchlist: () => _toggleWatchlist(item),
          onMarkWatched: () => _removeFromHistory(item),
        ),
      ),
    );
  }

  void _openSeeAll(String title, List<VodItem> fullList) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodSeeAllScreen(
          title: title,
          items: fullList,
          onSelect: _openDetails,
        ),
      ),
    );
  }

  List<Widget> _buildHorizontalRow(String title, List<VodItem> fullList, {bool autofocusFirst = false}) {
    if (fullList.isEmpty) return [];
    final previewCount = fullList.length > 15 ? 15 : fullList.length;
    final showSeeAll = fullList.length > 15;

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
        sliver: SliverToBoxAdapter(
          child: Row(
            children: [
              Text('$title (${fullList.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
              const Spacer(),
              if (showSeeAll)
                _VodPill(label: 'See All →', onTap: () => _openSeeAll(title, fullList)),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 205,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            itemCount: previewCount + (showSeeAll ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              if (showSeeAll && i == previewCount) {
                return SizedBox(
                  width: 132,
                  child: _SeeAllCard(count: fullList.length, onTap: () => _openSeeAll(title, fullList)),
                );
              }
              return SizedBox(
                width: 132,
                child: _PosterCard(
                  item: fullList[i],
                  autofocus: autofocusFirst && i == 0,
                  onTap: () => _openDetails(fullList[i]),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _items.where((i) {
      if (_selectedCategoryId != 'ALL' && i.categoryId != _selectedCategoryId) return false;
      if (q.isNotEmpty && !i.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final topImdbList = [...filtered]
      ..sort((a, b) {
        final ra = double.tryParse(a.rating.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
        final rb = double.tryParse(b.rating.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
        return rb.compareTo(ra);
      });

    final recentlyAddedList = [...filtered]
      ..sort((a, b) {
        if (a.addedTimestamp != b.addedTimestamp) {
          return b.addedTimestamp.compareTo(a.addedTimestamp);
        }
        return b.year.compareTo(a.year);
      });

    final matchingHistory = _watchHistory.where((h) => h.mediaType == _contentType).toList();
    final matchingWatchlist = _watchlist.where((w) => w.mediaType == _contentType).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
              child: Row(
                children: [
                  _VodPill(icon: Icons.arrow_back, label: 'Live TV', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 12),
                  Text(_contentType == 'movie' ? 'ZIVO MOVIES' : 'ZIVO SERIES', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                  const SizedBox(width: 14),
                  if (_hasXtream) ...[
                    _VodPill(label: 'My Xtream', active: _activeSource == 'xtream', onTap: () { setState(() => _activeSource = 'xtream'); _fetchActiveSource(); }),
                    const SizedBox(width: 8),
                  ],
                  _VodPill(label: 'Free Classics', active: _activeSource == 'archive', onTap: () { setState(() => _activeSource = 'archive'); _fetchActiveSource(); }),
                  const SizedBox(width: 8),
                  _VodPill(label: 'Tubi / Pluto / Plex', active: _activeSource == 'deeplink', onTap: () { setState(() => _activeSource = 'deeplink'); _fetchActiveSource(); }),
                  const Spacer(),
                  _VodPill(icon: Icons.search, label: _searchQuery.isEmpty ? 'Search' : _searchQuery, active: _searchQuery.isNotEmpty, onTap: _openSearchDialog),
                  if (_activeSource == 'deeplink') ...[
                    const SizedBox(width: 8),
                    _VodPill(icon: Icons.key, label: 'TMDB Key', onTap: _openTmdbSetupDialog),
                  ],
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
              child: Row(
                children: [
                  _VodPill(icon: Icons.movie, label: 'Movies', active: _contentType == 'movie', onTap: () { setState(() => _contentType = 'movie'); _fetchActiveSource(); }),
                  const SizedBox(width: 8),
                  _VodPill(icon: Icons.tv, label: 'Series', active: _contentType == 'series', onTap: () { setState(() => _contentType = 'series'); _fetchActiveSource(); }),
                  const SizedBox(width: 14),
                  Text('${filtered.length} titles', style: const TextStyle(color: Colors.white54, fontSize: 13)),
                ],
              ),
            ),

            if (_categories.length > 1)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
                  scrollDirection: Axis.horizontal,
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final cat = _categories[i];
                    return _VodPill(
                      label: cat.name,
                      active: _selectedCategoryId == cat.id,
                      onTap: () => setState(() => _selectedCategoryId = cat.id),
                    );
                  },
                ),
              ),

            Expanded(
              child: CustomScrollView(
                slivers: [
                  if (matchingHistory.isNotEmpty && _searchQuery.isEmpty && _selectedCategoryId == 'ALL')
                    ..._buildHorizontalRow('Continue Watching', matchingHistory),
                  if (matchingWatchlist.isNotEmpty && _searchQuery.isEmpty && _selectedCategoryId == 'ALL')
                    ..._buildHorizontalRow('My Watchlist', matchingWatchlist),

                  if (_isLoading)
                    const SliverFillRemaining(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Color(0xFFE50914)),
                            SizedBox(height: 12),
                            Text('Loading full catalog...', style: TextStyle(color: Colors.white70)),
                          ],
                        ),
                      ),
                    )
                  else if (_errorMsg != null)
                    SliverFillRemaining(child: Center(child: Text(_errorMsg!, style: const TextStyle(color: Colors.redAccent))))
                  else if (filtered.isEmpty)
                    const SliverFillRemaining(child: Center(child: Text('No titles match this filter.', style: TextStyle(color: Colors.white60, fontSize: 15))))
                  else ...[
                    if (_searchQuery.isEmpty) ...[
                      ..._buildHorizontalRow('Trending', filtered, autofocusFirst: true),
                      ..._buildHorizontalRow('Top IMDB', topImdbList),
                      ..._buildHorizontalRow('Recently Added', recentlyAddedList),
                    ],
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          _searchQuery.isNotEmpty ? 'Search Results (${filtered.length})' : 'All Titles (${filtered.length})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                      sliver: SliverGrid(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 155,
                          childAspectRatio: 0.64,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _PosterCard(
                            item: filtered[index],
                            autofocus: _searchQuery.isNotEmpty && index == 0,
                            onTap: () => _openDetails(filtered[index]),
                          ),
                          childCount: filtered.length,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VodSeeAllScreen extends StatefulWidget {
  final String title;
  final List<VodItem> items;
  final void Function(VodItem) onSelect;

  const _VodSeeAllScreen({required this.title, required this.items, required this.onSelect});

  @override
  State<_VodSeeAllScreen> createState() => _VodSeeAllScreenState();
}

class _VodSeeAllScreenState extends State<_VodSeeAllScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final list = q.isEmpty ? widget.items : widget.items.where((i) => i.title.toLowerCase().contains(q)).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Row(
                children: [
                  _VodPill(icon: Icons.arrow_back, label: 'Back', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 14),
                  Expanded(child: Text('${widget.title} (${list.length})', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
                  _VodPill(
                    icon: Icons.search,
                    label: _query.isEmpty ? 'Filter' : _query,
                    active: _query.isNotEmpty,
                    onTap: () {
                      final ctrl = TextEditingController(text: _query);
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: const Color(0xFF171C28),
                          title: Text('Filter ${widget.title}'),
                          content: TextField(
                            controller: ctrl,
                            autofocus: true,
                            onSubmitted: (v) { setState(() => _query = v.trim()); Navigator.pop(ctx); },
                            decoration: const InputDecoration(hintText: 'Title...', filled: true, fillColor: Color(0xFF222A3A)),
                          ),
                          actions: [
                            _VodPill(label: 'Clear', onTap: () { setState(() => _query = ''); Navigator.pop(ctx); }),
                            const SizedBox(width: 8),
                            _VodPill(label: 'Apply', active: true, onTap: () { setState(() => _query = ctrl.text.trim()); Navigator.pop(ctx); }),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 155,
                  childAspectRatio: 0.64,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: list.length,
                itemBuilder: (context, index) => _PosterCard(
                  item: list[index],
                  autofocus: index == 0,
                  onTap: () => widget.onSelect(list[index]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// DETAILS SCREEN WITH BACKDROP, IN-APP TRAILER + YOUTUBE FALLBACK & RICH EPISODES
// ============================================================================
class _VodDetailsScreen extends StatefulWidget {
  final VodItem item;
  final bool useHardwareDecoding;
  final String xtreamServer;
  final String xtreamUser;
  final String xtreamPass;
  final Map<String, String> headers;
  final bool inWatchlist;
  final VoidCallback onPlayed;
  final VoidCallback onToggleWatchlist;
  final VoidCallback onMarkWatched;

  const _VodDetailsScreen({
    required this.item,
    required this.useHardwareDecoding,
    required this.xtreamServer,
    required this.xtreamUser,
    required this.xtreamPass,
    required this.headers,
    required this.inWatchlist,
    required this.onPlayed,
    required this.onToggleWatchlist,
    required this.onMarkWatched,
  });

  @override
  State<_VodDetailsScreen> createState() => _VodDetailsScreenState();
}

class _VodDetailsScreenState extends State<_VodDetailsScreen> {
  bool _resolving = false;
  bool _loadingTrailer = false;
  String? _statusMsg;

  late bool _inWatchlist;
  String _plot = '';
  String _genre = '';
  String _director = '';
  String _cast = '';
  String _duration = '';
  String _releaseDate = '';
  String _rating = '';
  String _backdropUrl = '';
  String _youtubeTrailerId = '';

  List<VodEpisode> _episodes = [];
  List<String> _seasons = [];
  String _selectedSeason = '';
  Map<String, double> _episodeProgress = {};

  @override
  void initState() {
    super.initState();
    _inWatchlist = widget.inWatchlist;
    _plot = widget.item.synopsis;
    _releaseDate = widget.item.year;
    _rating = widget.item.rating;
    _backdropUrl = widget.item.posterUrl;

    if (widget.item.sourceType == 'xtream') {
      if (widget.item.mediaType == 'series') {
        _loadXtreamSeriesInfo();
      } else {
        _loadXtreamMovieInfo();
      }
    }
  }

  String _extractBackdrop(dynamic raw) {
    if (raw is List && raw.isNotEmpty) return raw.first.toString();
    if (raw is String && raw.isNotEmpty) return raw;
    return '';
  }

  Future<void> _loadXtreamMovieInfo() async {
    final vodId = widget.item.rawId.isNotEmpty ? widget.item.rawId : widget.item.id.replaceFirst('xt_m_', '');
    if (vodId.isEmpty || widget.xtreamServer.isEmpty) return;

    try {
      final cleanServer = widget.xtreamServer.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$cleanServer/player_api.php?username=${Uri.encodeComponent(widget.xtreamUser)}'
        '&password=${Uri.encodeComponent(widget.xtreamPass)}&action=get_vod_info&vod_id=$vodId',
      );
      final res = await http.get(uri, headers: widget.headers).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['info'] is Map) {
          final info = data['info'] as Map;
          if (!mounted) return;
          setState(() {
            final p = (info['plot'] ?? info['description'] ?? '').toString().trim();
            if (p.isNotEmpty) _plot = p;
            _genre = (info['genre'] ?? '').toString().trim();
            _director = (info['director'] ?? '').toString().trim();
            _cast = (info['cast'] ?? info['actors'] ?? '').toString().trim();
            _duration = (info['duration'] ?? '').toString().trim();
            final rel = (info['releasedate'] ?? info['release_date'] ?? '').toString().trim();
            if (rel.isNotEmpty) _releaseDate = rel;
            final r = (info['rating'] ?? '').toString().trim();
            if (r.isNotEmpty) _rating = r;
            final bd = _extractBackdrop(info['backdrop_path']);
            if (bd.isNotEmpty) _backdropUrl = bd;
            _youtubeTrailerId = (info['youtube_trailer'] ?? '').toString().trim();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _loadXtreamSeriesInfo() async {
    setState(() => _resolving = true);
    final seriesId = widget.item.rawId.isNotEmpty ? widget.item.rawId : widget.item.id.replaceFirst('xt_s_', '');
    try {
      final cleanServer = widget.xtreamServer.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$cleanServer/player_api.php?username=${Uri.encodeComponent(widget.xtreamUser)}'
        '&password=${Uri.encodeComponent(widget.xtreamPass)}&action=get_series_info&series_id=$seriesId',
      );
      final res = await http.get(uri, headers: widget.headers).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map) {
          if (data['info'] is Map) {
            final info = data['info'] as Map;
            final p = (info['plot'] ?? '').toString().trim();
            if (p.isNotEmpty) _plot = p;
            _genre = (info['genre'] ?? '').toString().trim();
            _director = (info['director'] ?? '').toString().trim();
            _cast = (info['cast'] ?? '').toString().trim();
            final rel = (info['releaseDate'] ?? '').toString().trim();
            if (rel.isNotEmpty) _releaseDate = rel;
            final r = (info['rating'] ?? '').toString().trim();
            if (r.isNotEmpty) _rating = r;
            final bd = _extractBackdrop(info['backdrop_path']);
            if (bd.isNotEmpty) _backdropUrl = bd;
            _youtubeTrailerId = (info['youtube_trailer'] ?? '').toString().trim();
          }

          final parsed = <VodEpisode>[];
          final seasonList = <String>[];
          if (data['episodes'] is Map) {
            final epsMap = data['episodes'] as Map;
            epsMap.forEach((seasonKey, epList) {
              final sStr = seasonKey.toString();
              if (!seasonList.contains(sStr)) seasonList.add(sStr);
              if (epList is List) {
                for (final ep in epList) {
                  if (ep is! Map) continue;
                  final id = (ep['id'] ?? '').toString();
                  final ext = (ep['container_extension'] ?? 'mp4').toString();
                  final title = (ep['title'] ?? 'Episode ${ep['episode_num']}').toString();
                  final epInfo = ep['info'] is Map ? ep['info'] as Map : {};
                  parsed.add(
                    VodEpisode(
                      id: 'ep_$id',
                      season: sStr,
                      title: 'E${ep['episode_num'] ?? ''} • $title',
                      url: '$cleanServer/series/${widget.xtreamUser}/${widget.xtreamPass}/$id.$ext',
                      thumbUrl: (epInfo['movie_image'] ?? '').toString(),
                      plot: (epInfo['plot'] ?? '').toString(),
                      duration: (epInfo['duration'] ?? '').toString(),
                    ),
                  );
                }
              }
            });
          }

          final prefs = await SharedPreferences.getInstance();
          final prog = <String, double>{};
          for (final ep in parsed) {
            final pos = prefs.getInt('$kVodProgressPrefix${ep.id}') ?? 0;
            final dur = prefs.getInt('$kVodDurationPrefix${ep.id}') ?? 0;
            if (pos > 0 && dur > 0) {
              prog[ep.id] = (pos / dur).clamp(0.0, 1.0);
            }
          }

          if (mounted) {
            setState(() {
              _episodes = parsed;
              _seasons = seasonList;
              _selectedSeason = seasonList.isNotEmpty ? seasonList.first : '';
              _episodeProgress = prog;
            });
          }
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _resolving = false);
  }

  // 2-Step Trailer Flow: In-App via youtube_explode_dart -> External YouTube Fallback
  Future<void> _watchTrailer() async {
    if (_loadingTrailer) return;
    setState(() {
      _loadingTrailer = true;
      _statusMsg = 'Finding trailer for "${widget.item.title}"...';
    });

    String videoId = _youtubeTrailerId;
    if (videoId.contains('v=')) {
      videoId = Uri.tryParse(videoId)?.queryParameters['v'] ?? videoId;
    } else if (videoId.contains('youtu.be/')) {
      videoId = videoId.split('youtu.be/').last.split('?').first;
    }

    final yt = YoutubeExplode();
    try {
      if (videoId.isEmpty) {
        final query = '${widget.item.title} ${_releaseDate.length >= 4 ? _releaseDate.substring(0, 4) : ''} official trailer'.trim();
        final results = await yt.search.search(query).timeout(const Duration(seconds: 12));
        if (results.isNotEmpty) {
          videoId = results.first.id.value;
        }
      }

      if (videoId.isNotEmpty) {
        final manifest = await yt.videos.streamsClient.getManifest(videoId).timeout(const Duration(seconds: 12));
        if (manifest.muxed.isNotEmpty) {
          final streamInfo = manifest.muxed.withHighestBitrate();
          final streamUrl = streamInfo.url.toString();
          if (mounted) {
            setState(() {
              _loadingTrailer = false;
              _statusMsg = null;
            });
            _launchPlayer('trailer_$videoId', '${widget.item.title} — Trailer', streamUrl);
            return;
          }
        }
      }
      throw Exception('No direct stream available');
    } catch (_) {
      // Fallback: notify user and open exact video or pre-filled search in YouTube app
      if (mounted) {
        setState(() {
          _loadingTrailer = false;
          _statusMsg = 'Could not play trailer inside ZIVO — opening in YouTube...';
        });
      }
      final fallbackUrl = videoId.isNotEmpty
          ? 'https://www.youtube.com/watch?v=$videoId'
          : 'https://www.youtube.com/results?search_query=${Uri.encodeComponent('${widget.item.title} official trailer')}';
      await launchUrl(Uri.parse(fallbackUrl), mode: LaunchMode.externalApplication);
    } finally {
      yt.close();
    }
  }

  Future<void> _playDirect() async {
    if (widget.item.sourceType == 'xtream') {
      widget.onPlayed();
      _launchPlayer(widget.item.id, widget.item.title, widget.item.streamUrl);
      return;
    }

    if (widget.item.sourceType == 'archive') {
      setState(() {
        _resolving = true;
        _statusMsg = 'Finding best MP4 stream on archive.org...';
      });
      try {
        final id = widget.item.streamUrl;
        final res = await http.get(Uri.parse('https://archive.org/metadata/$id')).timeout(const Duration(seconds: 15));
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final files = (data['files'] as List<dynamic>? ?? []);
        String? mp4Name;
        for (final f in files) {
          final name = (f['name'] ?? '').toString();
          if (name.toLowerCase().endsWith('.mp4')) {
            mp4Name = name;
            break;
          }
        }
        if (mp4Name == null) throw Exception('No MP4 file found for this title.');
        final playUrl = 'https://archive.org/download/$id/${Uri.encodeComponent(mp4Name)}';
        widget.onPlayed();
        if (mounted) {
          setState(() { _resolving = false; _statusMsg = null; });
          _launchPlayer(widget.item.id, widget.item.title, playUrl);
        }
      } catch (e) {
        if (mounted) setState(() { _resolving = false; _statusMsg = 'Playback error: $e'; });
      }
    }
  }

  void _launchPlayer(
    String itemId,
    String title,
    String url, {
    List<VodEpisode>? seasonEpisodes,
    int? episodeIndex,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodPlayerScreen(
          itemId: itemId,
          title: title,
          url: url,
          useHardwareDecoding: widget.useHardwareDecoding,
          seriesTitle: widget.item.title,
          seasonEpisodes: seasonEpisodes,
          episodeIndex: episodeIndex,
        ),
      ),
    );
  }

  Future<void> _openExternalApp(String service) async {
    final encoded = Uri.encodeComponent(widget.item.title);
    final url = service == 'tubi'
        ? 'https://tubitv.com/search/$encoded'
        : service == 'pluto'
            ? 'https://pluto.tv/search/details/$encoded'
            : 'https://watch.plex.tv/search?q=$encoded';

    widget.onPlayed();
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final seasonEpisodes = _selectedSeason.isEmpty
        ? _episodes
        : _episodes.where((e) => e.season == _selectedSeason).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0E1016),
      body: Stack(
        children: [
          // Cinematic Backdrop
          if (_backdropUrl.isNotEmpty)
            Positioned.fill(
              child: Image.network(
                _backdropUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC0E1016), Color(0xEE0E1016), Color(0xFF0E1016)],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 220,
                      height: 330,
                      child: item.posterUrl.isNotEmpty
                          ? Image.network(item.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1F222D), child: const Icon(Icons.movie, size: 64)))
                          : Container(color: const Color(0xFF1F222D), child: const Icon(Icons.movie, size: 64)),
                    ),
                  ),
                  const SizedBox(width: 26),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _VodPill(icon: Icons.arrow_back, label: 'Back', onTap: () => Navigator.pop(context)),
                            const SizedBox(width: 10),
                            _VodPill(
                              icon: _inWatchlist ? Icons.bookmark : Icons.bookmark_border,
                              label: _inWatchlist ? 'In Watchlist' : 'Add to Watchlist',
                              active: _inWatchlist,
                              onTap: () {
                                widget.onToggleWatchlist();
                                setState(() => _inWatchlist = !_inWatchlist);
                              },
                            ),
                            const SizedBox(width: 10),
                            _VodPill(
                              icon: Icons.check_circle_outline,
                              label: 'Mark Watched',
                              onTap: () {
                                widget.onMarkWatched();
                                setState(() => _statusMsg = 'Cleared from Continue Watching.');
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(item.title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_releaseDate.isNotEmpty) Text(_releaseDate, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            if (_duration.isNotEmpty) Text('•  $_duration', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            if (_genre.isNotEmpty) Text('•  $_genre', style: const TextStyle(color: Color(0xFF29B6F6), fontSize: 13, fontWeight: FontWeight.w600)),
                            if (_rating.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                                child: Text(_rating, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _plot.isEmpty ? 'No synopsis provided by server.' : _plot,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, color: Colors.white70, height: 1.4),
                        ),
                        if (_director.isNotEmpty || _cast.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          if (_director.isNotEmpty)
                            Text('Director: $_director', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white54)),
                          if (_cast.isNotEmpty)
                            Text('Cast: $_cast', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white54)),
                        ],
                        const SizedBox(height: 12),

                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (item.sourceType == 'deeplink') ...[
                              _VodPill(icon: Icons.play_arrow, label: 'Watch on Tubi', active: true, autofocus: true, onTap: () => _openExternalApp('tubi')),
                              _VodPill(icon: Icons.live_tv, label: 'Watch on Pluto', onTap: () => _openExternalApp('pluto')),
                              _VodPill(icon: Icons.video_library, label: 'Watch on Plex', onTap: () => _openExternalApp('plex')),
                            ] else if (item.mediaType == 'movie' || item.sourceType == 'archive')
                              _VodPill(
                                icon: Icons.play_arrow,
                                label: _resolving ? 'Loading Stream...' : 'Play / Resume in ZIVO',
                                active: true,
                                autofocus: true,
                                onTap: _resolving ? () {} : _playDirect,
                              ),
                            _VodPill(
                              icon: Icons.ondemand_video,
                              label: _loadingTrailer ? 'Loading Trailer...' : 'Watch Trailer',
                              onTap: _watchTrailer,
                            ),
                          ],
                        ),

                        if (_statusMsg != null) ...[
                          const SizedBox(height: 8),
                          Text(_statusMsg!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13)),
                        ],

                        if (_seasons.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 36,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _seasons.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (context, i) {
                                final s = _seasons[i];
                                return _VodPill(
                                  label: 'Season $s',
                                  active: _selectedSeason == s,
                                  onTap: () => setState(() => _selectedSeason = s),
                                );
                              },
                            ),
                          ),
                        ],

                        if (seasonEpisodes.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView.separated(
                              itemCount: seasonEpisodes.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final ep = seasonEpisodes[i];
                                final prog = _episodeProgress[ep.id] ?? 0.0;
                                return _RichEpisodeCard(
                                  episode: ep,
                                  progress: prog,
                                  autofocus: i == 0,
                                  onTap: () {
                                    widget.onPlayed();
                                    _launchPlayer(
                                      ep.id,
                                      '${item.title} — S${ep.season} ${ep.title}',
                                      ep.url,
                                      seasonEpisodes: seasonEpisodes,
                                      episodeIndex: i,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RichEpisodeCard extends StatefulWidget {
  final VodEpisode episode;
  final double progress;
  final bool autofocus;
  final VoidCallback onTap;

  const _RichEpisodeCard({
    required this.episode,
    required this.progress,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  State<_RichEpisodeCard> createState() => _RichEpisodeCardState();
}

class _RichEpisodeCardState extends State<_RichEpisodeCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ep = widget.episode;
    return Material(
      color: const Color(0xFF1A1E2A),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        autofocus: widget.autofocus,
        borderRadius: BorderRadius.circular(10),
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _focused ? Colors.white : Colors.white12, width: _focused ? 2.5 : 1),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 112,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ep.thumbUrl.isNotEmpty
                          ? Image.network(ep.thumbUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF262B3A), child: const Icon(Icons.play_circle_outline)))
                          : Container(color: const Color(0xFF262B3A), child: const Icon(Icons.play_circle_outline)),
                      if (widget.progress > 0.02)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: widget.progress,
                            minHeight: 4,
                            backgroundColor: Colors.black54,
                            color: const Color(0xFFE50914),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(ep.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold))),
                        if (ep.duration.isNotEmpty)
                          Text(ep.duration, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                      ],
                    ),
                    if (ep.plot.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(ep.plot, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// FULL-FEATURED VOD PLAYER (Slider, Next Episode, Audio/Sub Sync, External Player)
// ============================================================================
class _VodPlayerScreen extends StatefulWidget {
  final String itemId;
  final String title;
  final String url;
  final bool useHardwareDecoding;
  final String? seriesTitle;
  final List<VodEpisode>? seasonEpisodes;
  final int? episodeIndex;

  const _VodPlayerScreen({
    required this.itemId,
    required this.title,
    required this.url,
    required this.useHardwareDecoding,
    this.seriesTitle,
    this.seasonEpisodes,
    this.episodeIndex,
  });

  @override
  State<_VodPlayerScreen> createState() => _VodPlayerScreenState();
}

class _VodPlayerScreenState extends State<_VodPlayerScreen> {
  late Player _player;
  late VideoController _controller;
  final List<StreamSubscription<dynamic>> _subs = [];

  late String _currentItemId;
  late String _currentTitle;
  late String _currentUrl;
  int? _currentEpIndex;

  bool _isPlaying = true;
  bool _isBuffering = true;
  bool _showOverlay = true;
  bool _isMuted = false;
  bool _useHwDec = true;
  bool _showInfoHud = false;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _playbackSpeed = 1.0;
  String _aspectMode = 'Auto';
  int _videoWidth = 0;
  int _videoHeight = 0;
  int _sleepMinutesLeft = 0;
  int _audioDelayMs = 0;
  int _subDelayMs = 0;

  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  Timer? _hideTimer;
  Timer? _savePosTimer;
  Timer? _sleepTimer;
  bool _didResume = false;
  bool _sliderFocused = false;

  bool get _hasNextEpisode =>
      widget.seasonEpisodes != null &&
      _currentEpIndex != null &&
      _currentEpIndex! + 1 < widget.seasonEpisodes!.length;

  @override
  void initState() {
    super.initState();
    _currentItemId = widget.itemId;
    _currentTitle = widget.title;
    _currentUrl = widget.url;
    _currentEpIndex = widget.episodeIndex;
    _useHwDec = widget.useHardwareDecoding;
    _initEngine(_useHwDec);
    _startWithResume();
    _resetTimer();
  }

  void _initEngine(bool hw) {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();

    _player = Player();
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(enableHardwareAcceleration: hw),
    );

    _subs.add(_player.stream.playing.listen((p) { if (mounted) setState(() => _isPlaying = p); }));
    _subs.add(_player.stream.buffering.listen((b) { if (mounted) setState(() => _isBuffering = b); }));
    _subs.add(_player.stream.position.listen((pos) { if (mounted) setState(() => _position = pos); }));
    _subs.add(_player.stream.duration.listen((dur) { if (mounted) setState(() => _duration = dur); }));
    _subs.add(_player.stream.tracks.listen((t) { if (mounted) setState(() => _tracks = t); }));
    _subs.add(_player.stream.track.listen((t) { if (mounted) setState(() => _activeTrack = t); }));
    _subs.add(_player.stream.width.listen((w) { if (mounted && w != null) setState(() => _videoWidth = w); }));
    _subs.add(_player.stream.height.listen((h) { if (mounted && h != null) setState(() => _videoHeight = h); }));
  }

  Future<void> _applyMpvDelay(String prop, int ms) async {
    try {
      await (_player.platform as dynamic).setProperty(prop, (ms / 1000.0).toStringAsFixed(2));
    } catch (_) {}
  }

  Future<void> _switchDecoder(bool hw) async {
    final resumeAt = _position;
    await _player.dispose();
    setState(() {
      _useHwDec = hw;
      _initEngine(hw);
    });
    await _player.open(Media(_currentUrl));
    if (resumeAt.inSeconds > 2) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _player.seek(resumeAt);
      });
    }
  }

  Future<void> _startWithResume() async {
    final prefs = await SharedPreferences.getInstance();
    final savedSec = prefs.getInt('$kVodProgressPrefix$_currentItemId') ?? 0;
    _didResume = false;

    await _player.open(Media(_currentUrl));

    if (savedSec > 10) {
      _subs.add(_player.stream.duration.listen((dur) {
        if (!_didResume && dur.inSeconds > savedSec + 5) {
          _didResume = true;
          _player.seek(Duration(seconds: savedSec));
        }
      }));
    }

    _savePosTimer?.cancel();
    _savePosTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      final pos = _player.state.position.inSeconds;
      final dur = _player.state.duration.inSeconds;
      if (pos > 5) {
        await prefs.setInt('$kVodProgressPrefix$_currentItemId', pos);
        if (dur > 0) await prefs.setInt('$kVodDurationPrefix$_currentItemId', dur);
      }
    });
  }

  Future<void> _playNextEpisode() async {
    if (!_hasNextEpisode) return;
    final nextIdx = _currentEpIndex! + 1;
    final nextEp = widget.seasonEpisodes![nextIdx];
    setState(() {
      _currentEpIndex = nextIdx;
      _currentItemId = nextEp.id;
      _currentTitle = '${widget.seriesTitle ?? ''} — S${nextEp.season} ${nextEp.title}';
      _currentUrl = nextEp.url;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    await _startWithResume();
    _resetTimer();
  }

  void _resetTimer() {
    if (!_showOverlay && mounted) setState(() => _showOverlay = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  void _seekRelative(int seconds) {
    _resetTimer();
    final maxSec = _duration.inSeconds > 0 ? _duration.inSeconds : 999999;
    final target = (_position.inSeconds + seconds).clamp(0, maxSec);
    _player.seek(Duration(seconds: target));
  }

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  double? _resolveAspect() {
    if (_aspectMode == '16:9') return 16 / 9;
    if (_aspectMode == '4:3') return 4 / 3;
    return null;
  }

  BoxFit _resolveFit() => _aspectMode == 'Fill' ? BoxFit.cover : BoxFit.contain;

  void _setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    setState(() => _sleepMinutesLeft = minutes);
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          _player.stop();
          Navigator.pop(context);
        }
      });
    }
  }

  void _openVodToolsMenu() {
    _hideTimer?.cancel();
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final validSubs = _tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
          final validAudios = _tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
          final validVideos = _tracks.video.where((t) => t.id != 'auto' && t.id != 'no').toList();
          final resLabel = (_videoWidth > 0 && _videoHeight > 0) ? '${_videoWidth}×$_videoHeight' : 'Auto';

          return AlertDialog(
            backgroundColor: const Color(0xFF1A1A20),
            title: Row(
              children: [
                const Icon(Icons.tune, color: Color(0xFFE50914)),
                const SizedBox(width: 10),
                Expanded(child: Text(_currentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _VodPill(autofocus: true, icon: Icons.closed_caption, label: 'Subtitles / CC (${validSubs.length} embedded + External URL)', onTap: () { Navigator.pop(dialogCtx); _openSubtitlePicker(validSubs); }),
                    const SizedBox(height: 8),
                    _VodPill(icon: Icons.audiotrack, label: 'Audio Language Track (${validAudios.length} available)', onTap: () { Navigator.pop(dialogCtx); _openAudioPicker(validAudios); }),
                    const SizedBox(height: 8),
                    _VodPill(icon: Icons.high_quality, label: 'Video Quality ($resLabel)', onTap: () { Navigator.pop(dialogCtx); _openVideoQualityPicker(validVideos); }),
                    const SizedBox(height: 8),
                    _VodPill(
                      icon: Icons.open_in_new,
                      label: 'Open in External Player (VLC / MX)',
                      onTap: () async {
                        Navigator.pop(dialogCtx);
                        await _player.pause();
                        await launchUrl(Uri.parse(_currentUrl), mode: LaunchMode.externalApplication);
                      },
                    ),
                    const SizedBox(height: 8),
                    _VodPill(icon: _isMuted ? Icons.volume_off : Icons.volume_up, label: _isMuted ? 'Unmute Audio' : 'Mute Audio', onTap: () async { setState(() => _isMuted = !_isMuted); await _player.setVolume(_isMuted ? 0.0 : 100.0); setDialogState(() {}); }),
                    const SizedBox(height: 8),
                    _VodPill(icon: Icons.memory, label: 'Decoder: ${_useHwDec ? "Hardware (Fast)" : "Software (Color Fix)"}', onTap: () { Navigator.pop(dialogCtx); _switchDecoder(!_useHwDec); }),
                    const SizedBox(height: 8),
                    _VodPill(icon: Icons.bedtime, label: _sleepMinutesLeft > 0 ? 'Sleep Timer ($_sleepMinutesLeft min)' : 'Sleep Timer (Off)', onTap: () { Navigator.pop(dialogCtx); _openSleepTimerDialog(); }),
                    const SizedBox(height: 8),
                    _VodPill(icon: Icons.analytics_outlined, label: _showInfoHud ? 'Hide Stream Info HUD' : 'Show Stream Info HUD', onTap: () { setState(() => _showInfoHud = !_showInfoHud); setDialogState(() {}); }),
                    const SizedBox(height: 12),
                    Text('Audio Sync Delay: ${_audioDelayMs}ms', style: const TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        _VodPill(label: '-100ms', onTap: () async { _audioDelayMs -= 100; await _applyMpvDelay('audio-delay', _audioDelayMs); setDialogState(() {}); }),
                        _VodPill(label: 'Reset', onTap: () async { _audioDelayMs = 0; await _applyMpvDelay('audio-delay', 0); setDialogState(() {}); }),
                        _VodPill(label: '+100ms', onTap: () async { _audioDelayMs += 100; await _applyMpvDelay('audio-delay', _audioDelayMs); setDialogState(() {}); }),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('Subtitle Timing Offset: ${_subDelayMs}ms', style: const TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        _VodPill(label: '-500ms', onTap: () async { _subDelayMs -= 500; await _applyMpvDelay('sub-delay', _subDelayMs); setDialogState(() {}); }),
                        _VodPill(label: 'Reset', onTap: () async { _subDelayMs = 0; await _applyMpvDelay('sub-delay', 0); setDialogState(() {}); }),
                        _VodPill(label: '+500ms', onTap: () async { _subDelayMs += 500; await _applyMpvDelay('sub-delay', _subDelayMs); setDialogState(() {}); }),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Playback Speed', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((spd) {
                        return _VodPill(label: '${spd}x', active: _playbackSpeed == spd, onTap: () async { setState(() => _playbackSpeed = spd); await _player.setRate(spd); setDialogState(() {}); });
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    const Text('Aspect Ratio', style: TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: ['Auto', '16:9', '4:3', 'Fill'].map((m) {
                        return _VodPill(label: m, active: _aspectMode == m, onTap: () { setState(() => _aspectMode = m); setDialogState(() {}); });
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).then((_) => _resetTimer());
  }

  void _openSubtitlePicker(List<SubtitleTrack> subs) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Subtitles / Closed Captions'),
        content: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _VodPill(autofocus: true, icon: Icons.subtitles_off, label: 'Off', onTap: () { _player.setSubtitleTrack(SubtitleTrack.no()); Navigator.pop(ctx); }),
                const SizedBox(height: 6),
                _VodPill(icon: Icons.auto_awesome, label: 'Auto', onTap: () { _player.setSubtitleTrack(SubtitleTrack.auto()); Navigator.pop(ctx); }),
                const SizedBox(height: 6),
                _VodPill(icon: Icons.link, label: 'Load External Subtitle URL (.srt / .vtt)', onTap: () { Navigator.pop(ctx); _openExternalSubtitleDialog(); }),
                if (subs.isEmpty)
                  const Padding(padding: EdgeInsets.only(top: 12), child: Text('No embedded subtitle tracks in this video file.', style: TextStyle(color: Colors.white60, fontSize: 13))),
                ...subs.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final active = _activeTrack.subtitle.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _VodPill(icon: active ? Icons.check_circle : Icons.closed_caption, active: active, label: label.isEmpty ? 'Track ${t.id}' : label, onTap: () { _player.setSubtitleTrack(t); Navigator.pop(ctx); }),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openExternalSubtitleDialog() {
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('External Subtitle URL'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: 'https://.../subtitles.srt', filled: true, fillColor: Color(0xFF282830))),
        actions: [
          _VodPill(label: 'Cancel', onTap: () => Navigator.pop(ctx)),
          const SizedBox(width: 8),
          _VodPill(
            label: 'Load',
            active: true,
            onTap: () {
              final url = ctrl.text.trim();
              if (url.isNotEmpty) _player.setSubtitleTrack(SubtitleTrack.uri(url));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _openAudioPicker(List<AudioTrack> audios) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('Audio Language Tracks'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _VodPill(autofocus: true, icon: Icons.auto_awesome, label: 'Auto (Default)', onTap: () { _player.setAudioTrack(AudioTrack.auto()); Navigator.pop(ctx); }),
                ...audios.map((t) {
                  final label = [t.title, t.language].where((s) => s != null && s.isNotEmpty).join(' • ');
                  final active = _activeTrack.audio.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _VodPill(icon: active ? Icons.check_circle : Icons.audiotrack, active: active, label: label.isEmpty ? 'Audio ${t.id}' : label, onTap: () { _player.setAudioTrack(t); Navigator.pop(ctx); }),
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
                _VodPill(autofocus: true, icon: Icons.auto_awesome, label: 'Auto (Best Available)', onTap: () { _player.setVideoTrack(VideoTrack.auto()); Navigator.pop(ctx); }),
                ...videos.map((t) {
                  final res = (t.w != null && t.h != null) ? '${t.w}×${t.h}' : 'Track ${t.id}';
                  final active = _activeTrack.video.id == t.id;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _VodPill(icon: active ? Icons.check_circle : Icons.high_quality, active: active, label: t.title != null && t.title!.isNotEmpty ? '$res (${t.title})' : res, onTap: () { _player.setVideoTrack(t); Navigator.pop(ctx); }),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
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
            return _VodPill(label: m == 0 ? 'Off' : '$m min', active: _sleepMinutesLeft == m, autofocus: m == 0, onTap: () { _setSleepTimer(m); Navigator.pop(ctx); });
          }).toList(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _savePosTimer?.cancel();
    _sleepTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final curMs = _position.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final showNextBanner = _hasNextEpisode && _duration.inSeconds > 60 && (_duration.inSeconds - _position.inSeconds) <= 30;

    return Focus(
      autofocus: !_showOverlay,
      onKeyEvent: (n, e) {
        if (e is KeyDownEvent && e.logicalKey != LogicalKeyboardKey.goBack && e.logicalKey != LogicalKeyboardKey.escape) {
          if (!_showOverlay) {
            _resetTimer();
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
                    style: TextStyle(height: 1.35, fontSize: 24, color: Colors.white, fontWeight: FontWeight.bold, backgroundColor: Color(0xAA000000)),
                  ),
                ),
              ),

              if (_isBuffering)
                const Center(child: CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4)),

              if (_showInfoHud)
                Positioned(
                  top: 76,
                  left: 18,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0xBB000000), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white24)),
                    child: Text(
                      'Res: ${_videoWidth > 0 ? "${_videoWidth}×$_videoHeight" : "Auto"}  •  Decoder: ${_useHwDec ? "HW" : "SW"}  •  Speed: ${_playbackSpeed}x  •  Audio Sync: ${_audioDelayMs}ms',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.cyanAccent),
                    ),
                  ),
                ),

              // Next Episode Auto-Play Banner (Final 30s)
              if (showNextBanner)
                Positioned(
                  right: 24,
                  bottom: 130,
                  child: _VodPill(
                    icon: Icons.skip_next,
                    label: 'Play Next Episode',
                    active: true,
                    onTap: _playNextEpisode,
                  ),
                ),

              if (_showOverlay)
                Positioned(
                  top: 14,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Row(
                      children: [
                        _VodPill(icon: Icons.arrow_back, label: 'Back', autofocus: true, onTap: () => Navigator.pop(context)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
                            child: Text(_currentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        if (_hasNextEpisode) ...[
                          const SizedBox(width: 8),
                          _VodPill(icon: Icons.skip_next, label: 'Next Ep', onTap: _playNextEpisode),
                        ],
                        const SizedBox(width: 8),
                        _VodPill(icon: Icons.tune, label: 'CC & Tools', onTap: _openVodToolsMenu),
                        const SizedBox(width: 8),
                        _VodPill(icon: Icons.visibility_off, label: 'Hide', onTap: () { _hideTimer?.cancel(); setState(() => _showOverlay = false); }),
                      ],
                    ),
                  ),
                ),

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
                              Text(_fmtDuration(_position), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Focus(
                                  onFocusChange: (f) => setState(() => _sliderFocused = f),
                                  onKeyEvent: (node, event) {
                                    if (event is KeyDownEvent || event is KeyRepeatEvent) {
                                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) { _seekRelative(15); return KeyEventResult.handled; }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) { _seekRelative(-15); return KeyEventResult.handled; }
                                      if (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter) { _resetTimer(); _player.playOrPause(); return KeyEventResult.handled; }
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: _sliderFocused ? Colors.white : Colors.transparent, width: 2),
                                    ),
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
                                        onChanged: (v) { _resetTimer(); _player.seek(Duration(milliseconds: v.toInt())); },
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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _VodPill(icon: Icons.fast_rewind, label: '-30s', onTap: () => _seekRelative(-30)),
                              const SizedBox(width: 8),
                              _VodPill(icon: Icons.replay_10, label: '-10s', onTap: () => _seekRelative(-10)),
                              const SizedBox(width: 10),
                              _VodPill(icon: _isPlaying ? Icons.pause : Icons.play_arrow, label: _isPlaying ? 'Pause' : 'Play', active: true, onTap: () { _resetTimer(); _player.playOrPause(); }),
                              const SizedBox(width: 10),
                              _VodPill(icon: Icons.forward_10, label: '+10s', onTap: () => _seekRelative(10)),
                              const SizedBox(width: 8),
                              _VodPill(icon: Icons.fast_forward, label: '+30s', onTap: () => _seekRelative(30)),
                            ],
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

class _SeeAllCard extends StatefulWidget {
  final int count;
  final VoidCallback onTap;

  const _SeeAllCard({required this.count, required this.onTap});

  @override
  State<_SeeAllCard> createState() => _SeeAllCardState();
}

class _SeeAllCardState extends State<_SeeAllCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _focused ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 110),
      child: Material(
        color: const Color(0xFF1F2433),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onFocusChange: (f) => setState(() => _focused = f),
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _focused ? Colors.white : Colors.white24, width: _focused ? 3 : 1.5),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.arrow_forward_rounded, size: 36, color: Color(0xFFE50914)),
                const SizedBox(height: 8),
                const Text('See All', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('${widget.count} titles', style: const TextStyle(fontSize: 12, color: Colors.white60)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterCard extends StatefulWidget {
  final VodItem item;
  final VoidCallback onTap;
  final bool autofocus;

  const _PosterCard({required this.item, required this.onTap, this.autofocus = false});

  @override
  State<_PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<_PosterCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _focused ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 110),
      child: Material(
        color: const Color(0xFF1A1D26),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(10),
          onFocusChange: (f) => setState(() => _focused = f),
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                    child: widget.item.posterUrl.isNotEmpty
                        ? Image.network(widget.item.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.movie, size: 42, color: Colors.white38))
                        : const Icon(Icons.movie, size: 42, color: Colors.white38),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(widget.item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VodPill extends StatefulWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool autofocus;
  final FocusNode? focusNode;

  const _VodPill({this.icon, required this.label, required this.onTap, this.active = false, this.autofocus = false, this.focusNode});

  @override
  State<_VodPill> createState() => _VodPillState();
}

class _VodPillState extends State<_VodPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: widget.active ? const Color(0xFFE50914) : const Color(0xFF232734),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        borderRadius: BorderRadius.circular(20),
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 16, color: Colors.white), const SizedBox(width: 6)],
              Text(widget.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}

const List<VodItem> _curatedFreeMovies = [
  VodItem(id: 'c1', title: 'The Terminator', posterUrl: 'https://image.tmdb.org/t/p/w500/qvktm0BHcnmDpul4Hz01GIazWPr.jpg', synopsis: 'A cyborg assassin is sent back in time to 1984 to kill Sarah Connor.', year: '1984', rating: '8.1', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Sci-Fi'),
  VodItem(id: 'c2', title: 'Inception', posterUrl: 'https://image.tmdb.org/t/p/w500/ljsZTbVsrQSqZgWeep2B1QiDKuh.jpg', synopsis: 'A thief who steals corporate secrets through dream-sharing technology is tasked with planting an idea.', year: '2010', rating: '8.8', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Sci-Fi'),
  VodItem(id: 'c3', title: 'The Fifth Element', posterUrl: 'https://image.tmdb.org/t/p/w500/fPtlCO1yQtnoLHOwKtWz7db6RGU.jpg', synopsis: 'In the 23rd century, a cab driver becomes the central figure in the search for a cosmic weapon.', year: '1997', rating: '7.6', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Sci-Fi'),
  VodItem(id: 'c4', title: 'Interstellar', posterUrl: 'https://image.tmdb.org/t/p/w500/gEU2QniE6E77NI6lCU6MxlNBvIx.jpg', synopsis: 'A team of explorers travel through a wormhole in space in an attempt to ensure humanity\'s survival.', year: '2014', rating: '8.7', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Sci-Fi'),
  VodItem(id: 'c5', title: 'John Wick', posterUrl: 'https://image.tmdb.org/t/p/w500/fZPSd91yGE9fCcCe6OoQr6E3Bev.jpg', synopsis: 'An ex-hitman comes out of retirement to track down the gangsters who took everything from him.', year: '2014', rating: '7.4', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Action'),
  VodItem(id: 'c6', title: 'The Dark Knight', posterUrl: 'https://image.tmdb.org/t/p/w500/qJ2tW6WMUDux911r6m7haRef0WH.jpg', synopsis: 'Batman faces his greatest psychological and physical test when the Joker wreaks havoc on Gotham.', year: '2008', rating: '9.0', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Action'),
  VodItem(id: 'c7', title: 'Gladiator', posterUrl: 'https://image.tmdb.org/t/p/w500/ty8TGRuvJLPUmAR1H1nRIsgwvim.jpg', synopsis: 'A former Roman General sets out to exact vengeance against the corrupt emperor who murdered his family.', year: '2000', rating: '8.5', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Action'),
  VodItem(id: 'c8', title: 'The Shawshank Redemption', posterUrl: 'https://image.tmdb.org/t/p/w500/9cqNxx0GxF0bflZmeSMuL5tnGzr.jpg', synopsis: 'Over the course of several years, two convicts form a friendship, seeking consolation and redemption.', year: '1994', rating: '9.3', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Drama'),
  VodItem(id: 'c9', title: 'Heat', posterUrl: 'https://image.tmdb.org/t/p/w500/umSVjVdbVwtx5ryCA2QXL44Durm.jpg', synopsis: 'A group of high-end professional thieves start to feel the heat from the LAPD after a heist.', year: '1995', rating: '8.3', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Crime'),
  VodItem(id: 'c10', title: 'The Prestige', posterUrl: 'https://image.tmdb.org/t/p/w500/bdN3gXuIZYaJP7ftKK2sU0nPtEA.jpg', synopsis: 'Two stage magicians in 1890s London engage in a bitter battle to create the ultimate illusion.', year: '2006', rating: '8.5', mediaType: 'movie', sourceType: 'deeplink', streamUrl: '', categoryId: 'Drama'),
];

const List<VodItem> _curatedFreeSeries = [
  VodItem(id: 's1', title: 'Hell\'s Kitchen', posterUrl: 'https://image.tmdb.org/t/p/w500/1a1T7y9N0fJ1kS3Z8lK7p9G3p5H.jpg', synopsis: 'Aspiring chefs compete in intense culinary challenges hosted by Gordon Ramsay.', year: '2005', rating: '7.1', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Crime'),
  VodItem(id: 's2', title: 'Unsolved Mysteries', posterUrl: 'https://image.tmdb.org/t/p/w500/2t3gK5lH3vB9n7xP1rQ8kL9vN4T.jpg', synopsis: 'Real cases of perplexing disappearances, shocking murders, and paranormal encounters.', year: '1987', rating: '8.2', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Crime'),
  VodItem(id: 's3', title: 'Forensic Files', posterUrl: 'https://image.tmdb.org/t/p/w500/k9N8mP2jV5rL7tQ1wX3bY6cZ8nM.jpg', synopsis: 'How forensic science is used to solve violent crimes and mysterious accidents.', year: '1996', rating: '8.8', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Crime'),
  VodItem(id: 's4', title: 'Sherlock', posterUrl: 'https://image.tmdb.org/t/p/w500/7WTsnHkbA0FaG6R9twfFde0I9hl.jpg', synopsis: 'A modern update finds the famous sleuth and his doctor partner solving crime in 21st-century London.', year: '2010', rating: '9.1', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Crime'),
  VodItem(id: 's5', title: 'Breaking Bad', posterUrl: 'https://image.tmdb.org/t/p/w500/ztkUQFLlC19CCMYHW9o1zWhJRNq.jpg', synopsis: 'A chemistry teacher diagnosed with cancer turns to manufacturing meth to secure his family\'s future.', year: '2008', rating: '9.5', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Drama'),
  VodItem(id: 's6', title: 'Doctor Who', posterUrl: 'https://image.tmdb.org/t/p/w500/4edFyasCrkH4MKs6H4mHqlrxA6b.jpg', synopsis: 'The adventures of a Time Lord exploring the universe in a time-traveling space ship.', year: '2005', rating: '8.6', mediaType: 'series', sourceType: 'deeplink', streamUrl: '', categoryId: 'Sci-Fi'),
];
