import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const String kVodHistoryKey = 'zivo_vod_history_v1';
const String kVodProgressPrefix = 'zivo_vod_pos_';
const String kTmdbApiKeyPref = 'zivo_tmdb_api_key';
const String kXtreamVodServerPref = 'zivo_xtream_vod_server';
const String kXtreamVodUserPref = 'zivo_xtream_vod_user';
const String kXtreamVodPassPref = 'zivo_xtream_vod_pass';

class VodItem {
  final String id;
  final String title;
  final String posterUrl;
  final String synopsis;
  final String year;
  final String rating;
  final String mediaType;
  final String sourceType;
  final String streamUrl;

  const VodItem({
    required this.id,
    required this.title,
    required this.posterUrl,
    required this.synopsis,
    required this.year,
    required this.rating,
    required this.mediaType,
    required this.sourceType,
    required this.streamUrl,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'posterUrl': posterUrl,
        'synopsis': synopsis,
        'year': year,
        'rating': rating,
        'mediaType': mediaType,
        'sourceType': sourceType,
        'streamUrl': streamUrl,
      };

  factory VodItem.fromJson(Map<String, dynamic> j) => VodItem(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? 'Untitled',
        posterUrl: j['posterUrl'] as String? ?? '',
        synopsis: j['synopsis'] as String? ?? '',
        year: j['year'] as String? ?? '',
        rating: j['rating'] as String? ?? '',
        mediaType: j['mediaType'] as String? ?? 'movie',
        sourceType: j['sourceType'] as String? ?? 'archive',
        streamUrl: j['streamUrl'] as String? ?? '',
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

  bool _isLoading = true;
  String? _errorMsg;
  List<VodItem> _items = [];
  List<VodItem> _watchHistory = [];

  String _tmdbKey = '';
  String _xtreamServer = '';
  String _xtreamUser = '';
  String _xtreamPass = '';

  @override
  void initState() {
    super.initState();
    _contentType = widget.initialContentType;
    _loadPrefsAndFetch();
  }

  Future<void> _loadPrefsAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    final rawHist = prefs.getString(kVodHistoryKey);
    List<VodItem> hist = [];
    if (rawHist != null && rawHist.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHist) as List<dynamic>;
        hist = decoded.map((e) => VodItem.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _watchHistory = hist;
      _tmdbKey = prefs.getString(kTmdbApiKeyPref) ?? '';
      _xtreamServer = prefs.getString(kXtreamVodServerPref) ?? '';
      _xtreamUser = prefs.getString(kXtreamVodUserPref) ?? '';
      _xtreamPass = prefs.getString(kXtreamVodPassPref) ?? '';
    });

    await _fetchActiveSource();
  }

