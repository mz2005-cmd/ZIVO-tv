import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class ZivoMultiViewScreen extends StatefulWidget {
  final List channels; // List of {'name': ..., 'url': ...}
  final bool useHardwareDecoding;

  const ZivoMultiViewScreen({
    super.key,
    required this.channels,
    required this.useHardwareDecoding,
  });

  @override
  State<ZivoMultiViewScreen> createState() => _ZivoMultiViewScreenState();
}

class _ZivoMultiViewScreenState extends State<ZivoMultiViewScreen> {
  int _screenCount = 2; // 2 or 4
  int _activeAudioSlot = 0;

  final List<Player> _players = [];
  final List<VideoController> _controllers = [];
  final List<int> _slotChannelIndexes = [0, 1, 2, 3];

  @override
  void initState() {
    super.initState();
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
    _startActiveSlots();
  }

  Future<void> _startActiveSlots() async {
    if (widget.channels.isEmpty) return;
    for (int i = 0; i < 4; i++) {
      if (i < _screenCount) {
        final chIdx = _slotChannelIndexes[i] % widget.channels.length;
        final url = widget.channels[chIdx]['url'] as String;
        await _players[i].open(Media(url));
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

  void _openChannelPickerForSlot(int slot) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Text('Select Channel for Screen ${slot + 1}'),
        content: SizedBox(
          width: 400,
          height: 360,
          child: ListView.separated(
            itemCount: widget.channels.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final ch = widget.channels[index];
              final isSelected = _slotChannelIndexes[slot] == index;
              return Material(
                color: isSelected ? const Color(0xFFE50914) : const Color(0xFF26262E),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  autofocus: index == 0,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () async {
                    Navigator.pop(ctx);
                    setState(() => _slotChannelIndexes[slot] = index);
                    await _players[slot].open(Media(ch['url'] as String));
                    await _players[slot].setVolume(slot == _activeAudioSlot ? 100.0 : 0.0);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Text(
                      ch['name'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final p in _players) {
      p.dispose();
    }
    super.dispose();
  }

  Widget _buildTile(int slot) {
    final isAudioActive = _activeAudioSlot == slot;
    final chName = widget.channels.isNotEmpty
        ? widget.channels[_slotChannelIndexes[slot] % widget.channels.length]['name'] as String
        : 'Empty';

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: Colors.black,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            autofocus: slot == 0,
            borderRadius: BorderRadius.circular(10),
            onTap: () => _selectAudioSlot(slot),
            onLongPress: () => _openChannelPickerForSlot(slot),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isAudioActive ? const Color(0xFFE50914) : Colors.white24,
                  width: isAudioActive ? 3 : 1.5,
                ),
              ),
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
                          decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(6)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(isAudioActive ? Icons.volume_up : Icons.volume_off, size: 14, color: isAudioActive ? const Color(0xFF00E676) : Colors.white54),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 160),
                                child: Text(chName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Material(
                          color: const Color(0xAA000000),
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _openChannelPickerForSlot(slot),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              child: Text('Swap', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF29B6F6))),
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top Controls
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: const Color(0xFF14141A),
              child: Row(
                children: [
                  _mvBtn(icon: Icons.arrow_back, label: 'Back', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 14),
                  const Text('ZIVO Multi-View', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(width: 18),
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
                  const SizedBox(width: 8),
                  _mvBtn(
                    label: '4 Screens (2×2)',
                    active: _screenCount == 4,
                    onTap: () {
                      setState(() => _screenCount = 4);
                      _startActiveSlots();
                    },
                  ),
                  const Spacer(),
                  const Text('Click tile: Audio  •  Hold Select / Swap: Change Channel', style: TextStyle(fontSize: 12, color: Colors.white54)),
                ],
              ),
            ),

            // Video Grid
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
    );
  }

  Widget _mvBtn({IconData? icon, required String label, required VoidCallback onTap, bool active = false}) {
    return Material(
      color: active ? const Color(0xFFE50914) : const Color(0xFF26262E),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }
}
