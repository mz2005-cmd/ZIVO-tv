import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class ZivoMultiViewScreen extends StatefulWidget {
  final List initialChannels; // List of {'name', 'url', 'category'}
  final Set<String> favoriteUrls;
  final List playlists; // List of {'id', 'name', 'url'}
  final String activePlaylistId;
  final bool useHardwareDecoding;
  final String? startChannelUrl;
  final String? startChannelName;

  const ZivoMultiViewScreen({
    super.key,
    required this.initialChannels,
    required this.favoriteUrls,
    required this.playlists,
    required this.activePlaylistId,
    required this.useHardwareDecoding,
    this.startChannelUrl,
    this.startChannelName,
  });

  @override
  State<ZivoMultiViewScreen> createState() => _ZivoMultiViewScreenState();
}

class _ZivoMultiViewScreenState extends State<ZivoMultiViewScreen> {
  int _screenCount = 2; // 2 or 4
  int _activeAudioSlot = 0;

  // Fullscreen expansion state (null = grid view, 0..3 = expanded slot)
  int? _expandedSlot;
  bool _showFsOverlay = true;
  Timer? _fsHideTimer;

  final List<Player> _players = [];
  final List<VideoController> _controllers = [];

  // Per-slot active channel info: {'name': ..., 'url': ...}
  final List _slotChannels = List.filled(4, null, growable: false);

  // Picker state (persisted while inside Multi-View)
  late String _pickerPlaylistId;
  List _pickerChannels = [];
  bool _pickerLoading = false;
  String _pickerCategory = 'All';
  String _pickerSearch = '';

  static const List<String> _pickerCategories = [
    'All',
    'Favorites',
    'Kids',
    'Movies',
    'Sports',
    'News',
    'Music',
    'Entertainment',
  ];

  @override
  void initState() {
    super.initState();
    _pickerPlaylistId = widget.activePlaylistId;
    _pickerChannels = List.from(widget.initialChannels);

    for (int i = 0; i < 4; i++) {
      final p = Player();
      final c = VideoController(
        p,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: widget.useHardwareDecoding,
        ),
      );
      _players.add(p);
      _controllers.add(c);
    }

    // Seed slots: put currently playing channel in Screen 1 if provided
    if (widget.startChannelUrl != null && widget.startChannelUrl!.isNotEmpty) {
      _slotChannels[0] = {'name': widget.startChannelName ?? 'Live TV', 'url': widget.startChannelUrl};
    }
    int fillIdx = 0;
    for (int slot = 0; slot < 4; slot++) {
      if (_slotChannels[slot] == null && widget.initialChannels.isNotEmpty) {
        final ch = widget.initialChannels[fillIdx % widget.initialChannels.length];
        _slotChannels[slot] = {'name': ch['name'], 'url': ch['url']};
        fillIdx++;
      }
    }

