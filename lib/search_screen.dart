import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'zivo_prefs.dart';
import 'vod_screen.dart';

class SearchableChannel {
  final String name;
  final String url;
  final String group;
  final String logo;
  final String playlistName;

  const SearchableChannel({
    required this.name,
    required this.url,
    required this.group,
    this.logo = '',
    this.playlistName = 'Live TV',
  });
}

class ZivoGlobalSearchScreen extends StatefulWidget {
  final List<SearchableChannel> channels;
  final List<VodItem> vodItems;
  final bool useHardwareDecoding;
  final void Function(SearchableChannel channel) onPlayChannel;

  const ZivoGlobalSearchScreen({
    super.key,
    required this.channels,
    this.vodItems = const [],
    required this.useHardwareDecoding,
    required this.onPlayChannel,
  });

  @override
  State<ZivoGlobalSearchScreen> createState() => _ZivoGlobalSearchScreenState();
}

class _ZivoGlobalSearchScreenState extends State<ZivoGlobalSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFieldNode = FocusNode();

  String _query = '';
  String _selectedPlaylist = 'All Playlists';
  String _typeFilter = 'All'; // All, Live TV, VOD
  List<String> _history = [];
  late List<String> _playlistFilters;

  @override
  void initState() {
    super.initState();
    final playlists = <String>{'All Playlists'};
    for (final ch in widget.channels) {
      if (ch.playlistName.trim().isNotEmpty) {
        playlists.add(ch.playlistName.trim());
      }
    }
    _playlistFilters = playlists.toList();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final hist = await ZivoPrefs.getSearchHistory();
    if (mounted) setState(() => _history = hist);
  }

  Future<void> _submitQuery(String raw) async {
    final q = raw.trim();
    setState(() => _query = q);
    if (q.length >= 2) {
      await ZivoPrefs.addSearchQuery(q);
      _loadHistory();
    }
  }

  List<SearchableChannel> get _matchedChannels {
    if (_query.isEmpty || _typeFilter == 'VOD') return [];
    final q = _query.toLowerCase();
    return widget.channels.where((ch) {
      if (_selectedPlaylist != 'All Playlists' && ch.playlistName != _selectedPlaylist) {
        return false;
      }
      return ch.name.toLowerCase().contains(q) || ch.group.toLowerCase().contains(q);
    }).take(80).toList();
  }

  List<VodItem> get _matchedVod {
    if (_query.isEmpty || _typeFilter == 'Live TV') return [];
    final q = _query.toLowerCase();
    return widget.vodItems.where((v) {
      return v.title.toLowerCase().contains(q) || v.synopsis.toLowerCase().contains(q);
    }).take(40).toList();
  }

  Future<void> _playVod(VodItem item) async {
    if (item.streamUrl.isEmpty) return;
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
  }

  @override
  void dispose() {
    _controller.dispose();
    _searchFieldNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chResults = _matchedChannels;
    final vodResults = _matchedVod;

    return Scaffold(
      backgroundColor: const Color(0xFF0B101D),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Search Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              color: const Color(0xFF0E1525),
              child: Row(
                children: [
                  _SearchPill(
                    icon: Icons.arrow_back,
                    label: 'Back',
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151C2C),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.search, color: Colors.white54),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              focusNode: _searchFieldNode,
                              autofocus: true,
                              style: const TextStyle(color: Colors.white, fontSize: 15),
                              decoration: const InputDecoration(
                                hintText: 'Search channels, groups, movies, or shows...',
                                hintStyle: TextStyle(color: Colors.white38),
                                border: InputBorder.none,
                              ),
                              onChanged: (v) => setState(() => _query = v.trim()),
                              onSubmitted: _submitQuery,
                            ),
                          ),
                          if (_query.isNotEmpty)
                            IconButton(
                              icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                              onPressed: () {
                                _controller.clear();
                                setState(() => _query = '');
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _SearchPill(
                    icon: Icons.search,
                    label: 'Search',
                    active: true,
                    onTap: () => _submitQuery(_controller.text),
                  ),
                ],
              ),
            ),

            // Type & Playlist Filter Chips
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in ['All', 'Live TV', 'VOD'])
                    _SearchPill(
                      label: t,
                      active: _typeFilter == t,
                      onTap: () => setState(() => _typeFilter = t),
                    ),
                  const SizedBox(width: 8),
                  if (_playlistFilters.length > 1)
                    for (final pl in _playlistFilters)
                      _SearchPill(
                        icon: Icons.playlist_play,
                        label: pl,
                        active: _selectedPlaylist == pl,
                        onTap: () => setState(() => _selectedPlaylist = pl),
                      ),
                ],
              ),
            ),

            // Search History (when query is empty)
            if (_query.isEmpty)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Recent Searches',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const Spacer(),
                          if (_history.isNotEmpty)
                            _SearchPill(
                              icon: Icons.delete_outline,
                              label: 'Clear History',
                              onTap: () async {
                                await ZivoPrefs.clearSearchHistory();
                                _loadHistory();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (_history.isEmpty)
                        const Text(
                          'Your recent searches across playlists will appear here.',
                          style: TextStyle(color: Colors.white54),
                        )
                      else
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: _history.map((term) {
                            return _SearchPill(
                              icon: Icons.history,
                              label: term,
                              onTap: () {
                                _controller.text = term;
                                _submitQuery(term);
                              },
                            );
                          }).toList(),
                        ),
                    ],
                  ),
                ),
              )
            else
              // Results List
              Expanded(
                child: (chResults.isEmpty && vodResults.isEmpty)
                    ? Center(
                        child: Text(
                          'No matches for "$_query".',
                          style: const TextStyle(color: Colors.white54, fontSize: 16),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          if (chResults.isNotEmpty) ...[
                            Text(
                              'Live TV Channels (${chResults.length})',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ...chResults.map(
                              (ch) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _SearchResultTile(
                                  title: ch.name,
                                  subtitle: '${ch.playlistName}  •  ${ch.group}',
                                  icon: Icons.live_tv,
                                  onTap: () {
                                    ZivoPrefs.addSearchQuery(_query);
                                    widget.onPlayChannel(ch);
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          if (vodResults.isNotEmpty) ...[
                            Text(
                              'Movies & Series (${vodResults.length})',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ...vodResults.map(
                              (v) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _SearchResultTile(
                                  title: v.title,
                                  subtitle: '${v.mediaType.toUpperCase()}  ${v.year}',
                                  icon: v.mediaType == 'series' ? Icons.tv : Icons.movie,
                                  onTap: () {
                                    ZivoPrefs.addSearchQuery(_query);
                                    _playVod(v);
                                  },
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

class _SearchResultTile extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _SearchResultTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_SearchResultTile> createState() => _SearchResultTileState();
}

class _SearchResultTileState extends State<_SearchResultTile> {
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFF1F2B45) : const Color(0xFF151C2C),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? Colors.white : Colors.white12,
              width: _focused ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(widget.icon, color: const Color(0xFFE50914), size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.play_arrow, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchPill extends StatefulWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SearchPill({
    this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  State<_SearchPill> createState() => _SearchPillState();
}

class _SearchPillState extends State<_SearchPill> {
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
                Icon(widget.icon, size: 16, color: Colors.white),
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
