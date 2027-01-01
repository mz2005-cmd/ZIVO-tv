import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'zivo_prefs.dart';
import 'vod_screen.dart';
import 'plex_service.dart';

class ZivoHomeScreen extends StatefulWidget {
  final bool useHardwareDecoding;
  final void Function(WatchedChannelStat channel) onPlayLiveChannel;
  final VoidCallback onOpenLiveTv;
  final VoidCallback onOpenMovies;
  final VoidCallback onOpenSeries;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;
  final Future<void> Function()? onExitApp;

  const ZivoHomeScreen({
    super.key,
    required this.useHardwareDecoding,
    required this.onPlayLiveChannel,
    required this.onOpenLiveTv,
    required this.onOpenMovies,
    required this.onOpenSeries,
    required this.onOpenSearch,
    required this.onOpenSettings,
    this.onExitApp,
  });

  @override
  State<ZivoHomeScreen> createState() => _ZivoHomeScreenState();
}

class _ZivoHomeScreenState extends State<ZivoHomeScreen> {
  bool _isLoading = true;
  bool _exitDialogOpen = false;
  List<HomeSectionConfig> _sections = [];
  List<WatchProgressItem> _continueMovies = [];
  List<WatchProgressItem> _continueSeries = [];
  List<WatchedChannelStat> _topChannels = [];
  List<VodItem> _trendingVod = [];
  List<VodItem> _recentVod = [];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _confirmExitApp() async {
    if (_exitDialogOpen || !mounted) return;
    _exitDialogOpen = true;

    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Exit ZIVO?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text(
          'This will stop active streams and completely close ZIVO to free memory.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            autofocus: true,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE50914),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Exit App', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    _exitDialogOpen = false;
    if (shouldExit == true) {
      if (widget.onExitApp != null) {
        await widget.onExitApp!();
      } else {
        exit(0);
      }
    }
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    final sections = await ZivoPrefs.getHomeSections();
    final contMovies = await ZivoPrefs.getContinueWatching(type: 'movie');
    final contSeries = await ZivoPrefs.getContinueWatching(type: 'series');
    final topCh = await ZivoPrefs.getTopChannels(limit: 10);

    final vodItems = await _fetchVodHighlights();
    final recent = List<VodItem>.from(vodItems)
      ..sort((a, b) => b.addedTimestamp.compareTo(a.addedTimestamp));

    if (mounted) {
      setState(() {
        _sections = sections;
        _continueMovies = contMovies;
        _continueSeries = contSeries;
        _topChannels = topCh;
        _trendingVod = vodItems.take(15).toList();
        _recentVod = recent.take(15).toList();
        _isLoading = false;
      });
    }
  }

  Future<List<VodItem>> _fetchVodHighlights() async {
    // 1. Plex Media Server (if signed in)
    try {
      if (await PlexService.isConfigured()) {
        final plexMovies = await PlexService.fetchLibraryItems(type: 'movie', limit: 40);
        if (plexMovies.isNotEmpty) {
          return plexMovies
              .map((m) => VodItem(
                    id: 'plex_movie_${m.ratingKey}',
                    rawId: m.ratingKey,
                    title: m.title,
                    posterUrl: m.posterUrl,
                    synopsis: m.synopsis,
                    year: m.year,
                    rating: m.rating,
                    mediaType: 'movie',
                    sourceType: 'plex',
                    streamUrl: m.streamUrl,
                    addedTimestamp: m.addedAt,
                  ))
              .toList();
        }
      }
    } catch (_) {}

    // 2. Xtream Codes VOD (if configured)
    final prefs = await SharedPreferences.getInstance();
    final server = (prefs.getString(kXtreamVodServerPref) ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    final user = (prefs.getString(kXtreamVodUserPref) ?? '').trim();
    final pass = (prefs.getString(kXtreamVodPassPref) ?? '').trim();
    final ua = (prefs.getString(kVodUserAgentPref) ?? 'IPTVSmartersPlayer').trim();

    if (server.isNotEmpty && user.isNotEmpty && pass.isNotEmpty) {
      try {
        final uri = Uri.parse('$server/player_api.php?username=$user&password=$pass&action=get_vod_streams');
        final resp = await http.get(uri, headers: {'User-Agent': ua}).timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is List) {
            final list = <VodItem>[];
            for (final raw in decoded.take(40)) {
              if (raw is! Map) continue;
              final rawId = (raw['stream_id'] ?? '').toString();
              if (rawId.isEmpty) continue;
              final ext = (raw['container_extension'] ?? 'mp4').toString();
              list.add(VodItem(
                id: 'xt_movie_$rawId',
                rawId: rawId,
                title: (raw['name'] ?? 'Untitled').toString().trim(),
                posterUrl: (raw['stream_icon'] ?? '').toString(),
                synopsis: (raw['plot'] ?? '').toString(),
                year: (raw['year'] ?? '').toString(),
                rating: (raw['rating'] ?? '').toString(),
                mediaType: 'movie',
                sourceType: 'xtream',
                streamUrl: '$server/movie/$user/$pass/$rawId.$ext',
                addedTimestamp: int.tryParse((raw['added'] ?? '0').toString()) ?? 0,
              ));
            }
            if (list.isNotEmpty) return list;
          }
        }
      } catch (_) {}
    }

    return [];
  }

