import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EpgGuideChannel {
  final String name;
  final String url;
  final String logo;
  final String tvgId;
  final String groupTitle;
  final bool supportsCatchup;

  const EpgGuideChannel({
    required this.name,
    required this.url,
    required this.logo,
    required this.tvgId,
    required this.groupTitle,
    this.supportsCatchup = false,
  });
}

class EpgGuideScreen extends StatefulWidget {
  final List<EpgGuideChannel> channels;
  final Map epgSchedule;
  final Color accentColor;
  final void Function(EpgGuideChannel channel) onPlayLive;
  final void Function(EpgGuideChannel channel, String catchupUrl, String programTitle)? onPlayCatchup;

  const EpgGuideScreen({
    super.key,
    required this.channels,
    required this.epgSchedule,
    required this.accentColor,
    required this.onPlayLive,
    this.onPlayCatchup,
  });

  @override
  State<EpgGuideScreen> createState() => _EpgGuideScreenState();
}

class _EpgGuideScreenState extends State<EpgGuideScreen> {
  String _selectedGroup = 'All';
  bool _onlyWithEpg = false;

  List<String> get _groups {
    final set = <String>{'All', ...widget.channels.map((c) => c.groupTitle)};
    final list = set.toList()..sort();
    list.remove('All');
    list.insert(0, 'All');
    return list;
  }

  List<EpgGuideChannel> get _filteredChannels {
    return widget.channels.where((c) {
      if (_selectedGroup != 'All' && c.groupTitle != _selectedGroup) return false;
      if (_onlyWithEpg && _getPrograms(c).isEmpty) return false;
      return true;
    }).take(150).toList();
  }

  List<List<dynamic>> _getPrograms(EpgGuideChannel ch) {
    if (ch.tvgId.isEmpty || widget.epgSchedule.isEmpty) return const [];
    final raw = widget.epgSchedule[ch.tvgId];
    if (raw is! List) return const [];
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final minStart = nowSec - 6 * 3600; // show up to 6 hours back for Catch-Up
    final result = <List<dynamic>>[];
    for (final entry in raw) {
      if (entry is List && entry.length >= 3) {
        final stop = (entry[1] as num?)?.toInt() ?? 0;
        if (stop >= minStart) {
          result.add(entry);
        }
      }
    }
    return result.take(12).toList();
  }

