import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide ShortcutRegistry;
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import '../services/ai_tools_service.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/properties_panel.dart';
import '../widgets/timeline_panel.dart';
import '../widgets/ai_tools_tab.dart';
import '../widgets/shortcut_handler.dart';

class _MediaPoolItem {
  final String id;
  final String path;
  final String name;
  final String kind; // video, audio, image, srt, black_video, sequence
  String binName;
  double? durationSec;
  String resolution;
  double? fps;
  int fileSizeBytes;
  String extraInfo;

  _MediaPoolItem({
    required this.id,
    required this.path,
    required this.name,
    required this.kind,
    required this.binName,
    this.durationSec,
    this.resolution = '',
    this.fps,
    this.fileSizeBytes = 0,
    this.extraInfo = '',
  });

  String get formattedDuration {
    if (kind == 'image') return 'IMG';
    if (kind == 'srt') return 'SRT';
    if (durationSec == null) {
      return kind == 'sequence' ? '00:00' : '--:--';
    }
    final totalSec = durationSec!.round().clamp(0, 359999);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  String get formattedSize {
    if (fileSizeBytes <= 0) return '—';
    if (fileSizeBytes < 1024) return '${fileSizeBytes}B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    if (fileSizeBytes < 1024 * 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get specsSummary {
    final parts = <String>[];
    if (resolution.isNotEmpty) parts.add(resolution);
    if (fps != null && fps! > 0) parts.add('${fps!.round()}fps');
    if (extraInfo.isNotEmpty) parts.add(extraInfo);
    if (parts.isEmpty) return kind.toUpperCase();
    return parts.join(' • ');
  }
}

class _SequenceData {
  final String id;
  String name;
  List<VideoClipItem> clips;
  String? selectedClipId;
  String selectedClipTarget;
  List<TimelineLayer> layers;
  Map<String, LayerStyle> layerStyles;
  Map<String, String> layerFontFamilies;
  String? selectedLayerId;
  List<CaptionItem> captions;
  List<CaptionItem> rawCaptions;
  String? selectedCaptionId;
  CaptionTrackStyle captionStyle;
  List<CaptionTrackData> extraCaptionTracks;
  String activeCaptionTrackId;
  List<TimelineMarker> markers;
  String? activeSrtPath;
  String aspectRatioMode;
  String aspectFitMode;
  double fps;
  double videoAspectRatio;
  String resolutionBadge;
  String? previewPath;
  Duration currentPos;
  Duration totalDur;
  double brightness;
  double contrast;
  double saturation;
  List<ProjectSnapshot> undoStack;
  List<ProjectSnapshot> redoStack;

  _SequenceData({
    required this.id,
    required this.name,
    List<VideoClipItem>? clips,
    this.selectedClipId,
    this.selectedClipTarget = 'video',
    List<TimelineLayer>? layers,
    Map<String, LayerStyle>? layerStyles,
    Map<String, String>? layerFontFamilies,
    this.selectedLayerId,
    List<CaptionItem>? captions,
    List<CaptionItem>? rawCaptions,
    this.selectedCaptionId,
    CaptionTrackStyle? captionStyle,
    List<CaptionTrackData>? extraCaptionTracks,
    this.activeCaptionTrackId = 'C1',
    List<TimelineMarker>? markers,
    this.activeSrtPath,
    this.aspectRatioMode = 'auto',
    this.aspectFitMode = 'fit',
    this.fps = 30.0,
    this.videoAspectRatio = 16.0 / 9.0,
    this.resolutionBadge = '',
    this.previewPath,
    this.currentPos = Duration.zero,
    this.totalDur = const Duration(seconds: 30),
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
    List<ProjectSnapshot>? undoStack,
    List<ProjectSnapshot>? redoStack,
  })  : clips = clips ?? [],
        layers = layers ?? [],
        layerStyles = layerStyles ?? {},
        layerFontFamilies = layerFontFamilies ?? {},
        captions = captions ?? [],
        rawCaptions = rawCaptions ?? [],
        captionStyle = captionStyle ?? CaptionTrackStyle(),
        extraCaptionTracks = extraCaptionTracks ?? [],
        markers = markers ?? [],
        undoStack = undoStack ?? [],
        redoStack = redoStack ?? [];
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final List<VideoClipItem> _clips = [];
  String? _selectedClipId;
  String _selectedClipTarget = 'video';

  final List<TimelineLayer> _layers = [];
  final Map<String, LayerStyle> _layerStyles = {};
  final Map<String, String> _layerFontFamilies = {};
  String? _selectedLayerId;

  // Isolated Project Media Pool (Resources Panel) & Bins (Premiere Pro Style)
  final List<_MediaPoolItem> _mediaPool = [];
  final List<String> _bins = ['Main Bin'];
  String _activeBinFilter = 'ALL';
  final TextEditingController _resourceSearchController =
      TextEditingController();
  String _resourceSearchQuery = '';
  String _resourceKindFilter = 'all'; // all, video, audio, image, srt, sequence
  String _resourceSortBy = 'name'; // name, duration, size, kind
  bool _resourceSortAsc = true;
  String _resourceViewMode = 'list'; // list, grid
  double _resourceZoom = 0.35; // 0.0..1.0 scales row height or grid card size
  String? _selectedResourceId;
  double _resourcesPanelWidth = 315.0;
  double _inspectorPanelWidth = 365.0;
  final ScrollController _resourceVerticalScrollCtrl = ScrollController();
  final ScrollController _resourceHorizontalScrollCtrl = ScrollController();

  // Non-Destructive C1 Captions Track & Timeline Markers
  final List<CaptionItem> _captions = [];
  final List<CaptionItem> _rawCaptions = [];
  bool _isDownloadingFonts = false;
  String? _selectedCaptionId;
  int _captionListRev = 0;
  final List<TimelineMarker> _markers = [];
  int _nestCounter = 1;
  CaptionTrackStyle _captionStyle = CaptionTrackStyle();
  String? _activeSrtPath;
  String? _loadedCaptionFontFamily;
  final List<CaptionTrackData> _extraCaptionTracks = [];
  String _activeCaptionTrackId = 'C1';
  final Map<String, String> _extraCaptionFontFamilies = {};
  String? _loadedTextFontFamily;

  final List<ProjectSnapshot> _undoStack = [];
  final List<ProjectSnapshot> _redoStack = [];

  bool _isProcessing = false;
  bool _isCaptioning = false;
  bool _isDragging = false;
  bool _batchMode = true;
  bool _autoDucking = true;
  bool _isFullScreen = false;
  bool _showResourcesPanel = true;
  bool _showStatusCard = false;
  String _gpuMode = 'cpu';

  double _progress = 0.0;
  int _selectedTab = 0;
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready.';

  late final AnimationController _spinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _playSub;

  Duration _currentPos = Duration.zero;
  Duration _totalDur = const Duration(seconds: 30);
  double _currentVideoFps = 30.0;
  double _videoAspectRatio = 16.0 / 9.0;
  String _aspectRatioMode = 'auto'; // auto, 16:9, 9:16, 1:1
  String _aspectFitMode = 'fit'; // fit (black bars), crop (fill), blur (reels bg)
  final List<_SequenceData> _sequences = [];
  int _activeSequenceIndex = 0;
  String _activeSequenceName = 'Sequence 01';
  int _sequenceCounter = 1;
  String _videoResolutionBadge = '';
  bool _isPlaying = false;
  DateTime _seekLockUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _virtualPlayTimer;
  double _volume = 100.0;
  double _lastVolume = 100.0;
  double _pixelsPerSecond = 24.0;
  double _timelineHeightFraction = 0.40;

  final _propTextController = TextEditingController();
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  String _selectedTransition = 'dissolve';
  double _transitionDuration = 1.0;

  final _textController = TextEditingController(text: 'FFmpeg Studio');
  String _textPosition = 'bottom';
  String _textColor = '#FFFFFF';
  double _textSize = 48;
  String _selectedFontName = 'Arial';
  String? _customFontPath;
  String _textAlign = 'center';
  String _textCase = 'normal';
  double _letterSpacing = 0.0;
  double _lineSpacing = 1.2;
  double _textBgOpacity = 0.55;
  bool _textIsBold = true;
  bool _textHasStroke = false;
  String _textStrokeColor = '#000000';
  double _textStrokeWidth = 2.0;

  String _whisperLang = 'auto';
  String _whisperModel = 'small';
  int _maxWordsPerCaption = 4;
  String _karaokeHighlightColor = '#06B6D4';

  bool _geminiProofread = false;
  final TextEditingController _geminiKeyController =
      TextEditingController(text: AiToolsService.geminiApiKey);

  String _selectedColorPreset = 'Default (Reset)';
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;

  double _selectedSpeed = 2.0;
  int _selectedHeight = 720;
  String _selectedRotate = '90_cw';
  String _selectedAudioFormat = 'mp3';
  double _selectedVolume = 2.0;
  int _compressCrf = 28;
  String _targetFormat = 'mp4';
  String _selectedExportPreset = 'youtube_1080p';

  bool _isTextWatermark = false;
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';
  double _logoWidth = 150;
  final _wmTextController = TextEditingController(text: '© My Channel');
  double _wmTextSize = 36;
  double _wmOpacity = 0.6;
  String _wmTextColor = '#FFFFFF';

  String? _replaceAudioPath;

  bool get _isAnyBusy => _isProcessing || _isCaptioning || _isDownloadingFonts;

  double get _effectivePreviewRatio {
    switch (_aspectRatioMode) {
      case '16:9':
        return 16.0 / 9.0;
      case '9:16':
        return 9.0 / 16.0;
      case '1:1':
        return 1.0;
      default:
        return _videoAspectRatio;
    }
  }

  bool get _isAudioOnlyPreview {
    if (_clips.isNotEmpty || _previewPath == null) return false;
    final ext = p.extension(_previewPath!).toLowerCase();
    return const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'}
        .contains(ext);
  }

  void _syncSpinner() {
    if (_isAnyBusy) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else {
      if (_spinCtrl.isAnimating) {
        _spinCtrl.stop();
        _spinCtrl.reset();
      }
    }
  }

  Future<String?> _registerLocalFont(String fontPath) async {
    try {
      final file = File(fontPath);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      final familyName = 'custom_font_${DateTime.now().microsecondsSinceEpoch}';
      final loader = FontLoader(familyName)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      return familyName;
    } catch (e) {
      _setStatus('Font load error: $e');
      return null;
    }
  }

  CaptionTrackData? _findExtraCaptionTrack(String trackId) {
    for (final t in _extraCaptionTracks) {
      if (t.id == trackId) return t;
    }
    return null;
  }

  CaptionTrackData? get _activeExtraCaptionTrack =>
      _activeCaptionTrackId == 'C1'
          ? null
          : _findExtraCaptionTrack(_activeCaptionTrackId);

  List<CaptionItem> get _editingCaptions =>
      _activeExtraCaptionTrack?.captions ?? _captions;

  List<CaptionItem> get _editingRawCaptions =>
      _activeExtraCaptionTrack?.rawCaptions ?? _rawCaptions;

  CaptionTrackStyle get _editingCaptionStyle =>
      _activeExtraCaptionTrack?.style ?? _captionStyle;

  String? get _editingCaptionFontFamily => _activeCaptionTrackId == 'C1'
      ? _loadedCaptionFontFamily
      : _extraCaptionFontFamilies[_activeCaptionTrackId];

  String get _editingCaptionLang =>
      _activeExtraCaptionTrack?.languageCode ?? _whisperLang;

  int get _editingMaxWords =>
      _activeExtraCaptionTrack?.maxWordsPerLine ?? _maxWordsPerCaption;

  Color _captionTrackColor(String trackId) {
    if (trackId == 'C3') return const Color(0xFFF472B6);
    if (trackId == 'C2') return const Color(0xFF22D3EE);
    return const Color(0xFFFACC15);
  }

  Future<void> _syncCaptionFontPreview({String? trackId}) async {
    Future<void> loadFor(String tid, CaptionTrackStyle st) async {
      final fPath = st.customFontPath ??
          StudioFontManager.resolvePath(st.fontPresetName);
      if (fPath == null || fPath.isEmpty) return;
      final fam = await StudioFontManager.loadFontFamily(fPath);
      if (mounted && fam != null) {
        setState(() {
          if (tid == 'C1') {
            _loadedCaptionFontFamily = fam;
          } else {
            _extraCaptionFontFamilies[tid] = fam;
          }
        });
      }
    }

    if (trackId == null || trackId == 'C1') {
      await loadFor('C1', _captionStyle);
    }
    for (final t in _extraCaptionTracks) {
      if (trackId == null || trackId == t.id) {
        await loadFor(t.id, t.style);
      }
    }
  }

  Future<void> _syncTextFontPreview({TimelineLayer? layer}) async {
    final fPath = layer?.fontPath ??
        _customFontPath ??
        StudioFontManager.resolvePath(_selectedFontName);
    if (fPath == null || fPath.isEmpty) return;
    final fam = await StudioFontManager.loadFontFamily(fPath);
    if (mounted && fam != null) {
      setState(() {
        if (layer != null) {
          _layerFontFamilies[layer.id] = fam;
        } else {
          _loadedTextFontFamily = fam;
          final sel = _selectedLayer;
          if (sel != null && sel.type == 'text') {
            _layerFontFamilies[sel.id] = fam;
          }
        }
      });
    }
  }

  Future<void> _loadCustomCaptionFont(String fontPath) async {
    final fam = await StudioFontManager.loadFontFamily(fontPath) ??
        await _registerLocalFont(fontPath);
    if (fam != null && mounted) {
      final tid = _activeCaptionTrackId;
      final st = _editingCaptionStyle;
      setState(() {
        st.customFontPath = fontPath;
        st.fontPresetName = StudioFontManager.displayNameForPath(fontPath);
        if (tid == 'C1') {
          _loadedCaptionFontFamily = fam;
        } else {
          _extraCaptionFontFamilies[tid] = fam;
        }
        _statusMessage = '$tid font loaded: ${p.basename(fontPath)}';
      });
    }
  }

  Future<void> _loadCustomTextFont(String fontPath) async {
    final fam = await StudioFontManager.loadFontFamily(fontPath) ??
        await _registerLocalFont(fontPath);
    if (fam != null && mounted) {
      setState(() {
        _customFontPath = fontPath;
        _selectedFontName = StudioFontManager.displayNameForPath(fontPath);
        _loadedTextFontFamily = fam;
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'text') {
          sel.fontPath = fontPath;
          _layerFontFamilies[sel.id] = fam;
        }
        _statusMessage = 'Text font loaded: ${p.basename(fontPath)}';
      });
    }
  }