  Future<void> _addToHistory(VodItem item) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _watchHistory.removeWhere((x) => x.id == item.id && x.sourceType == item.sourceType);
      _watchHistory.insert(0, item);
      if (_watchHistory.length > 20) _watchHistory = _watchHistory.sublist(0, 20);
    });
    await prefs.setString(kVodHistoryKey, jsonEncode(_watchHistory.map((e) => e.toJson()).toList()));
  }

  Future<void> _fetchActiveSource() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
      _items = [];
    });

    try {
      if (_activeSource == 'archive') {
        await _fetchArchiveMovies();
      } else if (_activeSource == 'deeplink') {
        await _fetchDeepLinkCatalog();
      } else if (_activeSource == 'xtream') {
        await _fetchXtreamVod();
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

  Future<void> _fetchArchiveMovies() async {
    final collection = _contentType == 'movie' ? 'feature_films' : 'classic_tv';
    final uri = Uri.parse(
      'https://archive.org/advancedsearch.php'
      '?q=mediatype:movies+AND+collection:($collection)+AND+format:MPEG4'
      '&fl[]=identifier,title,description,year,downloads'
      '&sort[]=downloads+desc&rows=48&page=1&output=json',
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
          title: title,
          posterUrl: 'https://archive.org/services/img/$id',
          synopsis: desc.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
          year: year,
          rating: 'FREE',
          mediaType: _contentType,
          sourceType: 'archive',
          streamUrl: id,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _items = loaded;
      _isLoading = false;
    });
  }

  Future<void> _fetchDeepLinkCatalog() async {
    if (_tmdbKey.isEmpty) {
      setState(() {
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
        title: (r['title'] ?? r['name'] ?? 'Untitled').toString(),
        posterUrl: poster,
        synopsis: (r['overview'] ?? '').toString(),
        year: year,
        rating: vote.isNotEmpty ? '★ $vote' : 'TRENDING',
        mediaType: _contentType,
        sourceType: 'deeplink',
        streamUrl: '',
      );
    }).toList();

    if (!mounted) return;
    setState(() {
      _items = loaded;
      _isLoading = false;
    });
  }

  Future<void> _fetchXtreamVod() async {
    if (_xtreamServer.isEmpty || _xtreamUser.isEmpty || _xtreamPass.isEmpty) {
      setState(() {
        _items = [];
        _isLoading = false;
      });
      return;
    }

    final action = _contentType == 'movie' ? 'get_vod_streams' : 'get_series';
    final cleanServer = _xtreamServer.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$cleanServer/player_api.php?username=${Uri.encodeComponent(_xtreamUser)}'
      '&password=${Uri.encodeComponent(_xtreamPass)}&action=$action',
    );

    final res = await http.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) throw Exception('Xtream HTTP ${res.statusCode}');

    final list = jsonDecode(res.body) as List<dynamic>;
    final loaded = <VodItem>[];

    for (final raw in list.take(200)) {
      final map = raw as Map<String, dynamic>;
      if (_contentType == 'movie') {
        final streamId = (map['stream_id'] ?? '').toString();
        final ext = (map['container_extension'] ?? 'mp4').toString();
        loaded.add(
          VodItem(
            id: 'xt_m_$streamId',
            title: (map['name'] ?? 'Movie').toString(),
            posterUrl: (map['stream_icon'] ?? '').toString(),
            synopsis: 'Tap Play to stream directly from your Xtream Codes server.',
            year: '',
            rating: (map['rating'] ?? '').toString(),
            mediaType: 'movie',
            sourceType: 'xtream',
            streamUrl: '$cleanServer/movie/$_xtreamUser/$_xtreamPass/$streamId.$ext',
          ),
        );
      } else {
        final seriesId = (map['series_id'] ?? '').toString();
        loaded.add(
          VodItem(
            id: seriesId,
            title: (map['name'] ?? 'Series').toString(),
            posterUrl: (map['cover'] ?? '').toString(),
            synopsis: (map['plot'] ?? 'Select to browse seasons and episodes.').toString(),
            year: (map['releaseDate'] ?? '').toString(),
            rating: (map['rating'] ?? '').toString(),
            mediaType: 'series',
            sourceType: 'xtream',
            streamUrl: seriesId,
          ),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _items = loaded;
      _isLoading = false;
    });
  }

  Widget _vodInputField({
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
          fillColor: const Color(0xFF222A3A),
          focusedBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: Color(0xFF29B6F6), width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  void _openVodSetupDialog() {
    final tmdbCtrl = TextEditingController(text: _tmdbKey);
    final srvCtrl = TextEditingController(text: _xtreamServer);
    final userCtrl = TextEditingController(text: _xtreamUser);
    final passCtrl = TextEditingController(text: _xtreamPass);

    final fTmdb = FocusNode();
    final fSrv = FocusNode();
    final fUser = FocusNode();
    final fPass = FocusNode();
    final fSave = FocusNode();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF171C28),
        title: const Text('VOD Sources Setup'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Free Streaming Hub (Optional TMDB API Key)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
                const SizedBox(height: 6),
                _vodInputField(controller: tmdbCtrl, label: 'TMDB v3 API Key (Optional)', focusNode: fTmdb, nextFocus: fSrv, autofocus: true),
                const SizedBox(height: 16),
                const Text('Xtream Codes VOD Login (Movies & Series)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFE50914))),
                const SizedBox(height: 6),
                _vodInputField(controller: srvCtrl, label: 'Server URL (http://host:8080)', focusNode: fSrv, prevFocus: fTmdb, nextFocus: fUser),
                const SizedBox(height: 8),
                _vodInputField(controller: userCtrl, label: 'Username', focusNode: fUser, prevFocus: fSrv, nextFocus: fPass),
                const SizedBox(height: 8),
                _vodInputField(controller: passCtrl, label: 'Password', focusNode: fPass, prevFocus: fUser, nextFocus: fSave, obscureText: true),
              ],
            ),
          ),
        ),
        actions: [
          _VodPill(label: 'Cancel', onTap: () => Navigator.pop(ctx)),
          const SizedBox(width: 8),
          _VodPill(
            label: 'Save & Reload',
            active: true,
            focusNode: fSave,
            onTap: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(kTmdbApiKeyPref, tmdbCtrl.text.trim());
              await prefs.setString(kXtreamVodServerPref, srvCtrl.text.trim());
              await prefs.setString(kXtreamVodUserPref, userCtrl.text.trim());
              await prefs.setString(kXtreamVodPassPref, passCtrl.text.trim());
              if (mounted) {
                setState(() {
                  _tmdbKey = tmdbCtrl.text.trim();
                  _xtreamServer = srvCtrl.text.trim();
                  _xtreamUser = userCtrl.text.trim();
                  _xtreamPass = passCtrl.text.trim();
                });
              }
              if (ctx.mounted) Navigator.pop(ctx);
              await _fetchActiveSource();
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

  void _openDetails(VodItem item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodDetailsScreen(
          item: item,
          useHardwareDecoding: widget.useHardwareDecoding,
          xtreamServer: _xtreamServer,
          xtreamUser: _xtreamUser,
          xtreamPass: _xtreamPass,
          onPlayed: () => _addToHistory(item),
        ),
      ),
    );
  }

  List<Widget> _buildHorizontalRow(String title, List<VodItem> list, {bool autofocusFirst = false}) {
    if (list.isEmpty) return [];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
        sliver: SliverToBoxAdapter(
          child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 200,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => SizedBox(
              width: 128,
              child: _PosterCard(
                item: list[i],
                autofocus: autofocusFirst && i == 0,
                onTap: () => _openDetails(list[i]),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchQuery.toLowerCase();
    final filtered = q.isEmpty ? _items : _items.where((i) => i.title.toLowerCase().contains(q)).toList();

    final trendingList = filtered.take(15).toList();
    final topImdbList = [...filtered]
      ..sort((a, b) {
        final ra = double.tryParse(a.rating.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
        final rb = double.tryParse(b.rating.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
        return rb.compareTo(ra);
      });
    final recentlyAddedList = [...filtered]..sort((a, b) => b.year.compareTo(a.year));

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Row(
                children: [
                  _VodPill(icon: Icons.arrow_back, label: 'Live TV', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 14),
                  Text(_contentType == 'movie' ? 'ZIVO MOVIES' : 'ZIVO SERIES', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                  const SizedBox(width: 18),
                  _VodPill(label: 'Free Classics', active: _activeSource == 'archive', onTap: () { setState(() => _activeSource = 'archive'); _fetchActiveSource(); }),
                  const SizedBox(width: 8),
                  _VodPill(label: 'Tubi / Pluto / Plex Hub', active: _activeSource == 'deeplink', onTap: () { setState(() => _activeSource = 'deeplink'); _fetchActiveSource(); }),
                  const SizedBox(width: 8),
                  _VodPill(label: 'Xtream VOD', active: _activeSource == 'xtream', onTap: () { setState(() => _activeSource = 'xtream'); _fetchActiveSource(); }),
                  const Spacer(),
                  _VodPill(icon: Icons.search, label: _searchQuery.isEmpty ? 'Search' : _searchQuery, onTap: _openSearchDialog),
                  const SizedBox(width: 8),
                  _VodPill(icon: Icons.tune, label: 'Setup', onTap: _openVodSetupDialog),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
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

            Expanded(
              child: CustomScrollView(
                slivers: [
                  if (_watchHistory.isNotEmpty && _searchQuery.isEmpty)
                    ..._buildHorizontalRow('Continue Watching', _watchHistory),

                  if (_isLoading)
                    const SliverFillRemaining(child: Center(child: CircularProgressIndicator(color: Color(0xFFE50914))))
                  else if (_errorMsg != null)
                    SliverFillRemaining(child: Center(child: Text(_errorMsg!, style: const TextStyle(color: Colors.redAccent))))
                  else if (filtered.isEmpty && _activeSource == 'xtream')
                    SliverFillRemaining(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('No Xtream Codes VOD login configured yet.', style: TextStyle(fontSize: 16, color: Colors.white70)),
                            const SizedBox(height: 12),
                            _VodPill(icon: Icons.vpn_key, label: 'Configure Xtream Login', active: true, onTap: _openVodSetupDialog),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    ..._buildHorizontalRow('Trending', trendingList, autofocusFirst: true),
                    ..._buildHorizontalRow('Top IMDB', topImdbList.take(15).toList()),
                    ..._buildHorizontalRow('Recently Added', recentlyAddedList.take(15).toList()),
                    const SliverPadding(
                      padding: EdgeInsets.fromLTRB(18, 14, 18, 8),
                      sliver: SliverToBoxAdapter(child: Text('Others', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white))),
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
                          (context, index) => _PosterCard(item: filtered[index], onTap: () => _openDetails(filtered[index])),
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

class _VodDetailsScreen extends StatefulWidget {
  final VodItem item;
  final bool useHardwareDecoding;
  final String xtreamServer;
  final String xtreamUser;
  final String xtreamPass;
  final VoidCallback onPlayed;

  const _VodDetailsScreen({
    required this.item,
    required this.useHardwareDecoding,
    required this.xtreamServer,
    required this.xtreamUser,
    required this.xtreamPass,
    required this.onPlayed,
  });

  @override
  State<_VodDetailsScreen> createState() => _VodDetailsScreenState();
}

class _VodDetailsScreenState extends State<_VodDetailsScreen> {
  bool _resolving = false;
  String? _statusMsg;
  List _episodes = [];

  @override
  void initState() {
    super.initState();
    if (widget.item.sourceType == 'xtream' && widget.item.mediaType == 'series') {
      _loadXtreamEpisodes();
    }
  }

  Future<void> _loadXtreamEpisodes() async {
    setState(() => _resolving = true);
    try {
      final cleanServer = widget.xtreamServer.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$cleanServer/player_api.php?username=${Uri.encodeComponent(widget.xtreamUser)}'
        '&password=${Uri.encodeComponent(widget.xtreamPass)}&action=get_series_info&series_id=${widget.item.id}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final epsMap = data['episodes'] as Map<String, dynamic>? ?? {};
        final parsed = [];
        epsMap.forEach((season, epList) {
          for (final ep in (epList as List<dynamic>)) {
            final id = (ep['id'] ?? '').toString();
            final ext = (ep['container_extension'] ?? 'mp4').toString();
            final title = (ep['title'] ?? 'Episode ${ep['episode_num']}').toString();
            parsed.add({
              'id': 'ep_$id',
              'title': 'S$season • $title',
              'url': '$cleanServer/series/${widget.xtreamUser}/${widget.xtreamPass}/$id.$ext',
            });
          }
        });
        if (mounted) setState(() => _episodes = parsed);
      }
    } catch (_) {}
    if (mounted) setState(() => _resolving = false);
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

  void _launchPlayer(String itemId, String title, String url) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _VodPlayerScreen(
          itemId: itemId,
          title: title,
          url: url,
          useHardwareDecoding: widget.useHardwareDecoding,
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
    return Scaffold(
      backgroundColor: const Color(0xFF0E1016),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 240,
                  height: 360,
                  child: item.posterUrl.isNotEmpty
                      ? Image.network(item.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1F222D), child: const Icon(Icons.movie, size: 64)))
                      : Container(color: const Color(0xFF1F222D), child: const Icon(Icons.movie, size: 64)),
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _VodPill(icon: Icons.arrow_back, label: 'Back', onTap: () => Navigator.pop(context)),
                    const SizedBox(height: 16),
                    Text(item.title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (item.year.isNotEmpty) Text(item.year, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                        if (item.year.isNotEmpty && item.rating.isNotEmpty) const Text('  •  ', style: TextStyle(color: Colors.white38)),
                        if (item.rating.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                            child: Text(item.rating, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(item.synopsis.isEmpty ? 'No synopsis available.' : item.synopsis, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: Colors.white70, height: 1.45)),
                    const SizedBox(height: 20),

                    if (item.sourceType == 'deeplink')
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _VodPill(icon: Icons.play_arrow, label: 'Watch Free on Tubi', active: true, autofocus: true, onTap: () => _openExternalApp('tubi')),
                          _VodPill(icon: Icons.live_tv, label: 'Watch on Pluto TV', onTap: () => _openExternalApp('pluto')),
                          _VodPill(icon: Icons.video_library, label: 'Watch on Plex', onTap: () => _openExternalApp('plex')),
                        ],
                      )
                    else if (item.mediaType == 'movie' || item.sourceType == 'archive')
                      _VodPill(
                        icon: Icons.play_arrow,
                        label: _resolving ? 'Loading Stream...' : 'Play / Resume in ZIVO',
                        active: true,
                        autofocus: true,
                        onTap: _resolving ? () {} : _playDirect,
                      ),

                    if (_statusMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(_statusMsg!, style: const TextStyle(color: Colors.amberAccent, fontSize: 13)),
                    ],

                    if (_episodes.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Text('Episodes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.separated(
                          itemCount: _episodes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (context, i) {
                            final ep = _episodes[i];
                            return _VodPill(
                              icon: Icons.play_circle_outline,
                              label: (ep['title'] ?? 'Episode').toString(),
                              autofocus: i == 0,
                              onTap: () {
                                widget.onPlayed();
                                _launchPlayer((ep['id'] ?? i).toString(), '${item.title} — ${ep['title']}', ep['url'].toString());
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
    );
  }
}

// Built-in VOD Player with Auto-Resume Timestamp Saving
class _VodPlayerScreen extends StatefulWidget {
  final String itemId;
  final String title;
  final String url;
  final bool useHardwareDecoding;

  const _VodPlayerScreen({
    required this.itemId,
    required this.title,
    required this.url,
    required this.useHardwareDecoding,
  });

  @override
  State<_VodPlayerScreen> createState() => _VodPlayerScreenState();
}

class _VodPlayerScreenState extends State<_VodPlayerScreen> {
  late final Player _player;
  late final VideoController _controller;
  bool _isPlaying = true;
  bool _showOverlay = true;
  Timer? _hideTimer;
  Timer? _savePosTimer;
  bool _didResume = false;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player, configuration: VideoControllerConfiguration(enableHardwareAcceleration: widget.useHardwareDecoding));
    _startWithResume();
    _resetTimer();
  }

  Future<void> _startWithResume() async {
    final prefs = await SharedPreferences.getInstance();
    final savedSec = prefs.getInt('$kVodProgressPrefix${widget.itemId}') ?? 0;

    await _player.open(Media(widget.url));

    if (savedSec > 10) {
      _player.stream.duration.listen((dur) {
        if (!_didResume && dur.inSeconds > savedSec + 5) {
          _didResume = true;
          _player.seek(Duration(seconds: savedSec));
        }
      });
    }

    _savePosTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      final pos = _player.state.position.inSeconds;
      if (pos > 5) {
        await prefs.setInt('$kVodProgressPrefix${widget.itemId}', pos);
      }
    });
  }

  void _resetTimer() {
    if (!_showOverlay && mounted) setState(() => _showOverlay = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _savePosTimer?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: !_showOverlay,
      onKeyEvent: (n, e) {
        if (e is KeyDownEvent && e.logicalKey != LogicalKeyboardKey.goBack && e.logicalKey != LogicalKeyboardKey.escape) {
          _resetTimer();
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: _resetTimer,
          child: Stack(
            children: [
              Positioned.fill(child: Video(controller: _controller, controls: NoVideoControls)),
              if (_showOverlay)
                Positioned(
                  top: 16,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Row(
                      children: [
                        _VodPill(icon: Icons.arrow_back, label: 'Back', autofocus: true, onTap: () => Navigator.pop(context)),
                        const SizedBox(width: 12),
                        Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                        _VodPill(icon: Icons.replay_10, label: '-10s', onTap: () { _resetTimer(); _player.seek(_player.state.position - const Duration(seconds: 10)); }),
                        const SizedBox(width: 8),
                        _VodPill(
                          icon: _isPlaying ? Icons.pause : Icons.play_arrow,
                          label: _isPlaying ? 'Pause' : 'Play',
                          active: true,
                          onTap: () {
                            _resetTimer();
                            _player.playOrPause();
                            setState(() => _isPlaying = !_isPlaying);
                          },
                        ),
                        const SizedBox(width: 8),
                        _VodPill(icon: Icons.forward_10, label: '+10s', onTap: () { _resetTimer(); _player.seek(_player.state.position + const Duration(seconds: 10)); }),
                      ],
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

  const _VodPill({
    this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.autofocus = false,
    this.focusNode,
  });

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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 17, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Text(widget.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}

const List<VodItem> _curatedFreeMovies = [
  VodItem(id: 'c1', title: 'The Terminator', posterUrl: '', synopsis: 'A cyborg assassin is sent back in time to 1984 to kill Sarah Connor.', year: '1984', rating: '8.1', mediaType: 'movie', sourceType: 'deeplink', streamUrl: ''),
  VodItem(id: 'c2', title: 'Inception', posterUrl: '', synopsis: 'A thief who steals corporate secrets through dream-sharing technology.', year: '2010', rating: '8.8', mediaType: 'movie', sourceType: 'deeplink', streamUrl: ''),
  VodItem(id: 'c3', title: 'The Fifth Element', posterUrl: '', synopsis: 'A cab driver unwittingly becomes the central figure in the search for a legendary cosmic weapon.', year: '1997', rating: '7.6', mediaType: 'movie', sourceType: 'deeplink', streamUrl: ''),
  VodItem(id: 'c4', title: 'Interstellar', posterUrl: '', synopsis: 'A team of explorers travel through a wormhole in space in an attempt to ensure humanity\'s survival.', year: '2014', rating: '8.7', mediaType: 'movie', sourceType: 'deeplink', streamUrl: ''),
];

const List<VodItem> _curatedFreeSeries = [
  VodItem(id: 's1', title: 'Hell\'s Kitchen', posterUrl: '', synopsis: 'Aspiring chefs compete in intense culinary challenges hosted by Gordon Ramsay.', year: '2005', rating: '7.1', mediaType: 'series', sourceType: 'deeplink', streamUrl: ''),
  VodItem(id: 's2', title: 'Unsolved Mysteries', posterUrl: '', synopsis: 'Real cases of perplexing disappearances, shocking murders, and paranormal encounters.', year: '1987', rating: '8.2', mediaType: 'series', sourceType: 'deeplink', streamUrl: ''),
  VodItem(id: 's3', title: 'Forensic Files', posterUrl: '', synopsis: 'How forensic science is used to solve violent crimes and mysterious accidents.', year: '1996', rating: '8.8', mediaType: 'series', sourceType: 'deeplink', streamUrl: ''),
];
