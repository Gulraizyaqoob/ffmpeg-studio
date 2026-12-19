import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/sfx_service.dart';
import 'color_picker_dialog.dart';

class SfxStudioCard extends StatefulWidget {
  final bool isProcessing;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String audioPath) onAudioReady;
  final void Function(String outputPath) onOutputReady;

  const SfxStudioCard({
    super.key,
    required this.isProcessing,
    required this.onStatusUpdate,
    required this.onAudioReady,
    required this.onOutputReady,
  });

  @override
  State<SfxStudioCard> createState() => _SfxStudioCardState();
}

class _SfxStudioCardState extends State<SfxStudioCard> {
  // 'elevenlabs' | 'search' | 'offline'
  String _activeTab = 'elevenlabs';

  final TextEditingController _promptCtrl = TextEditingController(
    text: 'mechanical keyboard typing fast on wooden desk',
  );
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _elevenKeyCtrl = TextEditingController();
  final TextEditingController _freesoundKeyCtrl = TextEditingController();
  final TextEditingController _hfTokenCtrl = TextEditingController();

  bool _localBusy = false;
  double _localProgress = 0.0;
  String _localStatus = '';
  bool _autoAddToTimeline = true;

  // ElevenLabs options
  bool _autoDuration = true;
  double _durationSec = 3.0;
  double _promptInfluence = 0.35;
  ({int used, int limit, int remaining, String tier})? _elCredits;

  // Freesound Search state
  bool _cc0Only = true;
  List<FreesoundResult> _searchResults = const [];

  // Offline AI state
  OfflineSfxEngineStatus? _offlineStatus;
  bool _checkingOffline = true;
  double _offlineDurSec = 4.0;

  // Recent generated/downloaded SFX + lightweight preview audio player
  final List<({String name, String path})> _recentSfx = [];
  late final Player _previewPlayer = Player();
  StreamSubscription<bool>? _playSub;
  String? _playingKey;
  bool _isPreviewPlaying = false;

  static const List<({String label, String prompt})> _quickPrompts = [
    (label: 'Typing', prompt: 'mechanical keyboard typing fast crisp clicks'),
    (label: 'Door Open', prompt: 'heavy wooden door creaking open slowly'),
    (label: 'Whoosh', prompt: 'cinematic fast air whoosh transition swipe'),
    (label: 'Mouse Click', prompt: 'clean crisp computer mouse click'),
    (label: 'Bell Ding', prompt: 'warm bright notification bell ding chime'),
    (label: 'Footsteps', prompt: 'footsteps walking on wooden floor indoors'),
    (label: 'Camera', prompt: 'DSLR camera shutter click snap'),
    (label: 'Rain', prompt: 'gentle rain falling on window glass'),
  ];

  @override
  void initState() {
    super.initState();
    SfxService.loadSettings();
    _elevenKeyCtrl.text = SfxService.elevenLabsApiKey;
    _freesoundKeyCtrl.text = SfxService.freesoundApiKey;
    _hfTokenCtrl.text = SfxService.huggingFaceToken;
    _playSub = _previewPlayer.stream.playing.listen((playing) {
      if (!mounted) return;
      setState(() {
        _isPreviewPlaying = playing;
        if (!playing) _playingKey = null;
      });
    });
    _refreshOfflineStatus();
    if (SfxService.elevenLabsApiKey.isNotEmpty) {
      _refreshElevenLabsCredits();
    }
  }