  Future<void> _openCaptionFontPicker() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final st = _editingCaptionStyle;
    final lang = _editingCaptionLang;
    final initialCat = st.isRtl
        ? 'urdu'
        : (AiToolsService.isDevanagariLanguage(lang) ? 'hindi' : 'all');
    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: st.fontPresetName,
      currentFontPath:
          st.customFontPath ?? StudioFontManager.resolvePath(st.fontPresetName),
      initialCategory: initialCat,
      onPickCustomTtf: () => _pickSingleFile(
        FileType.custom,
        ['ttf', 'otf'],
        (path) => _loadCustomCaptionFont(path),
      ),
    );
    if (picked == null || picked.localPath == null) return;
    final fam = await StudioFontManager.loadFontFamily(picked.localPath);
    if (!mounted) return;
    setState(() {
      st.fontPresetName = picked.name;
      st.customFontPath = picked.localPath;
      if (tid == 'C1') {
        _loadedCaptionFontFamily = fam;
      } else if (fam != null) {
        _extraCaptionFontFamilies[tid] = fam;
      }
      _statusMessage = '$tid font: ${picked.name} (Live Preview Ready)';
    });
  }

  Future<String?> _pickLanguageDialog({
    String? currentCode,
    String title = 'Caption Language',
    bool excludeAuto = false,
  }) async {
    final th = StudioTheme.current;
    final searchCtrl = TextEditingController();
    String query = '';
    String tab = 'popular'; // 'popular', 'regional', 'roman', 'all'
    final activeCode = currentCode ?? _editingCaptionLang;

    final picked = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final entries = AiToolsService.supportedLanguages.entries
              .where((e) => !excludeAuto || e.key != 'auto')
              .toList();
          final q = query.trim().toLowerCase();

          final filtered = entries.where((e) {
            if (q.isNotEmpty) {
              return e.key.toLowerCase().contains(q) ||
                  e.value.toLowerCase().contains(q);
            }
            if (tab == 'popular') {
              return AiToolsService.popularLanguageCodes.contains(e.key);
            }
            if (tab == 'regional') {
              return AiToolsService.regionalLanguageCodes.contains(e.key);
            }
            if (tab == 'roman') {
              return AiToolsService.isRomanMode(e.key);
            }
            return true;
          }).toList();

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 13, 12, 8),
            contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            title: Row(
              children: [
                Icon(Icons.translate_rounded, size: 18, color: th.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$title (${entries.length} Modes)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: th.textPrimary,
                        ),
                      ),
                      Text(
                        'All 99 Whisper Languages + Saraiki, Pashto, Sindhi, Punjabi, Bengali, Marathi & Roman Modes',
                        style: TextStyle(fontSize: 9.5, color: th.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(ctx, null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              height: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 32,
                    child: TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      style: const TextStyle(fontSize: 11.5, color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        hintText:
                            'Search language (e.g. Saraiki, Pashto, Sindhi, Roman, Bengali, Japanese)...',
                        hintStyle: const TextStyle(
                            fontSize: 10.5, color: Colors.white38),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 16, color: Colors.white54),
                        suffixIcon: query.isNotEmpty
                            ? IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.close_rounded, size: 15),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDialogState(() => query = '');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                      onChanged: (v) => setDialogState(() => query = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final opt in const [
                        (id: 'popular', label: 'Popular'),
                        (id: 'regional', label: 'Regional (South Asia)'),
                        (id: 'roman', label: 'Roman (ABC)'),
                        (id: 'all', label: 'All 99+'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: InkWell(
                            onTap: () => setDialogState(() => tab = opt.id),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4.5),
                              decoration: BoxDecoration(
                                color: tab == opt.id
                                    ? th.accent.withAlpha(36)
                                    : th.bgInput,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tab == opt.id ? th.accent : th.border,
                                  width: tab == opt.id ? 1.2 : 0.9,
                                ),
                              ),
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: tab == opt.id
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: tab == opt.id
                                      ? th.accentSoft
                                      : th.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No language matches "$query"',
                              style: TextStyle(
                                  fontSize: 11.5, color: th.textMuted),
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (c, i) {
                              final item = filtered[i];
                              final isSel = item.key == activeCode;
                              final isRoman =
                                  AiToolsService.isRomanMode(item.key);
                              final isRtl =
                                  AiToolsService.isRtlLanguage(item.key);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? th.accent.withAlpha(28)
                                      : th.bgInput,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: isSel ? th.accent : th.border,
                                    width: isSel ? 1.3 : 0.85,
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () => Navigator.pop(ctx, item.key),
                                  borderRadius: BorderRadius.circular(7),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 7),
                                    child: Row(
                                      children: [
                                        if (isSel) ...[
                                          Icon(Icons.check_circle_rounded,
                                              size: 13.5, color: th.accent),
                                          const SizedBox(width: 6),
                                        ],
                                        Expanded(
                                          child: Text(
                                            item.value,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: isSel
                                                  ? FontWeight.bold
                                                  : FontWeight.w500,
                                              color: th.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (isRoman)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(right: 5),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF06B6D4)
                                                  .withAlpha(32),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'ROMAN',
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF22D3EE),
                                              ),
                                            ),
                                          ),
                                        if (isRtl)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(right: 5),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF22C55E)
                                                  .withAlpha(32),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'RTL',
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF4ADE80),
                                              ),
                                            ),
                                          ),
                                        Text(
                                          item.key,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontFamily: 'Consolas',
                                            color: th.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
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

    searchCtrl.dispose();
    return picked;
  }

  void _applySmartFontForLanguage(CaptionTrackStyle st, String langCode) {
    final isRtl = AiToolsService.isRtlLanguage(langCode);
    st.isRtl = isRtl;
    if (isRtl) {
      final nastaliq = StudioFontManager.resolvePath('Noto Nastaliq Urdu');
      final amiri = StudioFontManager.resolvePath('Amiri Bold (Urdu/Arabic)');
      final preferred = (langCode == 'ar' || langCode == 'ps')
          ? (amiri ?? nastaliq)
          : (nastaliq ?? amiri);
      st.fontPresetName = preferred != null
          ? StudioFontManager.displayNameForPath(preferred)
          : 'Tahoma (Urdu/Arabic)';
      st.customFontPath = preferred;
    } else if (AiToolsService.isDevanagariLanguage(langCode)) {
      final dev = StudioFontManager.resolvePath('Noto Sans Devanagari Bold');
      st.fontPresetName =
          dev != null ? 'Noto Sans Devanagari Bold' : 'Tahoma (Urdu/Arabic)';
      st.customFontPath = dev;
    } else {
      final mont = StudioFontManager.resolvePath('Montserrat Bold') ??
          StudioFontManager.resolvePath('Poppins ExtraBold (CapCut)');
      if (mont != null) {
        st.fontPresetName = StudioFontManager.displayNameForPath(mont);
        st.customFontPath = mont;
      } else {
        st.fontPresetName = 'Arial Bold';
        st.customFontPath = StudioFontManager.resolvePath('Arial Bold');
      }
    }
  }

  Future<void> _openLanguagePicker() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final picked = await _pickLanguageDialog(
      currentCode: _editingCaptionLang,
      title: '$tid Caption Language',
      excludeAuto: tid != 'C1',
    );
    if (picked == null || !mounted) return;

    setState(() {
      final extra = _activeExtraCaptionTrack;
      if (extra != null) {
        extra.languageCode = picked;
        _applySmartFontForLanguage(extra.style, picked);
      } else {
        _whisperLang = picked;
        _applySmartFontForLanguage(_captionStyle, picked);
      }
      final label = AiToolsService.supportedLanguages[picked] ?? picked;
      _statusMessage = '$tid language: $label';
    });
    await _syncCaptionFontPreview(trackId: tid);
  }

  /// Adds an empty extra caption track (C2 or C3) and switches to it
  void _addExtraCaptionTrack({String? preferredId}) {
    if (_extraCaptionTracks.length >= 2) {
      _setStatus('Maximum 3 caption tracks (C1, C2, C3) are active.');
      return;
    }
    final nextId = preferredId ??
        (_findExtraCaptionTrack('C2') == null ? 'C2' : 'C3');
    if (_findExtraCaptionTrack(nextId) != null) {
      setState(() => _activeCaptionTrackId = nextId);
      return;
    }
    final defaultLang = nextId == 'C2'
        ? (_whisperLang == 'en' ? 'ur' : 'en')
        : (_whisperLang == 'ps' ? 'ar' : 'ps');
    final newTrack =
        CaptionTrackData.createExtra(nextId, languageCode: defaultLang);
    _applySmartFontForLanguage(newTrack.style, defaultLang);

    _pushHistory();
    setState(() {
      _extraCaptionTracks.add(newTrack);
      _extraCaptionTracks.sort((a, b) => a.id.compareTo(b.id));
      _activeCaptionTrackId = nextId;
      _statusMessage =
          'Added $nextId Track — Translate from C1 or import .SRT anytime!';
      _showStatusCard = true;
    });
    _syncCaptionFontPreview(trackId: nextId);
  }

  void _deleteExtraCaptionTrack(String trackId) {
    final track = _findExtraCaptionTrack(trackId);
    if (track == null) return;
    _pushHistory();
    setState(() {
      if (_selectedCaptionId != null &&
          track.captions.any((c) => c.id == _selectedCaptionId)) {
        _selectedCaptionId = null;
      }
      _extraCaptionTracks.removeWhere((t) => t.id == trackId);
      _extraCaptionFontFamilies.remove(trackId);
      if (_activeCaptionTrackId == trackId) {
        _activeCaptionTrackId = 'C1';
      }
      _captionListRev++;
      _statusMessage = 'Removed $trackId caption track.';
    });
  }

  /// 1-Click Multi-Language Auto-Translate (e.g., C1 Urdu -> C2 English -> C3 Pashto!)
  /// Creates C2/C3 automatically if needed, translates with exact 1-to-1 sync, sets smart font & Y-Pos!
  Future<void> _handleTranslateToTrack({String? targetTrackId}) async {
    if (_isAnyBusy) return;
    if (_captions.isEmpty) {
      _setStatus('Pehle C1 captions generate ya .SRT import karein.');
      return;
    }

    // Decide target track: explicit -> active extra track -> first unused slot (C2 then C3)
    String destId = targetTrackId ??
        (_activeCaptionTrackId != 'C1'
            ? _activeCaptionTrackId
            : (_findExtraCaptionTrack('C2') == null
                ? 'C2'
                : (_findExtraCaptionTrack('C3') == null ? 'C3' : 'C2')));

    final existingTrack = _findExtraCaptionTrack(destId);
    final suggestedLang = existingTrack?.languageCode ??
        (destId == 'C2'
            ? (_whisperLang == 'en' ? 'ur' : 'en')
            : (_whisperLang == 'ps' ? 'ar' : 'ps'));

    final targetLang = await _pickLanguageDialog(
      currentCode: suggestedLang,
      title: 'Translate C1 -> $destId Language',
      excludeAuto: true,
    );
    if (targetLang == null || !mounted) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    final targetLabel =
        AiToolsService.supportedLanguages[targetLang] ?? targetLang;

    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage = 'Translating C1 -> $destId ($targetLabel)...';
    });
    _syncSpinner();

    try {
      final res = await AiToolsService.translateCaptionsToLanguage(
        _captions,
        targetLanguageCode: targetLang,
        sourceLanguageCode: _whisperLang,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;
      if (res.success && res.captions.isNotEmpty) {
        _pushHistory();
        late CaptionTrackData track;
        setState(() {
          var found = _findExtraCaptionTrack(destId);
          if (found == null) {
            found = CaptionTrackData.createExtra(destId,
                languageCode: targetLang);
            _extraCaptionTracks.add(found);
            _extraCaptionTracks.sort((a, b) => a.id.compareTo(b.id));
          }
          track = found;
          track.languageCode = targetLang;
          track.captions
            ..clear()
            ..addAll(res.captions);
          track.rawCaptions
            ..clear()
            ..addAll(_buildRawBaseCaptions(res.captions));
          track.style.isVisible = true;
          _applySmartFontForLanguage(track.style, targetLang);
          _activeCaptionTrackId = destId;
          _selectedCaptionId = track.captions.first.id;
          _captionListRev++;
          _statusMessage = '$destId Ready! ${res.report}';
          _showStatusCard = true;
        });
        await _syncCaptionFontPreview(trackId: destId);
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Translation Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _openTextFontPicker({TimelineLayer? targetLayer}) async {
    if (_isProcessing) return;
    final curPath = targetLayer?.fontPath ??
        _customFontPath ??
        StudioFontManager.resolvePath(_selectedFontName);
    final curName = targetLayer != null
        ? StudioFontManager.displayNameForPath(targetLayer.fontPath)
        : _selectedFontName;
    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: curName,
      currentFontPath: curPath,
      onPickCustomTtf: () => _pickSingleFile(
        FileType.custom,
        ['ttf', 'otf'],
        (path) async {
          if (targetLayer != null) {
            final fam = await StudioFontManager.loadFontFamily(path) ??
                await _registerLocalFont(path);
            if (fam != null && mounted) {
              setState(() {
                targetLayer.fontPath = path;
                _layerFontFamilies[targetLayer.id] = fam;
                _statusMessage =
                    'Font loaded for "${targetLayer.name}": ${p.basename(path)}';
              });
            }
          } else {
            await _loadCustomTextFont(path);
          }
        },
      ),
    );
    if (picked == null || picked.localPath == null) return;
    final fam = await StudioFontManager.loadFontFamily(picked.localPath);
    if (!mounted) return;
    setState(() {
      if (targetLayer != null) {
        targetLayer.fontPath = picked.localPath!;
        if (fam != null) _layerFontFamilies[targetLayer.id] = fam;
      } else {
        _selectedFontName = picked.name;
        _customFontPath = picked.localPath;
        _loadedTextFontFamily = fam;
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'text') {
          sel.fontPath = picked.localPath!;
          if (fam != null) _layerFontFamilies[sel.id] = fam;
        }
      }
      _statusMessage = 'Text font: ${picked.name} (Live Preview Ready)';
    });
  }

  Future<void> _handleDownloadProFontsFromTab() async {
    if (_isDownloadingFonts) {
      StudioFontManager.cancelFontDownload();
      return;
    }
    setState(() {
      _isDownloadingFonts = true;
      _showStatusCard = true;
      _progress = 0.04;
      _statusMessage = 'Downloading Pro Font Pack (48 Fonts • ~15 MB)...';
    });
    _syncSpinner();

    try {
      final res = await StudioFontManager.downloadProFontPack(
        onProgress: (done, total, curName) {
          if (!mounted) return;
          setState(() {
            _progress = total > 0 ? (done / total).clamp(0.02, 0.99) : 0.2;
            _statusMessage = 'Downloading Fonts ($done/$total): $curName';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _statusMessage = res.cancelled
            ? 'Font download paused (${res.downloaded}/${res.total} installed)'
            : 'Pro Font Pack Ready! (${res.downloaded}/${res.total} fonts installed offline)';
        _showStatusCard = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isDownloadingFonts = false);
        _syncSpinner();
      }
    }
  }

  /// Smartly builds sentence-level base captions from an imported or pre-chunked SRT
  /// so post-generation Words/Line switching can BOTH expand (e.g. 2W -> 6W) and shrink (6W -> 1W)!
  List<CaptionItem> _buildRawBaseCaptions(List<CaptionItem> source) {
    if (source.isEmpty) return [];
    final sorted = source.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    final merged = <CaptionItem>[];
    for (final cap in sorted) {
      final cleanText = cap.text.replaceAll('\n', ' ').trim();
      if (cleanText.isEmpty) continue;
      if (merged.isEmpty) {
        merged.add(CaptionItem(
          id: 'raw_${merged.length}_${cap.startSec.round()}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: cleanText,
        ));
        continue;
      }
      final prev = merged.last;
      final gap = cap.startSec - prev.endSec;
      final combinedDur = cap.endSec - prev.startSec;
      final prevEndsSentence =
          RegExp(r'[\.\!\?؟۔]$').hasMatch(prev.text.trim());
      final combinedWords =
          '${prev.text} $cleanText'.split(RegExp(r'\s+')).length;

      if (!prevEndsSentence &&
          gap <= 0.35 &&
          gap >= -0.15 &&
          combinedDur <= 7.5 &&
          combinedWords <= 14) {
        prev.endSec = math.max(prev.endSec, cap.endSec);
        prev.text = '${prev.text} $cleanText';
      } else {
        merged.add(CaptionItem(
          id: 'raw_${merged.length}_${cap.startSec.round()}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: cleanText,
        ));
      }
    }
    return merged;
  }

  /// Lossless, character-weighted proportional re-chunker for Instant Live Words/Line switching!
  /// maxWords == 0 -> Original full sentences; 1..6 -> exact words per caption block.
  List<CaptionItem> _rechunkCaptionsList(
    List<CaptionItem> baseList,
    int maxWords,
  ) {
    if (baseList.isEmpty) return [];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final out = <CaptionItem>[];
    int idx = 1;

    for (final cap in baseList) {
      final clean = cap.text.replaceAll('\n', ' ').trim();
      if (clean.isEmpty) continue;
      final words =
          clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (words.isEmpty) continue;

      if (maxWords <= 0 || words.length <= maxWords) {
        out.add(CaptionItem(
          id: 'cap_${stamp}_${idx++}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: words.join(' '),
        ));
        continue;
      }

      final totalDur = (cap.endSec - cap.startSec).clamp(0.15, 9999.0);
      final weights = [for (final w in words) (w.length + 1).toDouble()];
      final totalWeight = weights.fold<double>(0.0, (sum, w) => sum + w);
      double cursor = cap.startSec;

      for (int i = 0; i < words.length; i += maxWords) {
        final endIdx = (i + maxWords).clamp(0, words.length);
        final sliceWords = words.sublist(i, endIdx);
        double sliceWeight = 0.0;
        for (int k = i; k < endIdx; k++) {
          sliceWeight += weights[k];
        }
        final sliceDur = totalWeight > 0
            ? totalDur * (sliceWeight / totalWeight)
            : totalDur * (sliceWords.length / words.length);
        final rawEnd =
            (endIdx == words.length) ? cap.endSec : (cursor + sliceDur);
        final actualEnd = rawEnd > cursor + 0.04
            ? rawEnd
            : math.min(cap.endSec, cursor + 0.04);
        final safeEnd = actualEnd > cursor ? actualEnd : (cursor + 0.02);

        out.add(CaptionItem(
          id: 'cap_${stamp}_${idx++}',
          startSec: cursor,
          endSec: safeEnd,
          text: sliceWords.join(' '),
        ));
        cursor = safeEnd;
      }
    }
    return out;
  }

  /// Live Post-Generation Words/Line Switcher (1W..6W or Original Full — works on C1, C2 & C3!)
  void _applyLiveWordsPerLine(int newMaxWords) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra != null ? extra.captions : _captions;
    final targetRaw = extra != null ? extra.rawCaptions : _rawCaptions;

    setState(() {
      if (extra != null) {
        extra.maxWordsPerLine = newMaxWords;
      } else {
        _maxWordsPerCaption = newMaxWords;
      }
    });
    if (targetCaps.isEmpty && targetRaw.isEmpty) return;

    if (targetRaw.isEmpty && targetCaps.isNotEmpty) {
      targetRaw.addAll(_buildRawBaseCaptions(targetCaps));
    }

    final rechunked = _rechunkCaptionsList(targetRaw, newMaxWords);
    if (rechunked.isEmpty) return;

    _pushHistory();
    setState(() {
      targetCaps
        ..clear()
        ..addAll(rechunked);
      _captionListRev++;
      if (_selectedCaptionId != null &&
          !targetCaps.any((c) => c.id == _selectedCaptionId)) {
        _selectedCaptionId = targetCaps.isNotEmpty ? targetCaps.first.id : null;
      }
      final label = newMaxWords == 0
          ? 'Original (Full)'
          : '$newMaxWords ${newMaxWords == 1 ? "Word" : "Words"}/Line';
      _statusMessage =
          'Updated $tid layout live -> $label (${targetCaps.length} blocks)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, targetCaps).catchError((_) {});
    }
  }

  List<String> get _videoPaths => _clips.map((c) => c.path).toList();

  List<TimelineLayer> get _exportableLayers =>
      TimelineLayer.flattenVisible(_layers);

  VideoClipItem? get _selectedClip {
    if (_selectedClipId == null) return null;
    for (final c in _clips) {
      if (c.id == _selectedClipId) return c;
    }
    return null;
  }

  VideoClipItem? get _activePreviewClip {
    if (_selectedClip != null) return _selectedClip;
    if (_previewPath != null) {
      for (final c in _clips) {
        if (c.path == _previewPath) return c;
      }
    }
    return _clips.isNotEmpty ? _clips.first : null;
  }

  TimelineLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  CaptionItem? get _selectedCaption {
    if (_selectedCaptionId == null) return null;
    for (final c in _captions) {
      if (c.id == _selectedCaptionId) return c;
    }
    for (final t in _extraCaptionTracks) {
      for (final c in t.captions) {
        if (c.id == _selectedCaptionId) return c;
      }
    }
    return null;
  }

  String get _selectedCaptionTrackId {
    if (_selectedCaptionId != null) {
      if (_captions.any((c) => c.id == _selectedCaptionId)) return 'C1';
      for (final t in _extraCaptionTracks) {
        if (t.captions.any((c) => c.id == _selectedCaptionId)) return t.id;
      }
    }
    return _activeCaptionTrackId;
  }

  CaptionTrackStyle get _selectedCaptionTrackStyle {
    final tid = _selectedCaptionTrackId;
    if (tid == 'C1') return _captionStyle;
    return _findExtraCaptionTrack(tid)?.style ?? _captionStyle;
  }

  CaptionItem? _activeCaptionForList(List<CaptionItem> list, bool isVisible) {
    if (!isVisible || list.isEmpty) return null;
    final t = _currentSec;
    for (final cap in list) {
      if (t >= cap.startSec && t <= cap.endSec) {
        return cap;
      }
    }
    return null;
  }

  CaptionItem? get _activeCaptionAtPlayhead =>
      _activeCaptionForList(_captions, _captionStyle.isVisible);

  String get _activeFontPath =>
      _customFontPath ??
      FFmpegService.windowsFonts[_selectedFontName] ??
      r'C:\Windows\Fonts\arial.ttf';

  double get _currentSec => _currentPos.inMilliseconds / 1000.0;

  double get _totalSec {
    double maxSec = _totalDur.inMilliseconds / 1000.0;
    if (maxSec < 15.0) maxSec = 15.0;
    for (final c in _clips) {
      if (c.endSec > maxSec) maxSec = c.endSec + 5;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          l.endSec > maxSec) {
        maxSec = l.endSec + 5;
      }
    }
    for (final cap in _captions) {
      if (cap.endSec > maxSec) maxSec = cap.endSec + 5;
    }
    for (final t in _extraCaptionTracks) {
      for (final cap in t.captions) {
        if (cap.endSec > maxSec) maxSec = cap.endSec + 5;
      }
    }
    for (final mk in _markers) {
      if (mk.timeSec > maxSec) maxSec = mk.timeSec + 5;
    }
    return maxSec;
  }

  @override
  void initState() {
    super.initState();
    _sequences.add(_SequenceData(id: 'seq_1', name: 'Sequence 01'));
    StudioTheme.load();
    StudioFontManager.init();
    ShortcutRegistry.load();
    _syncCaptionFontPreview();
    _syncTextFontPreview();
    AiToolsService.loadGeminiSettings();
    _geminiProofread = AiToolsService.enableGeminiProofread;
    _geminiKeyController.text = AiToolsService.geminiApiKey;

    _posSub = _player.stream.position.listen((pos) {
      if (!mounted) return;
      if (DateTime.now().isBefore(_seekLockUntil)) return;
      if (_virtualPlayTimer != null && _virtualPlayTimer!.isActive) return;
      if (_isPlaying) {
        setState(() => _currentPos = pos);
      }
    });
    _durSub = _player.stream.duration.listen((dur) {
      if (mounted && dur.inMilliseconds > 0) setState(() => _totalDur = dur);
    });
    _playSub = _player.stream.playing.listen((playing) {
      if (!mounted) return;
      if (!playing &&
          _virtualPlayTimer != null &&
          _virtualPlayTimer!.isActive) {
        return;
      }
      setState(() => _isPlaying = playing);
    });
  }

  @override
  void dispose() {
    AiToolsService.cancelActiveTask();
    _spinCtrl.dispose();
    _virtualPlayTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();
    _player.dispose();
    _propTextController.dispose();
    _startController.dispose();
    _endController.dispose();
    _cutStartController.dispose();
    _cutEndController.dispose();
    _splitController.dispose();
    _frameTimeController.dispose();
    _textController.dispose();
    _geminiKeyController.dispose();
    _wmTextController.dispose();
    _resourceSearchController.dispose();
    _resourceVerticalScrollCtrl.dispose();
    _resourceHorizontalScrollCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _showStatusCard = true;
    });
  }

  /// Add or Edit a Colored Timeline Marker with Title & Detailed Note
  Future<void> _showMarkerDialog({
    TimelineMarker? existing,
    double? atSec,
  }) async {
    final isEdit = existing != null;
    final initialTime = existing?.timeSec ?? atSec ?? _currentSec;
    final labelCtrl = TextEditingController(
      text: existing?.label ?? 'Marker ${_markers.length + 1}',
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final timeCtrl = TextEditingController(text: initialTime.toStringAsFixed(2));
    String chosenHex = existing?.colorHex ?? '#22C55E';

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final previewCol = ColorUtils.parseColor(chosenHex,
              fallback: const Color(0xFF22C55E));
          return AlertDialog(
            backgroundColor: const Color(0xFF151E32),
            title: Row(
              children: [
                Icon(Icons.bookmark_rounded, size: 17, color: previewCol),
                const SizedBox(width: 7),
                Text(
                  isEdit ? 'Edit Timeline Marker' : 'Add Timeline Marker',
                  style: const TextStyle(fontSize: 13.5),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: labelCtrl,
                          autofocus: true,
                          style: const TextStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Marker Name / Label',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: timeCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              fontSize: 12, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                            labelText: 'Time (sec)',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'Note / Comment (Optional)',
                      hintText: 'e.g. Cut here, add SFX, check audio...',
                      alignLabelWithHint: true,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Marker Color:',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in TimelineMarker.colorPresets.entries)
                        Tooltip(
                          message: entry.value,
                          child: InkWell(
                            onTap: () =>
                                setDialogState(() => chosenHex = entry.key),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: ColorUtils.parseColor(entry.key),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: chosenHex == entry.key
                                      ? Colors.white
                                      : Colors.black54,
                                  width: chosenHex == entry.key ? 2.5 : 1.0,
                                ),
                                boxShadow: chosenHex == entry.key
                                    ? [
                                        BoxShadow(
                                          color: ColorUtils.parseColor(entry.key)
                                              .withAlpha(140),
                                          blurRadius: 7,
                                        )
                                      ]
                                    : null,
                              ),
                              child: chosenHex == entry.key
                                  ? const Icon(Icons.check_rounded,
                                      size: 14, color: Colors.black)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              if (isEdit)
                TextButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  style:
                      TextButton.styleFrom(foregroundColor: Colors.redAccent),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('Delete'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'save'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: previewCol,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.check_rounded, size: 14),
                label: Text(isEdit ? 'Save Marker' : 'Add Marker'),
              ),
            ],
          );
        },
      ),
    );

    if (action == null) return;
    if (action == 'delete' && existing != null) {
      _deleteMarker(existing);
      return;
    }

    final parsedTime =
        (double.tryParse(timeCtrl.text.trim()) ?? initialTime)
            .clamp(0.0, 99999.0)
            .toDouble();
    final cleanLabel = labelCtrl.text.trim().isEmpty
        ? 'Marker'
        : labelCtrl.text.trim();
    final cleanNote = noteCtrl.text.trim();

    _pushHistory();
    setState(() {
      if (isEdit) {
        existing.label = cleanLabel;
        existing.note = cleanNote;
        existing.timeSec = parsedTime;
        existing.colorHex = chosenHex;
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
        _statusMessage = 'Updated marker "$cleanLabel" at ${existing.formattedTime}';
      } else {
        final mk = TimelineMarker(
          id: 'mk_${DateTime.now().microsecondsSinceEpoch}',
          timeSec: parsedTime,
          label: cleanLabel,
          note: cleanNote,
          colorHex: chosenHex,
        );
        _markers.add(mk);
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
        _statusMessage = 'Added marker "$cleanLabel" at ${mk.formattedTime}';
      }
      _showStatusCard = true;
    });
  }

  void _deleteMarker(TimelineMarker marker) {
    _pushHistory();
    setState(() {
      _markers.removeWhere((m) => m.id == marker.id);
      _statusMessage = 'Deleted marker "${marker.label}"';
    });
  }

  void _jumpToPrevMarker() {
    if (_markers.isEmpty) {
      _setStatus('No timeline markers yet. Press Shift+M or + Marker to add one.');
      return;
    }
    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
    TimelineMarker? prev;
    for (final m in sorted) {
      if (m.timeSec < _currentSec - 0.15) {
        prev = m;
      }
    }
    prev ??= sorted.last;
    _seekToSeconds(prev.timeSec);
    _setStatus('Jumped to marker "${prev.label}" (${prev.formattedTime})');
  }

  void _jumpToNextMarker() {
    if (_markers.isEmpty) {
      _setStatus('No timeline markers yet. Press Shift+M or + Marker to add one.');
      return;
    }
    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
    TimelineMarker? next;
    for (final m in sorted) {
      if (m.timeSec > _currentSec + 0.15) {
        next = m;
        break;
      }
    }
    next ??= sorted.first;
    _seekToSeconds(next.timeSec);
    _setStatus('Jumped to marker "${next.label}" (${next.formattedTime})');
  }

  /// Opens Premiere Pro-style Nest Layers Dialog (group 2+ layers into 1 clean Nest block)
  Future<void> _showNestLayersDialog({List<String>? preselectedIds}) async {
    final eligible = _layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .toList();

    if (eligible.length < 2) {
      _setStatus('Add at least 2 layers on the timeline before creating a Nest.');
      return;
    }

    final selectedIds = <String>{};
    if (preselectedIds != null && preselectedIds.length >= 2) {
      for (final id in preselectedIds) {
        if (eligible.any((l) => l.id == id)) selectedIds.add(id);
      }
    }
    if (selectedIds.length < 2) {
      selectedIds.addAll(eligible.map((l) => l.id));
    }

    final nameCtrl = TextEditingController(
      text: 'Nested Sequence ${_nestCounter.toString().padLeft(2, '0')}',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: const Row(
            children: [
              Icon(Icons.folder_copy_rounded,
                  size: 17, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('Nest Layers (Group into 1 Track)',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 370,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Nested Sequence Name',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Select layers to Nest (${selectedIds.length}/${eligible.length}):',
                      style:
                          const TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => setDialogState(() {
                        selectedIds
                          ..clear()
                          ..addAll(eligible.map((l) => l.id));
                      }),
                      child:
                          const Text('All', style: TextStyle(fontSize: 10.5)),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () =>
                          setDialogState(() => selectedIds.clear()),
                      child:
                          const Text('None', style: TextStyle(fontSize: 10.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A1020),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withAlpha(18)),
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final l in eligible)
                          CheckboxListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            activeColor: const Color(0xFF10B981),
                            value: selectedIds.contains(l.id),
                            title: Text(
                              l.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            subtitle: Text(
                              '${l.type.toUpperCase()} • ${l.startSec.toStringAsFixed(1)}s – ${l.endSec.toStringAsFixed(1)}s',
                              style: const TextStyle(
                                  fontSize: 9,
                                  fontFamily: 'Consolas',
                                  color: Colors.white54),
                            ),
                            onChanged: (v) {
                              setDialogState(() {
                                if (v == true) {
                                  selectedIds.add(l.id);
                                } else {
                                  selectedIds.remove(l.id);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: selectedIds.length < 2
                  ? null
                  : () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.folder_copy_rounded, size: 14),
              label: Text('Nest (${selectedIds.length} Layers)'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || selectedIds.length < 2) return;

    final children = <TimelineLayer>[];
    int firstIdx = -1;
    for (int i = 0; i < _layers.length; i++) {
      if (selectedIds.contains(_layers[i].id)) {
        if (firstIdx == -1) firstIdx = i;
        children.add(_layers[i]);
      }
    }
    if (children.length < 2) return;

    double minStart = children.first.startSec;
    double maxEnd = children.first.endSec;
    for (final c in children) {
      if (c.startSec < minStart) minStart = c.startSec;
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }

    final nestName = nameCtrl.text.trim().isEmpty
        ? 'Nested Sequence ${_nestCounter.toString().padLeft(2, '0')}'
        : nameCtrl.text.trim();

    final nestLayer = TimelineLayer(
      id: 'nest_${DateTime.now().microsecondsSinceEpoch}',
      type: 'nest',
      name: nestName,
      content: 'nest',
      startSec: minStart,
      endSec: math.max(maxEnd, minStart + 0.5),
      nestedChildren: children,
    );

    _pushHistory();
    setState(() {
      _nestCounter++;
      _layers.removeWhere((l) => selectedIds.contains(l.id));
      final insertPos = firstIdx.clamp(0, _layers.length);
      _layers.insert(insertPos, nestLayer);
      _layerStyles[nestLayer.id] = LayerStyle();
      _selectedLayerId = nestLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage =
          'Nested ${children.length} layers into "$nestName" (click Nest to manage or Un-Nest anytime)';
      _showStatusCard = true;
    });
  }

  /// Expands a Nested Sequence layer back into its original individual layers on the Timeline
  void _unnestLayer(TimelineLayer nestLayer) {
    final idx = _layers.indexWhere((l) => l.id == nestLayer.id);
    if (idx == -1 || nestLayer.type != 'nest') return;
    final restored = List<TimelineLayer>.from(nestLayer.nestedChildren);
    _pushHistory();
    setState(() {
      _layers.removeAt(idx);
      _layerStyles.remove(nestLayer.id);
      _layers.insertAll(idx, restored);
      _selectedLayerId = restored.isNotEmpty ? restored.first.id : null;
      _statusMessage =
          'Un-Nested "${nestLayer.name}" (${restored.length} layers expanded back to Timeline)';
      _showStatusCard = true;
    });
  }

  /// Extracts a single child layer out of a Nest back onto the main Timeline
  void _extractChildFromNest(TimelineLayer nestLayer, String childId) {
    final nestIdx = _layers.indexWhere((l) => l.id == nestLayer.id);
    if (nestIdx == -1 || nestLayer.type != 'nest') return;
    final childIdx =
        nestLayer.nestedChildren.indexWhere((c) => c.id == childId);
    if (childIdx == -1) return;

    _pushHistory();
    setState(() {
      final extracted = nestLayer.nestedChildren.removeAt(childIdx);
      _layers.insert(nestIdx + 1, extracted);
      if (nestLayer.nestedChildren.isEmpty) {
        _layers.removeAt(nestIdx);
        _layerStyles.remove(nestLayer.id);
        _selectedLayerId = extracted.id;
      } else {
        double minS = nestLayer.nestedChildren.first.startSec;
        double maxE = nestLayer.nestedChildren.first.endSec;
        for (final c in nestLayer.nestedChildren) {
          if (c.startSec < minS) minS = c.startSec;
          if (c.endSec > maxE) maxE = c.endSec;
        }
        nestLayer.startSec = minS;
        nestLayer.endSec = math.max(maxE, minS + 0.5);
      }
      _statusMessage =
          'Extracted "${extracted.name}" out of "${nestLayer.name}"';
    });
  }

  Future<void> _showCreateBinDialog({String? defaultParent}) async {
    final nameCtrl = TextEditingController();
    String selectedParent = defaultParent ??
        (_activeBinFilter != 'ALL' ? _activeBinFilter : '');

    final createdPath = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Row(
            children: [
              const Icon(Icons.create_new_folder_rounded,
                  size: 16, color: Colors.amberAccent),
              const SizedBox(width: 7),
              Text(
                selectedParent.isEmpty
                    ? 'New Resource Bin'
                    : 'New Sub-Bin inside "${selectedParent.split('/').last}"',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: (_bins.contains(selectedParent)) ? selectedParent : '',
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Parent Folder (Location)',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Top Level (Root Resources)'),
                    ),
                    for (final b in _bins)
                      DropdownMenuItem(
                        value: b,
                        child: Text('Inside: ${b.replaceAll('/', ' / ')}'),
                      ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => selectedParent = v ?? ''),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Bin Name (e.g. Voiceovers, Urdu, Music)',
                    isDense: true,
                  ),
                  onSubmitted: (v) {
                    final clean = v.trim().replaceAll('/', '-');
                    if (clean.isEmpty) return;
                    final full = selectedParent.isEmpty
                        ? clean
                        : '$selectedParent/$clean';
                    Navigator.pop(ctx, full);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final clean = nameCtrl.text.trim().replaceAll('/', '-');
                if (clean.isEmpty) return;
                final full = selectedParent.isEmpty
                    ? clean
                    : '$selectedParent/$clean';
                Navigator.pop(ctx, full);
              },
              child: const Text('Create Bin'),
            ),
          ],
        ),
      ),
    );
    if (createdPath != null &&
        createdPath.isNotEmpty &&
        !_bins.contains(createdPath)) {
      setState(() {
        // Insert right after parent bin if nested so tree order stays clean
        final slashIdx = createdPath.lastIndexOf('/');
        if (slashIdx != -1) {
          final parent = createdPath.substring(0, slashIdx);
          final pIdx = _bins.indexOf(parent);
          if (pIdx != -1) {
            int insertAt = pIdx + 1;
            while (insertAt < _bins.length &&
                _bins[insertAt].startsWith('$parent/')) {
              insertAt++;
            }
            _bins.insert(insertAt, createdPath);
          } else {
            _bins.add(createdPath);
          }
        } else {
          _bins.add(createdPath);
        }
        _activeBinFilter = createdPath;
        _statusMessage =
            'Created bin: ${createdPath.replaceAll('/', ' > ')}';
      });
    }
  }

  void _deleteBin(String binPath) {
    if (binPath == 'ALL' || binPath == 'Main Bin') return;
    setState(() {
      // Safely move any media items inside this bin or its sub-bins to Main Bin
      int movedCount = 0;
      for (final item in _mediaPool) {
        if (item.binName == binPath ||
            item.binName.startsWith('$binPath/')) {
          item.binName = 'Main Bin';
          movedCount++;
        }
      }
      _bins.removeWhere((b) => b == binPath || b.startsWith('$binPath/'));
      if (_activeBinFilter == binPath ||
          _activeBinFilter.startsWith('$binPath/')) {
        final slashIdx = binPath.lastIndexOf('/');
        if (slashIdx != -1) {
          final parent = binPath.substring(0, slashIdx);
          _activeBinFilter = _bins.contains(parent) ? parent : 'ALL';
        } else {
          _activeBinFilter = 'ALL';
        }
      }
      final shortName = binPath.split('/').last;
      _statusMessage = movedCount > 0
          ? 'Deleted bin "$shortName" ($movedCount item(s) moved to Main Bin)'
          : 'Deleted bin "$shortName"';
    });
  }

  /// Saves the active timeline state into the currently selected sequence slot
  void _saveCurrentSequenceState() {
    if (_sequences.isEmpty ||
        _activeSequenceIndex < 0 ||
        _activeSequenceIndex >= _sequences.length) {
      return;
    }
    final cur = _sequences[_activeSequenceIndex];
    cur
      ..name = _activeSequenceName
      ..clips = List<VideoClipItem>.from(_clips)
      ..selectedClipId = _selectedClipId
      ..selectedClipTarget = _selectedClipTarget
      ..layers = List<TimelineLayer>.from(_layers)
      ..layerStyles = Map<String, LayerStyle>.from(_layerStyles)
      ..layerFontFamilies = Map<String, String>.from(_layerFontFamilies)
      ..selectedLayerId = _selectedLayerId
      ..captions = List<CaptionItem>.from(_captions)
      ..rawCaptions = List<CaptionItem>.from(_rawCaptions)
      ..selectedCaptionId = _selectedCaptionId
      ..captionStyle = _captionStyle.copy()
      ..extraCaptionTracks = _extraCaptionTracks.map((t) => t.copy()).toList()
      ..activeCaptionTrackId = _activeCaptionTrackId
      ..markers = List<TimelineMarker>.from(_markers)
      ..activeSrtPath = _activeSrtPath
      ..aspectRatioMode = _aspectRatioMode
      ..aspectFitMode = _aspectFitMode
      ..fps = _currentVideoFps
      ..videoAspectRatio = _videoAspectRatio
      ..resolutionBadge = _videoResolutionBadge
      ..previewPath = _previewPath
      ..currentPos = _currentPos
      ..totalDur = _totalDur
      ..brightness = _brightness
      ..contrast = _contrast
      ..saturation = _saturation
      ..undoStack = List<ProjectSnapshot>.from(_undoStack)
      ..redoStack = List<ProjectSnapshot>.from(_redoStack);
  }

  /// Switches seamlessly between multiple open Sequence Tabs (Premiere Pro style)
  Future<void> _switchToSequence(int targetIndex) async {
    if (_isAnyBusy ||
        targetIndex < 0 ||
        targetIndex >= _sequences.length ||
        targetIndex == _activeSequenceIndex) {
      return;
    }

    _saveCurrentSequenceState();
    await _player.pause();

    final next = _sequences[targetIndex];
    setState(() {
      _activeSequenceIndex = targetIndex;
      _activeSequenceName = next.name;
      _clips
        ..clear()
        ..addAll(next.clips);
      _selectedClipId = next.selectedClipId;
      _selectedClipTarget = next.selectedClipTarget;
      _layers
        ..clear()
        ..addAll(next.layers);
      _layerStyles
        ..clear()
        ..addAll(next.layerStyles);
      _layerFontFamilies
        ..clear()
        ..addAll(next.layerFontFamilies);
      _selectedLayerId = next.selectedLayerId;
      _captions
        ..clear()
        ..addAll(next.captions);
      _rawCaptions
        ..clear()
        ..addAll(next.rawCaptions);
      _selectedCaptionId = next.selectedCaptionId;
      _captionStyle = next.captionStyle.copy();
      _extraCaptionTracks
        ..clear()
        ..addAll(next.extraCaptionTracks.map((t) => t.copy()));
      _activeCaptionTrackId = next.activeCaptionTrackId;
      _markers
        ..clear()
        ..addAll(next.markers);
      _activeSrtPath = next.activeSrtPath;
      _aspectRatioMode = next.aspectRatioMode;
      _aspectFitMode = next.aspectFitMode;
      _currentVideoFps = next.fps;
      _videoAspectRatio = next.videoAspectRatio;
      _videoResolutionBadge = next.resolutionBadge;
      _previewPath = next.previewPath;
      _currentPos = next.currentPos;
      _totalDur = next.totalDur;
      _brightness = next.brightness;
      _contrast = next.contrast;
      _saturation = next.saturation;
      _undoStack
        ..clear()
        ..addAll(next.undoStack);
      _redoStack
        ..clear()
        ..addAll(next.redoStack);
      _statusMessage = 'Switched to ${next.name}';
    });

    final reloadPath = next.previewPath ??
        (next.clips.isNotEmpty ? next.clips.first.path : null);
    if (reloadPath != null && File(reloadPath).existsSync()) {
      await _loadPreview(reloadPath, autoPlay: false);
      if (next.currentPos.inMilliseconds > 0) {
        await _player.seek(next.currentPos);
      }
    } else {
      await _player.stop();
    }
  }

  Future<void> _openSequenceById(String seqId) async {
    final idx = _sequences.indexWhere((s) => s.id == seqId);
    if (idx != -1) {
      await _switchToSequence(idx);
    }
  }

  Future<void> _closeSequenceTab(int idx) async {
    if (_isAnyBusy || _sequences.length <= 1) {
      _setStatus('At least one sequence must remain open.');
      return;
    }
    if (idx < 0 || idx >= _sequences.length) return;

    final closing = _sequences[idx];
    if (idx != _activeSequenceIndex) {
      setState(() {
        _sequences.removeAt(idx);
        if (idx < _activeSequenceIndex) _activeSequenceIndex--;
        _mediaPool.removeWhere((m) => m.path == 'sequence://${closing.id}');
        _statusMessage = 'Closed ${closing.name}';
      });
      return;
    }

    // Closing the active sequence -> switch to neighbor first
    final nextIdx = idx > 0 ? idx - 1 : 1;
    await _switchToSequence(nextIdx);
    final removeIdx = _sequences.indexWhere((s) => s.id == closing.id);
    if (removeIdx != -1) {
      setState(() {
        _sequences.removeAt(removeIdx);
        if (removeIdx < _activeSequenceIndex) _activeSequenceIndex--;
        _mediaPool.removeWhere((m) => m.path == 'sequence://${closing.id}');
        _statusMessage = 'Closed ${closing.name}';
      });
    }
  }

  Future<void> _renameSequenceDialog(int idx) async {
    if (idx < 0 || idx >= _sequences.length) return;
    final currentName =
        idx == _activeSequenceIndex ? _activeSequenceName : _sequences[idx].name;
    final ctrl = TextEditingController(text: currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151E32),
        title: const Text('Rename Sequence', style: TextStyle(fontSize: 13)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Sequence Name',
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Rename')),
        ],
      ),
    );
    if (newName != null && newName.isNotEmpty) {
      setState(() {
        _sequences[idx].name = newName;
        if (idx == _activeSequenceIndex) {
          _activeSequenceName = newName;
        }
        _statusMessage = 'Renamed sequence to "$newName"';
      });
    }
  }

  /// Compact Premiere Pro-style Multi-Sequence Tab Strip right above the Timeline
  Widget _buildSequenceTabBar() {
    final th = StudioTheme.current;
    return Container(
      height: 27,
      margin: const EdgeInsets.fromLTRB(10, 2, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
        border: Border(
          top: BorderSide(color: th.border),
          left: BorderSide(color: th.border),
          right: BorderSide(color: th.border),
        ),
      ),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, right: 6),
            child: Icon(Icons.view_timeline_rounded,
                size: 12.5, color: Color(0xFF06B6D4)),
          ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _sequences.length,
              itemBuilder: (ctx, i) {
                final isActive = i == _activeSequenceIndex;
                final seq = _sequences[i];
                final title = isActive ? _activeSequenceName : seq.name;
                final ratio =
                    isActive ? _aspectRatioMode : seq.aspectRatioMode;
                final clipCount = isActive ? _clips.length : seq.clips.length;

                return GestureDetector(
                  onTap: () => _switchToSequence(i),
                  onDoubleTap: () => _renameSequenceDialog(i),
                  child: Container(
                    margin: const EdgeInsets.only(right: 4, top: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: isActive ? th.bgHeader : Colors.transparent,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                      border: Border(
                        top: BorderSide(
                          color: isActive ? th.accent : Colors.transparent,
                          width: isActive ? 2.0 : 1.0,
                        ),
                        left: BorderSide(
                          color: isActive ? th.border : Colors.transparent,
                        ),
                        right: BorderSide(
                          color: isActive ? th.border : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight:
                                isActive ? FontWeight.bold : FontWeight.w500,
                            color: isActive
                                ? const Color(0xFF06B6D4)
                                : Colors.white60,
                          ),
                        ),
                        if (ratio != 'auto') ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 0.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFA855F7).withAlpha(35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              ratio,
                              style: const TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD8B4FE),
                              ),
                            ),
                          ),
                        ],
                        if (clipCount > 0) ...[
                          const SizedBox(width: 4),
                          Text(
                            '($clipCount)',
                            style: const TextStyle(
                              fontSize: 8.5,
                              color: Colors.white38,
                            ),
                          ),
                        ],
                        if (_sequences.length > 1) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: 'Close $title',
                            child: InkWell(
                              onTap: () => _closeSequenceTab(i),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 11,
                                color: Colors.white38,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Tooltip(
            message: 'New Sequence Tab (Double-click tab to rename)',
            child: InkWell(
              onTap: _isAnyBusy ? null : _showNewSequenceDialog,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withAlpha(28),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(110)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 12, color: Color(0xFF06B6D4)),
                    SizedBox(width: 2),
                    Text(
                      'New Seq',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Premiere Pro style: Create a New Sequence (Resolution, Ratio, FPS + optional default Black Video)
  Future<void> _showNewSequenceDialog() async {
    final nameCtrl =
        TextEditingController(text: 'Sequence 0${_sequenceCounter + 1}');
    String seqRatio = _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode;
    int seqHeight = 1080;
    int seqFps = 30;
    bool includeBlackVideo = true;
    double blackDurSec = 30.0;

    final result = await showDialog<
        ({
          String name,
          String ratio,
          int height,
          int fps,
          bool addBlack,
          double blackDur,
        })?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: const Row(
            children: [
              Icon(Icons.video_settings_rounded,
                  size: 17, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('New Sequence Settings', style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Sequence Name',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: seqRatio,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Aspect Ratio'),
                  items: const [
                    DropdownMenuItem(
                        value: '16:9', child: Text('16:9 Horizontal (YouTube)')),
                    DropdownMenuItem(
                        value: '9:16',
                        child: Text('9:16 Vertical (Shorts / Reels)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (Instagram)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => seqRatio = v ?? '16:9'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: seqHeight,
                        isDense: true,
                        dropdownColor: const Color(0xFF0F172A),
                        style:
                            const TextStyle(fontSize: 12, color: Colors.white),
                        decoration:
                            const InputDecoration(labelText: 'Resolution'),
                        items: const [
                          DropdownMenuItem(value: 2160, child: Text('4K (2160p)')),
                          DropdownMenuItem(value: 1080, child: Text('1080p HD')),
                          DropdownMenuItem(value: 720, child: Text('720p HD')),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => seqHeight = v ?? 1080),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: seqFps,
                        isDense: true,
                        dropdownColor: const Color(0xFF0F172A),
                        style:
                            const TextStyle(fontSize: 12, color: Colors.white),
                        decoration: const InputDecoration(labelText: 'FPS'),
                        items: const [
                          DropdownMenuItem(value: 24, child: Text('24 fps')),
                          DropdownMenuItem(value: 30, child: Text('30 fps')),
                          DropdownMenuItem(value: 60, child: Text('60 fps')),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => seqFps = v ?? 30),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                StudioCompactToggle(
                  label: 'Include Default Black Video Track',
                  subtitle: 'Stretchable black canvas on V1 (drag edge to extend)',
                  value: includeBlackVideo,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) =>
                      setDialogState(() => includeBlackVideo = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  name: nameCtrl.text.trim().isEmpty
                      ? 'Sequence 0${_sequenceCounter + 1}'
                      : nameCtrl.text.trim(),
                  ratio: seqRatio,
                  height: seqHeight,
                  fps: seqFps,
                  addBlack: includeBlackVideo,
                  blackDur: blackDurSec,
                ),
              ),
              icon: const Icon(Icons.add_to_queue_rounded, size: 14),
              label: const Text('Create Sequence'),
            ),
          ],
        ),
      ),
    );

    if (result == null) return;

    // Preserve everything in the current sequence tab before creating the new tab!
    _saveCurrentSequenceState();
    await _player.pause();

    final canvas =
        FFmpegService.resolveTargetCanvas(result.height, result.ratio);
    final w = canvas?.width ?? 1920;
    final h = canvas?.height ?? 1080;
    final newSeqId = 'seq_${DateTime.now().microsecondsSinceEpoch}';

    final newSeq = _SequenceData(
      id: newSeqId,
      name: result.name,
      aspectRatioMode: result.ratio,
      fps: result.fps.toDouble(),
      videoAspectRatio: w / h,
      resolutionBadge: '${w}x$h',
    );

    setState(() {
      _sequenceCounter++;
      _sequences.add(newSeq);
      _activeSequenceIndex = _sequences.length - 1;
      _activeSequenceName = newSeq.name;
      _aspectRatioMode = newSeq.aspectRatioMode;
      _aspectFitMode = newSeq.aspectFitMode;
      _currentVideoFps = newSeq.fps;
      _videoAspectRatio = newSeq.videoAspectRatio;
      _videoResolutionBadge = newSeq.resolutionBadge;
      _clips.clear();
      _selectedClipId = null;
      _layers.clear();
      _layerStyles.clear();
      _layerFontFamilies.clear();
      _selectedLayerId = null;
      _captions.clear();
      _rawCaptions.clear();
      _extraCaptionTracks.clear();
      _extraCaptionFontFamilies.clear();
      _activeCaptionTrackId = 'C1';
      _selectedCaptionId = null;
      _markers.clear();
      _activeSrtPath = null;
      _previewPath = null;
      _currentPos = Duration.zero;
      _totalDur = const Duration(seconds: 30);
      _undoStack.clear();
      _redoStack.clear();
      _mediaPool.add(_MediaPoolItem(
        id: 'pool_$newSeqId',
        path: 'sequence://$newSeqId',
        name: result.name,
        kind: 'sequence',
        binName: _activeBinFilter == 'ALL' ? _bins.first : _activeBinFilter,
        durationSec: result.addBlack ? result.blackDur : 0.0,
        resolution: '${w}×$h',
        fps: result.fps.toDouble(),
        extraInfo: result.ratio,
      ));
      _statusMessage =
          'Created & opened "${result.name}" (${w}x$h @ ${result.fps}fps) — previous sequence preserved!';
      _showStatusCard = true;
    });

    if (result.addBlack) {
      await _generateAndAddBlackVideo(
        width: w,
        height: h,
        fps: result.fps,
        initialDurationSec: result.blackDur,
        colorHex: 'black',
        displayName: 'Black Video (${result.ratio})',
        addToTimelineImmediately: true,
      );
    }
  }

  /// Premiere Pro style: Create a stretchable Black Video / Color Matte
  Future<void> _showCreateBlackVideoDialog() async {
    String ratio = _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode;
    double durSec = 30.0;
    String colorKey = 'black';
    bool addToTimeline = true;

    final picked = await showDialog<
        ({
          String ratio,
          double durSec,
          String colorKey,
          bool addToTimeline,
        })?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: const Row(
            children: [
              Icon(Icons.crop_din_rounded, size: 17, color: Colors.white),
              SizedBox(width: 8),
              Text('New Black Video / Matte',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Adds a solid black canvas clip you can stretch to any duration on the timeline (drag right edge).',
                  style: TextStyle(fontSize: 10.5, color: Colors.white60),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: ratio,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Aspect Ratio'),
                  items: const [
                    DropdownMenuItem(
                        value: '16:9', child: Text('16:9 Horizontal (1920×1080)')),
                    DropdownMenuItem(
                        value: '9:16', child: Text('9:16 Vertical (1080×1920)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (1080×1080)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => ratio = v ?? '16:9'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: colorKey,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Matte Color'),
                  items: const [
                    DropdownMenuItem(
                        value: 'black', child: Text('Pure Black (#000000)')),
                    DropdownMenuItem(
                        value: '#0F172A', child: Text('Dark Slate (#0F172A)')),
                    DropdownMenuItem(
                        value: '#FFFFFF', child: Text('Pure White (#FFFFFF)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => colorKey = v ?? 'black'),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Initial Length (Stretchable):',
                        style: TextStyle(fontSize: 11, color: Colors.white70)),
                    Text(
                      '${durSec.round()}s',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: durSec,
                  min: 5,
                  max: 300,
                  divisions: 59,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) => setDialogState(() => durSec = v),
                ),
                StudioCompactToggle(
                  label: 'Add Directly to Timeline (V1)',
                  value: addToTimeline,
                  activeColor: const Color(0xFF06B6D4),
                  boxed: true,
                  onChanged: (v) =>
                      setDialogState(() => addToTimeline = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  ratio: ratio,
                  durSec: durSec,
                  colorKey: colorKey,
                  addToTimeline: addToTimeline,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('Create Black Video'),
            ),
          ],
        ),
      ),
    );

    if (picked == null) return;
    final canvas = FFmpegService.resolveTargetCanvas(1080, picked.ratio);
    final w = canvas?.width ?? 1920;
    final h = canvas?.height ?? 1080;

    await _generateAndAddBlackVideo(
      width: w,
      height: h,
      fps: _currentVideoFps.round().clamp(24, 60),
      initialDurationSec: picked.durSec,
      colorHex: picked.colorKey,
      displayName: picked.colorKey == 'black'
          ? 'Black Video (${picked.ratio})'
          : 'Color Matte (${picked.ratio})',
      addToTimelineImmediately: picked.addToTimeline,
    );
  }

  Future<void> _generateAndAddBlackVideo({
    required int width,
    required int height,
    required int fps,
    required double initialDurationSec,
    required String colorHex,
    required String displayName,
    required bool addToTimelineImmediately,
  }) async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.25;
      _statusMessage = 'Creating $displayName (${width}x$height)...';
    });
    _syncSpinner();
    try {
      final path = await FFmpegService.createBlackVideo(
        width: width,
        height: height,
        fps: fps,
        sourceClipSec: 5.0,
        colorHex: colorHex,
        customName:
            colorHex == 'black' ? 'black_video_${width}x$height' : 'color_matte_${width}x$height',
      );

      final targetBin =
          _activeBinFilter == 'ALL' ? _bins.first : _activeBinFilter;
      int blkBytes = 0;
      try {
        blkBytes = File(path).lengthSync();
      } catch (_) {}
      setState(() {
        _mediaPool.add(_MediaPoolItem(
          id: 'blk_${DateTime.now().microsecondsSinceEpoch}',
          path: path,
          name: displayName,
          kind: 'black_video',
          binName: targetBin,
          durationSec: initialDurationSec,
          resolution: '${width}×$height',
          fps: fps.toDouble(),
          fileSizeBytes: blkBytes,
          extraInfo: 'Stretchable',
        ));
      });

      if (addToTimelineImmediately) {
        _pushHistory();
        double startAt = 0.0;
        for (final c in _clips) {
          if (c.endSec > startAt) startAt = c.endSec;
        }
        final clip = VideoClipItem(
          id: 'blkclip_${DateTime.now().microsecondsSinceEpoch}',
          path: path,
          name: displayName,
          startSec: startAt,
          durationSec: initialDurationSec,
          sourceDurationSec: 36000.0, // Stretchable up to 10 hours!
          hasAudio: false,
          isAudioLinked: false,
        );
        setState(() {
          _clips.add(clip);
          _selectedClipId = clip.id;
          _selectedClipTarget = 'video';
          _selectedLayerId = null;
          _selectedCaptionId = null;
          _selectedTab = 0;
          _statusMessage =
              'Added $displayName (${initialDurationSec.round()}s) — drag right edge to stretch!';
        });
        await _loadPreview(path, autoPlay: false);
      } else {
        setState(() {
          _statusMessage =
              'Created $displayName in Resources (Drag to Timeline & stretch freely)';
        });
      }
    } catch (e) {
      _setStatus('Error creating Black Video: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click AI Background Removal for any imported Image (Resources or Timeline Layer)
  Future<void> _handleRemoveImageBackground(
    String imagePath, {
    TimelineLayer? targetLayer,
  }) async {
    if (_isAnyBusy || !File(imagePath).existsSync()) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.12;
      _statusMessage =
          'Removing background: ${p.basename(imagePath)}...';
    });
    _syncSpinner();

    try {
      final outPath = await AiToolsService.removeImageBackground(
        imagePath,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;
      _addFileToMediaPool(outPath);

      if (targetLayer != null) {
        _pushHistory();
        setState(() {
          targetLayer.content = outPath;
          targetLayer.name = p.basename(outPath);
          _lastOutputPath = outPath;
          _statusMessage =
              'Background removed & updated layer: ${p.basename(outPath)}';
          _showStatusCard = true;
        });
      } else {
        setState(() {
          _lastOutputPath = outPath;
          _statusMessage =
              'Background removed! Saved to Resources: ${p.basename(outPath)}';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Remove BG Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<({double ratio, String badge})> _probeVideoDimensions(
      String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m != null) {
        final w = int.tryParse(m.group(1)!) ?? 1920;
        final h = int.tryParse(m.group(2)!) ?? 1080;
        if (w > 0 && h > 0) {
          final isRotated =
              RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
                  .hasMatch(err);
          final effW = isRotated ? h : w;
          final effH = isRotated ? w : h;
          final ratio = (effW / effH).clamp(0.35, 3.0);
          return (ratio: ratio, badge: '${effW}x$effH');
        }
      }
    } catch (_) {}
    return (ratio: 16.0 / 9.0, badge: '');
  }

  ProjectSnapshot _captureSnapshot() {
    return ProjectSnapshot(
      clips: _clips.map((c) => c.copy()).toList(),
      layersData: _layers.map(ProjectFileService.layerToJson).toList(),
      layerStyles: _layerStyles.map((k, v) => MapEntry(k, v.copy())),
      captions: _captions.map((c) => c.copy()).toList(),
      captionStyle: _captionStyle.copy(),
      extraCaptionTracks: _extraCaptionTracks.map((t) => t.copy()).toList(),
      markers: _markers.map((m) => m.copy()).toList(),
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
    );
  }

  void _pushHistory() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _restoreSnapshot(ProjectSnapshot snap) {
    setState(() {
      _clips
        ..clear()
        ..addAll(snap.clips.map((c) => c.copy()));
      _layers
        ..clear()
        ..addAll(snap.layersData.map(ProjectFileService.layerFromJson));
      _layerStyles
        ..clear()
        ..addAll(snap.layerStyles.map((k, v) => MapEntry(k, v.copy())));
      _captions
        ..clear()
        ..addAll(snap.captions.map((c) => c.copy()));
      _captionListRev++;
      _captionStyle = snap.captionStyle.copy();
      _extraCaptionTracks
        ..clear()
        ..addAll(snap.extraCaptionTracks.map((t) => t.copy()));
      if (_activeCaptionTrackId != 'C1' &&
          _findExtraCaptionTrack(_activeCaptionTrackId) == null) {
        _activeCaptionTrackId = 'C1';
      }
      _markers
        ..clear()
        ..addAll(snap.markers.map((m) => m.copy()));
      _brightness = snap.brightness;
      _contrast = snap.contrast;
      _saturation = snap.saturation;

      if (_selectedClipId != null &&
          !_clips.any((c) => c.id == _selectedClipId)) {
        _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
      }
      if (_selectedLayerId != null &&
          !_layers.any((l) => l.id == _selectedLayerId)) {
        _selectedLayerId = null;
      }
      if (_selectedCaptionId != null && _selectedCaption == null) {
        _selectedCaptionId = null;
      }
    });
  }

  void _undo() {
    if (_undoStack.isEmpty || _isProcessing) return;
    _redoStack.add(_captureSnapshot());
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
    _setStatus('Undo applied.');
  }

  void _redo() {
    if (_redoStack.isEmpty || _isProcessing) return;
    _undoStack.add(_captureSnapshot());
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
    _setStatus('Redo applied.');
  }

  Future<void> _saveProject() async {
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Save FFmpeg Studio Project',
      fileName: 'project.ffproj',
      type: FileType.custom,
      allowedExtensions: ['ffproj'],
    );
    if (chosen == null) return;
    final savePath = chosen.toLowerCase().endsWith('.ffproj')
        ? chosen
        : '$chosen.ffproj';

    await ProjectFileService.saveProject(
      filePath: savePath,
      clips: _clips,
      layers: _layers,
      layerStyles: _layerStyles,
      captions: _captions,
      captionStyle: _captionStyle,
      extraCaptionTracks: _extraCaptionTracks,
      markers: _markers,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
    );
    setState(() {
      _lastOutputPath = savePath;
      _statusMessage = 'Project saved: ${p.basename(savePath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _loadProject() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open FFmpeg Studio Project',
      type: FileType.custom,
      allowedExtensions: ['ffproj'],
    );
    if (res == null || res.files.single.path == null) return;
    final projPath = res.files.single.path!;

    try {
      final loaded = await ProjectFileService.loadProject(projPath);
      final loadedClips = loaded['clips'] as List<VideoClipItem>;
      final loadedLayers = loaded['layers'] as List<TimelineLayer>;
      final loadedStyles = loaded['layerStyles'] as Map<String, LayerStyle>;
      final loadedCaptions = loaded['captions'] as List<CaptionItem>? ?? [];
      final loadedCapStyle =
          loaded['captionStyle'] as CaptionTrackStyle? ?? CaptionTrackStyle();
      final loadedExtraTracks =
          loaded['extraCaptionTracks'] as List<CaptionTrackData>? ?? [];
      final loadedMarkers =
          loaded['markers'] as List<TimelineMarker>? ?? [];

      _pushHistory();
      setState(() {
        _clips
          ..clear()
          ..addAll(loadedClips);
        _layers
          ..clear()
          ..addAll(loadedLayers);
        _layerStyles
          ..clear()
          ..addAll(loadedStyles);
        _captions
          ..clear()
          ..addAll(loadedCaptions);
        _captionStyle = loadedCapStyle;
        _extraCaptionTracks
          ..clear()
          ..addAll(loadedExtraTracks);
        _activeCaptionTrackId = 'C1';
        _markers
          ..clear()
          ..addAll(loadedMarkers);
        _brightness = loaded['brightness'] as double;
        _contrast = loaded['contrast'] as double;
        _saturation = loaded['saturation'] as double;
        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _statusMessage = 'Project loaded: ${p.basename(projPath)}';
        _showStatusCard = true;
      });
      await _syncCaptionFontPreview();
      if (_clips.isNotEmpty) {
        await _loadPreview(_clips.first.path, autoPlay: false);
      }
    } catch (e) {
      _setStatus('Error loading project: $e');
    }
  }

  /// Adds media ONLY to the Resources Media Pool (does NOT auto-insert into Timeline)
  void _addFileToMediaPool(String path) {
    if (!File(path).existsSync()) return;
    if (_mediaPool.any((m) => m.path == path)) return;

    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};
    const imageExts = {'.png', '.jpg', '.jpeg', '.webp'};
    final baseLower = p.basename(path).toLowerCase();
    final isBlackMatte = baseLower.startsWith('black_video_') ||
        baseLower.startsWith('color_matte_');
    final kind = ext == '.srt'
        ? 'srt'
        : audioExts.contains(ext)
            ? 'audio'
            : imageExts.contains(ext)
                ? 'image'
                : isBlackMatte
                    ? 'black_video'
                    : 'video';

    int fileBytes = 0;
    try {
      fileBytes = File(path).lengthSync();
    } catch (_) {}

    final targetBin = _activeBinFilter == 'ALL' ? _bins.first : _activeBinFilter;
    final newItem = _MediaPoolItem(
      id: 'res_${DateTime.now().microsecondsSinceEpoch}_${_mediaPool.length}',
      path: path,
      name: p.basename(path),
      kind: kind,
      binName: targetBin,
      fileSizeBytes: fileBytes,
    );
    setState(() {
      _mediaPool.add(newItem);
      _statusMessage =
          'Imported to Resources: ${p.basename(path)} (Drag to Timeline to use)';
    });
    _probeMediaPoolMetadata(newItem);
  }

  /// Background non-blocking metadata probe (Duration, Resolution, FPS, Audio info)
  Future<void> _probeMediaPoolMetadata(_MediaPoolItem item) async {
    try {
      if (item.kind == 'srt') {
        final raw = const Utf8Decoder(allowMalformed: true)
            .convert(await File(item.path).readAsBytes());
        final blocks = raw.trim().split(RegExp(r'\r?\n\s*\r?\n'));
        if (mounted) {
          setState(() => item.extraInfo = '${blocks.length} captions');
        }
        return;
      }
      if (item.kind == 'sequence') return;

      final res =
          await Process.run(FFmpegService.ffmpegPath, ['-i', item.path]);
      final err = res.stderr.toString();

      double? durSec;
      final durMatch =
          RegExp(r'Duration:\s*(\d+):(\d+):(\d+\.\d+)').firstMatch(err);
      if (durMatch != null && item.kind != 'image') {
        durSec = int.parse(durMatch.group(1)!) * 3600 +
            int.parse(durMatch.group(2)!) * 60 +
            double.parse(durMatch.group(3)!);
      }

      String resolution = item.resolution;
      final dimMatch =
          RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (dimMatch != null) {
        int w = int.tryParse(dimMatch.group(1)!) ?? 0;
        int h = int.tryParse(dimMatch.group(2)!) ?? 0;
        if (w > 0 && h > 0) {
          final isRot = RegExp(r'rotation of\s+-?(?:90|270)',
                  caseSensitive: false)
              .hasMatch(err);
          if (isRot) {
            final tmp = w;
            w = h;
            h = tmp;
          }
          resolution = '${w}×$h';
        }
      }

      double? fps;
      if (item.kind == 'video' || item.kind == 'black_video') {
        final fpsMatch = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(err);
        if (fpsMatch != null) {
          final f = double.tryParse(fpsMatch.group(1)!);
          if (f != null && f > 1 && f < 240) fps = f;
        }
      }

      String extra = item.extraInfo;
      if (item.kind == 'audio') {
        final srMatch = RegExp(r'(\d{4,6})\s*Hz').firstMatch(err);
        if (srMatch != null) {
          final khz = (int.parse(srMatch.group(1)!) / 1000.0).toStringAsFixed(1);
          extra = '$khz kHz';
        }
      }

      if (mounted) {
        setState(() {
          if (durSec != null) item.durationSec = durSec;
          if (resolution.isNotEmpty) item.resolution = resolution;
          if (fps != null) item.fps = fps;
          if (extra.isNotEmpty) item.extraInfo = extra;
        });
      }
    } catch (_) {}
  }

  Future<void> _importAnyResource() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Media to Resources Bin (Video, Audio, Image, SRT)',
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: [
        'mp4',
        'mov',
        'mkv',
        'avi',
        'webm',
        'mp3',
        'wav',
        'm4a',
        'aac',
        'ogg',
        'flac',
        'png',
        'jpg',
        'jpeg',
        'webp',
        'srt',
      ],
    );
    if (res == null) return;
    for (final path in res.paths.whereType<String>()) {
      _addFileToMediaPool(path);
    }
  }

  Future<void> _importSpecificMedia(String kind) async {
    FileType pickerType = FileType.custom;
    List<String>? exts;
    String title = 'Import Media';
    switch (kind) {
      case 'video':
        title = 'Import Video Files';
        exts = ['mp4', 'mov', 'mkv', 'avi', 'webm', 'flv', 'wmv'];
        break;
      case 'audio':
        title = 'Import Audio / Music / Voiceover';
        exts = ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'];
        break;
      case 'image':
        title = 'Import Images / Logos';
        exts = ['png', 'jpg', 'jpeg', 'webp'];
        break;
      case 'srt':
        title = 'Import .SRT Subtitles';
        exts = ['srt'];
        break;
      default:
        await _importAnyResource();
        return;
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: title,
      allowMultiple: true,
      type: pickerType,
      allowedExtensions: exts,
    );
    if (res == null) return;
    for (final path in res.paths.whereType<String>()) {
      _addFileToMediaPool(path);
    }
  }

  Future<void> _addMediaToTimeline(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};
    const imageExts = {'.png', '.jpg', '.jpeg', '.webp'};

    if (ext == '.srt') {
      await _loadSrtIntoCaptionsTrack(path);
      return;
    }

    _pushHistory();

    if (audioExts.contains(ext)) {
      final dur = await ClipService.probeDurationSec(path);
      final targetLane = _clips.isEmpty ? 'a1' : 'a2';
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'audio',
        name: p.basename(path),
        content: path,
        startSec: _currentSec,
        endSec: _currentSec + dur,
        position: targetLane,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _statusMessage =
            'Added Audio to Timeline (${targetLane.toUpperCase()}): ${p.basename(path)}';
      });
      if (_clips.isEmpty) {
        await _loadPreview(path, autoPlay: autoPlay);
      }
      return;
    }

    if (imageExts.contains(ext)) {
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'image',
        name: p.basename(path),
        content: path,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 180,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle();
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _statusMessage = 'Added Image to Timeline: ${p.basename(path)}';
      });
      return;
    }

    final baseLower = p.basename(path).toLowerCase();
    final isBlackMatte = baseLower.startsWith('black_video_') ||
        baseLower.startsWith('color_matte_') ||
        _mediaPool.any((m) => m.path == path && m.kind == 'black_video');

    final probedDur = await ClipService.probeDurationSec(path);
    final initialDur = isBlackMatte ? math.max(probedDur, 30.0) : probedDur;
    final maxStretchDur = isBlackMatte ? 36000.0 : probedDur; // 10 hours stretchable!

    double startAt = 0.0;
    for (final c in _clips) {
      if (c.endSec > startAt) startAt = c.endSec;
    }

    final newClip = VideoClipItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      path: path,
      name: isBlackMatte ? 'Black Video' : p.basename(path),
      startSec: startAt,
      durationSec: initialDur,
      sourceDurationSec: maxStretchDur,
      hasAudio: !isBlackMatte,
      isAudioLinked: !isBlackMatte,
    );

    setState(() {
      _clips.add(newClip);
      _selectedClipId = newClip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = 'Added to Timeline (V1 + A1): ${newClip.name}';
    });

    await _loadPreview(path, autoPlay: autoPlay);
  }

  /// Moves a V1 clip up to V2, or an A1 clip audio down to A2
  void _handleMoveClipTrack(VideoClipItem clip, String target, int direction) {
    _pushHistory();
    if (target == 'video' && direction < 0) {
      // Move Video from V1 -> V2 Overlay Track
      final newLayer = TimelineLayer(
        id: 'v2_${DateTime.now().microsecondsSinceEpoch}',
        type: 'video',
        name: clip.name,
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'center',
        size: 320,
      );
      setState(() {
        _clips.removeWhere((c) => c.id == clip.id);
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle();
        _selectedClipId = null;
        _selectedLayerId = newLayer.id;
        _statusMessage = 'Moved "${clip.name}" from V1 → V2';
      });
    } else if (target == 'audio' && direction > 0 && clip.hasAudio) {
      // Move Audio from A1 -> A2 Audio Track
      final newAudio = TimelineLayer(
        id: 'a2_${DateTime.now().microsecondsSinceEpoch}',
        type: 'audio',
        name: '${clip.name} (Audio)',
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'a2',
      );
      setState(() {
        clip.hasAudio = false;
        _layers.add(newAudio);
        _layerStyles[newAudio.id] = LayerStyle();
        _selectedClipId = null;
        _selectedLayerId = newAudio.id;
        _statusMessage = 'Moved "${clip.name}" audio from A1 → A2';
      });
      _player.setVolume(0.0);
    }
  }

  /// Cleans up unused trailing empty_audio tracks when audio moves up
  void _cleanupTrailingEmptyAudioTracks() {
    while (_layers.isNotEmpty) {
      final lastAudioIdx = _layers.lastIndexWhere(
          (l) => (l.type == 'audio' && l.position != 'a1') || l.type == 'empty_audio');
      if (lastAudioIdx != -1 && _layers[lastAudioIdx].type == 'empty_audio') {
        _layers.removeAt(lastAudioIdx);
      } else {
        break;
      }
    }
  }

  /// Directly moves an audio layer to track A1, A2, A3, or A4
  void _handleMoveLayerToAudioTrack(int idx, int targetTrackNum) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    if (layer.type != 'audio') return;

    _pushHistory();
    setState(() {
      if (targetTrackNum <= 1) {
        layer.position = 'a1';
        _cleanupTrailingEmptyAudioTracks();
        _statusMessage = 'Moved "${layer.name}" → A1';
        return;
      }

      layer.position = 'a2';
      final item = _layers.removeAt(idx);
      final targetSlotIndex = targetTrackNum - 2; // 0 => A2, 1 => A3, 2 => A4

      // Count current A2+ audio entries
      int currentA2PlusCount() => _layers
          .where((l) =>
              (l.type == 'audio' && l.position != 'a1') ||
              l.type == 'empty_audio')
          .length;

      while (currentA2PlusCount() < targetSlotIndex) {
        _layers.add(TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}_${currentA2PlusCount()}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ));
      }

      // Insert item at exact targetSlotIndex among A2+ audio entries
      int seen = 0;
      int insertPos = _layers.length;
      for (int i = 0; i < _layers.length; i++) {
        final l = _layers[i];
        final isA2Plus =
            (l.type == 'audio' && l.position != 'a1') || l.type == 'empty_audio';
        if (isA2Plus) {
          if (seen == targetSlotIndex) {
            insertPos = i;
            break;
          }
          seen++;
        }
      }
      _layers.insert(insertPos, item);
      // If we replaced an empty_audio slot right after it, remove that redundant empty slot
      if (insertPos + 1 < _layers.length &&
          _layers[insertPos + 1].type == 'empty_audio') {
        _layers.removeAt(insertPos + 1);
      }
      _cleanupTrailingEmptyAudioTracks();
      _statusMessage = 'Moved "${item.name}" → A$targetTrackNum';
    });
  }

  /// Reorders V2 <-> V3 or A1 <-> A2 <-> A3 <-> A4 tracks vertically (and moves V2 video back down to V1)
  void _handleMoveLayerTrack(int idx, int direction) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    final isAudio = layer.type == 'audio' || layer.type == 'empty_audio';

    // 1. Audio on A1 dragged DOWN -> move to A2 (top of A2+ list)
    if (layer.type == 'audio' && layer.position == 'a1' && direction > 0) {
      _pushHistory();
      setState(() {
        layer.position = 'a2';
        final item = _layers.removeAt(idx);
        final firstA2Idx = _layers.indexWhere((l) =>
            (l.type == 'audio' && l.position != 'a1') ||
            l.type == 'empty_audio');
        if (firstA2Idx != -1) {
          _layers.insert(firstA2Idx, item);
          if (firstA2Idx + 1 < _layers.length &&
              _layers[firstA2Idx + 1].type == 'empty_audio') {
            _layers.removeAt(firstA2Idx + 1);
          }
        } else {
          _layers.add(item);
        }
        _statusMessage = 'Moved "${item.name}" from A1 → A2';
      });
      return;
    }

    // 2. Find nearest track in same group (visual or A2+ audio, skipping A1 audio)
    int step = isAudio ? direction : -direction;
    int target = idx + step;
    while (target >= 0 && target < _layers.length) {
      final targetLayer = _layers[target];
      final targetIsAudio = targetLayer.type == 'audio' ||
          targetLayer.type == 'empty_audio';
      final targetIsA1 =
          targetLayer.type == 'audio' && targetLayer.position == 'a1';
      if (targetIsAudio == isAudio && !targetIsA1) {
        _pushHistory();
        setState(() {
          final item = _layers.removeAt(idx);
          _layers.insert(target, item);
          if (isAudio && direction < 0) {
            _cleanupTrailingEmptyAudioTracks();
          }
          _statusMessage =
              'Moved "${item.name}" track ${direction < 0 ? "Up" : "Down"}';
        });
        return;
      }
      target += step;
    }

    // 3. Audio on A2+ dragged DOWN when no track exists below it -> create empty slot above so it moves to A3 / A4
    if (layer.type == 'audio' && layer.position != 'a1' && direction > 0) {
      final a2PlusList = _layers
          .where((l) =>
              (l.type == 'audio' && l.position != 'a1') ||
              l.type == 'empty_audio')
          .toList();
      final currentSlot = a2PlusList.indexOf(layer); // 0 => A2, 1 => A3, 2 => A4
      final nextTrackNum = currentSlot + 3; // A3, A4, ...
      if (nextTrackNum <= 6) {
        _pushHistory();
        setState(() {
          _layers.insert(
            idx,
            TimelineLayer(
              id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
              type: 'empty_audio',
              name: 'Open Audio Layer',
              content: '',
              startSec: 0,
              endSec: 5,
            ),
          );
          _statusMessage = 'Moved "${layer.name}" → A$nextTrackNum';
        });
      }
      return;
    }

    // 4. Topmost A2 audio layer dragged UP -> move into A1 track
    if (layer.type == 'audio' && layer.position != 'a1' && direction < 0) {
      _pushHistory();
      setState(() {
        layer.position = 'a1';
        _cleanupTrailingEmptyAudioTracks();
        _statusMessage = 'Moved "${layer.name}" from A2 → A1';
      });
      return;
    }

    // 5. V2 video layer dragged DOWN past bottom visual track -> put back on V1
    if (!isAudio && direction > 0 && layer.type == 'video') {
      _pushHistory();
      final dur = (layer.endSec - layer.startSec).clamp(0.5, 99999.0);
      final restoredClip = VideoClipItem(
        id: 'v1_${DateTime.now().microsecondsSinceEpoch}',
        path: layer.content,
        name: layer.name,
        startSec: layer.startSec,
        durationSec: dur,
        sourceDurationSec: dur,
        hasAudio: true,
        isAudioLinked: true,
      );
      setState(() {
        _layers.removeAt(idx);
        _clips.add(restoredClip);
        _selectedLayerId = null;
        _selectedClipId = restoredClip.id;
        _selectedClipTarget = 'video';
        _statusMessage = 'Moved "${layer.name}" back to V1';
      });
    }
  }

  void _handleAddLayerAction(String type) {
    if (type == 'video_track') {
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_v_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_video',
          name: 'Open Video Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ));
        _statusMessage = 'Added Video Layer (V2+)';
      });
      return;
    }
    if (type == 'audio_track') {
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ));
        _statusMessage = 'Added Audio Layer (A2+)';
      });
      return;
    }
    _showAddLayerDialog(type);
  }

  Future<void> _populateEmptyTrack(int idx, String itemType) async {
    if (idx < 0 || idx >= _layers.length) return;
    final id = _layers[idx].id;

    if (itemType == 'video') {
      final res = await FilePicker.platform.pickFiles(type: FileType.video);
      if (res == null || res.files.single.path == null) return;
      final vidPath = res.files.single.path!;
      setState(() => _layers.removeAt(idx));
      await _addMediaToTimeline(vidPath, autoPlay: false);
      return;
    }

    if (itemType == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      final audPath = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(audPath);
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'audio',
        name: p.basename(audPath),
        content: audPath,
        startSec: _currentSec,
        endSec: _currentSec + dur,
        position: 'a2',
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      final imgPath = res.files.single.path!;
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'image',
        name: p.basename(imgPath),
        content: imgPath,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 180,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'text') {
      _pushHistory();
      final txt = _textController.text.trim().isEmpty
          ? 'New Text'
          : _textController.text.trim();
      final filled = TimelineLayer(
        id: id,
        type: 'text',
        name: txt,
        content: txt,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: _textSize.round(),
        color: _textColor,
        fontPath: _activeFontPath,
        align: _textAlign,
        textCase: _textCase,
        letterSpacing: _letterSpacing,
        lineSpacing: _lineSpacing,
        bgOpacity: _textBgOpacity,
        isBold: _textIsBold,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: _textHasStroke,
          strokeColor: _textStrokeColor,
          strokeWidth: _textStrokeWidth,
        );
        if (_loadedTextFontFamily != null) {
          _layerFontFamilies[id] = _loadedTextFontFamily!;
        }
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'shape') {
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'shape',
        name: 'Rectangle Box',
        content: 'rectangle',
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 160,
        color: '#06B6D4',
        bgOpacity: 0.75,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: false,
          strokeColor: '#FFFFFF',
          strokeWidth: 3.0,
        );
      });
      _selectLayer(filled);
    }
  }

  Future<void> _loadSrtIntoCaptionsTrack(
    String srtPath, {
    String? targetTrackId,
  }) async {
    final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
    if (loaded.isEmpty) {
      _setStatus('No valid subtitle entries found in SRT.');
      return;
    }
    final tid = targetTrackId ?? _activeCaptionTrackId;
    final extra = tid == 'C1' ? null : _findExtraCaptionTrack(tid);
    _pushHistory();
    setState(() {
      if (extra != null) {
        extra.srtPath = srtPath;
        extra.rawCaptions
          ..clear()
          ..addAll(_buildRawBaseCaptions(loaded));
        extra.captions
          ..clear()
          ..addAll(loaded);
        extra.style.isVisible = true;
        _selectedCaptionId = extra.captions.first.id;
      } else {
        _activeSrtPath = srtPath;
        _rawCaptions
          ..clear()
          ..addAll(_buildRawBaseCaptions(loaded));
        _captions
          ..clear()
          ..addAll(loaded);
        _captionStyle.isVisible = true;
        _selectedCaptionId = _captions.first.id;
      }
      _captionListRev++;
      _selectedClipId = null;
      _selectedLayerId = null;
      _statusMessage = 'Loaded ${loaded.length} captions onto $tid Track!';
      _showStatusCard = true;
    });
  }

  Future<void> _importSrtToTimeline() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import .SRT Subtitles onto C1 Track',
      type: FileType.custom,
      allowedExtensions: ['srt'],
    );
    if (res == null || res.files.single.path == null) return;
    await _loadSrtIntoCaptionsTrack(res.files.single.path!);
  }

  void _addCaptionAtPlayhead() {
    _pushHistory();
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final st = extra?.style ?? _captionStyle;
    final list = extra?.captions ?? _captions;
    final start = _currentSec;
    final newCap = CaptionItem(
      id: 'cap_${tid}_${DateTime.now().microsecondsSinceEpoch}',
      startSec: start,
      endSec: start + 3.0,
      text: st.isRtl ? 'نیا کیپشن یہاں لکھیں' : 'New Caption Text',
    );
    setState(() {
      list.add(newCap);
      list.sort((a, b) => a.startSec.compareTo(b.startSec));
      _selectedCaptionId = newCap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      st.isVisible = true;
      _selectedTab = 0;
      _statusMessage =
          'Added caption block on $tid at ${start.toStringAsFixed(1)}s';
    });
  }

  void _selectCaption(CaptionItem cap, {String? trackId}) {
    final resolvedTrack = trackId ??
        (_captions.any((c) => c.id == cap.id)
            ? 'C1'
            : (_extraCaptionTracks
                    .where((t) => t.captions.any((c) => c.id == cap.id))
                    .map((t) => t.id)
                    .firstOrNull ??
                _activeCaptionTrackId));
    setState(() {
      _activeCaptionTrackId = resolvedTrack;
      _selectedCaptionId = cap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      _selectedTab = 0;
      _statusMessage =
          'Selected $resolvedTrack Caption (${cap.startSec.toStringAsFixed(1)}s–${cap.endSec.toStringAsFixed(1)}s)';
    });
  }

  void _deleteCaption(CaptionItem cap, {String? trackId}) {
    _pushHistory();
    setState(() {
      String removedFrom = trackId ?? 'C1';
      if (trackId == null || trackId == 'C1') {
        final before = _captions.length;
        _captions.removeWhere((c) => c.id == cap.id);
        if (_captions.length != before) removedFrom = 'C1';
      }
      for (final t in _extraCaptionTracks) {
        if (trackId == null || trackId == t.id) {
          final before = t.captions.length;
          t.captions.removeWhere((c) => c.id == cap.id);
          if (t.captions.length != before) removedFrom = t.id;
        }
      }
      if (_selectedCaptionId == cap.id) _selectedCaptionId = null;
      _statusMessage = 'Deleted caption block from $removedFrom Track.';
    });
  }

  void _addShapeLayer(String shapeType) {
    _pushHistory();
    final labels = {
      'rectangle': 'Rectangle Box',
      'circle': 'Circle Shape',
      'rounded_box': 'Rounded Box',
      'line': 'Accent Line',
      'fullscreen': 'Full Screen Overlay',
    };
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'shape',
      name: labels[shapeType] ?? 'Shape',
      content: shapeType,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: 'center',
      size: shapeType == 'fullscreen' ? 1080 : 260,
      color: '#06B6D4',
      bgOpacity: 0.75,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: false,
        strokeColor: '#FFFFFF',
        strokeWidth: 3.0,
      );
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = 'Added ${newLayer.name}';
    });
  }

  void _addPresetTextLayer(String presetKind) {
    _pushHistory();
    String defaultTxt = _textController.text.trim();
    double sizeVal = _textSize;
    String posVal = _textPosition;

    if (presetKind == 'title') {
      defaultTxt = defaultTxt.isEmpty ? 'Main Heading Title' : defaultTxt;
      sizeVal = 64;
      posVal = 'center';
    } else if (presetKind == 'subtitle') {
      defaultTxt = defaultTxt.isEmpty ? 'Subtitle Caption Text' : defaultTxt;
      sizeVal = 42;
      posVal = 'bottom';
    } else if (presetKind == 'body') {
      defaultTxt = defaultTxt.isEmpty ? 'Body description text' : defaultTxt;
      sizeVal = 30;
      posVal = 'bottom_left';
    }

    _textController.text = defaultTxt;
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'text',
      name: defaultTxt,
      content: defaultTxt,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: posVal,
      size: sizeVal.round(),
      color: _textColor,
      fontPath: _activeFontPath,
      align: _textAlign,
      textCase: _textCase,
      letterSpacing: _letterSpacing,
      lineSpacing: _lineSpacing,
      bgOpacity: _textBgOpacity,
      isBold: _textIsBold,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: _textHasStroke,
        strokeColor: _textStrokeColor,
        strokeWidth: _textStrokeWidth,
      );
      if (_loadedTextFontFamily != null) {
        _layerFontFamilies[newLayer.id] = _loadedTextFontFamily!;
      }
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _propTextController.text = defaultTxt;
      _statusMessage = 'Added text layer: $defaultTxt';
    });
  }

  void _selectClip(VideoClipItem clip, String target) async {
    setState(() {
      _selectedClipId = clip.id;
      _selectedClipTarget = target;
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = target == 'audio'
          ? 'Selected Audio (A1): ${clip.name}'
          : 'Selected Video (V1): ${clip.name}';
    });
    if (_previewPath != clip.path) {
      await _loadPreview(clip.path, autoPlay: false);
    }
    _player.setVolume(
        (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : _volume * clip.volume);
    _player.setRate(clip.speed);
  }

  void _selectLayer(TimelineLayer layer) {
    setState(() {
      _selectedLayerId = layer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      final st = _layerStyles.putIfAbsent(layer.id, () => LayerStyle());
      if (layer.type == 'text') {
        _propTextController.text = layer.content;
        _textController.text = layer.content;
        _textSize = layer.size.toDouble();
        _textColor = ColorUtils.toHex(ColorUtils.parseColor(layer.color));
        _textAlign = layer.align;
        _textCase = layer.textCase;
        _letterSpacing = layer.letterSpacing;
        _lineSpacing = layer.lineSpacing;
        _textBgOpacity = layer.bgOpacity;
        _textIsBold = layer.isBold;
        _textHasStroke = st.hasStroke;
        _textStrokeColor = st.strokeColor;
        _textStrokeWidth = st.strokeWidth;
        _selectedTab = 0;
      } else {
        _selectedTab = 0;
      }
      _statusMessage = 'Selected ${layer.type.toUpperCase()}: ${layer.name}';
    });
    if (layer.type == 'audio' &&
        _clips.isEmpty &&
        _previewPath != layer.content &&
        File(layer.content).existsSync()) {
      _loadPreview(layer.content, autoPlay: false);
    }
  }

  void _deleteSelected() {
    if (_selectedCaptionId != null) {
      final cap = _selectedCaption;
      if (cap != null) _deleteCaption(cap);
      return;
    }
    if (_selectedLayerId != null) {
      _pushHistory();
      setState(() {
        _layers.removeWhere((l) => l.id == _selectedLayerId);
        _layerStyles.remove(_selectedLayerId);
        _layerFontFamilies.remove(_selectedLayerId);
        _selectedLayerId = null;
        if (_clips.isEmpty && !_layers.any((l) => l.type == 'audio')) {
          _previewPath = null;
          _videoResolutionBadge = '';
          _player.stop();
        }
        _statusMessage = 'Layer deleted.';
      });
      return;
    }
    final clip = _selectedClip;
    if (clip != null) {
      _pushHistory();
      if (_selectedClipTarget == 'audio') {
        setState(() {
          clip.hasAudio = false;
          _selectedClipTarget = 'video';
          _statusMessage = 'Audio track (A1) deleted for ${clip.name}.';
        });
        _player.setVolume(0.0);
      } else {
        setState(() {
          _clips.removeWhere((c) => c.id == clip.id);
          _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
          if (_clips.isEmpty) {
            _previewPath = null;
            _videoResolutionBadge = '';
            _player.stop();
          }
          _statusMessage = 'Video clip deleted from timeline.';
        });
      }
    }
  }

  void _duplicateClip(VideoClipItem clip) {
    _pushHistory();
    final dup = clip.copy(
      newId: 'dup_${DateTime.now().microsecondsSinceEpoch}',
      newStartSec: clip.endSec + 0.1,
    );
    setState(() {
      _clips.add(dup);
      _selectedClipId = dup.id;
      _statusMessage = 'Duplicated clip: ${clip.name}';
    });
  }

  void _changeClipSpeed(VideoClipItem clip, double speed) {
    _pushHistory();
    setState(() {
      clip.speed = speed;
      _statusMessage = 'Set clip speed to ${speed.toStringAsFixed(1)}x';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setRate(speed);
    }
  }

  void _toggleClipMute(VideoClipItem clip) {
    _pushHistory();
    setState(() {
      clip.isAudioMuted = !clip.isAudioMuted;
      _statusMessage = clip.isAudioMuted
          ? 'Muted audio (A1) for ${clip.name}'
          : 'Unmuted audio (A1) for ${clip.name}';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setVolume(
          (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : _volume * clip.volume);
    }
  }

  void _toggleMute() {
    setState(() {
      if (_volume > 0) {
        _lastVolume = _volume;
        _volume = 0;
      } else {
        _volume = _lastVolume > 0 ? _lastVolume : 100.0;
      }
    });
    _player.setVolume(_volume);
  }

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${two(d.inHours)}:$mins:$secs' : '$mins:$secs';
  }

  String _formatFfmpegDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }

  /// Applies Premiere/CapCut-style easing curve (linear, ease_in, ease_out, ease_in_out)
  double _applyEasing(double p, String easing) {
    final u = p.clamp(0.0, 1.0);
    switch (easing) {
      case 'ease_in':
        return u * u * u;
      case 'ease_out':
        final inv = 1.0 - u;
        return 1.0 - (inv * inv * inv);
      case 'ease_in_out':
        return u * u * (3.0 - 2.0 * u);
      case 'linear':
      default:
        return u;
    }
  }

  /// Interpolates Keyframes smoothly between two points using the selected Easing Curve
  KeyframePoint? _evalKeyframes(AdvancedEffectsData fx, double t) {
    if (fx.keyframes.isEmpty) return null;
    if (fx.keyframes.length == 1 || t <= fx.keyframes.first.timeSec) {
      return fx.keyframes.first;
    }
    if (t >= fx.keyframes.last.timeSec) {
      return fx.keyframes.last;
    }
    for (int i = 0; i < fx.keyframes.length - 1; i++) {
      final a = fx.keyframes[i];
      final b = fx.keyframes[i + 1];
      if (t >= a.timeSec && t <= b.timeSec) {
        final span = (b.timeSec - a.timeSec).clamp(0.001, 99999.0);
        final rawP = ((t - a.timeSec) / span).clamp(0.0, 1.0);
        final e = _applyEasing(rawP, fx.easing);
        double lerp(double v1, double v2) => v1 + (v2 - v1) * e;
        return KeyframePoint(
          timeSec: t,
          scale: lerp(a.scale, b.scale),
          rotation: lerp(a.rotation, b.rotation),
          xPos: lerp(a.xPos, b.xPos),
          yPos: lerp(a.yPos, b.yPos),
          opacity: lerp(a.opacity, b.opacity),
          blur: lerp(a.blur, b.blur),
          maskSize: lerp(a.maskSize, b.maskSize),
          maskX: lerp(a.maskX, b.maskX),
          maskY: lerp(a.maskY, b.maskY),
        );
      }
    }
    return fx.keyframes.last;
  }

  /// Applies Live Blur, Animated Mask & Blending Mode to Preview Widget
  Widget _applyLiveEffects({
    required Widget child,
    required AdvancedEffectsData? fx,
    required double blurSigma,
    required double maskSize,
    double maskX = 0.5,
    double maskY = 0.5,
  }) {
    Widget result = child;

    // 1. Live Blur (Gaussian / Box / Motion)
    if (blurSigma > 0.1) {
      final isMotion = fx?.blurType == 'motion';
      result = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: isMotion ? (blurSigma * 0.15) : blurSigma,
          tileMode: TileMode.decal,
        ),
        child: result,
      );
    }

    // 2. Live Mask (Rectangle / Circle / Split H / Split V + Position X/Y + Invert)
    if (fx != null && fx.maskType != 'none') {
      result = ClipPath(
        clipper: _StudioMaskClipper(
          maskType: fx.maskType,
          maskSize: maskSize,
          maskX: maskX,
          maskY: maskY,
          invert: fx.maskInvert,
        ),
        child: result,
      );
    }

    // 3. Live Blending Mode
    if (fx != null && fx.blendMode != 'normal') {
      const modeMap = {
        'multiply': BlendMode.multiply,
        'screen': BlendMode.screen,
        'overlay': BlendMode.overlay,
        'darken': BlendMode.darken,
        'lighten': BlendMode.lighten,
        'addition': BlendMode.plus,
        'difference': BlendMode.difference,
      };
      final mode = modeMap[fx.blendMode];
      if (mode != null) {
        result = ColorFiltered(
          colorFilter: ColorFilter.mode(Colors.white.withAlpha(235), mode),
          child: result,
        );
      }
    }

    return result;
  }

  List<double> _buildColorMatrix() {
    final s = _saturation, c = _contrast, b = _brightness * 255.0;
    final sr = (1.0 - s) * 0.2126,
        sg = (1.0 - s) * 0.7152,
        sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - c) + b;
    return [
      (sr + s) * c, sg * c, sb * c, 0, t,
      sr * c, (sg + s) * c, sb * c, 0, t,
      sr * c, sg * c, (sb + s) * c, 0, t,
      0, 0, 0, 1, 0,
    ];
  }

  Future<void> _loadPreview(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    final wasEmpty = _previewPath == null;
    setState(() => _previewPath = path);

    AiToolsService.probeFps(path).then((fps) {
      if (mounted && _previewPath == path) {
        setState(() => _currentVideoFps = fps);
      }
    });

    _probeVideoDimensions(path).then((dim) {
      if (mounted && _previewPath == path) {
        setState(() {
          _videoAspectRatio = dim.ratio;
          _videoResolutionBadge = dim.badge;
        });
      }
    });

    await WidgetsBinding.instance.endOfFrame;
    if (wasEmpty) {
      await Future.delayed(const Duration(milliseconds: 120));
    }
    if (!mounted || _previewPath != path) return;

    await _player.open(Media(path), play: autoPlay);
    await _player.setVolume(_volume);
  }

  void _stopVirtualPlayback() {
    _virtualPlayTimer?.cancel();
    _virtualPlayTimer = null;
  }

  double get _playableTimelineEndSec {
    double maxEnd = _totalDur.inMilliseconds / 1000.0;
    for (final c in _clips) {
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          l.endSec > maxEnd) {
        maxEnd = l.endSec;
      }
    }
    for (final cap in _captions) {
      if (cap.endSec > maxEnd) maxEnd = cap.endSec;
    }
    return math.max(maxEnd, 5.0);
  }

  void _startVirtualPlayback() {
    _stopVirtualPlayback();
    final endSec = _playableTimelineEndSec;
    if (_currentSec >= endSec - 0.05) {
      setState(() => _currentPos = Duration.zero);
    }
    setState(() => _isPlaying = true);
    _virtualPlayTimer =
        Timer.periodic(const Duration(milliseconds: 33), (timer) {
      if (!mounted || !_isPlaying) {
        timer.cancel();
        return;
      }
      final nextMs = _currentPos.inMilliseconds + 33;
      final maxMs = (endSec * 1000).round();
      if (nextMs >= maxMs) {
        timer.cancel();
        _virtualPlayTimer = null;
        _player.pause();
        setState(() {
          _currentPos = Duration(milliseconds: maxMs);
          _isPlaying = false;
        });
      } else {
        setState(() {
          _currentPos = Duration(milliseconds: nextMs);
        });
      }
    });
  }

  Future<void> _togglePlayPause() async {
    if (_isPlaying) {
      _stopVirtualPlayback();
      _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
      setState(() => _isPlaying = false);
      await _player.pause();
      return;
    }

    String? targetPath = _previewPath ?? _activePreviewClip?.path;
    if (targetPath == null) {
      for (final l in _layers) {
        if (l.type == 'audio' && File(l.content).existsSync()) {
          targetPath = l.content;
          break;
        }
      }
    }
    if (targetPath == null || !File(targetPath).existsSync()) return;

    final hasLoadedMedia = _player.state.playlist.medias.isNotEmpty;
    if (!hasLoadedMedia) {
      await _loadPreview(targetPath, autoPlay: true);
      return;
    }

    final playerMaxSec =
        (_totalDur.inMilliseconds / 1000.0).clamp(0.1, 99999.0);
    final playableEnd = _playableTimelineEndSec;

    if (playableEnd > playerMaxSec + 0.35 || _currentSec >= playerMaxSec - 0.1) {
      _startVirtualPlayback();
      if (_currentSec < playerMaxSec - 0.1) {
        await _player.seek(_currentPos);
        await _player.play();
      }
      return;
    }

    if (_player.state.completed) {
      await _player.seek(Duration.zero);
      setState(() => _currentPos = Duration.zero);
    }
    await _player.play();
  }

  Future<void> _seekToSeconds(double sec) async {
    final playerMaxSec =
        (_totalDur.inMilliseconds / 1000.0).clamp(0.1, 99999.0);
    final timelineMaxSec = math.max(_totalSec, playerMaxSec);
    final clamped = sec.clamp(0.0, timelineMaxSec).toDouble();
    _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 300));
    if (mounted) {
      setState(() {
        _currentPos = Duration(milliseconds: (clamped * 1000).round());
      });
    }
    if (_previewPath != null && _player.state.playlist.medias.isNotEmpty) {
      final playerTargetSec = clamped <= playerMaxSec
          ? clamped
          : (playerMaxSec > 0.2 ? (clamped % playerMaxSec) : 0.0);
      await _player
          .seek(Duration(milliseconds: (playerTargetSec * 1000).round()));
    }
  }

  Future<void> _stepFrames(int frames) async {
    if (_previewPath == null) return;
    if (_isPlaying) {
      await _player.pause();
    }
    final fps = _currentVideoFps > 0 ? _currentVideoFps : 30.0;
    final stepSec = frames / fps;
    await _seekToSeconds(_currentSec + stepSec);
  }

  Future<void> _pickVideos() async {
    await _importAnyResource();
  }

  Future<void> _pickOutputFolder() async {
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Select Output Folder');
    if (dir != null) {
      setState(() {
        _outputFolder = dir;
        FFmpegService.customOutputDir = dir;
        _statusMessage = 'Output folder set to: $dir';
        _showStatusCard = true;
      });
    }
  }

  void _clearOutputFolder() {
    setState(() {
      _outputFolder = null;
      FFmpegService.customOutputDir = null;
      _statusMessage = 'Output folder reset to original video folder.';
    });
  }

  Future<void> _openOutputFolder() async {
    final target = _lastOutputPath ?? _outputFolder;
    if (target == null) return;
    if (FileSystemEntity.isDirectorySync(target)) {
      await Process.run('explorer', [target]);
    } else if (FileSystemEntity.isFileSync(target)) {
      await Process.run('explorer', ['/select,', target]);
    } else {
      await Process.run('explorer', [p.dirname(target)]);
    }
  }

  Future<void> _pickSingleFile(FileType type, List<String>? exts,
      void Function(String) onPicked) async {
    final result = await FilePicker.platform.pickFiles(
      type: exts != null ? FileType.custom : type,
      allowedExtensions: exts,
    );
    if (result != null && result.files.single.path != null) {
      onPicked(result.files.single.path!);
    }
  }

  Future<void> _runBladeSplit() async {
    final targetClip = _activePreviewClip;
    if (targetClip == null || _isProcessing) return;
    if (_currentPos.inMilliseconds <= 100) {
      _setStatus('Move the Cyan Playhead forward before clicking Split.');
      return;
    }
    _pushHistory();
    final splitTime = _formatFfmpegDuration(_currentPos);
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = 'Blade splitting at $splitTime...';
    });
    _syncSpinner();
    try {
      final parts = await FFmpegService.bladeSplitAt(
        targetClip.path,
        splitTime,
        onProgress: (val) => setState(() => _progress = val),
      );
      final dur1 = await ClipService.probeDurationSec(parts[0]);
      final dur2 = await ClipService.probeDurationSec(parts[1]);

      setState(() {
        final idx = _clips.indexOf(targetClip);
        final c1 = VideoClipItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_1',
          path: parts[0],
          name: p.basename(parts[0]),
          startSec: targetClip.startSec,
          durationSec: dur1,
          sourceDurationSec: dur1,
          hasAudio: targetClip.hasAudio,
          isAudioLinked: targetClip.isAudioLinked,
        );
        final c2 = VideoClipItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_2',
          path: parts[1],
          name: p.basename(parts[1]),
          startSec: targetClip.startSec + dur1,
          durationSec: dur2,
          sourceDurationSec: dur2,
          hasAudio: targetClip.hasAudio,
          isAudioLinked: targetClip.isAudioLinked,
        );
        if (idx != -1) {
          _clips.removeAt(idx);
          _clips.insertAll(idx, [c1, c2]);
        } else {
          _clips.addAll([c1, c2]);
        }
        _selectedClipId = c1.id;
        _lastOutputPath = parts.first;
        _statusMessage = 'Split complete at $splitTime!';
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  Future<void> _applySelectedClipEdits() async {
    final clip = _selectedClip;
    if (clip == null || _isProcessing) return;
    _pushHistory();
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.2;
      _statusMessage = 'Rendering clip edits ($_gpuMode)...';
    });
    _syncSpinner();
    try {
      final out = await ClipService.renderClipEdits(
        clip,
        gpuMode: _gpuMode,
        onProgress: (v) => setState(() => _progress = v),
      );
      final newDur = await ClipService.probeDurationSec(out);
      setState(() {
        clip.path = out;
        clip.name = p.basename(out);
        clip.trimStartSec = 0.0;
        clip.durationSec = newDur;
        clip.sourceDurationSec = newDur;
        clip.scale = 1.0;
        clip.rotation = 0.0;
        clip.opacity = 1.0;
        clip.xPos = 0.5;
        clip.yPos = 0.5;
        clip.speed = 1.0;
        clip.fadeInSec = 0.0;
        clip.fadeOutSec = 0.0;
        _lastOutputPath = out;
        _statusMessage = 'Clip edits saved: ${p.basename(out)}';
      });
      await _loadPreview(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  Future<void> _showAddLayerDialog(String type) async {
    final startCtrl = TextEditingController(text: _currentSec.toStringAsFixed(0));
    final endCtrl =
        TextEditingController(text: (_currentSec + 5).toStringAsFixed(0));
    final textCtrl = TextEditingController(text: _textController.text);
    String? pickedFile;
    String pos = 'center';
    double size = type == 'image' ? 180 : 48;

    if (type == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
    } else if (type == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(pickedFile);
      endCtrl.text = (_currentSec + dur).toStringAsFixed(1);
    }

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Text(
              type == 'audio'
                  ? 'Add Audio Layer'
                  : 'Add ${type.toUpperCase()} Layer',
              style: const TextStyle(fontSize: 13)),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type == 'text') ...[
                  TextField(
                      controller: textCtrl,
                      style: const TextStyle(fontSize: 12),
                      decoration:
                          const InputDecoration(labelText: 'Layer Text')),
                  const SizedBox(height: 8),
                ] else ...[
                  Text('File: ${p.basename(pickedFile!)}',
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFF06B6D4))),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        style: const TextStyle(fontSize: 12),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Start (sec)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        style: const TextStyle(fontSize: 12),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'End (sec)'),
                      ),
                    ),
                  ],
                ),
                if (type != 'audio') ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: pos,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(labelText: 'Position'),
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(value: 'top', child: Text('Top Center')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom', child: Text('Bottom Center')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => pos = v ?? 'center'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(type == 'image' ? 'Width (px):' : 'Font Size:',
                          style: const TextStyle(fontSize: 11)),
                      Text('${size.round()}',
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  Slider(
                    value: size,
                    min: type == 'image' ? 50 : 20,
                    max: type == 'image' ? 600 : 120,
                    activeColor: const Color(0xFF06B6D4),
                    onChanged: (v) => setDialogState(() => size = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                _pushHistory();
                final newLayer = TimelineLayer(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  type: type,
                  name: type == 'text'
                      ? textCtrl.text
                      : p.basename(pickedFile!),
                  content: type == 'text' ? textCtrl.text : pickedFile!,
                  startSec: double.tryParse(startCtrl.text) ?? 0,
                  endSec: double.tryParse(endCtrl.text) ?? 5,
                  position:
                      type == 'audio' ? (_clips.isEmpty ? 'a1' : 'a2') : pos,
                  size: size.round(),
                  color: _textColor,
                  fontPath: _activeFontPath,
                  align: _textAlign,
                  textCase: _textCase,
                  letterSpacing: _letterSpacing,
                  lineSpacing: _lineSpacing,
                  bgOpacity: _textBgOpacity,
                  isBold: _textIsBold,
                );
                setState(() {
                  _layers.add(newLayer);
                  _layerStyles[newLayer.id] = LayerStyle(
                    hasStroke: type == 'text' ? _textHasStroke : false,
                    strokeColor: _textStrokeColor,
                    strokeWidth: _textStrokeWidth,
                  );
                  if (type == 'text' && _loadedTextFontFamily != null) {
                    _layerFontFamilies[newLayer.id] = _loadedTextFontFamily!;
                  }
                });
                _selectLayer(newLayer);
                Navigator.pop(ctx);
              },
              child: const Text('Add Layer'),
            ),
          ],
        ),
      ),
    );
  }

  /// Export se pehle Aspect Ratio (Auto / 16:9 / 9:16 / 1:1), Fit Mode aur Resolution dialog
  Future<({int? height, String ratioMode, String fitMode})?>
      _showExportResolutionDialog() async {
    int? chosenHeight = 1080; // Default: 1080p Full HD
    String chosenRatio = _aspectRatioMode;
    String chosenFit = _aspectFitMode;

    String dimHint(int h, String ratio) {
      if (ratio == '9:16') {
        final longEdge = (((h * 16.0 / 9.0).round()) ~/ 2) * 2;
        return '$h × $longEdge';
      }
      if (ratio == '1:1') {
        return '$h × $h';
      }
      final w = (((h * 16.0 / 9.0).round()) ~/ 2) * 2;
      return '$w × $h';
    }

    return await showDialog<({int? height, String ratioMode, String fitMode})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: const Row(
            children: [
              Icon(Icons.high_quality_rounded,
                  size: 18, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('Export Ratio & Resolution Settings',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: chosenRatio,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Aspect Ratio (Dimensions)',
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'auto', child: Text('Original (Auto Source Ratio)')),
                    DropdownMenuItem(
                        value: '16:9',
                        child: Text('16:9 Horizontal (YouTube / Landscape)')),
                    DropdownMenuItem(
                        value: '9:16',
                        child: Text('9:16 Vertical (Reels / Shorts / TikTok)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (Instagram)')),
                  ],
                  onChanged: (v) => setDialogState(() {
                    chosenRatio = v ?? 'auto';
                    if (chosenRatio != 'auto' && chosenHeight == null) {
                      chosenHeight = 1080;
                    }
                  }),
                ),
                if (chosenRatio != 'auto') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: chosenFit,
                    isDense: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Frame Fit Mode',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'fit',
                        child: Text('Fit Inside (Black Bars — Same as Preview)'),
                      ),
                      DropdownMenuItem(
                        value: 'crop',
                        child: Text('Fill Screen (Center Crop — No Black Bars)'),
                      ),
                      DropdownMenuItem(
                        value: 'blur',
                        child: Text('Blur Background (Reels / Shorts Style)'),
                      ),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => chosenFit = v ?? 'fit'),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : (chosenHeight ?? 0),
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration:
                      const InputDecoration(labelText: 'Output Resolution'),
                  items: [
                    if (chosenRatio == 'auto')
                      const DropdownMenuItem(
                          value: 0,
                          child: Text('Original (Source Resolution)')),
                    DropdownMenuItem(
                        value: 2160,
                        child: Text(
                            '4K Ultra HD (${dimHint(2160, chosenRatio)})')),
                    DropdownMenuItem(
                        value: 1440,
                        child: Text('2K QHD (${dimHint(1440, chosenRatio)})')),
                    DropdownMenuItem(
                        value: 1080,
                        child: Text(
                            '1080p Full HD (${dimHint(1080, chosenRatio)}) — Recommended')),
                    DropdownMenuItem(
                        value: 720,
                        child: Text(
                            '720p HD (${dimHint(720, chosenRatio)} — Fast)')),
                    DropdownMenuItem(
                        value: 480,
                        child: Text(
                            '480p SD (${dimHint(480, chosenRatio)} — Small Size)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => chosenHeight = (v == 0) ? null : v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  height: (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : chosenHeight,
                  ratioMode: chosenRatio,
                  fitMode: chosenFit,
                ),
              ),
              icon: const Icon(Icons.movie_creation_rounded, size: 14),
              label: const Text('Start Export'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportTimeline() async {
    final activeLayers = _exportableLayers;
    final activeClip = _activePreviewClip;
    final activeFx = activeClip != null ? EffectsStore.of(activeClip.id) : null;

    if (_isProcessing || activeClip == null) {
      return;
    }

    // Export se pehle user se Aspect Ratio, Fit Mode aur Resolution poochein
    final picked = await _showExportResolutionDialog();
    if (picked == null) return; // User ne Cancel kiya
    final int? targetHeight = picked.height;
    final String chosenRatio = picked.ratioMode;
    final String chosenFit = picked.fitMode;

    setState(() {
      _aspectRatioMode = chosenRatio;
      _aspectFitMode = chosenFit;
    });

    final ratioLabel = chosenRatio == 'auto' ? '' : '$chosenRatio • ';
    final resLabel =
        '$ratioLabel${targetHeight == null ? 'Original' : '${targetHeight}p'}';

    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = 'Exporting ($resLabel)...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.exportTimeline(
        activeClip.path,
        activeLayers,
        layerStyles: _layerStyles,
        captions: _captions,
        captionStyle: _captionStyle,
        extraCaptionTracks: _extraCaptionTracks,
        autoDucking: _autoDucking,
        targetHeight: targetHeight,
        aspectRatioMode: chosenRatio,
        aspectFitMode: chosenFit,
        baseClipDurationSec: activeClip.durationSec,
        clipEffects: activeFx,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Exported ($resLabel): ${p.basename(out)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  Future<void> _runTool(
    Future<String> Function(String path, void Function(double) onProg)
        singleTask,
    String label,
  ) async {
    final targets = _batchMode ? _videoPaths : [_activePreviewClip!.path];
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = '$label started...';
    });
    _syncSpinner();
    try {
      final outputs = await FFmpegService.runBatch(
        targets,
        (path) => singleTask(path, (val) => setState(() => _progress = val)),
        onProgress: (current, total, fileName) {
          setState(() {
            _progress = 0.0;
            _statusMessage = '$label ($current/$total): $fileName';
          });
        },
      );
      setState(() {
        _lastOutputPath = outputs.last;
        _statusMessage = 'Done! Saved: ${p.basename(outputs.last)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  Future<void> _runMerge({bool withTransition = false}) async {
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = withTransition
          ? 'Applying $_selectedTransition transition...'
          : 'Merging ${_clips.length} videos...';
    });
    _syncSpinner();
    try {
      final output = withTransition
          ? await FFmpegService.mergeWithTransition(
              _videoPaths,
              transition: _selectedTransition,
              duration: _transitionDuration,
              onProgress: (val) => setState(() => _progress = val),
            )
          : await FFmpegService.mergeVideos(
              _videoPaths,
              onProgress: (val) => setState(() => _progress = val),
            );
      setState(() {
        _lastOutputPath = output;
        _statusMessage = 'Done! Saved: ${p.basename(output)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  void _handleCancelActiveAiTask() {
    AiToolsService.cancelActiveTask();
    StudioFontManager.cancelFontDownload();
    setState(() {
      _isDownloadingFonts = false;
      _isCaptioning = false;
      _isProcessing = false;
      _progress = 0.0;
      _statusMessage = 'Task cancelled.';
      _showStatusCard = true;
    });
    _syncSpinner();
  }

  Future<void> _handleDownloadWhisperModelOnly() async {
    if (_isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.02;
      _statusMessage = 'Downloading Whisper $_whisperModel model...';
    });
    _syncSpinner();
    try {
      await AiToolsService.downloadWhisperModel(
        _whisperModel,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      if (mounted) {
        _setStatus('Whisper $_whisperModel model ready offline!');
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleGenerateCaptionsToTrack() async {
    final activeClip = _activePreviewClip;
    final activeVid = activeClip?.path;
    if (activeClip == null || activeVid == null || _isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage =
          'Starting fast whisper.cpp ($_whisperModel) for "${activeClip.name}"...';
    });
    _syncSpinner();
    try {
      final srtPath = await AiToolsService.generateAutoCaptions(
        activeVid,
        language: _whisperLang,
        modelSize: _whisperModel,
        burnIntoVideo: false,
        maxWordsPerCaption: 0,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
      if (mounted) {
        // Offset newly generated captions to the selected clip's timeline position
        final clipStart = activeClip.startSec;
        final clipEnd = activeClip.endSec;
        for (final cap in loaded) {
          cap.startSec += clipStart;
          cap.endSec += clipStart;
          if (_clips.length > 1 && cap.endSec > clipEnd) {
            cap.endSec = clipEnd;
          }
        }
        final validLoaded =
            loaded.where((c) => c.endSec > c.startSec + 0.05).toList();

        final chunkedNew =
            _rechunkCaptionsList(validLoaded, _maxWordsPerCaption);

        _pushHistory();
        setState(() {
          _activeSrtPath = srtPath;
          _lastOutputPath = srtPath;

          // Non-destructive partial regeneration on both raw base & chunked C1 captions:
          final keptRawOutside = _rawCaptions.where((existing) {
            final mid = (existing.startSec + existing.endSec) / 2.0;
            return mid < (clipStart - 0.05) || mid > (clipEnd + 0.05);
          }).toList();

          _rawCaptions
            ..clear()
            ..addAll(keptRawOutside)
            ..addAll(validLoaded.map((c) => c.copy()))
            ..sort((a, b) => a.startSec.compareTo(b.startSec));

          final keptOutside = _captions.where((existing) {
            final mid = (existing.startSec + existing.endSec) / 2.0;
            return mid < (clipStart - 0.05) || mid > (clipEnd + 0.05);
          }).toList();

          _captions
            ..clear()
            ..addAll(keptOutside)
            ..addAll(chunkedNew)
            ..sort((a, b) => a.startSec.compareTo(b.startSec));
          _captionListRev++;

          _selectedCaptionId =
              chunkedNew.isNotEmpty ? chunkedNew.first.id : null;
          _captionStyle.isVisible = true;
          _captionStyle.isRtl = AiToolsService.isRtlLanguage(_whisperLang);
          final reportSuffix = AiToolsService.lastCaptionReport.isNotEmpty
              ? ' • ${AiToolsService.lastCaptionReport}'
              : '';
          _statusMessage = keptOutside.isNotEmpty
              ? 'Updated ${chunkedNew.length} captions$reportSuffix'
              : 'Added ${chunkedNew.length} captions$reportSuffix';
          _showStatusCard = true;
        });
        await AiToolsService.saveCaptionsToSrt(srtPath, _captions);
        await _syncCaptionFontPreview();
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleFixC1WithGemini() async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    final targetLang = extra?.languageCode ?? _whisperLang;
    final targetStyle = extra?.style ?? _captionStyle;
    if (targetCaps.isEmpty || _isAnyBusy) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    if (AiToolsService.geminiApiKey.trim().isEmpty) {
      setState(() {
        _geminiProofread = true;
        AiToolsService.enableGeminiProofread = true;
        _statusMessage =
            'Gemini API Key empty hai — pehle AIza... key paste karein.';
        _showStatusCard = true;
      });
      return;
    }

    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.12;
      _statusMessage =
          'Fixing ${targetCaps.length} $tid captions with Gemini (No Whisper)...';
    });
    _syncSpinner();

    try {
      // If a single video clip starts at 0s, pass it so Gemini hears the actual speaker audio!
      String? audioSourcePath;
      if (_clips.length == 1 &&
          _clips.first.startSec.abs() < 0.15 &&
          File(_clips.first.path).existsSync()) {
        audioSourcePath = _clips.first.path;
      }

      final prevSelectedIdx = _selectedCaptionId == null
          ? -1
          : targetCaps.indexWhere((c) => c.id == _selectedCaptionId);

      final res = await AiToolsService.fixExistingCaptionsWithGemini(
        targetCaps,
        languageCode: targetLang,
        videoPath: audioSourcePath,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;

      if (res.success) {
        _pushHistory();
        setState(() {
          targetCaps
            ..clear()
            ..addAll(res.captions);
          targetRaw
            ..clear()
            ..addAll(_buildRawBaseCaptions(res.captions));
          _captionListRev++;
          if (prevSelectedIdx >= 0 && prevSelectedIdx < targetCaps.length) {
            _selectedCaptionId = targetCaps[prevSelectedIdx].id;
          } else if (targetCaps.isNotEmpty) {
            _selectedCaptionId = targetCaps.first.id;
          }
          targetStyle.isVisible = true;
          targetStyle.isRtl = AiToolsService.isRtlLanguage(targetLang);
          _statusMessage =
              'Fixed ${targetCaps.length} $tid captions • ${res.report}';
          _showStatusCard = true;
        });
        final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
        if (saveSrt != null) {
          try {
            await AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps);
          } catch (_) {}
        }
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Gemini Fix Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleSaveC1ToSrt() async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final list = extra?.captions ?? _captions;
    if (list.isEmpty) return;
    String? targetPath = extra != null ? extra.srtPath : _activeSrtPath;
    if (targetPath == null) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export $tid Captions as .SRT',
        fileName: 'captions_${tid.toLowerCase()}.srt',
        type: FileType.custom,
        allowedExtensions: ['srt'],
      );
      if (chosen == null) return;
      targetPath =
          chosen.toLowerCase().endsWith('.srt') ? chosen : '$chosen.srt';
      if (extra != null) {
        extra.srtPath = targetPath;
      } else {
        _activeSrtPath = targetPath;
      }
    }
    await AiToolsService.saveCaptionsToSrt(targetPath, list);
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage = 'Saved $tid SRT: ${p.basename(targetPath!)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleDirectBurnC1Captions() async {
    final activeVid = _activePreviewClip?.path;
    final hasAnyCaps = _captions.isNotEmpty ||
        _extraCaptionTracks.any((t) => t.captions.isNotEmpty);
    if (activeVid == null || !hasAnyCaps || _isAnyBusy) return;
    final trackNames = <String>[
      if (_captions.isNotEmpty && _captionStyle.isVisible) 'C1',
      for (final t in _extraCaptionTracks)
        if (t.captions.isNotEmpty && t.style.isVisible) t.id,
    ].join('+');
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage = 'Direct-burning $trackNames animated captions...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.burnCaptionItems(
        activeVid,
        _captions,
        _captionStyle,
        extraCaptionTracks: _extraCaptionTracks,
        aspectRatioMode: _aspectRatioMode,
        aspectFitMode: _aspectFitMode,
        onProgress: (v) => setState(() => _progress = v),
      );
      setState(() {
        _lastOutputPath = out;
        _captionStyle.isVisible = false;
        for (final t in _extraCaptionTracks) {
          t.style.isVisible = false;
        }
        _statusMessage =
            'Burned $trackNames captions: ${p.basename(out)} (tracks hidden to avoid double-burn)';
        _showStatusCard = true;
      });
      await _addMediaToTimeline(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  bool get _canPreviewLastOutput {
    if (_lastOutputPath == null || !File(_lastOutputPath!).existsSync()) {
      return false;
    }
    const playable = {'.mp4', '.mov', '.mkv', '.avi', '.webm', '.mp3', '.wav'};
    return playable.contains(p.extension(_lastOutputPath!).toLowerCase());
  }

  Widget _buildShapePreviewWidget(
    TimelineLayer layer,
    LayerStyle style,
    double canvasW,
    double canvasH,
  ) {
    final unit = (canvasH / 1080.0).clamp(0.08, 4.0);
    final hPx = (layer.size * unit).clamp(12.0, canvasH * 4.0).toDouble();
    final aspectW = (hPx * (canvasW / canvasH)).clamp(12.0, canvasW * 4.0).toDouble();
    final fillCol = ColorUtils.parseColor(layer.color,
            fallback: const Color(0xFF06B6D4))
        .withOpacity(layer.bgOpacity.clamp(0.0, 1.0));
    final strokePx = (style.strokeWidth * unit * 1.5).clamp(1.0, 24.0).toDouble();
    final border = style.hasStroke && style.strokeWidth >= 0.5
        ? Border.all(
            color: ColorUtils.parseColor(style.strokeColor,
                fallback: Colors.white),
            width: strokePx,
          )
        : null;
    final kind = layer.content.toLowerCase();

    if (kind.contains('full')) {
      return Container(
        width: canvasW,
        height: canvasH,
        decoration: BoxDecoration(
          color: fillCol,
          border: border,
        ),
      );
    } else if (kind.contains('circle')) {
      return Container(
        width: hPx,
        height: hPx,
        decoration: BoxDecoration(
          color: fillCol,
          shape: BoxShape.circle,
          border: border,
        ),
      );
    } else if (kind.contains('round')) {
      return Container(
        width: aspectW,
        height: hPx,
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular((18.0 * unit * 1.6).clamp(4.0, 32.0)),
          border: border,
        ),
      );
    } else if (kind.contains('line')) {
      return Container(
        width: aspectW,
        height: (style.hasStroke ? (8.0 + style.strokeWidth) : 8.0) * unit < 3.0
            ? 3.0
            : ((style.hasStroke ? (8.0 + style.strokeWidth) : 8.0) * unit),
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular(3),
          border: border,
        ),
      );
    }
    return Container(
      width: aspectW,
      height: hPx,
      decoration: BoxDecoration(
        color: fillCol,
        border: border,
      ),
    );
  }

  Widget _buildStrokedText({
    required String text,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required double fontSize,
    required Color fillColor,
    required bool isBold,
    bool isItalic = false,
    bool isUnderline = false,
    bool hasFill = true,
    double letterSpacing = 0.0,
    required double lineHeight,
    required bool hasStroke,
    required Color strokeColor,
    required double strokeWidth,
    List<Shadow>? shadows,
    String? fontFamily,
  }) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
      fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
      decoration: isUnderline ? TextDecoration.underline : TextDecoration.none,
      decorationColor: fillColor,
      letterSpacing: letterSpacing,
      height: lineHeight,
      fontFamily: fontFamily,
      shadows: shadows,
    );

    final effectiveFill = hasFill ? fillColor : Colors.transparent;

    if (!hasStroke || strokeWidth < 0.4) {
      return Text(
        text,
        textAlign: textAlign,
        textDirection: textDirection,
        style: baseStyle.copyWith(color: effectiveFill),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          text,
          textAlign: textAlign,
          textDirection: textDirection,
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth * 1.8
              ..strokeJoin = StrokeJoin.round
              ..color = strokeColor,
          ),
        ),
        if (hasFill)
          Text(
            text,
            textAlign: textAlign,
            textDirection: textDirection,
            style: baseStyle.copyWith(color: fillColor, shadows: const []),
          ),
      ],
    );
  }

  Widget _buildLiveAnimatedCaptionOverlay(
    CaptionItem cap, {
    CaptionTrackStyle? styleOverride,
    String? fontFamilyOverride,
    String trackId = 'C1',
  }) {
    final style = styleOverride ?? _captionStyle;
    final effFontFamily = fontFamilyOverride ?? _loadedCaptionFontFamily;
    final selBorderColor = _captionTrackColor(trackId);
    final tpl = style.animationTemplate;
    final elapsed = (_currentSec - cap.startSec).clamp(0.0, 999.0);
    final remaining = (cap.endSec - _currentSec).clamp(0.0, 999.0);
    final dur = (cap.endSec - cap.startSec).clamp(0.1, 9999.0);

    final baseCol =
        ColorUtils.parseColor(style.textColorHex, fallback: Colors.white);
    final hiCol = ColorUtils.parseColor(style.karaokeHighlightColorHex,
        fallback: const Color(0xFF06B6D4));
    final strokeCol =
        ColorUtils.parseColor(style.strokeColorHex, fallback: Colors.black);
    final bgColor = ColorUtils.parseColor(style.bgColorHex,
            fallback: Colors.black)
        .withOpacity(style.bgOpacity.clamp(0.0, 1.0));
    final alignY = (style.yPosition * 2.0 - 1.0).clamp(-0.9, 0.94);

    // 1. Word-by-Word Animations (karaoke, word_pop, word_box, word_glow, word_reveal, word_underline)
    const wordTemplates = {
      'karaoke',
      'word_pop',
      'word_box',
      'word_glow',
      'word_reveal',
      'word_underline',
    };
    if (wordTemplates.contains(tpl)) {
      final words = cap.text
          .replaceAll('\n', ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final ratio = (elapsed / dur).clamp(0.0, 0.999);
      final activeIdx = words.isEmpty
          ? 0
          : (ratio * words.length).floor().clamp(0, words.length - 1);
      final fSize = (style.fontSize * 0.74).clamp(13.0, 40.0);
      final visibleWords = tpl == 'word_reveal'
          ? words.sublist(0, (activeIdx + 1).clamp(0, words.length))
          : words;

      return Align(
        alignment: Alignment(0.0, alignY),
        child: GestureDetector(
          onTap: () => _selectCaption(cap, trackId: trackId),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 18),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: style.hasBackgroundBox && style.bgOpacity > 0.04
                ? BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                    border: cap.id == _selectedCaptionId
                        ? Border.all(color: selBorderColor, width: 1.5)
                        : null,
                  )
                : null,
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              textDirection:
                  style.isRtl ? TextDirection.rtl : TextDirection.ltr,
              children: [
                for (int i = 0; i < visibleWords.length; i++)
                  () {
                    final isActive = i == activeIdx;
                    final isSpoken = i <= activeIdx;
                    double wScale = 1.0;
                    Color fillCol = baseCol;
                    bool underline = false;
                    List<Shadow>? shadows;
                    BoxDecoration? wordBoxDeco;

                    switch (tpl) {
                      case 'word_pop':
                        fillCol = isActive ? hiCol : baseCol;
                        wScale = isActive ? 1.18 : 1.0;
                        break;
                      case 'word_box':
                        fillCol = isActive ? Colors.white : baseCol;
                        wScale = isActive ? 1.07 : 1.0;
                        if (isActive) {
                          wordBoxDeco = BoxDecoration(
                            color: hiCol,
                            borderRadius: BorderRadius.circular(6),
                          );
                        }
                        break;
                      case 'word_glow':
                        fillCol = isActive ? hiCol : baseCol;
                        wScale = isActive ? 1.12 : 1.0;
                        if (isActive) {
                          shadows = [
                            Shadow(color: hiCol, blurRadius: 14),
                            Shadow(color: hiCol.withAlpha(200), blurRadius: 24),
                          ];
                        }
                        break;
                      case 'word_reveal':
                        fillCol = hiCol;
                        wScale = isActive ? 1.06 : 1.0;
                        break;
                      case 'word_underline':
                        fillCol = isActive ? hiCol : baseCol;
                        underline = isActive;
                        wScale = isActive ? 1.06 : 1.0;
                        break;
                      case 'karaoke':
                      default:
                        fillCol = isSpoken ? hiCol : baseCol;
                        wScale = isActive ? 1.08 : 1.0;
                        break;
                    }

                    Widget wordWidget = _buildStrokedText(
                      text: visibleWords[i],
                      textAlign: TextAlign.center,
                      textDirection:
                          style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                      fontSize: fSize,
                      fillColor: fillCol,
                      isBold: style.isBold || tpl == 'word_pop',
                      isUnderline: underline,
                      lineHeight: 1.25,
                      hasStroke: style.hasStroke,
                      strokeColor: strokeCol,
                      strokeWidth: style.strokeWidth,
                      shadows: shadows,
                      fontFamily: effFontFamily,
                    );

                    if (wordBoxDeco != null) {
                      wordWidget = Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: wordBoxDeco,
                        child: wordWidget,
                      );
                    }

                    return Transform.scale(scale: wScale, child: wordWidget);
                  }(),
              ],
            ),
          ),
        ),
      );
    }

    // 2. Standard / Motion / Bounce / Cinematic / Glitch / Typewriter Styles
    String displayText = cap.text;
    double scaleX = 1.0;
    double scaleY = 1.0;
    double dx = 0.0;
    double dy = 0.0;
    double rotDeg = 0.0;
    double opacity = 1.0;
    double blurSigma = 0.0;
    double letterSpacing = 0.0;
    List<Shadow>? textShadows;

    switch (tpl) {
      case 'typewriter':
        final hasRtl = style.isRtl ||
            RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(cap.text);
        if (hasRtl) {
          final words = cap.text
              .replaceAll('\n', ' ')
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          if (words.isNotEmpty) {
            final count = ((elapsed / (dur * 0.85)).clamp(0.0, 1.0) * words.length)
                .ceil()
                .clamp(1, words.length);
            displayText = words.sublist(0, count).join(' ');
          }
        } else {
          final chars =
              cap.text.runes.map((r) => String.fromCharCode(r)).toList();
          if (chars.isNotEmpty) {
            final typeDur = math.min(dur * 0.85, math.max(0.25, chars.length * 0.045));
            final count = ((elapsed / typeDur).clamp(0.0, 1.0) * chars.length)
                .ceil()
                .clamp(1, chars.length);
            displayText = chars.sublist(0, count).join();
          }
        }
        break;
      case 'pop_up':
        if (elapsed < 0.11) {
          final t = elapsed / 0.11;
          scaleX = scaleY = 0.65 + (1.12 - 0.65) * t;
        } else if (elapsed < 0.20) {
          final t = (elapsed - 0.11) / 0.09;
          scaleX = scaleY = 1.12 - 0.12 * t;
        }
        break;
      case 'elastic_bounce':
        if (elapsed < 0.11) {
          final t = elapsed / 0.11;
          scaleX = scaleY = 0.45 + (1.18 - 0.45) * t;
        } else if (elapsed < 0.19) {
          final t = (elapsed - 0.11) / 0.08;
          scaleX = scaleY = 1.18 - (1.18 - 0.93) * t;
        } else if (elapsed < 0.26) {
          final t = (elapsed - 0.19) / 0.07;
          scaleX = scaleY = 0.93 + (1.05 - 0.93) * t;
        } else if (elapsed < 0.32) {
          final t = (elapsed - 0.26) / 0.06;
          scaleX = scaleY = 1.05 - 0.05 * t;
        }
        break;
      case 'zoom_in':
        final t = (elapsed / 0.22).clamp(0.0, 1.0);
        scaleX = scaleY = 0.82 + 0.18 * t;
        opacity = (elapsed / 0.12).clamp(0.0, 1.0);
        break;
      case 'zoom_out_punch':
        if (elapsed < 0.18) {
          final t = elapsed / 0.18;
          scaleX = scaleY = 1.38 - (1.38 - 0.97) * t;
        } else if (elapsed < 0.25) {
          final t = (elapsed - 0.18) / 0.07;
          scaleX = scaleY = 0.97 + 0.03 * t;
        }
        opacity = (elapsed / 0.07).clamp(0.0, 1.0);
        break;
      case 'heartbeat_pulse':
        final wave = math.sin(elapsed * 8.0).abs();
        scaleX = scaleY = 1.0 + 0.07 * wave;
        break;
      case 'stretch_pop':
        if (elapsed < 0.13) {
          final t = elapsed / 0.13;
          scaleX = 1.45 - (1.45 - 0.94) * t;
          scaleY = 0.62 + (1.08 - 0.62) * t;
        } else if (elapsed < 0.23) {
          final t = (elapsed - 0.13) / 0.10;
          scaleX = 0.94 + 0.06 * t;
          scaleY = 1.08 - 0.08 * t;
        }
        break;
      case 'slide_up':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = 26.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_down':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = -26.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_left':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = -54.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_right':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = 54.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'tilt_swing':
        if (elapsed < 0.14) {
          final t = elapsed / 0.14;
          rotDeg = -8.0 + 11.0 * t;
          scaleX = scaleY = 0.80 + 0.25 * t;
        } else if (elapsed < 0.24) {
          final t = (elapsed - 0.14) / 0.10;
          rotDeg = 3.0 * (1.0 - t);
          scaleX = scaleY = 1.05 - 0.05 * t;
        }
        break;
      case 'flip_in':
        if (elapsed < 0.17) {
          final t = elapsed / 0.17;
          scaleY = 0.10 + (1.08 - 0.10) * t;
        } else if (elapsed < 0.25) {
          final t = (elapsed - 0.17) / 0.08;
          scaleY = 1.08 - 0.08 * t;
        }
        opacity = (elapsed / 0.08).clamp(0.0, 1.0);
        break;
      case 'fade':
        final inOp = (elapsed / 0.22).clamp(0.0, 1.0);
        final outOp = (remaining / 0.22).clamp(0.0, 1.0);
        opacity = math.min(inOp, outOp);
        break;
      case 'highlight_pill':
        final t = (elapsed / 0.13).clamp(0.0, 1.0);
        scaleX = scaleY = 0.92 + 0.08 * t;
        break;
      case 'blur_focus':
        final t = (elapsed / 0.26).clamp(0.0, 1.0);
        blurSigma = 7.0 * (1.0 - t);
        scaleX = scaleY = 1.10 - 0.10 * t;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'neon_glow':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        scaleX = scaleY = 0.95 + 0.05 * t;
        opacity = math.min((elapsed / 0.12).clamp(0.0, 1.0),
            (remaining / 0.12).clamp(0.0, 1.0));
        textShadows = [
          Shadow(color: hiCol, blurRadius: 12),
          Shadow(color: hiCol.withAlpha(210), blurRadius: 24),
        ];
        break;
      case 'cinematic_spread':
        final t = (elapsed / 0.28).clamp(0.0, 1.0);
        letterSpacing = style.isRtl ? 0.0 : (7.5 * (1.0 - t));
        opacity = math.min((elapsed / 0.18).clamp(0.0, 1.0),
            (remaining / 0.15).clamp(0.0, 1.0));
        break;
      case 'glitch_flicker':
        if (elapsed < 0.16) {
          final step = (elapsed * 30).floor();
          dx = step.isEven ? 3.5 : -3.5;
          dy = step % 3 == 0 ? -1.5 : 1.5;
          opacity = step % 2 == 0 ? 0.65 : 1.0;
          textShadows = [
            Shadow(color: hiCol, offset: const Offset(3, 0), blurRadius: 2),
            const Shadow(
                color: Colors.pinkAccent,
                offset: Offset(-3, 0),
                blurRadius: 2),
          ];
        }
        break;
      case 'shake_impact':
        if (elapsed < 0.18) {
          final decay = 1.0 - (elapsed / 0.18);
          dx = math.sin(elapsed * 55.0) * 6.5 * decay;
          rotDeg = math.sin(elapsed * 55.0) * 3.5 * decay;
          scaleX = scaleY = 1.0 + 0.12 * decay;
        }
        break;
    }

    final showBox = (style.hasBackgroundBox || tpl == 'highlight_pill') &&
        style.bgOpacity > 0.04;
    final isPill = tpl == 'highlight_pill';

    Widget captionBox = Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: EdgeInsets.symmetric(
        horizontal: isPill ? 16 : 10,
        vertical: isPill ? 7 : 4,
      ),
      decoration: showBox
          ? BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(isPill ? 24 : 8),
              border: cap.id == _selectedCaptionId
                  ? Border.all(color: selBorderColor, width: 1.5)
                  : null,
            )
          : null,
      child: _buildStrokedText(
        text: displayText,
        textAlign: TextAlign.center,
        textDirection: style.isRtl ? TextDirection.rtl : TextDirection.ltr,
        fontSize: (style.fontSize * 0.72).clamp(13.0, 38.0),
        fillColor: baseCol,
        isBold: style.isBold,
        letterSpacing: letterSpacing,
        lineHeight: 1.35,
        hasStroke: style.hasStroke,
        strokeColor: strokeCol,
        strokeWidth: style.strokeWidth,
        shadows: textShadows,
        fontFamily: effFontFamily,
      ),
    );

    if (blurSigma > 0.15) {
      captionBox = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.decal,
        ),
        child: captionBox,
      );
    }

    return Align(
      alignment: Alignment(0.0, alignY),
      child: GestureDetector(
        onTap: () => _selectCaption(cap, trackId: trackId),
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.rotate(
              angle: rotDeg * math.pi / 180.0,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
                child: captionBox,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Returns Premiere Pro-style label color & icon for each media item kind
  ({IconData icon, Color accent, Color labelBox}) _mediaItemVisuals(String kind) {
    switch (kind) {
      case 'sequence':
        return (
          icon: Icons.video_settings_rounded,
          accent: const Color(0xFF22D3EE),
          labelBox: const Color(0xFF84CC16),
        );
      case 'black_video':
        return (
          icon: Icons.crop_din_rounded,
          accent: Colors.white70,
          labelBox: const Color(0xFF64748B),
        );
      case 'video':
        return (
          icon: Icons.videocam_rounded,
          accent: const Color(0xFF06B6D4),
          labelBox: const Color(0xFF0EA5E9),
        );
      case 'audio':
        return (
          icon: Icons.audiotrack_rounded,
          accent: Colors.greenAccent,
          labelBox: const Color(0xFF10B981),
        );
      case 'image':
        return (
          icon: Icons.image_rounded,
          accent: const Color(0xFFA855F7),
          labelBox: const Color(0xFFA855F7),
        );
      default:
        return (
          icon: Icons.closed_caption_rounded,
          accent: const Color(0xFFFACC15),
          labelBox: const Color(0xFFEAB308),
        );
    }
  }

  void _toggleResourceSort(String column) {
    setState(() {
      if (_resourceSortBy == column) {
        _resourceSortAsc = !_resourceSortAsc;
      } else {
        _resourceSortBy = column;
        _resourceSortAsc = true;
      }
    });
  }

  Widget _resourceSortHeaderCell(
    String label,
    String sortKey, {
    required double width,
    Alignment align = Alignment.centerLeft,
  }) {
    final active = _resourceSortBy == sortKey;
    return InkWell(
      onTap: () => _toggleResourceSort(sortKey),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        alignment: align,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: active ? FontWeight.bold : FontWeight.w600,
                  color: active ? const Color(0xFF06B6D4) : Colors.white60,
                ),
              ),
            ),
            if (active) ...[
              const SizedBox(width: 2),
              Icon(
                _resourceSortAsc
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 10,
                color: const Color(0xFF06B6D4),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kindFilterPill(String key, String label, Color color) {
    final active = _resourceKindFilter == key;
    final th = StudioTheme.current;
    return InkWell(
      onTap: () => setState(() => _resourceKindFilter = key),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
        decoration: BoxDecoration(
          color: active ? th.accent.withAlpha(32) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active ? th.accent.withAlpha(120) : th.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? th.accentSoft : th.textMuted,
          ),
        ),
      ),
    );
  }

  /// Premiere Pro-Inspired Project Resources Panel:
  /// Search Bar, Clip Details (Duration, Resolution, FPS, File Size),
  /// Sortable List View + Icon/Grid View, Horizontal & Vertical Scrollbars,
  /// Zoom Slider, Nested Bins, + Sequence & + Black Video.
  Widget _buildProjectResourcesPanel() {
    // 1. Filter by Bin
    var visibleItems = _activeBinFilter == 'ALL'
        ? List<_MediaPoolItem>.from(_mediaPool)
        : _mediaPool
            .where((m) =>
                m.binName == _activeBinFilter ||
                m.binName.startsWith('$_activeBinFilter/'))
            .toList();

    // 2. Filter by Media Type
    if (_resourceKindFilter != 'all') {
      visibleItems = visibleItems.where((m) {
        if (_resourceKindFilter == 'video') {
          return m.kind == 'video' || m.kind == 'black_video';
        }
        return m.kind == _resourceKindFilter;
      }).toList();
    }

    // 3. Filter by Search Query (matches Name, Kind, Resolution, Bin, Extra Info)
    final q = _resourceSearchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      visibleItems = visibleItems.where((m) {
        return m.name.toLowerCase().contains(q) ||
            m.kind.toLowerCase().contains(q) ||
            m.resolution.toLowerCase().contains(q) ||
            m.binName.toLowerCase().contains(q) ||
            m.extraInfo.toLowerCase().contains(q);
      }).toList();
    }

    // 4. Sort items
    visibleItems.sort((a, b) {
      int cmp;
      switch (_resourceSortBy) {
        case 'duration':
          cmp = (a.durationSec ?? -1.0).compareTo(b.durationSec ?? -1.0);
          break;
        case 'size':
          cmp = a.fileSizeBytes.compareTo(b.fileSizeBytes);
          break;
        case 'kind':
          cmp = a.kind.compareTo(b.kind);
          if (cmp == 0) cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case 'name':
        default:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
      }
      return _resourceSortAsc ? cmp : -cmp;
    });

    final directSubBins = _activeBinFilter == 'ALL'
        ? <String>[]
        : _bins.where((b) {
            if (!b.startsWith('$_activeBinFilter/')) return false;
            final rest = b.substring(_activeBinFilter.length + 1);
            if (rest.contains('/')) return false;
            if (q.isNotEmpty && !rest.toLowerCase().contains(q)) return false;
            return true;
          }).toList();

    _MediaPoolItem? selectedResItem;
    if (_selectedResourceId != null) {
      for (final m in _mediaPool) {
        if (m.id == _selectedResourceId) {
          selectedResItem = m;
          break;
        }
      }
    }

    final isFiltering = q.isNotEmpty || _resourceKindFilter != 'all';
    final countLabel = isFiltering
        ? '${visibleItems.length}/${_mediaPool.length}'
        : '${visibleItems.length} ${visibleItems.length == 1 ? "item" : "items"}';

    final listTableWidth = math.max(_resourcesPanelWidth - 14.0, 480.0);

    final th = StudioTheme.current;
    return Container(
      width: _resourcesPanelWidth,
      margin: const EdgeInsets.fromLTRB(10, 8, 0, 2),
      decoration: BoxDecoration(
        color: th.bgPanel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: th.border),
      ),
      child: Column(
        children: [
          // TOP HEADER (Title + Bin + Import)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
            decoration: BoxDecoration(
              color: th.bgHeader,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(10)),
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                const Icon(Icons.perm_media_rounded,
                    size: 13.5, color: Color(0xFF06B6D4)),
                const SizedBox(width: 5),
                const Expanded(
                  child: Text(
                    'Resources',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  countLabel,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontFamily: 'Consolas',
                    color: Colors.white54,
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Create New Top-Level Bin',
                  child: InkWell(
                    onTap: () => _showCreateBinDialog(defaultParent: ''),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: th.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.create_new_folder_rounded,
                              size: 11, color: th.textMuted),
                          const SizedBox(width: 3),
                          Text('Bin',
                              style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w500,
                                  color: th.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_activeBinFilter != 'ALL') ...[
                  const SizedBox(width: 3),
                  Tooltip(
                    message:
                        'Create Sub-Bin inside "${_activeBinFilter.split('/').last}"',
                    child: InkWell(
                      onTap: () =>
                          _showCreateBinDialog(defaultParent: _activeBinFilter),
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4).withAlpha(28),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                              color: const Color(0xFF06B6D4).withAlpha(120)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.subdirectory_arrow_right_rounded,
                                size: 11, color: Color(0xFF06B6D4)),
                            SizedBox(width: 2),
                            Text('Sub',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF06B6D4))),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Import Media (or Double-Click empty area)',
                  child: InkWell(
                    onTap: _isProcessing ? null : _importAnyResource,
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFA855F7).withAlpha(45),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Icon(Icons.add_rounded,
                          size: 12.5, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // PREMIERE-STYLE SEARCH BAR + QUICK TYPE FILTER
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            decoration: BoxDecoration(
              color: th.bgPanel,
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 26,
                  child: TextField(
                    controller: _resourceSearchController,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: th.bgInput,
                      hintText: 'Search clips, resolution, type...',
                      hintStyle: const TextStyle(
                          fontSize: 10, color: Colors.white38),
                      prefixIcon: const Icon(Icons.search_rounded,
                          size: 14, color: Colors.white54),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 26, minHeight: 24),
                      suffixIcon: _resourceSearchQuery.isNotEmpty
                          ? InkWell(
                              onTap: () {
                                _resourceSearchController.clear();
                                setState(() => _resourceSearchQuery = '');
                              },
                              child: const Icon(Icons.close_rounded,
                                  size: 13, color: Colors.white54),
                            )
                          : null,
                      suffixIconConstraints:
                          const BoxConstraints(minWidth: 24, minHeight: 24),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 5),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide:
                            BorderSide(color: Colors.white.withAlpha(22)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide:
                            BorderSide(color: Colors.white.withAlpha(22)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(
                            color: Color(0xFF06B6D4), width: 1.2),
                      ),
                    ),
                    onChanged: (v) => setState(() => _resourceSearchQuery = v),
                  ),
                ),
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _kindFilterPill('all', 'All', const Color(0xFF06B6D4)),
                      const SizedBox(width: 4),
                      _kindFilterPill(
                          'video', 'Video', const Color(0xFF0EA5E9)),
                      const SizedBox(width: 4),
                      _kindFilterPill('audio', 'Audio', Colors.greenAccent),
                      const SizedBox(width: 4),
                      _kindFilterPill(
                          'image', 'Image', const Color(0xFFA855F7)),
                      const SizedBox(width: 4),
                      _kindFilterPill('srt', 'SRT', const Color(0xFFFACC15)),
                      const SizedBox(width: 4),
                      _kindFilterPill(
                          'sequence', 'Seq', const Color(0xFF84CC16)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // BINS & NESTED BREADCRUMB STRIP
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: th.bgHeader,
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    _binChip('ALL', 'All (${_mediaPool.length})'),
                    for (final b in _bins)
                      _binChip(
                        b,
                        '${b.contains('/') ? '↳ ' : ''}${b.split('/').last} (${_mediaPool.where((m) => m.binName == b || m.binName.startsWith('$b/')).length})',
                      ),
                  ],
                ),
                if (_activeBinFilter != 'ALL') ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.folder_open_rounded,
                          size: 11, color: Colors.amberAccent),
                      const SizedBox(width: 4),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              InkWell(
                                onTap: () =>
                                    setState(() => _activeBinFilter = 'ALL'),
                                child: const Text(
                                  'All',
                                  style: TextStyle(
                                    fontSize: 9,
                                    color: Color(0xFF06B6D4),
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                              ...() {
                                final parts = _activeBinFilter.split('/');
                                final widgets = <Widget>[];
                                String acc = '';
                                for (int i = 0; i < parts.length; i++) {
                                  acc = i == 0 ? parts[i] : '$acc/${parts[i]}';
                                  final target = acc;
                                  final isLast = i == parts.length - 1;
                                  widgets.add(const Text(' > ',
                                      style: TextStyle(
                                          fontSize: 9, color: Colors.white38)));
                                  widgets.add(InkWell(
                                    onTap: isLast
                                        ? null
                                        : () => setState(
                                            () => _activeBinFilter = target),
                                    child: Text(
                                      parts[i],
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: isLast
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: isLast
                                            ? Colors.amberAccent
                                            : const Color(0xFF06B6D4),
                                      ),
                                    ),
                                  ));
                                }
                                return widgets;
                              }(),
                            ],
                          ),
                        ),
                      ),
                      if (_activeBinFilter != 'Main Bin')
                        Tooltip(
                          message:
                              'Delete Bin "${_activeBinFilter.split('/').last}"',
                          child: InkWell(
                            onTap: () => _deleteBin(_activeBinFilter),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withAlpha(30),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                    color: Colors.redAccent.withAlpha(110)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.delete_outline_rounded,
                                      size: 10.5, color: Colors.redAccent),
                                  SizedBox(width: 2),
                                  Text('Delete Bin',
                                      style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.redAccent)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // QUICK IMPORT ROW
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(
              color: th.bgPanel,
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _quickImportBtn(
                    icon: Icons.videocam_rounded,
                    label: 'Video',
                    color: const Color(0xFF06B6D4),
                    onTap: _isProcessing
                        ? null
                        : () => _importSpecificMedia('video'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _quickImportBtn(
                    icon: Icons.audiotrack_rounded,
                    label: 'Audio',
                    color: Colors.greenAccent,
                    onTap: _isProcessing
                        ? null
                        : () => _importSpecificMedia('audio'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _quickImportBtn(
                    icon: Icons.image_rounded,
                    label: 'Image',
                    color: const Color(0xFFA855F7),
                    onTap: _isProcessing
                        ? null
                        : () => _importSpecificMedia('image'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _quickImportBtn(
                    icon: Icons.closed_caption_rounded,
                    label: 'SRT',
                    color: const Color(0xFFFACC15),
                    onTap: _isProcessing
                        ? null
                        : () => _importSpecificMedia('srt'),
                  ),
                ),
              ],
            ),
          ),

          // MAIN MEDIA AREA: LIST VIEW (Sortable + Horizontal & Vertical Scroll) OR GRID VIEW
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _isProcessing ? null : _importAnyResource,
              child: (visibleItems.isEmpty && directSubBins.isEmpty)
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isFiltering
                                  ? Icons.search_off_rounded
                                  : Icons.folder_open_rounded,
                              size: 24,
                              color: Colors.white.withAlpha(55),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isFiltering
                                  ? 'No matching clips found'
                                  : 'Double-Click to Import Media',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white60),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isFiltering
                                  ? 'Clear search or switch filter above'
                                  : 'Then Drag & Drop items onto Timeline',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 9, color: Colors.white38),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _resourceViewMode == 'grid'
                      ? _buildResourcesGridView(directSubBins, visibleItems)
                      : _buildResourcesListView(
                          directSubBins, visibleItems, listTableWidth),
            ),
          ),

          // SELECTED CLIP FULL DETAILS STRIP
          if (selectedResItem != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1020),
                border: Border(
                  top: BorderSide(color: const Color(0xFF06B6D4).withAlpha(65)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _mediaItemVisuals(selectedResItem.kind).labelBox,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${selectedResItem.name}  •  ${selectedResItem.formattedDuration}  •  ${selectedResItem.specsSummary}'
                      '${selectedResItem.fileSizeBytes > 0 ? "  •  ${selectedResItem.formattedSize}" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9,
                        fontFamily: 'Consolas',
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // PREMIERE-STYLE BOTTOM TOOLBAR (View Toggle + Zoom Slider + Seq + Black Video + Delete)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
            decoration: BoxDecoration(
              color: th.bgHeader,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(10)),
              border: Border(top: BorderSide(color: th.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Row 1: List/Grid View Toggle + Zoom Slider + Delete Selected
                Row(
                  children: [
                    Tooltip(
                      message: 'List View (Details & Columns)',
                      child: InkWell(
                        onTap: () =>
                            setState(() => _resourceViewMode = 'list'),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.all(3.5),
                          decoration: BoxDecoration(
                            color: _resourceViewMode == 'list'
                                ? const Color(0xFF06B6D4).withAlpha(45)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _resourceViewMode == 'list'
                                  ? const Color(0xFF06B6D4)
                                  : Colors.white12,
                            ),
                          ),
                          child: Icon(
                            Icons.view_list_rounded,
                            size: 13,
                            color: _resourceViewMode == 'list'
                                ? const Color(0xFF06B6D4)
                                : Colors.white54,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Icon / Grid View (Thumbnails)',
                      child: InkWell(
                        onTap: () =>
                            setState(() => _resourceViewMode = 'grid'),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.all(3.5),
                          decoration: BoxDecoration(
                            color: _resourceViewMode == 'grid'
                                ? const Color(0xFF06B6D4).withAlpha(45)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _resourceViewMode == 'grid'
                                  ? const Color(0xFF06B6D4)
                                  : Colors.white12,
                            ),
                          ),
                          child: Icon(
                            Icons.grid_view_rounded,
                            size: 13,
                            color: _resourceViewMode == 'grid'
                                ? const Color(0xFF06B6D4)
                                : Colors.white54,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SliderTheme(
                        data: const SliderThemeData(
                          trackHeight: 2.2,
                          thumbShape:
                              RoundSliderThumbShape(enabledThumbRadius: 4.5),
                          overlayShape:
                              RoundSliderOverlayShape(overlayRadius: 8),
                        ),
                        child: Slider(
                          value: _resourceZoom,
                          min: 0.0,
                          max: 1.0,
                          activeColor: const Color(0xFF06B6D4),
                          inactiveColor: Colors.white12,
                          onChanged: (v) => setState(() => _resourceZoom = v),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: selectedResItem != null
                          ? 'Remove "${selectedResItem.name}" from Resources'
                          : 'Select an item to remove',
                      child: InkWell(
                        onTap: (_isProcessing || selectedResItem == null)
                            ? null
                            : () {
                                final targetId = selectedResItem!.id;
                                setState(() {
                                  _mediaPool
                                      .removeWhere((m) => m.id == targetId);
                                  _selectedResourceId = null;
                                });
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 14,
                            color: selectedResItem != null
                                ? Colors.redAccent
                                : Colors.white24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Row 2: + Sequence & + Black Video
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message:
                            'Create New Sequence (Ratio, Resolution & FPS)',
                        child: InkWell(
                          onTap:
                              _isProcessing ? null : _showNewSequenceDialog,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: th.border),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.video_settings_rounded,
                                    size: 12, color: th.accentSoft),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '+ Sequence',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: th.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Tooltip(
                        message:
                            'Add Stretchable Black Video / Matte (Drag to any length)',
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : _showCreateBlackVideoDialog,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: th.border),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.crop_din_rounded,
                                    size: 12, color: th.textMuted),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '+ Black Video',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: th.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Premiere Pro-style Sortable Table List View with BOTH Horizontal & Vertical Scrollbars
  Widget _buildResourcesListView(
    List<String> directSubBins,
    List<_MediaPoolItem> visibleItems,
    double tableWidth,
  ) {
    final rowPadV = 4.0 + (_resourceZoom * 5.0);
    return Scrollbar(
      controller: _resourceHorizontalScrollCtrl,
      thumbVisibility: true,
      trackVisibility: true,
      thickness: 6,
      radius: const Radius.circular(4),
      notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
      child: SingleChildScrollView(
        controller: _resourceHorizontalScrollCtrl,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: tableWidth,
          child: Column(
            children: [
              // Sticky Sortable Column Header Row
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1020),
                  border: Border(
                    bottom: BorderSide(color: Colors.white.withAlpha(20)),
                  ),
                ),
                child: Row(
                  children: [
                    _resourceSortHeaderCell('Name', 'name', width: 176),
                    _resourceSortHeaderCell('Duration', 'duration', width: 58),
                    _resourceSortHeaderCell('Info / Specs', 'kind', width: 112),
                    _resourceSortHeaderCell('Size', 'size', width: 54),
                    const Expanded(
                      child: Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                        child: Text(
                          'Actions',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white54,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Vertically Scrollable Rows with Visible Scrollbar
              Expanded(
                child: Scrollbar(
                  controller: _resourceVerticalScrollCtrl,
                  thumbVisibility: true,
                  thickness: 5,
                  radius: const Radius.circular(4),
                  child: ListView(
                    controller: _resourceVerticalScrollCtrl,
                    padding: const EdgeInsets.only(bottom: 14),
                    children: [
                      for (final sb in directSubBins)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(5, 4, 5, 0),
                          child: _subBinFolderTile(sb),
                        ),
                      for (int i = 0; i < visibleItems.length; i++)
                        _draggableMediaRow(visibleItems[i], i, rowPadV),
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

  /// Premiere Pro-style Grid / Icon Thumbnail View with Vertical Scrollbar
  Widget _buildResourcesGridView(
    List<String> directSubBins,
    List<_MediaPoolItem> visibleItems,
  ) {
    final crossAxisCount = _resourceZoom > 0.65
        ? 1
        : (_resourcesPanelWidth > 410 && _resourceZoom < 0.35 ? 3 : 2);
    final aspect = _resourceZoom > 0.65 ? 2.1 : 1.05;

    return Scrollbar(
      controller: _resourceVerticalScrollCtrl,
      thumbVisibility: true,
      thickness: 5,
      radius: const Radius.circular(4),
      child: CustomScrollView(
        controller: _resourceVerticalScrollCtrl,
        slivers: [
          if (directSubBins.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _subBinFolderTile(directSubBins[i]),
                  childCount: directSubBins.length,
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(6),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: aspect,
              ),
              delegate: SliverChildBuilderDelegate(
                (ctx, i) => _draggableMediaCard(visibleItems[i]),
                childCount: visibleItems.length,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _draggableMediaRow(_MediaPoolItem item, int rowIndex, double padV) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected = _selectedResourceId == item.id;

    final rowContent = GestureDetector(
      onTap: () => setState(() => _selectedResourceId = item.id),
      onDoubleTap: () {
        if (item.kind == 'sequence') {
          final id = item.path.replaceFirst('sequence://', '');
          _openSequenceById(id);
        } else if (!_isProcessing) {
          _addMediaToTimeline(item.path, autoPlay: false);
        }
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 5, vertical: padV),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF06B6D4).withAlpha(36)
              : (rowIndex.isEven
                  ? const Color(0xFF0F172A)
                  : const Color(0xFF121B2E)),
          border: Border(
            bottom: BorderSide(color: Colors.white.withAlpha(10)),
            left: BorderSide(
              color: isSelected ? const Color(0xFF06B6D4) : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
          children: [
            // 1. Color Label Box + Icon + Name (176px)
            SizedBox(
              width: 171,
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: vis.labelBox.withAlpha(210),
                      borderRadius: BorderRadius.circular(2),
                      border: Border.all(color: Colors.white24, width: 0.7),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(vis.icon, size: 13, color: vis.accent),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Tooltip(
                      message:
                          '${item.name}\n${item.formattedDuration} • ${item.specsSummary} • ${item.formattedSize}\nBin: ${item.binName}',
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 2. Duration (58px)
            SizedBox(
              width: 58,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  item.formattedDuration,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontFamily: 'Consolas',
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
            // 3. Info / Specs (112px)
            SizedBox(
              width: 112,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  item.specsSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.white54,
                  ),
                ),
              ),
            ),
            // 4. File Size (54px)
            SizedBox(
              width: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  item.formattedSize,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9,
                    fontFamily: 'Consolas',
                    color: Colors.white54,
                  ),
                ),
              ),
            ),
            // 5. Actions (NoBG / Open / Add / Move / Delete)
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (item.kind == 'image')
                    Tooltip(
                      message: 'Remove Background (HD AI)',
                      child: InkWell(
                        onTap: _isAnyBusy
                            ? null
                            : () => _handleRemoveImageBackground(item.path),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          margin: const EdgeInsets.only(right: 3),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFA855F7).withAlpha(42),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: const Color(0xFFA855F7).withAlpha(130)),
                          ),
                          child: const Text(
                            'NoBG',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (item.kind == 'sequence')
                    Tooltip(
                      message: 'Open / Switch to this Sequence Tab',
                      child: InkWell(
                        onTap: _isAnyBusy
                            ? null
                            : () {
                                final id =
                                    item.path.replaceFirst('sequence://', '');
                                _openSequenceById(id);
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          margin: const EdgeInsets.only(right: 3),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF06B6D4).withAlpha(32),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: const Color(0xFF06B6D4).withAlpha(120)),
                          ),
                          child: const Text(
                            'Open',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF06B6D4),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Tooltip(
                      message: 'Add to Timeline',
                      child: InkWell(
                        onTap: _isProcessing
                            ? null
                            : () =>
                                _addMediaToTimeline(item.path, autoPlay: false),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.add_circle_outline_rounded,
                              size: 13, color: Color(0xFF06B6D4)),
                        ),
                      ),
                    ),
                  if (_bins.length > 1)
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      tooltip: 'Move to Bin',
                      color: const Color(0xFF151E32),
                      icon: const Icon(Icons.drive_file_move_rounded,
                          size: 12, color: Colors.amberAccent),
                      onSelected: (targetBin) =>
                          setState(() => item.binName = targetBin),
                      itemBuilder: (_) => _bins
                          .map((b) => PopupMenuItem(
                                value: b,
                                child: Text('Move to "$b"',
                                    style: const TextStyle(fontSize: 11)),
                              ))
                          .toList(),
                    ),
                  InkWell(
                    onTap: _isProcessing
                        ? null
                        : () => setState(() {
                              _mediaPool.removeWhere((m) => m.id == item.id);
                              if (_selectedResourceId == item.id) {
                                _selectedResourceId = null;
                              }
                            }),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.close_rounded,
                          size: 12, color: Colors.white38),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (item.kind == 'sequence') return rowContent;

    return Draggable<String>(
      data: item.path,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent),
      childWhenDragging: Opacity(opacity: 0.35, child: rowContent),
      child: rowContent,
    );
  }

  Widget _draggableMediaCard(_MediaPoolItem item) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected = _selectedResourceId == item.id;
    final canPreviewImage =
        item.kind == 'image' && File(item.path).existsSync();

    final cardContent = GestureDetector(
      onTap: () => setState(() => _selectedResourceId = item.id),
      onDoubleTap: () {
        if (item.kind == 'sequence') {
          final id = item.path.replaceFirst('sequence://', '');
          _openSequenceById(id);
        } else if (!_isProcessing) {
          _addMediaToTimeline(item.path, autoPlay: false);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF06B6D4)
                : Colors.white.withAlpha(18),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(6)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (canPreviewImage)
                      Image.file(File(item.path), fit: BoxFit.cover)
                    else
                      Container(
                        color: const Color(0xFF090E1A),
                        alignment: Alignment.center,
                        child: Icon(vis.icon, size: 26, color: vis.accent),
                      ),
                    // Top-left label dot
                    Positioned(
                      left: 5,
                      top: 5,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: vis.labelBox,
                          borderRadius: BorderRadius.circular(2),
                          border: Border.all(color: Colors.black54, width: 0.7),
                        ),
                      ),
                    ),
                    // Bottom-right duration / type badge
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(190),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          item.formattedDuration,
                          style: const TextStyle(
                            fontSize: 8.5,
                            fontFamily: 'Consolas',
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 5, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.specsSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 8, color: Colors.white54),
                        ),
                      ),
                      if (item.kind == 'image')
                        InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _handleRemoveImageBackground(item.path),
                          child: Container(
                            margin: const EdgeInsets.only(right: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 3.5, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFA855F7).withAlpha(45),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text('NoBG',
                                style: TextStyle(
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white)),
                          ),
                        ),
                      if (item.kind != 'sequence')
                        InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => _addMediaToTimeline(item.path,
                                  autoPlay: false),
                          child: const Icon(Icons.add_circle_outline_rounded,
                              size: 12, color: Color(0xFF06B6D4)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (item.kind == 'sequence') return cardContent;

    return Draggable<String>(
      data: item.path,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent),
      childWhenDragging: Opacity(opacity: 0.35, child: cardContent),
      child: cardContent,
    );
  }

  Widget _dragFeedbackBadge(
      _MediaPoolItem item, IconData icon, Color accent) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 210,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withAlpha(240),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: accent, width: 1.4),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${item.name} (${item.formattedDuration})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickImportBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
        decoration: BoxDecoration(
          color: StudioTheme.current.bgSurface,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: StudioTheme.current.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 11, color: color.withAlpha(210)),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                  color: StudioTheme.current.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _subBinFolderTile(String subBinPath) {
    final shortName = subBinPath.split('/').last;
    final count = _mediaPool
        .where((m) =>
            m.binName == subBinPath || m.binName.startsWith('$subBinPath/'))
        .length;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: Colors.amberAccent.withAlpha(16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.amberAccent.withAlpha(65)),
      ),
      child: InkWell(
        onTap: () => setState(() => _activeBinFilter = subBinPath),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          child: Row(
            children: [
              const Icon(Icons.folder_rounded,
                  size: 14, color: Colors.amberAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$shortName ($count)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.amberAccent,
                  ),
                ),
              ),
              Tooltip(
                message: 'Create Sub-Bin inside "$shortName"',
                child: InkWell(
                  onTap: () =>
                      _showCreateBinDialog(defaultParent: subBinPath),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.create_new_folder_rounded,
                        size: 12.5, color: Color(0xFF06B6D4)),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Tooltip(
                message: 'Delete Bin "$shortName"',
                child: InkWell(
                  onTap: () => _deleteBin(subBinPath),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.delete_outline_rounded,
                        size: 12.5, color: Colors.redAccent),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _binChip(String key, String label) {
    final active = _activeBinFilter == key;
    final canDelete = key != 'ALL' && key != 'Main Bin';
    return GestureDetector(
      onSecondaryTapUp: key == 'ALL'
          ? null
          : (d) async {
              final choice = await showMenu<String>(
                context: context,
                color: const Color(0xFF151E32),
                position: RelativeRect.fromLTRB(
                  d.globalPosition.dx,
                  d.globalPosition.dy,
                  d.globalPosition.dx + 1,
                  d.globalPosition.dy + 1,
                ),
                items: [
                  PopupMenuItem(
                    value: 'sub_bin',
                    child: Row(children: [
                      const Icon(Icons.create_new_folder_rounded,
                          size: 14, color: Color(0xFF06B6D4)),
                      const SizedBox(width: 7),
                      Text('New Sub-Bin inside "${key.split('/').last}"',
                          style: const TextStyle(fontSize: 11.5)),
                    ]),
                  ),
                  if (canDelete)
                    PopupMenuItem(
                      value: 'delete_bin',
                      child: Row(children: [
                        const Icon(Icons.delete_outline_rounded,
                            size: 14, color: Colors.redAccent),
                        const SizedBox(width: 7),
                        Text('Delete Bin "${key.split('/').last}"',
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.redAccent)),
                      ]),
                    ),
                ],
              );
              if (choice == 'sub_bin') {
                await _showCreateBinDialog(defaultParent: key);
              } else if (choice == 'delete_bin') {
                _deleteBin(key);
              }
            },
      child: InkWell(
        onTap: () => setState(() => _activeBinFilter = key),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF06B6D4).withAlpha(40)
                : Colors.white.withAlpha(8),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: active ? const Color(0xFF06B6D4) : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  color: active ? const Color(0xFF06B6D4) : Colors.white60,
                ),
              ),
              if (canDelete) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Delete Bin',
                  child: InkWell(
                    onTap: () => _deleteBin(key),
                    child: const Icon(Icons.close_rounded,
                        size: 10.5, color: Colors.redAccent),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCornerProgressWidget() {
    if (_isFullScreen) return const SizedBox.shrink();

    if (!_showStatusCard && !_isAnyBusy) {
      return Positioned(
        right: 14,
        bottom: 12,
        child: InkWell(
          onTap: () => setState(() => _showStatusCard = true),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF151E32).withAlpha(235),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF06B6D4).withAlpha(110)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 12, color: Color(0xFF06B6D4)),
                SizedBox(width: 4),
                Text('Status',
                    style: TextStyle(fontSize: 10, color: Colors.white70)),
              ],
            ),
          ),
        ),
      );
    }

    final isErrorMsg = _statusMessage.toLowerCase().contains('error') ||
        _statusMessage.toLowerCase().contains('failed');

    return Positioned(
      right: 14,
      bottom: 12,
      width: isErrorMsg ? 440 : 360,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withAlpha(245),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: isErrorMsg
                  ? Colors.redAccent.withAlpha(180)
                  : (_isAnyBusy
                      ? const Color(0xFF06B6D4)
                      : Colors.white.withAlpha(30)),
              width: (_isAnyBusy || isErrorMsg) ? 1.3 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: _isAnyBusy
                        ? RotationTransition(
                            turns: _spinCtrl,
                            child: Icon(
                              Icons.sync_rounded,
                              size: 13.5,
                              color: _isCaptioning
                                  ? const Color(0xFFA855F7)
                                  : const Color(0xFF06B6D4),
                            ),
                          )
                        : Icon(
                            isErrorMsg
                                ? Icons.error_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 13.5,
                            color: isErrorMsg
                                ? Colors.redAccent
                                : const Color(0xFF06B6D4),
                          ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SelectableText(
                      _statusMessage,
                      maxLines: isErrorMsg ? 5 : 2,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isErrorMsg
                            ? const Color(0xFFFCA5A5)
                            : Colors.white,
                      ),
                    ),
                  ),
                  if (_isAnyBusy && _progress > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      '${(_progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                  if (!_isAnyBusy) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => setState(() => _showStatusCard = false),
                      child: const Icon(Icons.close_rounded,
                          size: 13.5, color: Colors.white54),
                    ),
                  ],
                ],
              ),
              if (_isAnyBusy) ...[
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: const Color(0xFF1E293B),
                    color: _isCaptioning
                        ? const Color(0xFFA855F7)
                        : const Color(0xFF06B6D4),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _handleCancelActiveAiTask,
                      icon: const Icon(Icons.stop_circle_rounded, size: 12.5),
                      label: const Text('Cancel',
                          style: TextStyle(fontSize: 10)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                    ),
                  ],
                ),
              ] else if (_canPreviewLastOutput ||
                  _lastOutputPath != null ||
                  _outputFolder != null) ...[
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (_canPreviewLastOutput)
                      OutlinedButton.icon(
                        onPressed: () => _addMediaToTimeline(_lastOutputPath!,
                            autoPlay: true),
                        icon: const Icon(Icons.play_arrow_rounded, size: 12),
                        label: const Text('Load Output',
                            style: TextStyle(fontSize: 10)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFA855F7),
                          side: BorderSide(
                              color: const Color(0xFFA855F7).withAlpha(140)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                    if (_canPreviewLastOutput) const SizedBox(width: 5),
                    if (_lastOutputPath != null || _outputFolder != null)
                      OutlinedButton.icon(
                        onPressed: _openOutputFolder,
                        icon:
                            const Icon(Icons.folder_open_rounded, size: 12),
                        label: const Text('Open Folder',
                            style: TextStyle(fontSize: 10)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF06B6D4),
                          side: BorderSide(
                              color: const Color(0xFF06B6D4).withAlpha(120)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
  ThemeData _buildCompactInspectorTheme(BuildContext context) {
    final base = Theme.of(context);
    final th = StudioTheme.current;
    final borderSide = BorderSide(color: th.border, width: 1);
    final focusBorder = BorderSide(color: th.accent, width: 1.2);
    final radius = BorderRadius.circular(6);

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        titleMedium: const TextStyle(
            fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w500),
        bodyLarge: const TextStyle(fontSize: 11.5, color: Colors.white),
        bodyMedium: const TextStyle(fontSize: 11, color: Colors.white70),
        bodySmall: const TextStyle(fontSize: 10, color: Colors.white54),
        labelLarge:
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: th.bgInput,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        labelStyle: TextStyle(fontSize: 10.5, color: th.textMuted),
        floatingLabelStyle:
            TextStyle(fontSize: 10.5, color: th.accentSoft),
        border: OutlineInputBorder(borderRadius: radius, borderSide: borderSide),
        enabledBorder:
            OutlineInputBorder(borderRadius: radius, borderSide: borderSide),
        focusedBorder:
            OutlineInputBorder(borderRadius: radius, borderSide: focusBorder),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          minimumSize: const Size(0, 28),
          textStyle:
              const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          minimumSize: const Size(0, 28),
          textStyle:
              const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500),
          side: BorderSide(color: Colors.white.withAlpha(45)),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 2.4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
        inactiveTrackColor: Colors.white12,
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        trackOutlineWidth: WidgetStateProperty.all(1.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _clips.isNotEmpty;
    final activeClip = _activePreviewClip;
    final activeCaption = _activeCaptionAtPlayhead;

    return ShortcutHandler(
      onPlayPause: _togglePlayPause,
      onBladeSplit: _runBladeSplit,
      onDeleteSelected: _deleteSelected,
      onSeekBackward: () => _stepFrames(-1),
      onSeekForward: () => _stepFrames(1),
      onStepFrames: _stepFrames,
      onToggleMute: _toggleMute,
      onExportTimeline: _exportTimeline,
      onZoomIn: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
      onZoomOut: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
      onUndo: _undo,
      onRedo: _redo,
      onToggleFullScreen: () =>
          setState(() => _isFullScreen = !_isFullScreen),
      onExitFullScreen: () {
        if (_isFullScreen) setState(() => _isFullScreen = false);
      },
      onAddMarker: () {
        if (!_isProcessing) _showMarkerDialog(atSec: _currentSec);
      },
      onPrevMarker: _jumpToPrevMarker,
      onNextMarker: _jumpToNextMarker,
      onNestLayers: () {
        if (!_isProcessing) _showNestLayersDialog();
      },
      child: Builder(builder: (context) {
        final th = StudioTheme.current;
        return Scaffold(
        backgroundColor: th.bgBase,
        appBar: _isFullScreen
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(38),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: th.bgHeader,
                    border: Border(bottom: BorderSide(color: th.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Brand Mark
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [th.accent, th.accentAlt],
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(Icons.bolt_rounded,
                            color: Colors.white, size: 13.5),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'FFmpeg Studio',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.15,
                          color: th.textPrimary,
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.only(left: 5),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: th.accent.withAlpha(26),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'PRO',
                          style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: th.accentSoft,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Clean Ghost Pill: Resources
                      InkWell(
                        onTap: () => setState(
                            () => _showResourcesPanel = !_showResourcesPanel),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 8.5),
                          decoration: BoxDecoration(
                            color: _showResourcesPanel
                                ? th.accent.withAlpha(26)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _showResourcesPanel
                                  ? th.accent.withAlpha(90)
                                  : th.border,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.perm_media_rounded,
                                  size: 12,
                                  color: _showResourcesPanel
                                      ? th.accentSoft
                                      : th.textMuted),
                              const SizedBox(width: 5),
                              Text(
                                'Resources',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  color: _showResourcesPanel
                                      ? th.textPrimary
                                      : th.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Clean Ghost Pill: Shortcuts Manager
                      Tooltip(
                        message: 'View & Customize Keyboard Shortcuts',
                        child: InkWell(
                          onTap: () => showShortcutManagerDialog(
                            context,
                            onUpdated: () => setState(() {}),
                          ),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 25,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 8.5),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: th.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.keyboard_rounded,
                                    size: 12.5, color: th.textMuted),
                                const SizedBox(width: 5),
                                Text(
                                  'Shortcuts',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: th.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const Spacer(),

                      // Center Studio Sequence Info Pill (CapCut / DaVinci Style)
                      Container(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: th.bgInput,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: th.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: hasVideos
                                    ? const Color(0xFF22C55E)
                                    : th.textMuted.withAlpha(140),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$_activeSequenceName'
                              '${_videoResolutionBadge.isNotEmpty ? "  •  $_videoResolutionBadge" : ""}'
                              '  •  ${_currentVideoFps.round()}fps',
                              style: TextStyle(
                                fontSize: 10,
                                fontFamily: 'Consolas',
                                color: th.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const Spacer(),

                      // 3-Theme Live Switcher (Obsidian Pro / Premiere Graphite / Midnight Neon)
                      PopupMenuButton<String>(
                        tooltip: 'Switch Studio Theme (${th.name})',
                        color: th.bgPanel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: th.borderStrong),
                        ),
                        onSelected: (themeId) {
                          setState(() {
                            StudioTheme.setTheme(themeId);
                            _statusMessage =
                                'Theme switched to ${StudioTheme.current.name}';
                          });
                        },
                        itemBuilder: (_) => [
                          for (final item in StudioTheme.all)
                            PopupMenuItem(
                              value: item.id,
                              child: Row(
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: item.bgPanel,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: item.accent,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: item.id == th.id
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            color: Colors.white,
                                          ),
                                        ),
                                        Text(
                                          item.subtitle,
                                          style: const TextStyle(
                                            fontSize: 9,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item.id == th.id)
                                    Icon(Icons.check_rounded,
                                        size: 14, color: item.accent),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: th.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.palette_outlined,
                                  size: 12.5, color: th.accentSoft),
                              const SizedBox(width: 4.5),
                              Text(
                                th.name.split(' ').first,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                  color: th.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Clean Studio Settings Popover (GPU Engine, Output Folder, Batch Mode & Clear)
                      PopupMenuButton<String>(
                        enabled: !_isProcessing,
                        tooltip:
                            'Studio Settings (GPU: ${_gpuMode.toUpperCase()} • Output: ${_outputFolder == null ? "Auto" : p.basename(_outputFolder!)} • Batch: ${_batchMode ? "ON" : "OFF"})',
                        color: th.bgPanel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: th.borderStrong),
                        ),
                        onSelected: (action) async {
                          if (action == 'gpu_cpu' ||
                              action == 'gpu_nvenc' ||
                              action == 'gpu_qsv') {
                            final mode = action.replaceFirst('gpu_', '');
                            setState(() {
                              _gpuMode = mode;
                              FFmpegService.gpuMode = _gpuMode;
                              _statusMessage =
                                  'Encoder: ${_gpuMode.toUpperCase()}';
                            });
                          } else if (action == 'pick_output') {
                            await _pickOutputFolder();
                          } else if (action == 'reset_output') {
                            _clearOutputFolder();
                          } else if (action == 'toggle_batch') {
                            setState(() => _batchMode = !_batchMode);
                          } else if (action == 'clear_timeline') {
                            _pushHistory();
                            await _player.stop();
                            setState(() {
                              _clips.clear();
                              _selectedClipId = null;
                              _layers.clear();
                              _layerStyles.clear();
                              _layerFontFamilies.clear();
                              _selectedLayerId = null;
                              _captions.clear();
                              _rawCaptions.clear();
                              _extraCaptionTracks.clear();
                              _extraCaptionFontFamilies.clear();
                              _activeCaptionTrackId = 'C1';
                              _selectedCaptionId = null;
                              _markers.clear();
                              _activeSrtPath = null;
                              _previewPath = null;
                              _videoResolutionBadge = '';
                              _currentPos = Duration.zero;
                              _statusMessage = 'Timeline cleared.';
                            });
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'gpu_cpu',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'cpu'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'cpu'
                                    ? th.accent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('Render: CPU (x264)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'gpu_nvenc',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'nvenc'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'nvenc'
                                    ? Colors.greenAccent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('GPU: NVIDIA NVENC',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'gpu_qsv',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'qsv'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'qsv'
                                    ? Colors.greenAccent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('GPU: Intel QSV',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'pick_output',
                            child: Row(children: [
                              Icon(Icons.folder_open_rounded,
                                  size: 14, color: th.accentSoft),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _outputFolder == null
                                      ? 'Output Folder: Auto (Choose...)'
                                      : 'Output: ${p.basename(_outputFolder!)} (Change)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ]),
                          ),
                          if (_outputFolder != null)
                            const PopupMenuItem(
                              value: 'reset_output',
                              child: Row(children: [
                                Icon(Icons.restart_alt_rounded,
                                    size: 14, color: Colors.white60),
                                SizedBox(width: 8),
                                Text('Reset Output to Auto',
                                    style: TextStyle(fontSize: 11.5)),
                              ]),
                            ),
                          PopupMenuItem(
                            value: 'toggle_batch',
                            child: Row(children: [
                              Icon(
                                _batchMode
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 14,
                                color: _batchMode ? th.accent : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Batch Mode (${_batchMode ? "ON" : "OFF"})',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ]),
                          ),
                          if (hasVideos ||
                              _layers.isNotEmpty ||
                              _mediaPool.isNotEmpty) ...[
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'clear_timeline',
                              child: Row(children: [
                                Icon(Icons.delete_sweep_rounded,
                                    size: 14, color: Colors.redAccent),
                                SizedBox(width: 8),
                                Text('Clear Timeline',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.redAccent)),
                              ]),
                            ),
                          ],
                        ],
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: th.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.tune_rounded,
                                  size: 12.5, color: th.textMuted),
                              if (_gpuMode != 'cpu' ||
                                  _outputFolder != null) ...[
                                const SizedBox(width: 4),
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: th.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Clean Ghost Import Button
                      InkWell(
                        onTap: _isProcessing ? null : _pickVideos,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: th.borderStrong),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_rounded,
                                  size: 13.5, color: th.textPrimary),
                              const SizedBox(width: 4),
                              Text(
                                'Import',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: th.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Primary Hero CTA: Export Button (Single Focal Accent!)
                      if (hasVideos) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _isProcessing ? null : _exportTimeline,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 25,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 11),
                            decoration: BoxDecoration(
                              color: th.accent,
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: [
                                BoxShadow(
                                  color: th.accent.withAlpha(65),
                                  blurRadius: 8,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.movie_creation_rounded,
                                    size: 12.5, color: Colors.black),
                                SizedBox(width: 5),
                                Text(
                                  'Export',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        body: DropTarget(
          onDragEntered: (_) => setState(() => _isDragging = true),
          onDragExited: (_) => setState(() => _isDragging = false),
          onDragDone: (details) async {
            const validExts = {
              '.mp4',
              '.mov',
              '.mkv',
              '.avi',
              '.webm',
              '.flv',
              '.wmv',
              '.mp3',
              '.wav',
              '.m4a',
              '.aac',
              '.ogg',
              '.flac',
              '.png',
              '.jpg',
              '.jpeg',
              '.webp',
              '.srt',
            };
            final dropped = details.files
                .map((f) => f.path)
                .where(
                    (path) => validExts.contains(p.extension(path).toLowerCase()))
                .toList();
            setState(() => _isDragging = false);
            for (final path in dropped) {
              _addFileToMediaPool(path);
            }
          },
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, bodyConstraints) {
                  final totalH = bodyConstraints.maxHeight.clamp(300.0, 4000.0);
                  final timelineFlex = (_timelineHeightFraction * 1000).round();
                  final topFlex =
                      ((1.0 - _timelineHeightFraction) * 1000).round();

                  return Column(
                    children: [
                      Expanded(
                        flex: _isFullScreen ? 1000 : topFlex,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_isFullScreen && _showResourcesPanel) ...[
                              _buildProjectResourcesPanel(),
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    setState(() {
                                      _resourcesPanelWidth =
                                          (_resourcesPanelWidth + d.delta.dx)
                                              .clamp(250.0, 520.0);
                                    });
                                  },
                                  child: Container(
                                    width: 6,
                                    margin:
                                        const EdgeInsets.fromLTRB(0, 8, 0, 2),
                                    alignment: Alignment.center,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: 2.2,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(45),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            Expanded(
                              child: Container(
                                margin: _isFullScreen
                                    ? const EdgeInsets.all(6)
                                    : const EdgeInsets.fromLTRB(2, 8, 2, 2),
                                decoration: BoxDecoration(
                                  color: _isDragging
                                      ? th.accent.withAlpha(24)
                                      : th.stageBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: _isDragging ? th.accent : th.border,
                                    width: _isDragging ? 1.8 : 1,
                                  ),
                                ),
                                child: !hasVideos && _previewPath == null
                                    ? Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 26, vertical: 20),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0E1627),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                                color: const Color(0xFF06B6D4)
                                                    .withAlpha(45)),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.all(12),
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      const Color(0xFF06B6D4)
                                                          .withAlpha(45),
                                                      const Color(0xFFA855F7)
                                                          .withAlpha(45),
                                                    ],
                                                  ),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                    Icons.movie_filter_rounded,
                                                    size: 30,
                                                    color: Color(0xFF06B6D4)),
                                              ),
                                              const SizedBox(height: 10),
                                              const Text(
                                                'Drag Media from Resources to Timeline',
                                                style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                              const SizedBox(height: 4),
                                              const Text(
                                                'Double-click Resources to import • Switch 16:9 / 9:16 / 1:1 anytime',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    color: Colors.white54),
                                              ),
                                              const SizedBox(height: 12),
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  ElevatedButton.icon(
                                                    onPressed: _isProcessing
                                                        ? null
                                                        : _importAnyResource,
                                                    icon: const Icon(
                                                        Icons.add_rounded,
                                                        size: 14),
                                                    label: const Text(
                                                        'Import Media',
                                                        style: TextStyle(
                                                            fontSize: 11)),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  OutlinedButton.icon(
                                                    onPressed: _isProcessing
                                                        ? null
                                                        : _loadProject,
                                                    icon: const Icon(
                                                        Icons
                                                            .folder_open_rounded,
                                                        size: 13.5),
                                                    label: const Text(
                                                        'Open Project',
                                                        style: TextStyle(
                                                            fontSize: 11)),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                    : Column(
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                10, 6, 10, 4),
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: th.bgPanel,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                          color: th.border),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                            Icons
                                                                .movie_outlined,
                                                            size: 12,
                                                            color: th.textMuted),
                                                        const SizedBox(
                                                            width: 5),
                                                        Flexible(
                                                          child: Text(
                                                            _previewPath == null
                                                                ? 'No Preview'
                                                                : p.basename(
                                                                    _previewPath!),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                                fontSize: 10,
                                                                color: th
                                                                    .textPrimary),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const Spacer(),
                                                // Sleek Segmented Aspect Ratio Pill (Auto | 16:9 | 9:16 | 1:1)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(2),
                                                  decoration: BoxDecoration(
                                                    color: th.bgPanel,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    border: Border.all(
                                                        color: th.border),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      for (final opt in const [
                                                        (
                                                          key: 'auto',
                                                          label: 'Auto'
                                                        ),
                                                        (
                                                          key: '16:9',
                                                          label: '16:9'
                                                        ),
                                                        (
                                                          key: '9:16',
                                                          label: '9:16'
                                                        ),
                                                        (
                                                          key: '1:1',
                                                          label: '1:1'
                                                        ),
                                                      ])
                                                        InkWell(
                                                          onTap: () => setState(
                                                              () => _aspectRatioMode =
                                                                  opt.key),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                          child:
                                                              AnimatedContainer(
                                                            duration:
                                                                const Duration(
                                                                    milliseconds:
                                                                        120),
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        6.5,
                                                                    vertical:
                                                                        2.5),
                                                            decoration:
                                                                BoxDecoration(
                                                              color: _aspectRatioMode ==
                                                                      opt.key
                                                                  ? th.accent
                                                                      .withAlpha(
                                                                          34)
                                                                  : Colors
                                                                      .transparent,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4),
                                                            ),
                                                            child: Text(
                                                              opt.label,
                                                              style: TextStyle(
                                                                fontSize: 9.5,
                                                                fontWeight: _aspectRatioMode ==
                                                                        opt.key
                                                                    ? FontWeight
                                                                        .bold
                                                                    : FontWeight
                                                                        .w500,
                                                                color: _aspectRatioMode ==
                                                                        opt.key
                                                                    ? th.accentSoft
                                                                    : th.textMuted,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (_isFullScreen) ...[
                                                  const SizedBox(width: 6),
                                                  OutlinedButton.icon(
                                                    style: OutlinedButton
                                                        .styleFrom(
                                                      foregroundColor:
                                                          Colors.amberAccent,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3),
                                                      minimumSize: Size.zero,
                                                    ),
                                                    onPressed: () => setState(
                                                        () => _isFullScreen =
                                                            false),
                                                    icon: const Icon(
                                                        Icons
                                                            .fullscreen_exit_rounded,
                                                        size: 14),
                                                    label: const Text(
                                                        'Exit [Esc]',
                                                        style: TextStyle(
                                                            fontSize: 10.5)),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            child: LayoutBuilder(
                                              builder: (context, playerArea) {
                                                final availW = playerArea
                                                    .maxWidth
                                                    .clamp(120.0, 6000.0);
                                                final availH = playerArea
                                                    .maxHeight
                                                    .clamp(120.0, 4000.0);
                                                final videoMaxH =
                                                    (availH - 38.0)
                                                        .clamp(80.0, 4000.0);
                                                final videoRenderW = math.min(
                                                  (availW - 12.0)
                                                      .clamp(80.0, 6000.0),
                                                  videoMaxH *
                                                      _effectivePreviewRatio,
                                                );
                                                final controlsMaxW =
                                                    videoRenderW
                                                        .clamp(
                                                          math.min(
                                                              360.0, availW),
                                                          availW,
                                                        )
                                                        .toDouble();
                                                return Column(
                                                  children: [
                                                    Expanded(
                                                      child: Padding(
                                                        padding: const EdgeInsets
                                                            .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2),
                                                        child: Center(
                                                          child: AspectRatio(
                                                  aspectRatio:
                                                      _effectivePreviewRatio,
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              7),
                                                      border: Border.all(
                                                        color: Colors.white
                                                            .withAlpha(30),
                                                      ),
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      child: LayoutBuilder(
                                                        builder: (context,
                                                            constraints) {
                                                          final canvasW =
                                                              constraints
                                                                  .maxWidth
                                                                  .clamp(1.0,
                                                                      9999.0);
                                                          final canvasH =
                                                              constraints
                                                                  .maxHeight
                                                                  .clamp(1.0,
                                                                      9999.0);

                                                          final activeFx =
                                                              activeClip != null
                                                                  ? EffectsStore
                                                                      .of(activeClip
                                                                          .id)
                                                                  : null;
                                                          final kf = activeFx !=
                                                                  null
                                                              ? _evalKeyframes(
                                                                  activeFx,
                                                                  _currentSec)
                                                              : null;

                                                          final clipScale =
                                                              kf?.scale ??
                                                                  activeClip
                                                                      ?.scale ??
                                                                  1.0;
                                                          final clipRotRad = ((kf
                                                                          ?.rotation ??
                                                                      activeClip
                                                                          ?.rotation ??
                                                                      0.0) *
                                                                  math.pi /
                                                                  180.0);
                                                          final clipOpacity = (kf
                                                                      ?.opacity ??
                                                                  activeClip
                                                                      ?.opacity ??
                                                                  1.0)
                                                              .clamp(0.0, 1.0);
                                                          final dx = ((kf?.xPos ??
                                                                      activeClip
                                                                          ?.xPos ??
                                                                      0.5) -
                                                                  0.5) *
                                                              canvasW;
                                                          final dy = ((kf?.yPos ??
                                                                      activeClip
                                                                          ?.yPos ??
                                                                      0.5) -
                                                                  0.5) *
                                                              canvasH;
                                                          final blurSigma =
                                                              kf?.blur ??
                                                                  activeFx
                                                                      ?.blurStrength ??
                                                                  0.0;
                                                          final maskSize =
                                                              kf?.maskSize ??
                                                                  activeFx
                                                                      ?.maskSize ??
                                                                  0.65;
                                                          final maskX =
                                                              kf?.maskX ??
                                                                  activeFx
                                                                      ?.maskX ??
                                                                  0.5;
                                                          final maskY =
                                                              kf?.maskY ??
                                                                  activeFx
                                                                      ?.maskY ??
                                                                  0.5;

                                                          return Stack(
                                                            fit:
                                                                StackFit.expand,
                                                            children: [
                                                              Opacity(
                                                                opacity:
                                                                    clipOpacity,
                                                                child: Transform
                                                                    .translate(
                                                                  offset:
                                                                      Offset(dx,
                                                                          dy),
                                                                  child:
                                                                      Transform
                                                                          .rotate(
                                                                    angle:
                                                                        clipRotRad,
                                                                    child: Transform
                                                                        .scale(
                                                                      scale:
                                                                          clipScale,
                                                                      child: _applyLiveEffects(
                                                                        fx: activeFx,
                                                                        blurSigma:
                                                                            blurSigma,
                                                                        maskSize:
                                                                            maskSize,
                                                                        maskX:
                                                                            maskX,
                                                                        maskY:
                                                                            maskY,
                                                                        child: ColorFiltered(
                                                                          colorFilter:
                                                                              ColorFilter.matrix(_buildColorMatrix()),
                                                                          child:
                                                                              Video(
                                                                            controller:
                                                                                _videoController,
                                                                            fit:
                                                                                BoxFit.contain,
                                                                            controls: (state) =>
                                                                                const SizedBox.shrink(),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              if (_isAudioOnlyPreview)
                                                                Container(
                                                                  color: const Color(
                                                                      0xFF0A1020),
                                                                  alignment:
                                                                      Alignment
                                                                          .center,
                                                                  child: Column(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    children: [
                                                                      Container(
                                                                        padding:
                                                                            const EdgeInsets.all(14),
                                                                        decoration:
                                                                            BoxDecoration(
                                                                          color: Colors
                                                                              .greenAccent
                                                                              .withAlpha(28),
                                                                          shape:
                                                                              BoxShape.circle,
                                                                          border:
                                                                              Border.all(
                                                                            color: Colors
                                                                                .greenAccent
                                                                                .withAlpha(140),
                                                                          ),
                                                                        ),
                                                                        child:
                                                                            const Icon(
                                                                          Icons
                                                                              .audiotrack_rounded,
                                                                          size:
                                                                              32,
                                                                          color:
                                                                              Colors.greenAccent,
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                          height:
                                                                              8),
                                                                      Padding(
                                                                        padding:
                                                                            const EdgeInsets.symmetric(
                                                                                horizontal: 16),
                                                                        child:
                                                                            Text(
                                                                          p.basename(
                                                                              _previewPath!),
                                                                          maxLines:
                                                                              1,
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                          style:
                                                                              const TextStyle(
                                                                            fontSize:
                                                                                12,
                                                                            fontWeight:
                                                                                FontWeight.bold,
                                                                            color:
                                                                                Colors.white,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                          height:
                                                                              3),
                                                                      const Text(
                                                                        'Audio-Only Preview',
                                                                        style:
                                                                            TextStyle(
                                                                          fontSize:
                                                                              10,
                                                                          color:
                                                                              Colors.greenAccent,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                              ...TimelineLayer.flattenVisible(_layers)
                                                                  .where((l) =>
                                                                      l.type !=
                                                                          'audio' &&
                                                                      l.type !=
                                                                          'video' &&
                                                                      _currentSec >=
                                                                          l.startSec &&
                                                                      _currentSec <=
                                                                          l.endSec)
                                                                  .map((layer) {
                                                                final isSel =
                                                                    layer.id ==
                                                                        _selectedLayerId;
                                                                final lStyle =
                                                                    _layerStyles[
                                                                            layer
                                                                                .id] ??
                                                                        LayerStyle();
                                                                final lFx =
                                                                    EffectsStore
                                                                        .of(layer
                                                                            .id);
                                                                final lKf =
                                                                    _evalKeyframes(
                                                                        lFx,
                                                                        _currentSec);

                                                                final effX =
                                                                    lKf?.xPos ??
                                                                        layer
                                                                            .xPos;
                                                                final effY =
                                                                    lKf?.yPos ??
                                                                        layer
                                                                            .yPos;
                                                                final effScale =
                                                                    lKf?.scale ??
                                                                        lStyle
                                                                            .scale;
                                                                final effRot = lKf
                                                                        ?.rotation ??
                                                                    lStyle
                                                                        .rotation;
                                                                final effOpacity =
                                                                    (lKf?.opacity ??
                                                                            lStyle
                                                                                .opacity)
                                                                        .clamp(
                                                                            0.0,
                                                                            1.0);
                                                                final effBlur =
                                                                    lKf?.blur ??
                                                                        lFx.blurStrength;
                                                                final effMaskSize =
                                                                    lKf?.maskSize ??
                                                                        lFx.maskSize;
                                                                final effMaskX =
                                                                    lKf?.maskX ??
                                                                        lFx.maskX;
                                                                final effMaskY =
                                                                    lKf?.maskY ??
                                                                        lFx.maskY;

                                                                final layerFontFam =
                                                                    _layerFontFamilies[
                                                                            layer
                                                                                .id] ??
                                                                        _loadedTextFontFamily;
                                                                final showBg =
                                                                    lStyle.hasBackground &&
                                                                        layer.bgOpacity >
                                                                            0.02;
                                                                final textShadows =
                                                                    lStyle.hasShadow
                                                                        ? [
                                                                            Shadow(
                                                                              color: ColorUtils.parseColor(lStyle.shadowColor, fallback: Colors.black).withOpacity(lStyle.shadowOpacity.clamp(0.0, 1.0)),
                                                                              blurRadius: lStyle.shadowBlur,
                                                                              offset: Offset(lStyle.shadowOffsetX, lStyle.shadowOffsetY),
                                                                            ),
                                                                          ]
                                                                        : null;

                                                                return Center(
                                                                  child:
                                                                      Transform
                                                                          .translate(
                                                                    offset:
                                                                        Offset(
                                                                      (effX -
                                                                                  0.5) *
                                                                              canvasW +
                                                                          lStyle
                                                                              .anchorX,
                                                                      (effY -
                                                                                  0.5) *
                                                                              canvasH +
                                                                          lStyle
                                                                              .anchorY,
                                                                    ),
                                                                    child:
                                                                        Opacity(
                                                                      opacity:
                                                                          effOpacity,
                                                                      child: Transform
                                                                          .rotate(
                                                                        angle: effRot *
                                                                            math.pi /
                                                                            180.0,
                                                                        child: Transform
                                                                            .scale(
                                                                          scale:
                                                                              effScale,
                                                                          child:
                                                                              _applyLiveEffects(
                                                                            fx: lFx,
                                                                            blurSigma:
                                                                                effBlur,
                                                                            maskSize:
                                                                                effMaskSize,
                                                                            maskX:
                                                                                effMaskX,
                                                                            maskY:
                                                                                effMaskY,
                                                                            child:
                                                                                MouseRegion(
                                                                              cursor: SystemMouseCursors.move,
                                                                              child: GestureDetector(
                                                                                onTap: () => _selectLayer(layer),
                                                                                onPanStart: (_) => _selectLayer(layer),
                                                                                onPanUpdate: (details) {
                                                                                  setState(() {
                                                                                    layer.xPos = (layer.xPos + details.delta.dx / canvasW).clamp(-2.0, 3.0);
                                                                                    layer.yPos = (layer.yPos + details.delta.dy / canvasH).clamp(-2.0, 3.0);
                                                                                    layer.position = 'custom';
                                                                                    // If parked on an active keyframe, update it live!
                                                                                    final kfIdx = lFx.keyframes.indexWhere((k) => (k.timeSec - _currentSec).abs() < 0.08);
                                                                                    if (kfIdx != -1) {
                                                                                      lFx.keyframes[kfIdx] = KeyframePoint(
                                                                                        timeSec: lFx.keyframes[kfIdx].timeSec,
                                                                                        scale: lStyle.scale,
                                                                                        rotation: lStyle.rotation,
                                                                                        xPos: layer.xPos,
                                                                                        yPos: layer.yPos,
                                                                                        opacity: lStyle.opacity,
                                                                                        blur: lFx.blurStrength,
                                                                                        maskSize: lFx.maskSize,
                                                                                        maskX: lFx.maskX,
                                                                                        maskY: lFx.maskY,
                                                                                      );
                                                                                    }
                                                                                  });
                                                                                },
                                                                                child: Container(
                                                                                  padding: (isSel && layer.type != 'shape') ? const EdgeInsets.all(2) : EdgeInsets.zero,
                                                                                  foregroundDecoration: isSel
                                                                                      ? BoxDecoration(
                                                                                          border: Border.all(
                                                                                            color: const Color(0xFF06B6D4),
                                                                                            width: 1.5,
                                                                                          ),
                                                                                          borderRadius: BorderRadius.circular(layer.type == 'shape' ? 2 : 6),
                                                                                        )
                                                                                      : null,
                                                                                  child: layer.type == 'image'
                                                                                      ? Image.file(
                                                                                          File(layer.content),
                                                                                          width: (layer.size * 0.55).clamp(30.0, 260.0),
                                                                                          fit: BoxFit.contain,
                                                                                        )
                                                                                      : layer.type == 'shape'
                                                                                          ? _buildShapePreviewWidget(layer, lStyle, canvasW, canvasH)
                                                                                          : Container(
                                                                                              padding: EdgeInsets.symmetric(
                                                                                                horizontal: (lStyle.bgPaddingH * 0.65).clamp(0.0, 48.0),
                                                                                                vertical: (lStyle.bgPaddingV * 0.65).clamp(0.0, 32.0),
                                                                                              ),
                                                                                              decoration: showBg
                                                                                                  ? BoxDecoration(
                                                                                                      color: ColorUtils.parseColor(lStyle.bgColor, fallback: Colors.black).withOpacity(layer.bgOpacity.clamp(0.0, 1.0)),
                                                                                                      borderRadius: BorderRadius.circular(lStyle.bgCornerRadius),
                                                                                                    )
                                                                                                  : null,
                                                                                              child: _buildStrokedText(
                                                                                                text: layer.formattedText,
                                                                                                textAlign: layer.align == 'left'
                                                                                                    ? TextAlign.left
                                                                                                    : layer.align == 'right'
                                                                                                        ? TextAlign.right
                                                                                                        : TextAlign.center,
                                                                                                textDirection: lStyle.isRtl ? TextDirection.rtl : TextDirection.ltr,
                                                                                                fontSize: (layer.size * 0.45).clamp(10.0, 110.0),
                                                                                                fillColor: ColorUtils.parseColor(layer.color),
                                                                                                isBold: layer.isBold,
                                                                                                isItalic: lStyle.isItalic,
                                                                                                isUnderline: lStyle.isUnderline,
                                                                                                hasFill: lStyle.hasFill,
                                                                                                letterSpacing: layer.letterSpacing * 0.5,
                                                                                                lineHeight: layer.lineSpacing,
                                                                                                hasStroke: lStyle.hasStroke,
                                                                                                strokeColor: ColorUtils.parseColor(lStyle.strokeColor, fallback: Colors.black),
                                                                                                strokeWidth: lStyle.strokeWidth,
                                                                                                shadows: textShadows,
                                                                                                fontFamily: layerFontFam,
                                                                                              ),
                                                                                            ),
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                );
                                                              }),
                                                              if (activeCaption !=
                                                                  null)
                                                                _buildLiveAnimatedCaptionOverlay(
                                                                  activeCaption,
                                                                  styleOverride:
                                                                      _captionStyle,
                                                                  fontFamilyOverride:
                                                                      _loadedCaptionFontFamily,
                                                                  trackId: 'C1',
                                                                ),
                                                              for (final extraTrack
                                                                  in _extraCaptionTracks)
                                                                if (_activeCaptionForList(
                                                                        extraTrack
                                                                            .captions,
                                                                        extraTrack
                                                                            .style
                                                                            .isVisible) !=
                                                                    null)
                                                                  _buildLiveAnimatedCaptionOverlay(
                                                                    _activeCaptionForList(
                                                                      extraTrack
                                                                          .captions,
                                                                      extraTrack
                                                                          .style
                                                                          .isVisible,
                                                                    )!,
                                                                    styleOverride:
                                                                        extraTrack
                                                                            .style,
                                                                    fontFamilyOverride:
                                                                        _extraCaptionFontFamilies[
                                                                            extraTrack
                                                                                .id],
                                                                    trackId:
                                                                        extraTrack
                                                                            .id,
                                                                  ),
                                                              if (activeFx != null &&
                                                                  activeFx
                                                                      .chromaKeyEnabled)
                                                                Positioned(
                                                                  left: 8,
                                                                  top: 8,
                                                                  child: IgnorePointer(
                                                                    child: Container(
                                                                      padding: const EdgeInsets.symmetric(
                                                                          horizontal: 7,
                                                                          vertical: 3),
                                                                      decoration: BoxDecoration(
                                                                        color: Colors.black.withAlpha(185),
                                                                        borderRadius: BorderRadius.circular(12),
                                                                        border: Border.all(
                                                                          color: activeFx.chromaKeyColor == 'blue'
                                                                              ? const Color(0xFF3B82F6)
                                                                              : const Color(0xFF22C55E),
                                                                        ),
                                                                      ),
                                                                      child: Row(
                                                                        mainAxisSize: MainAxisSize.min,
                                                                        children: [
                                                                          Container(
                                                                            width: 7,
                                                                            height: 7,
                                                                            decoration: BoxDecoration(
                                                                              color: activeFx.chromaKeyColor == 'blue'
                                                                                  ? const Color(0xFF3B82F6)
                                                                                  : const Color(0xFF22C55E),
                                                                              shape: BoxShape.circle,
                                                                            ),
                                                                          ),
                                                                          const SizedBox(width: 5),
                                                                          Text(
                                                                            'Chroma Key: ${activeFx.chromaKeyColor == 'blue' ? 'BLUE' : 'GREEN'}',
                                                                            style: const TextStyle(
                                                                              fontSize: 9.5,
                                                                              fontWeight: FontWeight.bold,
                                                                              color: Colors.white,
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                                    Center(
                                                      child: ConstrainedBox(
                                                        constraints:
                                                            BoxConstraints(
                                                          maxWidth:
                                                              controlsMaxW,
                                                        ),
                                                        child: Container(
                                                          margin:
                                                              const EdgeInsets
                                                                  .fromLTRB(
                                                                  8, 4, 8, 7),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal:
                                                                      10,
                                                                  vertical: 2),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: th.bgPanel
                                                                .withAlpha(235),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        18),
                                                            border: Border.all(
                                                                color: th
                                                                    .borderStrong),
                                                            boxShadow: [
                                                              BoxShadow(
                                                                color: Colors
                                                                    .black
                                                                    .withAlpha(
                                                                        95),
                                                                blurRadius: 12,
                                                                offset:
                                                                    const Offset(
                                                                        0, 3),
                                                              ),
                                                            ],
                                                          ),
                                                          child: Row(
                                              children: [
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip:
                                                      'Previous Frame (Left Arrow)',
                                                  icon: const Icon(
                                                      Icons
                                                          .skip_previous_rounded,
                                                      size: 17,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(-1),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 30,
                                                          minHeight: 28),
                                                  tooltip:
                                                      'Play / Pause (Space)',
                                                  icon: Icon(
                                                    _isPlaying
                                                        ? Icons
                                                            .pause_circle_filled_rounded
                                                        : Icons
                                                            .play_circle_filled_rounded,
                                                    color:
                                                        const Color(0xFF06B6D4),
                                                    size: 24,
                                                  ),
                                                  onPressed: _togglePlayPause,
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip:
                                                      'Next Frame (Right Arrow)',
                                                  icon: const Icon(
                                                      Icons.skip_next_rounded,
                                                      size: 17,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(1),
                                                ),
                                                Text(
                                                  '${_formatDuration(_currentPos)} / ${_formatDuration(Duration(milliseconds: (math.max(_totalSec, _totalDur.inMilliseconds / 1000.0) * 1000).round()))}',
                                                  style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontFamily: 'Consolas',
                                                      color: Colors.white70),
                                                ),
                                                Expanded(
                                                  child: SliderTheme(
                                                    data: SliderTheme.of(
                                                            context)
                                                        .copyWith(
                                                      trackHeight: 3,
                                                      thumbShape:
                                                          const RoundSliderThumbShape(
                                                              enabledThumbRadius:
                                                                  5),
                                                    ),
                                                    child: Slider(
                                                      value: _currentSec
                                                          .clamp(
                                                            0.0,
                                                            math
                                                                .max(
                                                                  _totalSec,
                                                                  _totalDur
                                                                          .inMilliseconds /
                                                                      1000.0,
                                                                )
                                                                .clamp(
                                                                    0.1,
                                                                    99999.0),
                                                          )
                                                          .toDouble(),
                                                      min: 0.0,
                                                      max: math
                                                          .max(
                                                            _totalSec,
                                                            _totalDur
                                                                    .inMilliseconds /
                                                                1000.0,
                                                          )
                                                          .clamp(0.1, 99999.0)
                                                          .toDouble(),
                                                      activeColor: const Color(
                                                          0xFF06B6D4),
                                                      inactiveColor:
                                                          Colors.white12,
                                                      onChanged: (v) =>
                                                          _seekToSeconds(v),
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 24,
                                                          minHeight: 26),
                                                  tooltip: 'Mute / Unmute (M)',
                                                  icon: Icon(
                                                    _volume == 0
                                                        ? Icons
                                                            .volume_off_rounded
                                                        : Icons
                                                            .volume_up_rounded,
                                                    size: 15,
                                                    color: Colors.white54,
                                                  ),
                                                  onPressed: _toggleMute,
                                                ),
                                                SizedBox(
                                                  width: 62,
                                                  child: SliderTheme(
                                                    data: SliderTheme.of(
                                                            context)
                                                        .copyWith(
                                                      trackHeight: 2.5,
                                                      thumbShape:
                                                          const RoundSliderThumbShape(
                                                              enabledThumbRadius:
                                                                  4),
                                                    ),
                                                    child: Slider(
                                                      value: _volume,
                                                      min: 0,
                                                      max: 100,
                                                      activeColor: const Color(
                                                          0xFFA855F7),
                                                      inactiveColor:
                                                          Colors.white12,
                                                      onChanged: (v) {
                                                        setState(
                                                            () => _volume = v);
                                                        _player.setVolume(v);
                                                      },
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip: _isFullScreen
                                                      ? 'Exit Full Screen (Esc / F)'
                                                      : 'Full Screen Preview (F)',
                                                  icon: Icon(
                                                    _isFullScreen
                                                        ? Icons
                                                            .fullscreen_exit_rounded
                                                        : Icons
                                                            .fullscreen_rounded,
                                                    size: 19,
                                                    color:
                                                        const Color(0xFF06B6D4),
                                                  ),
                                                  onPressed: () => setState(
                                                      () => _isFullScreen =
                                                          !_isFullScreen),
                                                ),
                                              ],
                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),

                            if (!_isFullScreen) ...[
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    final maxAllowed =
                                        (bodyConstraints.maxWidth * 0.55)
                                            .clamp(280.0, 680.0);
                                    setState(() {
                                      _inspectorPanelWidth =
                                          (_inspectorPanelWidth - d.delta.dx)
                                              .clamp(260.0, maxAllowed)
                                              .toDouble();
                                    });
                                  },
                                  child: Container(
                                    width: 6,
                                    margin:
                                        const EdgeInsets.fromLTRB(0, 8, 0, 2),
                                    alignment: Alignment.center,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: 2.2,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(45),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: _inspectorPanelWidth
                                    .clamp(
                                      260.0,
                                      (bodyConstraints.maxWidth * 0.55)
                                          .clamp(280.0, 680.0),
                                    )
                                    .toDouble(),
                                child: Container(
                                  margin:
                                      const EdgeInsets.fromLTRB(0, 8, 10, 2),
                                  decoration: BoxDecoration(
                                    color: th.bgPanel,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: th.border),
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.fromLTRB(
                                            4, 4, 4, 0),
                                        decoration: BoxDecoration(
                                          color: th.bgHeader,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                  top: Radius.circular(10)),
                                        ),
                                        child: Row(
                                          children: [
                                            _buildTabButton(0,
                                                Icons.tune_rounded, 'Props'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                1,
                                                Icons.text_fields_rounded,
                                                'Text'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                2,
                                                Icons.auto_fix_high_rounded,
                                                'Edit'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                3,
                                                Icons.movie_filter_rounded,
                                                'Video'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                4,
                                                Icons.audiotrack_rounded,
                                                'Audio'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                5,
                                                Icons.transform_rounded,
                                                'Convert'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                6,
                                                Icons.auto_awesome_rounded,
                                                'Pro'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(7,
                                                Icons.smart_toy_rounded, 'AI'),
                                          ],
                                        ),
                                      ),
                                      Divider(
                                          height: 1,
                                          color: Colors.white.withAlpha(18)),
                                      Expanded(
                                        child: Theme(
                                          data: _buildCompactInspectorTheme(
                                              context),
                                          child: SingleChildScrollView(
                                            padding: const EdgeInsets.all(8),
                                            child: _buildSelectedTabContent(
                                                hasVideos),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!_isFullScreen)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: (d) {
                              setState(() {
                                _timelineHeightFraction =
                                    (_timelineHeightFraction -
                                            (d.delta.dy / totalH))
                                        .clamp(0.22, 0.72);
                              });
                            },
                            child: Container(
                              height: 6,
                              width: double.infinity,
                              alignment: Alignment.center,
                              color: Colors.transparent,
                              child: Container(
                                width: 42,
                                height: 2.5,
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(50),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        ),

                      if (!_isFullScreen)
                        Expanded(
                          flex: timelineFlex,
                          child: Column(
                            children: [
                              _buildSequenceTabBar(),
                              Expanded(
                                child: TimelinePanel(
                            clips: _clips,
                            selectedClipId: _selectedClipId,
                            selectedClipTarget: _selectedClipTarget,
                            layers: _layers,
                            selectedLayerId: _selectedLayerId,
                            captions: _captions,
                            selectedCaptionId: _selectedCaptionId,
                            captionTrackVisible: _captionStyle.isVisible,
                            extraCaptionTracks: _extraCaptionTracks,
                            activeCaptionTrackId: _activeCaptionTrackId,
                            markers: _markers,
                            previewPath: _previewPath,
                            currentPos: _currentPos,
                            totalDur: _totalDur,
                            totalSec: _totalSec,
                            isPlaying: _isPlaying,
                            isProcessing: _isProcessing,
                            pixelsPerSecond: _pixelsPerSecond,
                            selectedTransition: _selectedTransition,
                            canUndo: _undoStack.isNotEmpty,
                            canRedo: _redoStack.isNotEmpty,
                            autoDucking: _autoDucking,
                            onPlayPause: _togglePlayPause,
                            onBladeSplit: _runBladeSplit,
                            onAddLayer: _handleAddLayerAction,
                            onPopulateEmptyTrack: _populateEmptyTrack,
                            onAddShape: _addShapeLayer,
                            onImportSrt: _importSrtToTimeline,
                            onAddCaptionAtPlayhead: _addCaptionAtPlayhead,
                            onSelectCaption: (cap) =>
                                _selectCaption(cap, trackId: 'C1'),
                            onDeleteCaption: (cap) =>
                                _deleteCaption(cap, trackId: 'C1'),
                            onToggleCaptionTrackVisibility: () => setState(() {
                              _captionStyle.isVisible =
                                  !_captionStyle.isVisible;
                            }),
                            onSelectCaptionTrack: (tid) => setState(() {
                              _activeCaptionTrackId = tid;
                              _selectedTab = 1;
                            }),
                            onSelectExtraCaption: (tid, cap) =>
                                _selectCaption(cap, trackId: tid),
                            onDeleteExtraCaption: (tid, cap) =>
                                _deleteCaption(cap, trackId: tid),
                            onToggleExtraCaptionTrackVisibility: (tid) =>
                                setState(() {
                                  final t = _findExtraCaptionTrack(tid);
                                  if (t != null) {
                                    t.style.isVisible = !t.style.isVisible;
                                  }
                                }),
                            onDeleteExtraCaptionTrack: _deleteExtraCaptionTrack,
                            onExportTimeline: _exportTimeline,
                            onZoomChanged: (v) =>
                                setState(() => _pixelsPerSecond = v),
                            onZoomIn: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
                            onZoomOut: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
                            onSeek: _seekToSeconds,
                            onSelectClip: _selectClip,
                            onToggleClipLink: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.isAudioLinked = !clip.isAudioLinked;
                                _statusMessage = clip.isAudioLinked
                                    ? 'Linked V1 Video & A1 Audio'
                                    : 'Unlinked A1 Audio';
                              });
                            },
                            onDeleteClip: (clip) {
                              _pushHistory();
                              setState(() {
                                _clips.removeWhere((c) => c.id == clip.id);
                                if (_selectedClipId == clip.id) {
                                  _selectedClipId = null;
                                }
                                _statusMessage = 'Deleted clip: ${clip.name}';
                              });
                            },
                            onDeleteClipAudio: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.hasAudio = false;
                                _selectedClipTarget = 'video';
                                _statusMessage =
                                    'Removed A1 Audio from ${clip.name}';
                              });
                              _player.setVolume(0.0);
                            },
                            onDuplicateClip: _duplicateClip,
                            onChangeClipSpeed: _changeClipSpeed,
                            onToggleClipMute: _toggleClipMute,
                            onSelectLayer: _selectLayer,
                            onToggleVisibility: (idx) {
                              _pushHistory();
                              setState(() => _layers[idx].isVisible =
                                  !_layers[idx].isVisible);
                            },
                            onDeleteLayer: (idx) {
                              _pushHistory();
                              setState(() {
                                final id = _layers[idx].id;
                                if (_selectedLayerId == id) {
                                  _selectedLayerId = null;
                                }
                                _layerStyles.remove(id);
                                _layerFontFamilies.remove(id);
                                _layers.removeAt(idx);
                              });
                            },
                            onLayerChanged: () => setState(() {}),
                            onDropResource: (path) =>
                                _addMediaToTimeline(path, autoPlay: false),
                            onMoveClipTrack: _handleMoveClipTrack,
                            onMoveLayerTrack: _handleMoveLayerTrack,
                            onMoveLayerToAudioTrack:
                                _handleMoveLayerToAudioTrack,
                            onUndo: _undo,
                            onRedo: _redo,
                            onSaveProject: _saveProject,
                            onLoadProject: _loadProject,
                            onToggleAutoDucking: (v) => setState(() {
                              _autoDucking = v;
                              _statusMessage =
                                  v ? 'Auto-Ducking ON' : 'Auto-Ducking OFF';
                            }),
                            onAddMarker: (tSec) =>
                                _showMarkerDialog(atSec: tSec),
                            onEditMarker: (mk) =>
                                _showMarkerDialog(existing: mk),
                            onDeleteMarker: _deleteMarker,
                            onNestLayers: (ids) =>
                                _showNestLayersDialog(preselectedIds: ids),
                            onUnnestLayer: (idx) {
                              if (idx >= 0 && idx < _layers.length) {
                                _unnestLayer(_layers[idx]);
                              }
                            },
                          ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              _buildCornerProgressWidget(),
            ],
          ),
        ),
      );
      }),
    );
  }

  Widget _buildTabButton(int index, IconData icon, String label) {
    final isSelected = _selectedTab == index;
    final th = StudioTheme.current;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.fromLTRB(2, 5, 2, 5),
          decoration: BoxDecoration(
            color: isSelected ? th.accent.withAlpha(16) : Colors.transparent,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(6)),
            border: Border(
              bottom: BorderSide(
                color: isSelected ? th.accent : Colors.transparent,
                width: 2.0,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 13, color: isSelected ? th.accentSoft : th.textMuted),
              const SizedBox(height: 2.5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? th.textPrimary : th.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolCard(String title, Widget child,
      {Color accent = const Color(0xFF22D3EE)}) {
    final th = StudioTheme.current;
    final effAccent =
        accent == const Color(0xFF22D3EE) ? th.accentSoft : accent;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: th.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 2.5,
                height: 11,
                decoration: BoxDecoration(
                  color: effAccent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.15,
                    color: th.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _buildFontSelector() {
    final th = StudioTheme.current;
    final displayFont = _customFontPath != null
        ? StudioFontManager.displayNameForPath(_customFontPath,
            fallback: _selectedFontName)
        : _selectedFontName;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _isProcessing ? null : () => _openTextFontPicker(),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: th.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: th.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.font_download_rounded,
                      size: 13.5, color: th.accentSoft),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      displayFont,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: _loadedTextFontFamily,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: th.accent.withAlpha(28),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${StudioFontManager.allFonts.length}+',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.bold,
                        color: th.accentSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: _isProcessing
              ? null
              : () => _pickSingleFile(FileType.custom, ['ttf', 'otf'],
                  (path) => _loadCustomTextFont(path)),
          icon: const Icon(Icons.upload_file_rounded, size: 12.5),
          label: const Text('TTF', style: TextStyle(fontSize: 10)),
        ),
      ],
    );
  }

  Widget _buildSelectedTabContent(bool hasVideos) {
    switch (_selectedTab) {
      case 0:
        return PropertiesPanel(
          selectedClip: _selectedClip,
          selectedClipTarget: _selectedClipTarget,
          selectedLayer: _selectedLayer,
          selectedLayerStyle: _selectedLayerId != null
              ? _layerStyles[_selectedLayerId!]
              : null,
          selectedCaption: _selectedCaption,
          captionStyle: _selectedCaptionTrackStyle,
          selectedCaptionTrackId: _selectedCaptionTrackId,
          totalSec: _totalSec,
          currentSec: _currentSec,
          isProcessing: _isProcessing,
          textController: _propTextController,
          onChanged: () {
            setState(() {});
            final c = _selectedClip;
            if (c != null) {
              _player.setVolume(
                  (!c.hasAudio || c.isAudioMuted) ? 0.0 : _volume * c.volume);
              _player.setRate(c.speed);
            }
          },
          onDeleteClip: _deleteSelected,
          onDeleteClipAudio: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() {
                c.hasAudio = false;
                _selectedClipTarget = 'video';
                _statusMessage = 'Audio track (A1) deleted.';
              });
              _player.setVolume(0.0);
            }
          },
          onToggleClipLink: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() => c.isAudioLinked = !c.isAudioLinked);
            }
          },
          onSplitClip: _runBladeSplit,
          onApplyClipEdits: _applySelectedClipEdits,
          onDeleteLayer: _deleteSelected,
          onDeleteCaption: _selectedCaption != null
              ? () => _deleteCaption(_selectedCaption!)
              : null,
          onAddLayer: _handleAddLayerAction,
          onAddShape: _addShapeLayer,
          onSeek: _seekToSeconds,
          onRemoveImageBackground: (layer) =>
              _handleRemoveImageBackground(layer.content, targetLayer: layer),
          onPickLayerCustomFont: (layer) => _pickSingleFile(
            FileType.custom,
            ['ttf', 'otf'],
            (path) async {
              final fam = await StudioFontManager.loadFontFamily(path) ??
                  await _registerLocalFont(path);
              if (fam != null && mounted) {
                setState(() {
                  layer.fontPath = path;
                  _layerFontFamilies[layer.id] = fam;
                  _statusMessage =
                      'Font loaded for "${layer.name}": ${p.basename(path)}';
                });
              }
            },
          ),
          onPickCaptionFont: _openCaptionFontPicker,
          onPickLayerFont: (layer) => _openTextFontPicker(targetLayer: layer),
          loadedCaptionFontFamily: _selectedCaptionTrackId == 'C1'
              ? _loadedCaptionFontFamily
              : _extraCaptionFontFamilies[_selectedCaptionTrackId],
          getLayerFontFamily: (id) => _layerFontFamilies[id],
          onUnnestLayer: _unnestLayer,
          onExtractFromNest: _extractChildFromNest,
        );
      case 1:
        return _buildTextAndCaptionsTab(hasVideos);
      case 2:
        return _buildEditTab(hasVideos);
      case 3:
        return _buildVideoTab(hasVideos);
      case 4:
        return _buildAudioTab(hasVideos);
      case 5:
        return _buildConvertTab(hasVideos);
      case 6:
        return _buildProTab(hasVideos);
      default:
        return AiToolsTab(
          hasVideos: hasVideos,
          isProcessing: _isAnyBusy,
          activeVideoPath: _activePreviewClip?.path,
          activeFontPath: _activeFontPath,
          onStatusUpdate: (busy, status, prog) {
            setState(() {
              _isProcessing = busy;
              _statusMessage = status;
              _progress = prog;
              _showStatusCard = true;
            });
            _syncSpinner();
          },
          onVideoReady: (path) async =>
              await _addMediaToTimeline(path, autoPlay: true),
          onOutputReady: (path) => setState(() {
            _lastOutputPath = path;
            _showStatusCard = true;
          }),
        );
    }
  }

  Widget _buildTextAndCaptionsTab(bool hasVideos) {
    final selLayer = _selectedLayer;
    final isEditingTextLayer = selLayer != null && selLayer.type == 'text';
    final modelReady = AiToolsService.isModelReady(_whisperModel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        () {
          final activeTrackId = _activeCaptionTrackId;
          final isC1 = activeTrackId == 'C1';
          final editCaps = _editingCaptions;
          final editStyle = _editingCaptionStyle;
          final editLang = _editingCaptionLang;
          final editMaxWords = _editingMaxWords;
          final editFontFam = _editingCaptionFontFamily;
          final trackAccent = _captionTrackColor(activeTrackId);
          final hasC2 = _findExtraCaptionTrack('C2') != null;
          final hasC3 = _findExtraCaptionTrack('C3') != null;

          return _buildToolCard(
            'Multi-Track Captions ($activeTrackId • C1 / C2 / C3)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // MULTI-TRACK SWITCHER BAR: [ C1 ] [ C2 ] [ C3 ] + Add Track
                Row(
                  children: [
                    for (final tid in [
                      'C1',
                      for (final t in _extraCaptionTracks) t.id,
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: () {
                            final isSel = activeTrackId == tid;
                            final col = _captionTrackColor(tid);
                            final tr = tid == 'C1'
                                ? null
                                : _findExtraCaptionTrack(tid);
                            final cnt =
                                tr != null ? tr.captions.length : _captions.length;
                            final langTag =
                                (tr != null ? tr.languageCode : _whisperLang)
                                    .toUpperCase();
                            return InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => setState(
                                      () => _activeCaptionTrackId = tid),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? col.withAlpha(36)
                                      : StudioTheme.current.bgInput,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isSel
                                        ? col
                                        : StudioTheme.current.border,
                                    width: isSel ? 1.4 : 0.9,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '$tid',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: isSel ? col : Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        cnt > 0 ? '($cnt)' : langTag,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 8.5,
                                          color: Colors.white54,
                                        ),
                                      ),
                                    ),
                                    if (tid != 'C1') ...[
                                      const SizedBox(width: 3),
                                      InkWell(
                                        onTap: _isAnyBusy
                                            ? null
                                            : () =>
                                                _deleteExtraCaptionTrack(tid),
                                        child: const Icon(Icons.close_rounded,
                                            size: 11, color: Colors.white54),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }(),
                        ),
                      ),
                    if (!hasC2 || !hasC3)
                      Tooltip(
                        message:
                            'Add ${!hasC2 ? "C2" : "C3"} Multi-Language Caption Layer (Own Font, Color & Y-Pos)',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _addExtraCaptionTrack(),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.accent.withAlpha(24),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: StudioTheme.current.accent.withAlpha(110),
                              ),
                            ),
                            child: Text(
                              '+ ${!hasC2 ? "C2" : "C3"}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: StudioTheme.current.accentSoft,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message:
                            'Search all 99 Whisper Languages + Saraiki, Pashto, Sindhi, Punjabi, Bengali, Marathi & Roman Modes',
                        child: InkWell(
                          onTap: _isAnyBusy ? null : _openLanguagePicker,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: StudioTheme.current.border),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.translate_rounded,
                                    size: 13.5, color: trackAccent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    AiToolsService
                                            .supportedLanguages[editLang] ??
                                        editLang,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4.5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: trackAccent.withAlpha(28),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${AiToolsService.supportedLanguages.length}',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.bold,
                                      color: trackAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 102,
                      child: DropdownButtonFormField<int>(
                        value: const [0, 1, 2, 3, 4, 5, 6]
                                .contains(editMaxWords)
                            ? editMaxWords
                            : 4,
                        isDense: true,
                        isExpanded: true,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.white),
                        decoration:
                            const InputDecoration(labelText: 'Words/Line'),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('1 Word')),
                          DropdownMenuItem(value: 2, child: Text('2 Words')),
                          DropdownMenuItem(value: 3, child: Text('3 Words')),
                          DropdownMenuItem(value: 4, child: Text('4 Words')),
                          DropdownMenuItem(value: 5, child: Text('5 Words')),
                          DropdownMenuItem(value: 6, child: Text('6 Words')),
                          DropdownMenuItem(value: 0, child: Text('Full Line')),
                        ],
                        onChanged: _isAnyBusy
                            ? null
                            : (v) => _applyLiveWordsPerLine(v ?? 4),
                      ),
                    ),
                  ],
                ),
                if (editCaps.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '$activeTrackId Words:',
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white60),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Row(
                          children: [
                            for (final opt in const [
                              (val: 1, label: '1W'),
                              (val: 2, label: '2W'),
                              (val: 3, label: '3W'),
                              (val: 4, label: '4W'),
                              (val: 5, label: '5W'),
                              (val: 6, label: '6W'),
                              (val: 0, label: 'Full'),
                            ])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 2.5),
                                  child: InkWell(
                                    onTap: _isAnyBusy
                                        ? null
                                        : () => _applyLiveWordsPerLine(opt.val),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 3.5),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: editMaxWords == opt.val
                                            ? trackAccent.withAlpha(45)
                                            : StudioTheme.current.bgInput,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: editMaxWords == opt.val
                                              ? trackAccent
                                              : StudioTheme.current.border,
                                          width:
                                              editMaxWords == opt.val ? 1.2 : 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        opt.label,
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: editMaxWords == opt.val
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          color: editMaxWords == opt.val
                                              ? trackAccent
                                              : Colors.white60,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                if (isC1) ...[
                  const SizedBox(height: 7),
                  DropdownButtonFormField<String>(
                    value: AiToolsService.whisperModels
                            .containsKey(_whisperModel)
                        ? _whisperModel
                        : 'small',
                    isDense: true,
                    isExpanded: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    decoration:
                        const InputDecoration(labelText: 'Whisper Model'),
                    items: AiToolsService.whisperModels.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child:
                                  Text(e.value, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: _isAnyBusy
                        ? null
                        : (v) => setState(() => _whisperModel = v ?? 'small'),
                  ),
                  if (!modelReady && !_isCaptioning) ...[
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed:
                          _isAnyBusy ? null : _handleDownloadWhisperModelOnly,
                      icon: const Icon(Icons.cloud_download_rounded,
                          size: 13, color: Colors.amberAccent),
                      label: Text('Download $_whisperModel',
                          style: const TextStyle(fontSize: 10.5)),
                    ),
                  ],
                ],
                const SizedBox(height: 6),
                if (_isCaptioning)
                  ElevatedButton.icon(
                    onPressed: _handleCancelActiveAiTask,
                    icon: const Icon(Icons.stop_circle_rounded, size: 14),
                    label: Text('Cancel (${(_progress * 100).round()}%)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                    ),
                  )
                else if (isC1)
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: (_isAnyBusy || !hasVideos)
                              ? null
                              : _handleGenerateCaptionsToTrack,
                          icon: const Icon(Icons.closed_caption_rounded,
                              size: 13.5),
                          label: Text(
                              modelReady ? 'Generate C1' : 'Download & C1'),
                        ),
                      ),
                      const SizedBox(width: 5),
                      OutlinedButton.icon(
                        onPressed: _isAnyBusy ? null : _importSrtToTimeline,
                        icon: const Icon(Icons.upload_file_rounded, size: 13),
                        label: const Text('.SRT'),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: trackAccent,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: (_isAnyBusy || _captions.isEmpty)
                              ? null
                              : () => _handleTranslateToTrack(
                                  targetTrackId: activeTrackId),
                          icon: const Icon(Icons.g_translate_rounded, size: 14),
                          label: Text(
                            editCaps.isEmpty
                                ? 'Translate C1 -> $activeTrackId'
                                : 'Re-Translate C1 -> $activeTrackId',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      OutlinedButton.icon(
                        onPressed: _isAnyBusy ? null : _importSrtToTimeline,
                        icon: const Icon(Icons.upload_file_rounded, size: 13),
                        label: const Text('.SRT'),
                      ),
                    ],
                  ),
                // 1-Click Auto-Translate Shortcut when on C1 (Dual/Triple Subtitles in 1 Click!)
                if (isC1 && _captions.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message:
                              '1-Click Auto-Translate C1 into C2 or C3 with its OWN font, color & Y-position (e.g. Urdu + English + Pashto)!',
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF22D3EE),
                              side: BorderSide(
                                color:
                                    const Color(0xFF22D3EE).withAlpha(150),
                              ),
                            ),
                            onPressed: _isAnyBusy
                                ? null
                                : () => _handleTranslateToTrack(
                                      targetTrackId: !hasC2
                                          ? 'C2'
                                          : (!hasC3 ? 'C3' : 'C2'),
                                    ),
                            icon: const Icon(Icons.g_translate_rounded,
                                size: 13.5),
                            label: Text(
                              !hasC2
                                  ? 'Auto-Translate -> +C2'
                                  : (!hasC3
                                      ? 'Auto-Translate -> +C3'
                                      : 'Translate -> C2'),
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Tooltip(
                        message:
                            'Fix existing C1 captions with Gemini without re-running Whisper (Ctrl+Z to Undo)',
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFFACC15),
                            side: BorderSide(
                              color: const Color(0xFFFACC15).withAlpha(130),
                            ),
                          ),
                          onPressed:
                              _isAnyBusy ? null : _handleFixC1WithGemini,
                          icon: const Icon(Icons.auto_awesome_rounded,
                              size: 13),
                          label: const Text('Fix AI',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ),
                    ],
                  ),
                ] else if (!isC1 && editCaps.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: trackAccent,
                      side: BorderSide(color: trackAccent.withAlpha(140)),
                    ),
                    onPressed: _isAnyBusy ? null : _handleFixC1WithGemini,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 13.5),
                    label: Text(
                      'Fix $activeTrackId with Gemini (${editCaps.length})',
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                StudioCompactToggle(
                  label: 'Gemini AI Proofread & Translate',
                  subtitle: 'High-accuracy regional spelling & translation',
                  value: _geminiProofread,
                  activeColor: const Color(0xFF06B6D4),
                  enabled: !_isAnyBusy,
                  onChanged: (v) {
                    setState(() {
                      _geminiProofread = v;
                      AiToolsService.enableGeminiProofread = v;
                    });
                    AiToolsService.saveGeminiSettings();
                  },
                ),
                if (_geminiProofread) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _geminiKeyController,
                          obscureText: true,
                          style: const TextStyle(fontSize: 11),
                          decoration: const InputDecoration(
                            labelText: 'Gemini Free API Key (AIza...)',
                            prefixIcon: Icon(Icons.key_rounded,
                                size: 14, color: Color(0xFF06B6D4)),
                          ),
                          onChanged: (v) {
                            AiToolsService.geminiApiKey = v.trim();
                            AiToolsService.saveGeminiSettings();
                          },
                        ),
                      ),
                      const SizedBox(width: 5),
                      Tooltip(
                        message: 'Test Gemini API Key right now',
                        child: OutlinedButton(
                          onPressed: _isAnyBusy
                              ? null
                              : () async {
                                  AiToolsService.geminiApiKey =
                                      _geminiKeyController.text.trim();
                                  AiToolsService.saveGeminiSettings();
                                  _setStatus('Testing Gemini API Key...');
                                  final res =
                                      await AiToolsService.testGeminiApiKey();
                                  if (!mounted) return;
                                  _setStatus(
                                      res.message.replaceAll('\n', ' • '));
                                  showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      backgroundColor: const Color(0xFF151E32),
                                      title: Row(
                                        children: [
                                          Icon(
                                            res.ok
                                                ? Icons.check_circle_rounded
                                                : Icons.error_outline_rounded,
                                            size: 18,
                                            color: res.ok
                                                ? Colors.greenAccent
                                                : Colors.redAccent,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            res.ok
                                                ? 'Gemini API Connected'
                                                : 'Gemini API Diagnostic',
                                            style:
                                                const TextStyle(fontSize: 13.5),
                                          ),
                                        ],
                                      ),
                                      content: SizedBox(
                                        width: 420,
                                        child: SelectableText(
                                          res.message,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontFamily: 'Consolas',
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      actions: [
                                        TextButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(
                                                text: res.message));
                                            Navigator.pop(ctx);
                                          },
                                          icon: const Icon(Icons.copy_rounded,
                                              size: 14),
                                          label: const Text('Copy'),
                                        ),
                                        ElevatedButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('OK'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF06B6D4),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 7),
                            minimumSize: const Size(0, 32),
                          ),
                          child: const Text('Test',
                              style: TextStyle(
                                  fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: CaptionTrackStyle.animationTemplates
                          .containsKey(editStyle.animationTemplate)
                      ? editStyle.animationTemplate
                      : 'karaoke',
                  isDense: true,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: InputDecoration(
                      labelText: '$activeTrackId Animation Style'),
                  items: CaptionTrackStyle.animationTemplates.entries
                      .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value,
                              overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: _isAnyBusy
                      ? null
                      : (v) => setState(
                          () => editStyle.animationTemplate = v ?? 'karaoke'),
                ),
                if (editStyle.usesHighlightColor) ...[
                  const SizedBox(height: 6),
                  StudioColorSwatchButton(
                    label: '$activeTrackId Highlight / Accent',
                    color: ColorUtils.parseColor(
                        editStyle.karaokeHighlightColorHex,
                        fallback: const Color(0xFF06B6D4)),
                    enabled: !_isAnyBusy,
                    onColorPicked: (c) => setState(() {
                      final hex = ColorUtils.toHex(c);
                      if (isC1) _karaokeHighlightColor = hex;
                      editStyle.karaokeHighlightColorHex = hex;
                    }),
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message:
                            'Open 100+ Categorized Fonts for $activeTrackId (Urdu Nastaleeq, Hindi, Reels, Cinematic & System)',
                        child: InkWell(
                          onTap: _isAnyBusy ? null : _openCaptionFontPicker,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: StudioTheme.current.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.font_download_rounded,
                                    size: 13.5, color: trackAccent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    editStyle.customFontPath != null
                                        ? StudioFontManager.displayNameForPath(
                                            editStyle.customFontPath,
                                            fallback: editStyle.fontPresetName,
                                          )
                                        : editStyle.fontPresetName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontFamily: editFontFam,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: trackAccent.withAlpha(30),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${StudioFontManager.allFonts.length} Fonts',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.bold,
                                      color: trackAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: _isAnyBusy
                          ? null
                          : () => _pickSingleFile(
                                FileType.custom,
                                ['ttf', 'otf'],
                                (path) => _loadCustomCaptionFont(path),
                              ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                      ),
                      child: const Text('TTF', style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
                if (!StudioFontManager.isProPackFullyDownloaded ||
                    _isDownloadingFonts) ...[
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    onPressed: _isAnyBusy && !_isDownloadingFonts
                        ? null
                        : _handleDownloadProFontsFromTab,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _isDownloadingFonts
                          ? Colors.redAccent
                          : StudioTheme.current.accentSoft,
                      side: BorderSide(
                        color: (_isDownloadingFonts
                                ? Colors.redAccent
                                : StudioTheme.current.accent)
                            .withAlpha(130),
                      ),
                    ),
                    icon: Icon(
                      _isDownloadingFonts
                          ? Icons.stop_circle_rounded
                          : Icons.cloud_download_rounded,
                      size: 13.5,
                    ),
                    label: Text(
                      _isDownloadingFonts
                          ? 'Stop Font Download (${(_progress * 100).round()}%)'
                          : 'Download Pro Font Pack (${StudioFontManager.proPackDownloadedCount}/${StudioFontManager.proPackTotalCount} • ~15 MB)',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Text Color',
                        color: ColorUtils.parseColor(editStyle.textColorHex),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) => setState(() =>
                            editStyle.textColorHex = ColorUtils.toHex(c)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Box Color',
                        color: ColorUtils.parseColor(editStyle.bgColorHex,
                            fallback: Colors.black),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) => setState(
                            () => editStyle.bgColorHex = ColorUtils.toHex(c)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Stroke',
                        value: editStyle.hasStroke,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) =>
                            setState(() => editStyle.hasStroke = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'RTL Script',
                        value: editStyle.isRtl,
                        activeColor: trackAccent,
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) => setState(() => editStyle.isRtl = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Size: ${editStyle.fontSize.round()}px',
                              style: const TextStyle(fontSize: 10)),
                          Slider(
                            value: editStyle.fontSize,
                            min: 16,
                            max: 48,
                            activeColor: const Color(0xFF06B6D4),
                            onChanged: _isAnyBusy
                                ? null
                                : (v) =>
                                    setState(() => editStyle.fontSize = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '$activeTrackId Y-Pos: ${(editStyle.yPosition * 100).round()}%',
                              style: const TextStyle(fontSize: 10)),
                          Slider(
                            value: editStyle.yPosition,
                            min: 0.08,
                            max: 0.94,
                            activeColor: trackAccent,
                            onChanged: _isAnyBusy
                                ? null
                                : (v) =>
                                    setState(() => editStyle.yPosition = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (editCaps.isNotEmpty) ...[
                  Container(
                    height: 150,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1120),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withAlpha(16)),
                    ),
                    child: ListView.builder(
                      itemCount: editCaps.length,
                      itemBuilder: (ctx, idx) {
                        final cap = editCaps[idx];
                        final isSel = cap.id == _selectedCaptionId;
                        return GestureDetector(
                          onTap: () {
                            _selectCaption(cap, trackId: activeTrackId);
                            _seekToSeconds(cap.startSec + 0.05);
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? trackAccent.withAlpha(24)
                                  : const Color(0xFF151E32),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isSel
                                    ? trackAccent
                                    : Colors.white.withAlpha(12),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '$activeTrackId #${idx + 1}  ${cap.timecode}',
                                  style: const TextStyle(
                                      fontSize: 9,
                                      fontFamily: 'Consolas',
                                      color: Colors.white54),
                                ),
                                const SizedBox(height: 3),
                                TextFormField(
                                  key: ValueKey(
                                      'list_cap_${activeTrackId}_${cap.id}_$_captionListRev'),
                                  initialValue: cap.text,
                                  maxLines: null,
                                  textDirection: editStyle.isRtl
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  style: const TextStyle(fontSize: 11.5),
                                  onChanged: (val) =>
                                      setState(() => cap.text = val),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isAnyBusy ? null : _handleSaveC1ToSrt,
                        icon: const Icon(Icons.save_rounded, size: 12.5),
                        label: Text('Save $activeTrackId .SRT'),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.amberAccent,
                            side: BorderSide(
                                color: Colors.amberAccent.withAlpha(110)),
                          ),
                          onPressed: (_isAnyBusy || !hasVideos)
                              ? null
                              : _handleDirectBurnC1Captions,
                          icon: const Icon(Icons.local_fire_department_rounded,
                              size: 13),
                          label: Text(_extraCaptionTracks.isEmpty
                              ? 'Burn C1 Now'
                              : 'Burn All Captions'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            accent: trackAccent,
          );
        }(),
        _buildToolCard(
          isEditingTextLayer
              ? 'Edit Text (${selLayer.name})'
              : 'Add Text Layer',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('title'),
                      child: const Text('+ Title'),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('subtitle'),
                      child: const Text('+ Sub'),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('body'),
                      child: const Text('+ Body'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _textController,
                maxLines: 2,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(labelText: 'Text Content'),
                onChanged: (v) {
                  setState(() {
                    if (isEditingTextLayer) {
                      selLayer.content = v;
                      selLayer.name = v.isEmpty ? 'Text' : v;
                      _propTextController.text = v;
                    }
                  });
                },
              ),
              const SizedBox(height: 6),
              _buildFontSelector(),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Color',
                      color: ColorUtils.parseColor(_textColor),
                      enabled: !_isProcessing,
                      onColorPicked: (c) => setState(() {
                        _textColor = ColorUtils.toHex(c);
                        if (isEditingTextLayer) selLayer.color = _textColor;
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Size: ${_textSize.round()}px',
                            style: const TextStyle(fontSize: 10)),
                        Slider(
                          value: _textSize,
                          min: 18,
                          max: 120,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isProcessing
                              ? null
                              : (v) => setState(() {
                                    _textSize = v;
                                    if (isEditingTextLayer) {
                                      selLayer.size = v.round();
                                    }
                                  }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Transitions',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedTransition,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Style'),
                items: const [
                  DropdownMenuItem(value: 'dissolve', child: Text('Dissolve')),
                  DropdownMenuItem(value: 'fade', child: Text('Fade')),
                  DropdownMenuItem(value: 'wipeleft', child: Text('Wipe Left')),
                  DropdownMenuItem(
                      value: 'wiperight', child: Text('Wipe Right')),
                  DropdownMenuItem(
                      value: 'slideleft', child: Text('Slide Left')),
                  DropdownMenuItem(
                      value: 'slideright', child: Text('Slide Right')),
                  DropdownMenuItem(
                      value: 'smoothleft', child: Text('Smooth Left')),
                  DropdownMenuItem(
                      value: 'circleopen', child: Text('Circle Open')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) =>
                        setState(() => _selectedTransition = v ?? 'dissolve'),
              ),
              Slider(
                value: _transitionDuration,
                min: 0.5,
                max: 3.0,
                divisions: 5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _transitionDuration = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || _clips.length < 2)
                    ? null
                    : () => _runMerge(withTransition: true),
                icon: const Icon(Icons.auto_awesome_motion_rounded, size: 14),
                label: Text('Merge (${_clips.length})'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Color Grading',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedColorPreset,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Preset'),
                items: FFmpegService.colorPresets.keys
                    .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                    .toList(),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        final key = v ?? 'Default (Reset)';
                        final preset = FFmpegService.colorPresets[key]!;
                        _pushHistory();
                        setState(() {
                          _selectedColorPreset = key;
                          _brightness = preset.brightness;
                          _contrast = preset.contrast;
                          _saturation = preset.saturation;
                        });
                      },
              ),
              const SizedBox(height: 6),
              Text('Brightness: ${_brightness.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 10)),
              Slider(
                value: _brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _brightness = v),
              ),
              Text('Contrast: ${_contrast.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 10)),
              Slider(
                value: _contrast,
                min: 0.5,
                max: 2.0,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _contrast = v),
              ),
              Text('Saturation: ${_saturation.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 10)),
              Slider(
                value: _saturation,
                min: 0.0,
                max: 2.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _saturation = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.adjustColors(
                            path,
                            brightness: _brightness,
                            contrast: _contrast,
                            saturation: _saturation,
                            onProgress: onProg,
                          ),
                          'Color Grading',
                        ),
                icon: const Icon(Icons.tune_rounded, size: 14),
                label: const Text('Apply Colors'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVideoTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Merge Videos',
          ElevatedButton.icon(
            onPressed:
                (_isProcessing || _clips.length < 2) ? null : () => _runMerge(),
            icon: const Icon(Icons.merge_type_rounded, size: 14),
            label: Text('Merge (${_clips.length})'),
          ),
        ),
        _buildToolCard(
          'Trim Video',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _startController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration:
                            const InputDecoration(labelText: 'Start'))),
                const SizedBox(width: 6),
                Expanded(
                    child: TextField(
                        controller: _endController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'End'))),
              ]),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.trimVideo(
                              path, _startController.text, _endController.text,
                              onProgress: onProg),
                          'Trimming',
                        ),
                child: const Text('Trim'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Remove Middle Section',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _cutStartController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'From'))),
                const SizedBox(width: 6),
                Expanded(
                    child: TextField(
                        controller: _cutEndController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'To'))),
              ]),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.removeSection(path,
                              _cutStartController.text, _cutEndController.text,
                              onProgress: onProg),
                          'Removing Section',
                        ),
                child: const Text('Remove Part'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Split / Speed / Resize / Rotate',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _splitController,
                        style: const TextStyle(fontSize: 11.5),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Split (sec)'))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.splitVideo(path,
                                int.tryParse(_splitController.text) ?? 60,
                                onProgress: onProg),
                            'Splitting',
                          ),
                  child: const Text('Split'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<double>(
                    value: _selectedSpeed,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 0.5, child: Text('0.5x')),
                      DropdownMenuItem(value: 1.25, child: Text('1.25x')),
                      DropdownMenuItem(value: 1.5, child: Text('1.5x')),
                      DropdownMenuItem(value: 2.0, child: Text('2.0x')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedSpeed = v ?? 2.0),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.changeSpeed(
                                path, _selectedSpeed,
                                onProgress: onProg),
                            'Speed',
                          ),
                  child: const Text('Speed'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _selectedHeight,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 1080, child: Text('1080p')),
                      DropdownMenuItem(value: 720, child: Text('720p')),
                      DropdownMenuItem(value: 480, child: Text('480p')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedHeight = v ?? 720),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.resizeVideo(
                                path, _selectedHeight,
                                onProgress: onProg),
                            'Resize',
                          ),
                  child: const Text('Resize'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedRotate,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(
                          value: '90_cw', child: Text('Rotate 90°')),
                      DropdownMenuItem(
                          value: '90_ccw', child: Text('Rotate -90°')),
                      DropdownMenuItem(value: '180', child: Text('180°')),
                      DropdownMenuItem(value: 'hflip', child: Text('Mirror')),
                      DropdownMenuItem(value: 'vflip', child: Text('Flip')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) =>
                            setState(() => _selectedRotate = v ?? '90_cw'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.rotateFlipVideo(
                                path, _selectedRotate,
                                onProgress: onProg),
                            'Rotate',
                          ),
                  child: const Text('Rotate'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Audio Tools',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.removeAudio(path, onProgress: onProg),
                          'Removing Audio',
                        ),
                icon: const Icon(Icons.volume_off_rounded, size: 14),
                label: const Text('Mute / Remove Audio'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedAudioFormat,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 'mp3', child: Text('MP3')),
                      DropdownMenuItem(value: 'wav', child: Text('WAV')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) =>
                            setState(() => _selectedAudioFormat = v ?? 'mp3'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.extractAudio(path,
                                format: _selectedAudioFormat,
                                onProgress: onProg),
                            'Extracting Audio',
                          ),
                  child: const Text('Extract'),
                ),
              ]),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(FileType.audio, null,
                        (path) => setState(() => _replaceAudioPath = path)),
                icon: const Icon(Icons.music_note_rounded, size: 13.5),
                label: Text(
                  _replaceAudioPath == null
                      ? 'Pick Audio'
                      : p.basename(_replaceAudioPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 4),
              ElevatedButton(
                onPressed:
                    (_isProcessing || !hasVideos || _replaceAudioPath == null)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.replaceAudio(
                                  path, _replaceAudioPath!,
                                  onProgress: onProg),
                              'Replacing Audio',
                            ),
                child: const Text('Replace Audio'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<double>(
                    value: _selectedVolume,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 0.5, child: Text('50%')),
                      DropdownMenuItem(value: 1.5, child: Text('150%')),
                      DropdownMenuItem(value: 2.0, child: Text('200%')),
                      DropdownMenuItem(value: 3.0, child: Text('300%')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedVolume = v ?? 2.0),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.adjustVolume(
                                path, _selectedVolume,
                                onProgress: onProg),
                            'Volume',
                          ),
                  child: const Text('Volume'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConvertTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Export Presets & Compress',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedExportPreset,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                items: const [
                  DropdownMenuItem(
                      value: 'youtube_1080p', child: Text('YouTube 1080p')),
                  DropdownMenuItem(
                      value: 'reels_9_16', child: Text('Reels / Shorts 9:16')),
                  DropdownMenuItem(
                      value: 'balanced_1080p', child: Text('Balanced 1080p')),
                  DropdownMenuItem(
                      value: 'small_size', child: Text('Small 720p')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(
                        () => _selectedExportPreset = v ?? 'youtube_1080p'),
              ),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.exportWithPreset(
                              path,
                              preset: _selectedExportPreset,
                              onProgress: onProg),
                          'Export Preset',
                        ),
                child: const Text('Export Preset'),
              ),
              const SizedBox(height: 6),
              Text('CRF: $_compressCrf',
                  style: const TextStyle(fontSize: 10)),
              Slider(
                value: _compressCrf.toDouble(),
                min: 18,
                max: 35,
                divisions: 17,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _compressCrf = v.round()),
              ),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.compressVideo(path,
                              crf: _compressCrf, onProgress: onProg),
                          'Compressing',
                        ),
                child: const Text('Compress'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _targetFormat,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                      DropdownMenuItem(value: 'mkv', child: Text('MKV')),
                      DropdownMenuItem(value: 'mov', child: Text('MOV')),
                      DropdownMenuItem(value: 'avi', child: Text('AVI')),
                      DropdownMenuItem(value: 'webm', child: Text('WEBM')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _targetFormat = v ?? 'mp4'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.convertFormat(
                                path, _targetFormat,
                                onProgress: onProg),
                            'Converting',
                          ),
                  child: const Text('Convert'),
                ),
              ]),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.videoToGif(path, onProgress: onProg),
                          'GIF',
                        ),
                icon: const Icon(Icons.gif_box_rounded, size: 14),
                label: const Text('To GIF'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Watermark & Frame',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                        child: Text('Logo', style: TextStyle(fontSize: 10.5))),
                    selected: !_isTextWatermark,
                    selectedColor: const Color(0xFF06B6D4),
                    onSelected: (_) =>
                        setState(() => _isTextWatermark = false),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                        child: Text('Text', style: TextStyle(fontSize: 10.5))),
                    selected: _isTextWatermark,
                    selectedColor: const Color(0xFFA855F7),
                    onSelected: (_) => setState(() => _isTextWatermark = true),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              if (!_isTextWatermark) ...[
                OutlinedButton.icon(
                  onPressed: _isProcessing
                      ? null
                      : () => _pickSingleFile(FileType.image, null,
                          (path) => setState(() => _watermarkPath = path)),
                  icon: const Icon(Icons.image_rounded, size: 13.5),
                  label: Text(
                    _watermarkPath == null
                        ? 'Select Logo'
                        : p.basename(_watermarkPath!),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Slider(
                  value: _logoWidth,
                  min: 40,
                  max: 500,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _logoWidth = v),
                ),
              ] else ...[
                TextField(
                    controller: _wmTextController,
                    style: const TextStyle(fontSize: 11.5),
                    decoration:
                        const InputDecoration(labelText: 'Watermark Text')),
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Color',
                  color: ColorUtils.parseColor(_wmTextColor),
                  enabled: !_isProcessing,
                  onColorPicked: (c) =>
                      setState(() => _wmTextColor = ColorUtils.toHex(c)),
                ),
              ],
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _watermarkPosition,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(
                            () => _watermarkPosition = v ?? 'bottom_right'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing ||
                          !hasVideos ||
                          (!_isTextWatermark && _watermarkPath == null))
                      ? null
                      : () => _isTextWatermark
                          ? _runTool(
                              (path, onProg) => FFmpegService.addTextWatermark(
                                path,
                                _wmTextController.text,
                                fontPath: _activeFontPath,
                                fontSize: _wmTextSize.round(),
                                fontColor: _wmTextColor,
                                opacity: _wmOpacity,
                                position: _watermarkPosition,
                                onProgress: onProg,
                              ),
                              'Text Watermark',
                            )
                          : _runTool(
                              (path, onProg) => FFmpegService.addWatermark(
                                path,
                                _watermarkPath!,
                                position: _watermarkPosition,
                                logoWidth: _logoWidth.round(),
                                onProgress: onProg,
                              ),
                              'Logo',
                            ),
                  child: const Text('Apply'),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _frameTimeController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration:
                            const InputDecoration(labelText: 'Frame Time'))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.extractFrame(
                                path, _frameTimeController.text,
                                onProgress: onProg),
                            'Frame',
                          ),
                  child: const Text('JPG'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudioMaskClipper extends CustomClipper<Path> {
  final String maskType;
  final double maskSize;
  final double maskX;
  final double maskY;
  final bool invert;

  _StudioMaskClipper({
    required this.maskType,
    required this.maskSize,
    this.maskX = 0.5,
    this.maskY = 0.5,
    required this.invert,
  });

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final s = maskSize.clamp(0.1, 1.0);
    final cx = w * maskX.clamp(0.0, 1.0);
    final cy = h * maskY.clamp(0.0, 1.0);
    final shape = Path();

    switch (maskType) {
      case 'circle':
        final rw = w * s;
        final rh = h * s;
        shape.addOval(Rect.fromCenter(
          center: Offset(cx, cy),
          width: rw,
          height: rh,
        ));
        break;
      case 'split_h':
        shape.addRect(Rect.fromLTWH(0, 0, w, h * s));
        break;
      case 'split_v':
        shape.addRect(Rect.fromLTWH(0, 0, w * s, h));
        break;
      default: // rectangle
        final rw = w * s;
        final rh = h * s;
        shape.addRect(Rect.fromCenter(
          center: Offset(cx, cy),
          width: rw,
          height: rh,
        ));
        break;
    }

    if (!invert) return shape;
    final full = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
    return Path.combine(PathOperation.difference, full, shape);
  }

  @override
  bool shouldReclip(covariant _StudioMaskClipper oldClipper) {
    return oldClipper.maskType != maskType ||
        oldClipper.maskSize != maskSize ||
        oldClipper.maskX != maskX ||
        oldClipper.maskY != maskY ||
        oldClipper.invert != invert;
  }
}