  String _formatClock(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000).toLocal();
    final hour12 = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $ampm';
  }

  String _buildCatchupUrl(EpgGuideChannel ch, int startSec, int stopSec) {
    final durationMin = ((stopSec - startSec) / 60).ceil().clamp(1, 360);
    final dt = DateTime.fromMillisecondsSinceEpoch(startSec * 1000, isUtc: true);
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final tsParam = '$y-$m-$d:$hh-$mm';

    // Standard Xtream Codes timeshift URL conversion:
    // http://server/live/user/pass/1234.ts -> http://server/timeshift/user/pass/60/2027-01-01:12-00/1234.ts
    final liveMatch = RegExp(r'^(https?://[^/]+)/live/([^/]+)/([^/]+)/(.+)$').firstMatch(ch.url);
    if (liveMatch != null) {
      final base = liveMatch.group(1)!;
      final user = liveMatch.group(2)!;
      final pass = liveMatch.group(3)!;
      final streamFile = liveMatch.group(4)!;
      return '$base/timeshift/$user/$pass/$durationMin/$tsParam/$streamFile';
    }
    return ch.url;
  }

  void _openGroupPicker() {
    final groups = _groups;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151C2C),
        title: const Text('Filter TV Guide by Group', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 400,
          height: 360,
          child: ListView.separated(
            itemCount: groups.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final g = groups[i];
              final selected = g == _selectedGroup;
              return _GuidePill(
                autofocus: i == 0,
                label: g,
                active: selected,
                accent: widget.accentColor,
                onTap: () {
                  setState(() => _selectedGroup = g);
                  Navigator.pop(ctx);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  void _onProgramTapped(EpgGuideChannel ch, int startSec, int stopSec, String title) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final isPast = stopSec <= nowSec;

    if (isPast && ch.supportsCatchup && widget.onPlayCatchup != null) {
      final catchupUrl = _buildCatchupUrl(ch, startSec, stopSec);
      widget.onPlayCatchup!(ch, catchupUrl, title);
    } else if (isPast) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Catch-Up requires an Xtream Codes stream. Tuning to live feed instead.'),
          duration: Duration(seconds: 2),
        ),
      );
      widget.onPlayLive(ch);
    } else {
      widget.onPlayLive(ch);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredChannels;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    return Scaffold(
      backgroundColor: const Color(0xFF0B101D),
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              color: const Color(0xFF0E1525),
              child: Row(
                children: [
                  _GuidePill(
                    autofocus: true,
                    icon: Icons.arrow_back,
                    label: 'Back',
                    accent: widget.accentColor,
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 14),
                  const Icon(Icons.calendar_view_day, color: Colors.cyanAccent, size: 22),
                  const SizedBox(width: 8),
                  const Text(
                    'TV Guide & Catch-Up',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const Spacer(),
                  _GuidePill(
                    icon: Icons.folder_open,
                    label: 'Group: $_selectedGroup',
                    active: _selectedGroup != 'All',
                    accent: widget.accentColor,
                    onTap: _openGroupPicker,
                  ),
                  const SizedBox(width: 10),
                  _GuidePill(
                    icon: Icons.subtitles,
                    label: _onlyWithEpg ? 'With Guide Only' : 'All Channels',
                    active: _onlyWithEpg,
                    accent: widget.accentColor,
                    onTap: () => setState(() => _onlyWithEpg = !_onlyWithEpg),
                  ),
                ],
              ),
            ),

            // Timeline Rows
            Expanded(
              child: list.isEmpty
                  ? const Center(
                      child: Text(
                        'No channels match this filter.',
                        style: TextStyle(color: Colors.white60, fontSize: 16),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final ch = list[idx];
                        final progs = _getPrograms(ch);

                        return Container(
                          height: 82,
                          decoration: BoxDecoration(
                            color: const Color(0xFF141B2B),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: Row(
                            children: [
                              // Channel Column (click to tune live)
                              SizedBox(
                                width: 210,
                                child: _GuideCard(
                                  accent: widget.accentColor,
                                  bgColor: const Color(0xFF1B2336),
                                  onTap: () => widget.onPlayLive(ch),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 36,
                                        height: 26,
                                        child: ch.logo.isNotEmpty
                                            ? Image.network(
                                                ch.logo,
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) => const Icon(Icons.tv, size: 20, color: Colors.white38),
                                              )
                                            : const Icon(Icons.tv, size: 20, color: Colors.white38),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ch.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                                            ),
                                            Text(
                                              ch.supportsCatchup ? 'LIVE • Catch-Up' : 'LIVE',
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: ch.supportsCatchup ? Colors.greenAccent : Colors.white54,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // Horizontal Program Timeline
                              Expanded(
                                child: progs.isEmpty
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'No EPG schedule available — select channel on left to watch live',
                                            style: const TextStyle(fontSize: 12, color: Colors.white38),
                                          ),
                                        ),
                                      )
                                    : ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        itemCount: progs.length,
                                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                                        itemBuilder: (_, pIdx) {
                                          final p = progs[pIdx];
                                          final start = (p[0] as num).toInt();
                                          final stop = (p[1] as num).toInt();
                                          final title = (p[2] ?? '').toString();
                                          final isLiveNow = nowSec >= start && nowSec < stop;
                                          final isPast = stop <= nowSec;

                                          return SizedBox(
                                            width: 220,
                                            child: _GuideCard(
                                              accent: widget.accentColor,
                                              bgColor: isLiveNow
                                                  ? widget.accentColor.withValues(alpha: 0.28)
                                                  : (isPast ? const Color(0xFF1A1F2C) : const Color(0xFF1D263B)),
                                              onTap: () => _onProgramTapped(ch, start, stop, title),
                                              child: Column(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Text(
                                                        '${_formatClock(start)} - ${_formatClock(stop)}',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight: FontWeight.bold,
                                                          color: isLiveNow ? Colors.cyanAccent : Colors.white54,
                                                        ),
                                                      ),
                                                      const Spacer(),
                                                      if (isLiveNow)
                                                        const Text('NOW', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.cyanAccent))
                                                      else if (isPast && ch.supportsCatchup)
                                                        const Icon(Icons.replay, size: 13, color: Colors.greenAccent),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    title,
                                                    maxLines: 2,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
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

class _GuidePill extends StatefulWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final bool autofocus;
  final Color accent;
  final VoidCallback onTap;

  const _GuidePill({
    this.icon,
    required this.label,
    this.active = false,
    this.autofocus = false,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_GuidePill> createState() => _GuidePillState();
}

class _GuidePillState extends State<_GuidePill> {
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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: widget.active ? widget.accent : (_focused ? Colors.white24 : const Color(0xFF1A2236)),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _focused ? Colors.white : Colors.white12, width: _focused ? 2 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: Colors.white),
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

class _GuideCard extends StatefulWidget {
  final Widget child;
  final Color bgColor;
  final Color accent;
  final VoidCallback onTap;

  const _GuideCard({
    required this.child,
    required this.bgColor,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_GuideCard> createState() => _GuideCardState();
}

class _GuideCardState extends State<_GuideCard> {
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
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _focused ? widget.accent.withValues(alpha: 0.45) : widget.bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _focused ? Colors.white : Colors.white12, width: _focused ? 2 : 1),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