  @override
  void dispose() {
    _playSub?.cancel();
    _previewPlayer.dispose();
    _promptCtrl.dispose();
    _searchCtrl.dispose();
    _elevenKeyCtrl.dispose();
    _freesoundKeyCtrl.dispose();
    _hfTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshOfflineStatus() async {
    if (mounted) setState(() => _checkingOffline = true);
    final st = await SfxService.checkOfflineEngineStatus();
    if (mounted) {
      setState(() {
        _offlineStatus = st;
        _checkingOffline = false;
      });
    }
  }

  Future<void> _refreshElevenLabsCredits() async {
    final info = await SfxService.fetchElevenLabsCredits();
    if (mounted && info != null) {
      setState(() => _elCredits = info);
    }
  }

  Future<void> _togglePreviewAudio(String key, String sourcePathOrUrl) async {
    try {
      if (_isPreviewPlaying && _playingKey == key) {
        await _previewPlayer.stop();
        if (mounted) {
          setState(() {
            _isPreviewPlaying = false;
            _playingKey = null;
          });
        }
        return;
      }
      setState(() => _playingKey = key);
      await _previewPlayer.open(Media(sourcePathOrUrl), play: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _localStatus = 'Preview error: $e';
          _playingKey = null;
        });
      }
    }
  }

  void _recordSfx(String path, {String? niceName}) {
    final item = (name: niceName ?? p.basename(path), path: path);
    _recentSfx.removeWhere((e) => e.path == path);
    _recentSfx.insert(0, item);
    if (_recentSfx.length > 8) _recentSfx.removeLast();
  }

  Future<void> _deliverAudio(String path, {String? niceName}) async {
    _recordSfx(path, niceName: niceName);
    widget.onOutputReady(path);
    await _togglePreviewAudio(path, path);
    if (_autoAddToTimeline) {
      await widget.onAudioReady(path);
    }
  }

  Future<void> _handleGenerateElevenLabs() async {
    if (_localBusy || widget.isProcessing) return;
    final key = _elevenKeyCtrl.text.trim();
    if (key.isNotEmpty) {
      SfxService.elevenLabsApiKey = key;
      SfxService.saveSettings();
    }
    setState(() {
      _localBusy = true;
      _localProgress = 0.1;
      _localStatus = 'Generating AI SFX via ElevenLabs...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.1);

    try {
      final outPath = await SfxService.generateElevenLabsSfx(
        prompt: _promptCtrl.text.trim(),
        durationSeconds: _autoDuration ? null : _durationSec,
        promptInfluence: _promptInfluence,
        onProgress: (m, pr) {
          if (!mounted) return;
          setState(() {
            _localStatus = m;
            _localProgress = pr;
          });
          widget.onStatusUpdate(true, m, pr);
        },
      );
      final doneMsg = _autoAddToTimeline
          ? 'AI SFX Added to Timeline (A2): ${p.basename(outPath)}'
          : 'AI SFX Ready: ${p.basename(outPath)} (Click + Timeline to add)';
      if (mounted) {
        setState(() {
          _localStatus = doneMsg;
          _localProgress = 1.0;
          _localBusy = false;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
      await _deliverAudio(outPath);
      if (mounted) _refreshElevenLabsCredits();
    } catch (e) {
      final msg = SfxService.isCancelRequested ? 'Cancelled.' : '$e';
      if (mounted) {
        setState(() {
          _localStatus = msg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, msg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleSearchFreesound() async {
    if (_localBusy || widget.isProcessing) return;
    final key = _freesoundKeyCtrl.text.trim();
    if (key.isNotEmpty) {
      SfxService.freesoundApiKey = key;
      SfxService.saveSettings();
    }
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) {
      setState(() => _localStatus = 'Type a sound to search (e.g. typing, door open, whoosh).');
      return;
    }
    setState(() {
      _localBusy = true;
      _localProgress = 0.35;
      _localStatus = 'Searching Freesound for "$q"...';
    });
    try {
      final list = await SfxService.searchFreesound(
        query: q,
        cc0Only: _cc0Only,
      );
      if (!mounted) return;
      setState(() {
        _searchResults = list;
        _localStatus = list.isEmpty
            ? 'No sounds found for "$q" (try turning off CC0 filter).'
            : 'Found ${list.length} real SFX — Click ▶ to listen or + to add to Timeline!';
        _localProgress = 1.0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localStatus = '$e';
        _localProgress = 0.0;
      });
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleAddFreesoundItem(FreesoundResult item) async {
    if (_localBusy || widget.isProcessing) return;
    setState(() {
      _localBusy = true;
      _localProgress = 0.15;
      _localStatus = 'Downloading "${item.name}"...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.15);
    try {
      final outPath = await SfxService.downloadFreesoundPreview(
        item,
        onProgress: (m, pr) {
          if (!mounted) return;
          setState(() {
            _localStatus = m;
            _localProgress = pr;
          });
          widget.onStatusUpdate(true, m, pr);
        },
      );
      final doneMsg = 'Added "${item.name}" to Timeline (A2)!';
      if (mounted) {
        setState(() {
          _recordSfx(outPath, niceName: item.name);
          _localStatus = doneMsg;
          _localProgress = 1.0;
          _localBusy = false;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
      widget.onOutputReady(outPath);
      await widget.onAudioReady(outPath);
    } catch (e) {
      if (mounted) {
        setState(() {
          _localStatus = '$e';
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, '$e', 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleInstantSynth(QuickSynthPreset preset) async {
    if (_localBusy || widget.isProcessing) return;
    setState(() {
      _localBusy = true;
      _localProgress = 0.4;
      _localStatus = 'Synthesizing "${preset.label}" offline...';
    });
    try {
      final outPath = await SfxService.generateInstantSynthSfx(
        presetId: preset.id,
      );
      if (!mounted) return;
      await _deliverAudio(outPath, niceName: preset.label);
      final doneMsg = _autoAddToTimeline
          ? 'Instant SFX "${preset.label}" added to Timeline (A2)!'
          : 'Instant SFX "${preset.label}" ready!';
      setState(() {
        _localStatus = doneMsg;
        _localProgress = 1.0;
      });
      widget.onStatusUpdate(false, doneMsg, 1.0);
    } catch (e) {
      if (!mounted) return;
      setState(() => _localStatus = 'Synth Error: $e');
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleInstallOfflineAi() async {
    if (_localBusy || widget.isProcessing) return;
    setState(() {
      _localBusy = true;
      _localProgress = 0.04;
      _localStatus = 'Setting up Offline AI SFX Engine...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.04);
    try {
      final st = await SfxService.installOfflineAiEngine(
        onProgress: (m, pr) {
          if (!mounted) return;
          setState(() {
            _localStatus = m;
            _localProgress = pr;
          });
          widget.onStatusUpdate(true, m, pr);
        },
      );
      if (!mounted) return;
      setState(() {
        _offlineStatus = st;
        _localStatus = 'Offline AI SFX Engine Ready!';
        _localProgress = 1.0;
      });
      widget.onStatusUpdate(false, _localStatus, 1.0);
    } catch (e) {
      if (!mounted) return;
      final msg = SfxService.isCancelRequested ? 'Cancelled.' : '$e';
      setState(() {
        _localStatus = msg;
        _localProgress = 0.0;
      });
      widget.onStatusUpdate(false, msg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleGenerateOfflineAi() async {
    if (_localBusy || widget.isProcessing) return;
    final hf = _hfTokenCtrl.text.trim();
    if (hf != SfxService.huggingFaceToken) {
      SfxService.huggingFaceToken = hf;
      SfxService.saveSettings();
    }
    setState(() {
      _localBusy = true;
      _localProgress = 0.08;
      _localStatus = 'Generating Offline AI SFX...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.08);
    try {
      final outPath = await SfxService.generateOfflineAiSfx(
        prompt: _promptCtrl.text.trim(),
        durationSec: _offlineDurSec,
        onProgress: (m, pr) {
          if (!mounted) return;
          setState(() {
            _localStatus = m;
            _localProgress = pr;
          });
          widget.onStatusUpdate(true, m, pr);
        },
      );
      final doneMsg = _autoAddToTimeline
          ? 'Offline AI SFX added to Timeline (A2): ${p.basename(outPath)}'
          : 'Offline AI SFX Ready: ${p.basename(outPath)}';
      if (mounted) {
        setState(() {
          _localStatus = doneMsg;
          _localProgress = 1.0;
          _localBusy = false;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
      await _deliverAudio(outPath);
    } catch (e) {
      final msg = SfxService.isCancelRequested ? 'Cancelled.' : '$e';
      if (mounted) {
        setState(() {
          _localStatus = msg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, msg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Widget _buildModePill({
    required String id,
    required String label,
    required IconData icon,
    required Color accent,
    required bool busy,
  }) {
    final th = StudioTheme.current;
    final active = _activeTab == id;
    return Expanded(
      child: InkWell(
        onTap: busy ? null : () => setState(() => _activeTab = id),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5.5, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? accent.withAlpha(38) : th.bgInput,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? accent : th.border,
              width: active ? 1.2 : 0.85,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 11.5, color: active ? accent : Colors.white54),
              const SizedBox(width: 3.5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.0,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active ? Colors.white : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickPromptsStrip(bool busy, {bool fillSearch = false}) {
    final th = StudioTheme.current;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final qp in _quickPrompts)
          InkWell(
            onTap: busy
                ? null
                : () {
                    setState(() {
                      if (fillSearch) {
                        _searchCtrl.text = qp.label.toLowerCase();
                      } else {
                        _promptCtrl.text = qp.prompt;
                      }
                    });
                  },
            borderRadius: BorderRadius.circular(5),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
              decoration: BoxDecoration(
                color: th.bgInput,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: th.border),
              ),
              child: Text(
                qp.label,
                style: const TextStyle(fontSize: 8.8, color: Colors.white70),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildElevenLabsBody(bool busy) {
    final th = StudioTheme.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // API Key row + live remaining credits badge
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.key_rounded,
                      size: 12, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'ElevenLabs API Key (Free: 10,000 credits/mo)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.0,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                  if (_elCredits != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withAlpha(32),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${_elCredits!.remaining} left',
                        style: const TextStyle(
                          fontSize: 8.3,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF6EE7B7),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _elevenKeyCtrl,
                      enabled: !busy,
                      obscureText: true,
                      style: const TextStyle(
                        fontSize: 10,
                        fontFamily: 'Consolas',
                        color: Colors.white,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFF070B14),
                        hintText: 'sk_... (elevenlabs.io → API Keys)',
                        hintStyle: const TextStyle(
                            fontSize: 9, color: Colors.white38),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  ElevatedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            SfxService.elevenLabsApiKey =
                                _elevenKeyCtrl.text.trim();
                            SfxService.saveSettings();
                            setState(() => _localStatus =
                                'Saved ElevenLabs API Key! Checking credits...');
                            await _refreshElevenLabsCredits();
                            if (mounted) {
                              setState(() => _localStatus = _elCredits != null
                                  ? 'Connected! ${_elCredits!.remaining}/${_elCredits!.limit} monthly credits available.'
                                  : 'API Key saved locally.');
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    child: const Text(
                      'Save',
                      style:
                          TextStyle(fontSize: 9.2, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // Prompt input
        TextField(
          controller: _promptCtrl,
          enabled: !busy,
          maxLines: 2,
          style: const TextStyle(fontSize: 10.8, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: th.bgInput,
            labelText: 'Describe Sound Effect (English Prompt)',
            hintText: 'e.g. wooden door creaking open, fast typing sound...',
            hintStyle: const TextStyle(fontSize: 9.5, color: Colors.white38),
            contentPadding: const EdgeInsets.all(8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: th.border),
            ),
          ),
        ),
        const SizedBox(height: 5),
        _buildQuickPromptsStrip(busy),
        const SizedBox(height: 7),

        // Duration + Influence row
        Row(
          children: [
            InkWell(
              onTap: busy
                  ? null
                  : () => setState(() => _autoDuration = !_autoDuration),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.5, vertical: 4.5),
                decoration: BoxDecoration(
                  color: _autoDuration
                      ? const Color(0xFFF59E0B).withAlpha(32)
                      : th.bgInput,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _autoDuration
                        ? const Color(0xFFFBBF24)
                        : th.border,
                  ),
                ),
                child: Text(
                  _autoDuration ? 'Auto Len' : '${_durationSec.toStringAsFixed(1)}s',
                  style: const TextStyle(
                    fontSize: 9.2,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _autoDuration
                  ? const Text(
                      'Auto chooses natural SFX length (~200 credits)',
                      style: TextStyle(fontSize: 8.8, color: Colors.white54),
                    )
                  : SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 5.5),
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(
                        value: _durationSec,
                        min: 0.5,
                        max: 12.0,
                        divisions: 23,
                        activeColor: const Color(0xFFF59E0B),
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _durationSec = v),
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 7),

        ElevatedButton.icon(
          onPressed: busy ? null : _handleGenerateElevenLabs,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFF59E0B),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 8),
            minimumSize: const Size(0, 32),
          ),
          icon: Icon(
            _localBusy
                ? Icons.hourglass_top_rounded
                : Icons.graphic_eq_rounded,
            size: 14.5,
          ),
          label: Text(
            _localBusy
                ? 'Generating (${(_localProgress * 100).round()}%)...'
                : 'Generate AI SFX (ElevenLabs)',
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Widget _buildFreesoundSearchBody(bool busy) {
    final th = StudioTheme.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Free Freesound API Key row
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.public_rounded,
                      size: 12, color: Color(0xFF38BDF8)),
                  SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Freesound Free Key (600,000+ Real SFX • Unlimited)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.0,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _freesoundKeyCtrl,
                      enabled: !busy,
                      obscureText: true,
                      style: const TextStyle(
                        fontSize: 10,
                        fontFamily: 'Consolas',
                        color: Colors.white,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFF070B14),
                        hintText: 'Free key at freesound.org/apiv2/apply',
                        hintStyle: const TextStyle(
                            fontSize: 9, color: Colors.white38),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  ElevatedButton(
                    onPressed: busy
                        ? null
                        : () {
                            SfxService.freesoundApiKey =
                                _freesoundKeyCtrl.text.trim();
                            SfxService.saveSettings();
                            setState(() => _localStatus =
                                'Freesound API Key saved! Search any sound below.');
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06B6D4),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    child: const Text(
                      'Save',
                      style:
                          TextStyle(fontSize: 9.2, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // Search input + CC0 filter
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 10.8, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: th.bgInput,
                  hintText: 'Search SFX (e.g. typing, door open, whoosh)...',
                  hintStyle:
                      const TextStyle(fontSize: 9.5, color: Colors.white38),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 15, color: Colors.white54),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(color: th.border),
                  ),
                ),
                onSubmitted: (_) => _handleSearchFreesound(),
              ),
            ),
            const SizedBox(width: 5),
            ElevatedButton(
              onPressed: busy ? null : _handleSearchFreesound,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: const Size(0, 32),
              ),
              child: const Text(
                'Search',
                style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            InkWell(
              onTap: busy ? null : () => setState(() => _cc0Only = !_cc0Only),
              borderRadius: BorderRadius.circular(5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _cc0Only
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 13.5,
                    color: _cc0Only ? const Color(0xFF4ADE80) : Colors.white54,
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'CC0 Only (100% Copyright-Free for YouTube)',
                    style: TextStyle(fontSize: 9.0, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        _buildQuickPromptsStrip(busy, fillSearch: true),

        if (_searchResults.isNotEmpty) ...[
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _searchResults.length,
              itemBuilder: (ctx, i) {
                final item = _searchResults[i];
                final playKey = 'fs_${item.id}';
                final playing = _isPreviewPlaying && _playingKey == playKey;
                return Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(
                    color: th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: playing ? const Color(0xFF22D3EE) : th.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: () =>
                            _togglePreviewAudio(playKey, item.bestPreviewUrl),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: playing
                                ? const Color(0xFF06B6D4)
                                : Colors.white12,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            playing
                                ? Icons.stop_rounded
                                : Icons.play_arrow_rounded,
                            size: 13.5,
                            color: playing ? Colors.black : Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.6,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              '${item.formattedDuration} • ${item.isCc0 ? "CC0 Free" : "CC-BY"} • ${item.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 8.2,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 5),
                      InkWell(
                        onTap:
                            busy ? null : () => _handleAddFreesoundItem(item),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6.5, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withAlpha(38),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: const Color(0xFF34D399).withAlpha(150)),
                          ),
                          child: const Text(
                            '+ A2',
                            style: TextStyle(
                              fontSize: 8.6,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF6EE7B7),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOfflineBody(bool busy) {
    final th = StudioTheme.current;
    final aiReady = _offlineStatus?.isReady ?? false;
    final needsHf = SfxService.offlineModelId.contains('stable-audio');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // SECTION A: Instant 0-MB Built-in Editor SFX Synthesizer
        const Row(
          children: [
            Icon(Icons.bolt_rounded, size: 12.5, color: Color(0xFF4ADE80)),
            SizedBox(width: 4),
            Text(
              'Instant Built-In SFX (0 MB • 100% Offline)',
              style: TextStyle(
                fontSize: 9.6,
                fontWeight: FontWeight.bold,
                color: Color(0xFF86EFAC),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final pr in SfxService.quickSynthPresets)
              InkWell(
                onTap: busy ? null : () => _handleInstantSynth(pr),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withAlpha(24),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFF34D399).withAlpha(105)),
                  ),
                  child: Text(
                    pr.label,
                    style: const TextStyle(
                      fontSize: 9.0,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),

        // SECTION B: On-Demand Local Offline AI SFX Model (AudioLDM2 / Stable Audio Open Small)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1020),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: const Color(0xFFA855F7).withAlpha(110)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.memory_rounded,
                      size: 13, color: Color(0xFFC084FC)),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'Offline AI SFX Model (Unlimited • Any Prompt)',
                      style: TextStyle(
                        fontSize: 9.6,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: _checkingOffline
                          ? Colors.white10
                          : (aiReady
                              ? const Color(0xFF10B981).withAlpha(36)
                              : const Color(0xFFF59E0B).withAlpha(34)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _checkingOffline
                          ? '...'
                          : (aiReady ? 'Ready' : 'Not Installed'),
                      style: TextStyle(
                        fontSize: 8.2,
                        fontWeight: FontWeight.bold,
                        color: aiReady
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFFFDE68A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: SfxService.offlineModelId,
                isDense: true,
                isExpanded: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 9.8, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Offline AI Model',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                ),
                items: [
                  for (final e in SfxService.offlineModelOptions.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() {
                          SfxService.offlineModelId = v;
                          SfxService.saveSettings();
                        });
                      },
              ),
              if (needsHf) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _hfTokenCtrl,
                  enabled: !busy,
                  obscureText: true,
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontFamily: 'Consolas',
                    color: Colors.white,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: th.bgInput,
                    labelText: 'Free Hugging Face Token (hf_...)',
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(5),
                      borderSide: BorderSide(color: th.border),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              if (!aiReady)
                ElevatedButton.icon(
                  onPressed: busy ? null : _handleInstallOfflineAi,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFA855F7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 14),
                  label: const Text(
                    'Install Offline AI SFX Engine (On-Demand)',
                    style:
                        TextStyle(fontSize: 9.6, fontWeight: FontWeight.bold),
                  ),
                )
              else ...[
                TextField(
                  controller: _promptCtrl,
                  enabled: !busy,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: th.bgInput,
                    labelText: 'Custom Offline AI SFX Prompt',
                    hintText: 'e.g. door creaking open, rain thunder, typing...',
                    contentPadding: const EdgeInsets.all(7),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(color: th.border),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text(
                      'Length: ${_offlineDurSec.toStringAsFixed(1)}s',
                      style:
                          const TextStyle(fontSize: 9.2, color: Colors.white70),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: _offlineDurSec,
                          min: 1.5,
                          max: 10.0,
                          divisions: 17,
                          activeColor: const Color(0xFFA855F7),
                          onChanged: busy
                              ? null
                              : (v) => setState(() => _offlineDurSec = v),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: 'Remove Offline AI Engine to free disk space',
                      child: InkWell(
                        onTap: busy
                            ? null
                            : () async {
                                await SfxService.uninstallOfflineAiEngine();
                                await _refreshOfflineStatus();
                              },
                        child: const Icon(Icons.delete_outline_rounded,
                            size: 14, color: Colors.white38),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ElevatedButton.icon(
                  onPressed: busy ? null : _handleGenerateOfflineAi,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFA855F7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 7.5),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                  label: Text(
                    _localBusy
                        ? 'Synthesizing (${(_localProgress * 100).round()}%)...'
                        : 'Generate Custom Offline AI SFX',
                    style: const TextStyle(
                        fontSize: 9.6, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = _localBusy || widget.isProcessing;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFFF59E0B).withAlpha(110),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // HEADER
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF59E0B), Color(0xFFEC4899)],
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.graphic_eq_rounded,
                    size: 13.5, color: Colors.black),
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Sound Effects Studio',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'ElevenLabs AI • Freesound Search • Offline AI & Synth',
                      style: TextStyle(fontSize: 8.8, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: 'Automatically place generated SFX on A2 at Playhead',
                child: InkWell(
                  onTap: busy
                      ? null
                      : () => setState(
                          () => _autoAddToTimeline = !_autoAddToTimeline),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: _autoAddToTimeline
                          ? const Color(0xFF10B981).withAlpha(32)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _autoAddToTimeline
                            ? const Color(0xFF34D399)
                            : Colors.white24,
                      ),
                    ),
                    child: Text(
                      _autoAddToTimeline ? 'Auto A2' : 'Manual',
                      style: TextStyle(
                        fontSize: 8.2,
                        fontWeight: FontWeight.bold,
                        color: _autoAddToTimeline
                            ? const Color(0xFF6EE7B7)
                            : Colors.white54,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 3 MODE TABS
          Row(
            children: [
              _buildModePill(
                id: 'elevenlabs',
                label: 'AI (API)',
                icon: Icons.auto_awesome_rounded,
                accent: const Color(0xFFF59E0B),
                busy: busy,
              ),
              const SizedBox(width: 4),
              _buildModePill(
                id: 'search',
                label: 'Search SFX',
                icon: Icons.search_rounded,
                accent: const Color(0xFF06B6D4),
                busy: busy,
              ),
              const SizedBox(width: 4),
              _buildModePill(
                id: 'offline',
                label: 'Offline',
                icon: Icons.offline_bolt_rounded,
                accent: const Color(0xFFA855F7),
                busy: busy,
              ),
            ],
          ),
          const SizedBox(height: 8),

          // ACTIVE TAB BODY
          if (_activeTab == 'elevenlabs')
            _buildElevenLabsBody(busy)
          else if (_activeTab == 'search')
            _buildFreesoundSearchBody(busy)
          else
            _buildOfflineBody(busy),

          // PROGRESS & STATUS
          if (_localBusy && _localProgress > 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _localProgress.clamp(0.05, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white12,
                      color: const Color(0xFFF59E0B),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () {
                    SfxService.cancelActiveTask();
                    setState(() {
                      _localBusy = false;
                      _localStatus = 'Cancelled.';
                    });
                    widget.onStatusUpdate(false, 'Cancelled.', 0.0);
                  },
                  child: const Text(
                    'Stop',
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_localStatus.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              _localStatus,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 8.8, color: Color(0xFFFDE68A)),
            ),
          ],

          // RECENTLY GENERATED SFX MINI-TRAY
          if (_recentSfx.isNotEmpty) ...[
            const SizedBox(height: 7),
            const Text(
              'Recent SFX (Click ▶ to Preview • + A2 to Insert):',
              style: TextStyle(
                fontSize: 8.6,
                fontWeight: FontWeight.bold,
                color: Colors.white54,
              ),
            ),
            const SizedBox(height: 4),
            for (final rec in _recentSfx.take(4))
              Container(
                margin: const EdgeInsets.only(bottom: 3.5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.5, vertical: 4),
                decoration: BoxDecoration(
                  color: th.bgInput,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: th.border),
                ),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () => _togglePreviewAudio(rec.path, rec.path),
                      child: Icon(
                        (_isPreviewPlaying && _playingKey == rec.path)
                            ? Icons.stop_circle_rounded
                            : Icons.play_circle_filled_rounded,
                        size: 16,
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        rec.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 9.2, color: Colors.white),
                      ),
                    ),
                    InkWell(
                      onTap: busy || !File(rec.path).existsSync()
                          ? null
                          : () => widget.onAudioReady(rec.path),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5.5, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withAlpha(35),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '+ A2',
                          style: TextStyle(
                            fontSize: 8.4,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF6EE7B7),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