    _startActiveSlots();
  }

  Future<void> _startActiveSlots() async {
    for (int i = 0; i < 4; i++) {
      if (i < _screenCount && _slotChannels[i] != null) {
        await _players[i].open(Media(_slotChannels[i]['url'].toString()));
        await _players[i].setVolume(i == _activeAudioSlot ? 100.0 : 0.0);
      } else {
        await _players[i].stop();
      }
    }
  }

  Future<void> _selectAudioSlot(int slot) async {
    setState(() => _activeAudioSlot = slot);
    for (int i = 0; i < _screenCount; i++) {
      await _players[i].setVolume(i == slot ? 100.0 : 0.0);
    }
  }

  void _expandSlot(int slot) {
    _selectAudioSlot(slot);
    setState(() {
      _expandedSlot = slot;
      _showFsOverlay = true;
    });
    _resetFsTimer();
  }

  void _minimizeToGrid() {
    _fsHideTimer?.cancel();
    setState(() {
      _expandedSlot = null;
      _showFsOverlay = true;
    });
  }

  void _cycleExpandedSlot(int delta) {
    if (_expandedSlot == null) return;
    final next = (_expandedSlot! + delta + _screenCount) % _screenCount;
    _expandSlot(next);
  }

  void _resetFsTimer() {
    if (!_showFsOverlay && mounted) setState(() => _showFsOverlay = true);
    _fsHideTimer?.cancel();
    _fsHideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _expandedSlot != null) {
        setState(() => _showFsOverlay = false);
      }
    });
  }

  String _mapCategory(String rawGroup) {
    final g = rawGroup.toLowerCase();
    if (g.contains('kid') || g.contains('animation') || g.contains('cartoon')) return 'Kids';
    if (g.contains('movie') || g.contains('cinema') || g.contains('film') || g.contains('vod')) return 'Movies';
    if (g.contains('sport') || g.contains('cricket') || g.contains('football')) return 'Sports';
    if (g.contains('news')) return 'News';
    if (g.contains('music')) return 'Music';
    return 'Entertainment';
  }

  List _parseQuickM3u(String body) {
    final result = [];
    final groupRegex = RegExp(r'group-title="([^"]*)"');
    String? name;
    String cat = 'Entertainment';
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        cat = _mapCategory(groupRegex.firstMatch(line)?.group(1) ?? '');
        final idx = line.lastIndexOf(',');
        name = idx != -1 ? line.substring(idx + 1).trim() : 'Channel';
      } else if (!line.startsWith('#') && name != null) {
        result.add({'name': name, 'url': line, 'category': cat});
        name = null;
      }
    }
    return result;
  }

  Future<void> _loadPlaylistForPicker(Map pl, StateSetter setDialogState) async {
    setDialogState(() {
      _pickerPlaylistId = pl['id'].toString();
      _pickerLoading = true;
    });
    const headers = {'User-Agent': 'IPTVSmartersPlayer', 'Accept': '*/*'};
    try {
      final url = pl['url'].toString();

      // Use player_api.php for Xtream playlists
      if (url.contains('/get.php?')) {
        final uri = Uri.parse(url);
        final user = uri.queryParameters['username'] ?? '';
        final pass = uri.queryParameters['password'] ?? '';
        final base = url.split('/get.php').first;
        if (user.isNotEmpty && pass.isNotEmpty) {
          final u = Uri.encodeComponent(user);
          final p = Uri.encodeComponent(pass);
          final results = await Future.wait([
            http.get(Uri.parse('$base/player_api.php?username=$u&password=$p&action=get_live_categories'), headers: headers).timeout(const Duration(seconds: 25)),
            http.get(Uri.parse('$base/player_api.php?username=$u&password=$p&action=get_live_streams'), headers: headers).timeout(const Duration(seconds: 35)),
          ]);
          final catNames = {};
          if (results[0].statusCode == 200) {
            final rawCats = jsonDecode(results[0].body);
            if (rawCats is List) {
              for (final c in rawCats) {
                if (c is Map) {
                  catNames[(c['category_id'] ?? '').toString()] = (c['category_name'] ?? '').toString();
                }
              }
            }
          }
          if (results[1].statusCode == 200) {
            final rawStreams = jsonDecode(results[1].body);
            if (rawStreams is List) {
              final parsed = [];
              for (final s in rawStreams) {
                if (s is! Map) continue;
                final sid = (s['stream_id'] ?? '').toString();
                if (sid.isEmpty) continue;
                final rawGroup = (catNames[(s['category_id'] ?? '').toString()] ?? '').toString();
                parsed.add({
                  'name': (s['name'] ?? 'Channel').toString(),
                  'url': '$base/live/$u/$p/$sid.ts',
                  'category': _mapCategory(rawGroup),
                });
              }
              setDialogState(() {
                _pickerChannels = parsed;
                _pickerLoading = false;
              });
              return;
            }
          }
        }
      }

      final res = await http.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final parsed = _parseQuickM3u(res.body);
        setDialogState(() {
          _pickerChannels = parsed;
          _pickerLoading = false;
        });
        return;
      }
    } catch (_) {}
    setDialogState(() => _pickerLoading = false);
  }

  void _openChannelPickerForSlot(int slot) {
    _fsHideTimer?.cancel();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final q = _pickerSearch.trim().toLowerCase();
          final filtered = _pickerChannels.where((ch) {
            final name = ch['name'].toString();
            final url = ch['url'].toString();
            final cat = (ch['category'] ?? 'Entertainment').toString();
            if (_pickerCategory == 'Favorites' && !widget.favoriteUrls.contains(url)) return false;
            if (_pickerCategory != 'All' && _pickerCategory != 'Favorites' && cat != _pickerCategory) return false;
            if (q.isNotEmpty && !name.toLowerCase().contains(q)) return false;
            return true;
          }).toList();

          return AlertDialog(
            backgroundColor: const Color(0xFF141822),
            title: Row(
              children: [
                Text('Screen ${slot + 1} — Pick Channel', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Spacer(),
                _mvBtn(
                  icon: Icons.search,
                  label: _pickerSearch.isEmpty ? 'Search' : 'Search: $_pickerSearch',
                  active: _pickerSearch.isNotEmpty,
                  onTap: () async {
                    final ctrl = TextEditingController(text: _pickerSearch);
                    final val = await showDialog<String>(
                      context: context,
                      builder: (sCtx) => AlertDialog(
                        backgroundColor: const Color(0xFF1B2232),
                        title: const Text('Search Multi-View Channels'),
                        content: TextField(
                          controller: ctrl,
                          autofocus: true,
                          onSubmitted: (v) => Navigator.pop(sCtx, v.trim()),
                          decoration: const InputDecoration(hintText: 'Channel name...', filled: true, fillColor: Color(0xFF0E131D)),
                        ),
                        actions: [
                          _mvBtn(label: 'Clear', onTap: () => Navigator.pop(sCtx, '')),
                          const SizedBox(width: 8),
                          _mvBtn(label: 'Search', active: true, onTap: () => Navigator.pop(sCtx, ctrl.text.trim())),
                        ],
                      ),
                    );
                    if (val != null) setDialogState(() => _pickerSearch = val);
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: 660,
              height: 430,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: widget.playlists.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (context, i) {
                        final pl = widget.playlists[i] as Map;
                        final isSelected = pl['id'].toString() == _pickerPlaylistId;
                        return _mvBtn(
                          label: pl['name'].toString(),
                          active: isSelected,
                          onTap: () => _loadPlaylistForPicker(pl, setDialogState),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pickerCategories.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (context, i) {
                        final cat = _pickerCategories[i];
                        return _mvBtn(
                          icon: cat == 'Favorites' ? Icons.star : null,
                          label: cat,
                          active: _pickerCategory == cat,
                          onTap: () => setDialogState(() => _pickerCategory = cat),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: _pickerLoading
                        ? const Center(child: CircularProgressIndicator(color: Color(0xFFE50914)))
                        : filtered.isEmpty
                            ? const Center(child: Text('No channels match this filter.', style: TextStyle(color: Colors.white60)))
                            : ListView.separated(
                                itemCount: filtered.length > 300 ? 300 : filtered.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 5),
                                itemBuilder: (context, index) {
                                  final ch = filtered[index];
                                  final url = ch['url'].toString();
                                  final isCurrent = _slotChannels[slot]?['url'] == url;
                                  final isFav = widget.favoriteUrls.contains(url);
                                  return _PickerChannelRow(
                                    name: ch['name'].toString(),
                                    category: (ch['category'] ?? '').toString(),
                                    isCurrent: isCurrent,
                                    isFav: isFav,
                                    autofocus: index == 0,
                                    blockDown: index == (filtered.length > 300 ? 299 : filtered.length - 1),
                                    onTap: () async {
                                      Navigator.pop(ctx);
                                      setState(() => _slotChannels[slot] = {'name': ch['name'], 'url': url});
                                      await _players[slot].open(Media(url));
                                      await _players[slot].setVolume(slot == _activeAudioSlot ? 100.0 : 0.0);
                                    },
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
    ).then((_) {
      if (_expandedSlot != null) _resetFsTimer();
    });
  }

  @override
  void dispose() {
    _fsHideTimer?.cancel();
    for (final p in _players) {
      p.dispose();
    }
    super.dispose();
  }

  Widget _buildExpandedView(int slot) {
    final chName = _slotChannels[slot]?['name']?.toString() ?? 'Screen ${slot + 1}';

    return Focus(
      autofocus: !_showFsOverlay,
      onKeyEvent: (n, e) {
        if (e is KeyDownEvent && e.logicalKey != LogicalKeyboardKey.goBack && e.logicalKey != LogicalKeyboardKey.escape) {
          if (!_showFsOverlay) {
            _resetFsTimer();
            return KeyEventResult.handled;
          }
          _resetFsTimer();
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _resetFsTimer,
        child: Stack(
          children: [
            Positioned.fill(
              child: Video(controller: _controllers[slot], controls: NoVideoControls),
            ),
            if (_showFsOverlay)
              Positioned(
                top: 14,
                left: 16,
                right: 16,
                child: SafeArea(
                  child: Row(
                    children: [
                      _mvBtn(
                        icon: Icons.grid_view_rounded,
                        label: 'Back to Grid',
                        active: true,
                        autofocus: true,
                        onTap: _minimizeToGrid,
                      ),
                      const SizedBox(width: 8),
                      _mvBtn(
                        icon: Icons.skip_previous,
                        label: 'Prev',
                        onTap: () => _cycleExpandedSlot(-1),
                      ),
                      const SizedBox(width: 6),
                      _mvBtn(
                        icon: Icons.skip_next,
                        label: 'Next',
                        onTap: () => _cycleExpandedSlot(1),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(18)),
                          child: Text('Screen ${slot + 1}: $chName', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _mvBtn(
                        icon: Icons.swap_horiz,
                        label: 'Swap Channel',
                        onTap: () => _openChannelPickerForSlot(slot),
                      ),
                      const SizedBox(width: 6),
                      _mvBtn(
                        icon: Icons.visibility_off,
                        label: 'Hide',
                        onTap: () {
                          _fsHideTimer?.cancel();
                          setState(() => _showFsOverlay = false);
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(int slot) {
    final isAudioActive = _activeAudioSlot == slot;
    final chName = _slotChannels[slot]?['name']?.toString() ?? 'Empty';

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: _MultiViewTileCard(
          autofocus: slot == 0,
          isAudioActive: isAudioActive,
          onTap: () {
            if (isAudioActive) {
              _openChannelPickerForSlot(slot);
            } else {
              _selectAudioSlot(slot);
            }
          },
          onLongPress: () => _expandSlot(slot),
          child: Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Video(controller: _controllers[slot], controls: NoVideoControls),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xBB000000), borderRadius: BorderRadius.circular(6)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(isAudioActive ? Icons.volume_up : Icons.volume_off, size: 14, color: isAudioActive ? const Color(0xFF00E676) : Colors.white54),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 190),
                            child: Text('S${slot + 1}: $chName', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (isAudioActive)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0xCC0091EA), borderRadius: BorderRadius.circular(6)),
                        child: const Text('Click: Swap • Hold: Fullscreen', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _expandedSlot == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _expandedSlot != null) {
          _minimizeToGrid();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _expandedSlot != null
            ? _buildExpandedView(_expandedSlot!)
            : SafeArea(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      color: const Color(0xFF14141A),
                      child: Row(
                        children: [
                          _mvBtn(icon: Icons.arrow_back, label: 'Back', onTap: () => Navigator.pop(context)),
                          const SizedBox(width: 10),
                          const Text('Multi-View', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          const SizedBox(width: 12),
                          _mvBtn(
                            label: '2 Screens',
                            active: _screenCount == 2,
                            onTap: () {
                              setState(() {
                                _screenCount = 2;
                                if (_activeAudioSlot >= 2) _activeAudioSlot = 0;
                              });
                              _startActiveSlots();
                            },
                          ),
                          const SizedBox(width: 6),
                          _mvBtn(
                            label: '4 Screens',
                            active: _screenCount == 4,
                            onTap: () {
                              setState(() => _screenCount = 4);
                              _startActiveSlots();
                            },
                          ),
                          const SizedBox(width: 10),
                          _mvBtn(
                            icon: Icons.fullscreen,
                            label: 'Fullscreen S${_activeAudioSlot + 1}',
                            active: true,
                            onTap: () => _expandSlot(_activeAudioSlot),
                          ),
                          const SizedBox(width: 6),
                          _mvBtn(
                            icon: Icons.swap_horiz,
                            label: 'Swap S${_activeAudioSlot + 1}',
                            onTap: () => _openChannelPickerForSlot(_activeAudioSlot),
                          ),
                          const Spacer(),
                          const Text('1st Click: Audio • 2nd: Swap • Hold: Fullscreen', style: TextStyle(fontSize: 11, color: Colors.white54)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _screenCount == 2
                          ? Row(children: [_buildTile(0), _buildTile(1)])
                          : Column(
                              children: [
                                Expanded(child: Row(children: [_buildTile(0), _buildTile(1)])),
                                Expanded(child: Row(children: [_buildTile(2), _buildTile(3)])),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _mvBtn({IconData? icon, required String label, required VoidCallback onTap, bool active = false, bool autofocus = false}) {
    return _MvFocusButton(icon: icon, label: label, onTap: onTap, active: active, autofocus: autofocus);
  }
}

class _MultiViewTileCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool isAudioActive;
  final bool autofocus;

  const _MultiViewTileCard({
    required this.child,
    required this.onTap,
    required this.onLongPress,
    required this.isAudioActive,
    this.autofocus = false,
  });

  @override
  State<_MultiViewTileCard> createState() => _MultiViewTileCardState();
}

class _MultiViewTileCardState extends State<_MultiViewTileCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final borderColor = _focused
        ? Colors.white
        : (widget.isAudioActive ? const Color(0xFFE50914) : Colors.white24);

    return Material(
      color: Colors.black,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        autofocus: widget.autofocus,
        borderRadius: BorderRadius.circular(10),
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: _focused ? 3.5 : (widget.isAudioActive ? 2.5 : 1.5)),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _MvFocusButton extends StatefulWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool autofocus;

  const _MvFocusButton({this.icon, required this.label, required this.onTap, this.active = false, this.autofocus = false});

  @override
  State<_MvFocusButton> createState() => _MvFocusButtonState();
}

class _MvFocusButtonState extends State<_MvFocusButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: widget.active ? const Color(0xFFE50914) : const Color(0xFF26262E),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        autofocus: widget.autofocus,
        borderRadius: BorderRadius.circular(18),
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 15, color: Colors.white), const SizedBox(width: 5)],
              Text(widget.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerChannelRow extends StatefulWidget {
  final String name;
  final String category;
  final bool isCurrent;
  final bool isFav;
  final bool autofocus;
  final bool blockDown;
  final VoidCallback onTap;

  const _PickerChannelRow({
    required this.name,
    required this.category,
    required this.isCurrent,
    required this.isFav,
    required this.onTap,
    this.autofocus = false,
    this.blockDown = false,
  });

  @override
  State<_PickerChannelRow> createState() => _PickerChannelRowState();
}

class _PickerChannelRowState extends State<_PickerChannelRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (widget.blockDown && (event is KeyDownEvent || event is KeyRepeatEvent) && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: widget.isCurrent ? const Color(0xFFE50914) : const Color(0xFF222736),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(8),
          onFocusChange: (f) => setState(() => _focused = f),
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2.5),
            ),
            child: Row(
              children: [
                Expanded(child: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold))),
                if (widget.category.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(widget.category, style: const TextStyle(fontSize: 11, color: Colors.white60)),
                ],
                if (widget.isFav) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.star, size: 15, color: Color(0xFFFFB300)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