  Future<void> _resumeItem(WatchProgressItem item) async {
    if (item.streamUrl.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoVodPlayerScreen(
          itemId: item.id,
          mediaType: item.type,
          posterUrl: item.poster,
          title: item.title,
          streamUrl: item.streamUrl,
          useHardwareDecoding: widget.useHardwareDecoding,
          startPositionSec: item.positionSec,
        ),
      ),
    );
    _loadDashboard();
  }

  Future<void> _playVodItem(VodItem item) async {
    if (item.streamUrl.isEmpty) {
      widget.onOpenMovies();
      return;
    }
    final saved = await ZivoPrefs.getWatchProgress(item.id);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZivoVodPlayerScreen(
          itemId: item.id,
          mediaType: item.mediaType,
          posterUrl: item.posterUrl,
          title: item.title,
          streamUrl: item.streamUrl,
          useHardwareDecoding: widget.useHardwareDecoding,
          startPositionSec: saved?.positionSec ?? 0,
        ),
      ),
    );
    _loadDashboard();
  }

  Future<void> _openCustomizeDialog() async {
    final working = List<HomeSectionConfig>.from(_sections);
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: const Color(0xFF151C2C),
          title: const Text('Customize Home Sections', style: TextStyle(color: Colors.white)),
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
                        activeColor: const Color(0xFFE50914),
                        onChanged: (v) {
                          setDlg(() {
                            working[idx] = sec.copyWith(enabled: v);
                          });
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
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE50914),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await ZivoPrefs.saveHomeSections(working);
                if (mounted) setState(() => _sections = working);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save Layout'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(HomeSectionConfig sec) {
    switch (sec.id) {
      case 'continue_movies':
        if (_continueMovies.isEmpty) return const SizedBox.shrink();
        return _HomeRowShell(
          title: sec.title,
          height: 215,
          itemCount: _continueMovies.length,
          itemBuilder: (_, i) => _ContinueCard(
            item: _continueMovies[i],
            onTap: () => _resumeItem(_continueMovies[i]),
          ),
        );
      case 'continue_series':
        if (_continueSeries.isEmpty) return const SizedBox.shrink();
        return _HomeRowShell(
          title: sec.title,
          height: 215,
          itemCount: _continueSeries.length,
          itemBuilder: (_, i) => _ContinueCard(
            item: _continueSeries[i],
            onTap: () => _resumeItem(_continueSeries[i]),
          ),
        );
      case 'top_channels':
        if (_topChannels.isEmpty) return const SizedBox.shrink();
        return _HomeRowShell(
          title: sec.title,
          height: 130,
          itemCount: _topChannels.length,
          itemBuilder: (_, i) => _TopChannelCard(
            rank: i + 1,
            channel: _topChannels[i],
            onTap: () => widget.onPlayLiveChannel(_topChannels[i]),
          ),
        );
      case 'trending_vod':
        if (_trendingVod.isEmpty) return const SizedBox.shrink();
        return _HomeRowShell(
          title: sec.title,
          height: 230,
          onSeeAll: widget.onOpenMovies,
          itemCount: _trendingVod.length,
          itemBuilder: (_, i) => _HomeVodCard(
            item: _trendingVod[i],
            onTap: () => _playVodItem(_trendingVod[i]),
          ),
        );
      case 'recent_vod':
        if (_recentVod.isEmpty) return const SizedBox.shrink();
        return _HomeRowShell(
          title: sec.title,
          height: 230,
          onSeeAll: widget.onOpenMovies,
          itemCount: _recentVod.length,
          itemBuilder: (_, i) => _HomeVodCard(
            item: _recentVod[i],
            onTap: () => _playVodItem(_recentVod[i]),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabledSections = _sections.where((s) => s.enabled).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmExitApp();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B101D),
        body: SafeArea(
          child: Column(
            children: [
              // Top Navigation & Quick Actions
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                color: const Color(0xFF0E1525),
                child: Row(
                  children: [
                    const Text(
                      'ZIVO',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                        color: Color(0xFFE50914),
                      ),
                    ),
                    const SizedBox(width: 24),
                    _HomePill(autofocus: true, icon: Icons.live_tv, label: 'Live TV', onTap: widget.onOpenLiveTv),
                    const SizedBox(width: 10),
                    _HomePill(icon: Icons.movie, label: 'Movies', onTap: widget.onOpenMovies),
                    const SizedBox(width: 10),
                    _HomePill(icon: Icons.tv, label: 'TV Shows', onTap: widget.onOpenSeries),
                    const SizedBox(width: 10),
                    _HomePill(icon: Icons.search, label: 'Search', onTap: widget.onOpenSearch),
                    const Spacer(),
                    _HomePill(icon: Icons.tune, label: 'Customize Home', onTap: _openCustomizeDialog),
                    const SizedBox(width: 10),
                    _HomePill(icon: Icons.settings, label: 'Settings', onTap: widget.onOpenSettings),
                  ],
                ),
              ),

              // Dashboard Rows
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFFE50914)))
                    : ListView(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        children: [
                          ...enabledSections.map(_buildSection),
                          if (_continueMovies.isEmpty &&
                              _continueSeries.isEmpty &&
                              _topChannels.isEmpty &&
                              _trendingVod.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(40),
                              child: Center(
                                child: Text(
                                  'Start watching Live TV, or sign in to Plex / Xtream Codes in Settings to populate your Movies & TV Shows.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white60, fontSize: 16),
                                ),
                              ),
                            ),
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

class _HomeRowShell extends StatelessWidget {
  final String title;
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final VoidCallback? onSeeAll;

  const _HomeRowShell({
    required this.title,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                if (onSeeAll != null)
                  _HomePill(label: 'See All', onTap: onSeeAll!),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: itemCount,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: itemBuilder,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContinueCard extends StatefulWidget {
  final WatchProgressItem item;
  final VoidCallback onTap;

  const _ContinueCard({required this.item, required this.onTap});

  @override
  State<_ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<_ContinueCard> {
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
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: 240,
            decoration: BoxDecoration(
              color: const Color(0xFF151C2C),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused ? Colors.white : Colors.white12,
                width: _focused ? 2.5 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.item.poster.isNotEmpty
                            ? Image.network(
                                widget.item.poster,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(Icons.play_circle, size: 42, color: Colors.white30),
                              )
                            : const Icon(Icons.play_circle, size: 42, color: Colors.white30),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xCC000000),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              ZivoPrefs.formatTimestamp(widget.item.positionSec),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  LinearProgressIndicator(
                    value: widget.item.progressRatio,
                    minHeight: 4,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFE50914)),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      widget.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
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

class _TopChannelCard extends StatefulWidget {
  final int rank;
  final WatchedChannelStat channel;
  final VoidCallback onTap;

  const _TopChannelCard({
    required this.rank,
    required this.channel,
    required this.onTap,
  });

  @override
  State<_TopChannelCard> createState() => _TopChannelCardState();
}

class _TopChannelCardState extends State<_TopChannelCard> {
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
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: 210,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF151C2C),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused ? Colors.white : Colors.white12,
                width: _focused ? 2.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Text(
                  '#${widget.rank}',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFE50914),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.channel.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.channel.count} plays',
                        style: const TextStyle(fontSize: 11, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeVodCard extends StatefulWidget {
  final VodItem item;
  final VoidCallback onTap;

  const _HomeVodCard({required this.item, required this.onTap});

  @override
  State<_HomeVodCard> createState() => _HomeVodCardState();
}

class _HomeVodCardState extends State<_HomeVodCard> {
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
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: 150,
            decoration: BoxDecoration(
              color: const Color(0xFF151C2C),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused ? Colors.white : Colors.white12,
                width: _focused ? 2.5 : 1,
              ),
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
                            errorBuilder: (_, __, ___) => const Icon(Icons.movie, size: 36, color: Colors.white30),
                          )
                        : const Icon(Icons.movie, size: 36, color: Colors.white30),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      widget.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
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

class _HomePill extends StatefulWidget {
  final IconData? icon;
  final String label;
  final bool autofocus;
  final VoidCallback onTap;

  const _HomePill({
    this.icon,
    required this.label,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  State<_HomePill> createState() => _HomePillState();
}

class _HomePillState extends State<_HomePill> {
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
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFFE50914) : const Color(0xFF1A2236),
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
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
