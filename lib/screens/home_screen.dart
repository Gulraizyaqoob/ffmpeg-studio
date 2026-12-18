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
import '../services/hyperframes_service.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/properties_panel.dart';
import '../widgets/timeline_panel.dart';
import '../widgets/ai_tools_tab.dart';
import '../widgets/hyperframes_card.dart';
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


class _CustomCaptionPreset {
  final String id;
  String name;
  CaptionTrackStyle style;

  _CustomCaptionPreset({
    required this.id,
    required this.name,
    required this.style,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'style': style.toJson(),
      };

  factory _CustomCaptionPreset.fromJson(Map<String, dynamic> j) =>
      _CustomCaptionPreset(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString())
            .toString(),
        name: (j['name'] ?? 'Custom Preset').toString(),
        style: j['style'] is Map
            ? CaptionTrackStyle.fromJson(
                Map<String, dynamic>.from(j['style'] as Map),
              )
            : CaptionTrackStyle(),
      );
}

class _CustomColorGradePreset {
  final String id;
  String name;
  double brightness;
  double contrast;
  double saturation;
  double warmth;
  double vignette;
  double sharpen;
  double filmGrain;
  double softGlow;
  double rgbSplit;
  String? lutPath;
  String? builtInLutId;
  double lutIntensity;

  _CustomColorGradePreset({
    required this.id,
    required this.name,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
    this.warmth = 0.0,
    this.vignette = 0.0,
    this.sharpen = 0.0,
    this.filmGrain = 0.0,
    this.softGlow = 0.0,
    this.rgbSplit = 0.0,
    this.lutPath,
    this.builtInLutId,
    this.lutIntensity = 1.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'vignette': vignette,
        'sharpen': sharpen,
        'filmGrain': filmGrain,
        'softGlow': softGlow,
        'rgbSplit': rgbSplit,
        'lutPath': lutPath,
        'builtInLutId': builtInLutId,
        'lutIntensity': lutIntensity,
      };

  factory _CustomColorGradePreset.fromJson(Map<String, dynamic> j) =>
      _CustomColorGradePreset(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString())
            .toString(),
        name: (j['name'] ?? 'My Grade').toString(),
        brightness: ((j['brightness'] ?? 0.0) as num).toDouble(),
        contrast: ((j['contrast'] ?? 1.0) as num).toDouble(),
        saturation: ((j['saturation'] ?? 1.0) as num).toDouble(),
        warmth: ((j['warmth'] ?? 0.0) as num).toDouble(),
        vignette: ((j['vignette'] ?? 0.0) as num).toDouble(),
        sharpen: ((j['sharpen'] ?? 0.0) as num).toDouble(),
        filmGrain: ((j['filmGrain'] ?? 0.0) as num).toDouble(),
        softGlow: ((j['softGlow'] ?? 0.0) as num).toDouble(),
        rgbSplit: ((j['rgbSplit'] ?? 0.0) as num).toDouble(),
        lutPath: j['lutPath']?.toString(),
        builtInLutId: j['builtInLutId']?.toString(),
        lutIntensity: ((j['lutIntensity'] ?? 1.0) as num).toDouble(),
      );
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
  final Set<String> _selectedResourceIds = {};

  // Timeline Clipboard for Ctrl+C / Ctrl+V & Ctrl+D Duplicate
  VideoClipItem? _copiedClip;
  AdvancedEffectsData? _copiedClipFx;
  TimelineLayer? _copiedLayer;
  LayerStyle? _copiedLayerStyle;
  AdvancedEffectsData? _copiedLayerFx;
  CaptionItem? _copiedCaption;
  double _resourcesPanelWidth = 360.0;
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
  final Map<String, String> _activeCaptionPresetByTrack = {};
  final List<_CustomCaptionPreset> _customCaptionPresets = [];
  bool _showCaptionFindReplace = false;
  bool _capFindCaseSensitive = false;
  bool _capFindWholeWord = false;
  bool _capFindAllTracks = false;
  bool _capFindFilterOnlyMatches = false;
  final TextEditingController _capFindController = TextEditingController();
  final TextEditingController _capReplaceController = TextEditingController();
  bool _showCaptionTimingShift = false;
  bool _capShiftAllTracks = false;
  bool _capCleanupAllTracks = false;
  bool _copiedTranscriptJustNow = false;
  bool _ytChaptersAutoIntro = true;
  bool _ytChaptersIncludeNotes = false;
  bool _copiedChaptersJustNow = false;
  final TextEditingController _capShiftController =
      TextEditingController(text: '0.25');
  String? _loadedTextFontFamily;

  final List<ProjectSnapshot> _undoStack = [];
  final List<ProjectSnapshot> _redoStack = [];
  ProjectSnapshot? _committedBaseline;
  String _committedSig = '';
  Timer? _historyCoalesceTimer;
  bool _isRestoringHistory = false;
  bool _hasPendingHistoryChange = false;

  bool _isProcessing = false;
  bool _isCaptioning = false;
  bool _isDragging = false;
  bool _batchMode = true;
  bool _autoDucking = true;
  bool _v1TrackVisible = true;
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
  StreamSubscription<bool>? _compSub;
  String? _playingClipId;
  bool _isSwitchingClip = false;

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
  double _timelineHeightFraction = 0.36;

  final _propTextController = TextEditingController();
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  String _selectedTransition = 'dissolve';
  double _transitionDuration = 1.0;
  int _selectedCutIndex = 0;
  String _transitionCategory = 'all'; // all, fades, slides, wipes, zoom, creative
  bool _isDraggingTransition = false;
  final Map<int, String> _perCutTransitions = {};
  final Map<int, double> _perCutDurations = {};
  final Map<String, String> _transitionSeamFrameCache = {};
  final Set<String> _transitionSeamFrameLoading = {};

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
  bool _autoEmojis = false;
  String _autoEmojiDensity = 'every'; // 'low', 'medium', 'every'
  final TextEditingController _geminiKeyController =
      TextEditingController(text: AiToolsService.geminiApiKey);

  String _selectedColorPreset = 'Default (Reset)';
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _colorWarmth = 0.0;
  double _colorVignette = 0.0;
  double _colorSharpen = 0.0;
  bool _colorBeforeAfter = false;
  bool _colorSplitScreen = false;
  double _colorSplitPos = 0.50;
  bool _isAutoAnalyzingColor = false;
  String? _autoColorDiagnosis;
  final List<_CustomColorGradePreset> _customColorPresets = [];
  String? _activeCustomColorPresetId;
  double _filmGrain = 0.0;
  double _softGlow = 0.0;
  double _rgbSplit = 0.0;
  double _fadeInSec = 0.0;
  double _fadeOutSec = 0.0;
  String _fadeColor = 'black'; // 'black' or 'white'
  double _punchZoomIntervalSec = 8.0;
  double _punchZoomPercent = 12.0;
  bool _punchZoomSmooth = false;
  bool _cinematicBarsEnabled = false;
  double _cinematicBarsRatio = 0.10;
  double _cinematicBarsFocus = 0.80; // +0.80 = Headroom Safe (+1.0 = Full Head Safe, 0.0 = Center, -1.0 = Bottom)
  double _silenceThresholdDb = -35.0;
  double _silenceMinDurSec = 0.60;
  String? _customLutPath;
  String? _selectedBuiltInLutId;
  List<double>? _activeLutPreviewMatrix;
  double _lutIntensity = 1.0;
  String _kenBurnsMode = 'zoom_in';
  double _kenBurnsAmount = 15.0;
  double _kenBurnsImageDurSec = 5.0;
  double _freezeHoldSec = 2.0;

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

  bool get _hasTimelineContent =>
      _clips.isNotEmpty ||
      _layers.any((l) => l.type != 'empty_video' && l.type != 'empty_audio') ||
      _captions.isNotEmpty ||
      _extraCaptionTracks.any((t) => t.captions.isNotEmpty);

  bool _isImagePath(String path) => FFmpegService.isImageFile(path);

  bool _isImageClip(VideoClipItem clip) => FFmpegService.isImageFile(clip.path);

  bool _isBlackVideoClip(VideoClipItem clip) {
    final lower = p.basename(clip.path).toLowerCase();
    return lower.startsWith('black_video_') ||
        lower.startsWith('color_matte_') ||
        clip.name.toLowerCase().startsWith('black video');
  }

  /// Smart Ken Burns target:
  /// 1) If an Image Layer is selected -> animate that Image!
  /// 2) If there is NO real video clip (empty V1 or only a Black Video canvas) and an Image Layer exists -> animate that Image!
  /// 3) Otherwise -> returns null so Ken Burns targets the selected V1 Video Clip.
  TimelineLayer? get _activeKenBurnsImageLayer {
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'image' && File(sel.content).existsSync()) {
      return sel;
    }
    final activeClip = _activePreviewClip;
    final onlyBlackOrEmpty =
        activeClip == null || _isBlackVideoClip(activeClip);
    if (onlyBlackOrEmpty) {
      for (final l in _layers.reversed) {
        if (l.type == 'image' && File(l.content).existsSync()) {
          return l;
        }
      }
    }
    return null;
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
      _pushHistory();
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
      _pushHistory();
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
    _pushHistory();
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
    } else if (AiToolsService.isGurmukhiLanguage(langCode)) {
      // Auto-select Windows Gurmukhi-capable font (Nirmala UI / Raavi) so Indian Punjabi (ਪੰਜਾਬੀ) renders cleanly
      const gurmukhiCandidates = [
        (name: 'Nirmala UI Bold', path: r'C:\Windows\Fonts\NirmalaB.ttf'),
        (name: 'Nirmala UI', path: r'C:\Windows\Fonts\Nirmala.ttf'),
        (name: 'Raavi Bold (Punjabi)', path: r'C:\Windows\Fonts\raavib.ttf'),
        (name: 'Raavi (Punjabi)', path: r'C:\Windows\Fonts\raavi.ttf'),
      ];
      String? foundPath;
      String foundName = 'Nirmala UI';
      for (final cand in gurmukhiCandidates) {
        if (File(cand.path).existsSync()) {
          foundPath = cand.path;
          foundName = cand.name;
          break;
        }
      }
      st.fontPresetName = foundName;
      st.customFontPath = foundPath;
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


  /// Picks the first locally available font from a preferred cascade (Pro Pack -> Windows System)
  void _applyPresetFontCascade(
    CaptionTrackStyle st,
    List<String> preferredFonts, {
    String fallbackName = 'Arial Bold',
  }) {
    for (final name in preferredFonts) {
      final resolved = StudioFontManager.resolvePath(name);
      if (resolved != null && resolved.isNotEmpty) {
        st.fontPresetName = name;
        st.customFontPath = resolved;
        return;
      }
    }
    st.fontPresetName = fallbackName;
    st.customFontPath = StudioFontManager.resolvePath(fallbackName);
  }

  /// 1-Click Viral Caption Style Presets (Hormozi, CapCut Neon, Urdu Nastaleeq Box,
  /// Cinematic Dual, MrBeast Pop, Highlight Pill, Glitch Tech, Minimal Clean)
  Future<void> _applyViralCaptionPreset(String presetId) async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final st = _editingCaptionStyle;
    final lang = _editingCaptionLang;

    _pushHistory();
    String appliedLabel = presetId;
    bool styleAllDual = false;

    setState(() {
      _activeCaptionPresetByTrack[tid] = presetId;
      st.isItalic = false;
      st.hasShadow = presetId != 'podcast_pill';
      st.shadowColorHex = '#000000';
      st.shadowOpacity = 0.82;
      st.shadowBlur = 4.5;
      st.shadowDistance = 3.0;

      switch (presetId) {
        case 'hormozi':
          appliedLabel = 'Hormozi Viral';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Cairo Black (Modern Arabic)',
            'Montserrat Black (Hormozi)',
            'Montserrat Bold',
            'Impact',
            'Arial Bold',
          ]);
          st.animationTemplate = 'word_pop';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#22C55E';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 4.2;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 42.0;
          st.xPosition = 0.50;
          st.yPosition = 0.78;
          if (tid == 'C1') _karaokeHighlightColor = '#22C55E';
          break;

        case 'capcut_neon':
          appliedLabel = 'CapCut Neon';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Tajawal Bold',
            'Poppins ExtraBold (CapCut)',
            'Rubik Black (Rounded Bold)',
            'Arial Bold',
          ]);
          st.animationTemplate = 'word_glow';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#06B6D4';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.4;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 38.0;
          st.xPosition = 0.50;
          st.yPosition = 0.82;
          if (tid == 'C1') _karaokeHighlightColor = '#06B6D4';
          break;

        case 'urdu_nastaleeq':
          appliedLabel = 'Urdu Nastaleeq Box';
          _applyPresetFontCascade(
            st,
            [
              'Noto Nastaliq Urdu',
              'Gulzar (Urdu Nastaleeq)',
              'Amiri Bold (Urdu/Arabic)',
              'Tahoma (Urdu/Arabic)',
            ],
            fallbackName: 'Tahoma (Urdu/Arabic)',
          );
          st.isRtl = true;
          st.animationTemplate = 'karaoke';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#FACC15';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.0;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#000000';
          st.bgOpacity = 0.74;
          st.fontSize = 34.0;
          st.xPosition = 0.50;
          st.yPosition = 0.84;
          if (tid == 'C1') _karaokeHighlightColor = '#FACC15';
          break;

        case 'cinematic_dual':
          appliedLabel = 'Cinematic Dual';
          styleAllDual = true;
          // Primary C1: Clean Documentary / Netflix bottom subtitle
          final c1Rtl =
              _captionStyle.isRtl || AiToolsService.isRtlLanguage(_whisperLang);
          _captionStyle.isRtl = c1Rtl;
          _applyPresetFontCascade(
            _captionStyle,
            c1Rtl
                ? [
                    'Noto Nastaliq Urdu',
                    'Amiri Bold (Urdu/Arabic)',
                    'Tahoma (Urdu/Arabic)',
                  ]
                : [
                    'Inter Bold (Clean UI)',
                    'Cinzel Bold (Movie Trailer)',
                    'Montserrat Bold',
                    'Segoe UI',
                  ],
            fallbackName: c1Rtl ? 'Tahoma (Urdu/Arabic)' : 'Arial Bold',
          );
          _captionStyle.animationTemplate = 'fade';
          _captionStyle.textColorHex = '#FFFFFF';
          _captionStyle.karaokeHighlightColorHex = '#FDE047';
          _captionStyle.isBold = true;
          _captionStyle.hasStroke = true;
          _captionStyle.strokeColorHex = '#000000';
          _captionStyle.strokeWidth = 1.6;
          _captionStyle.hasBackgroundBox = true;
          _captionStyle.bgColorHex = '#000000';
          _captionStyle.bgOpacity = 0.52;
          _captionStyle.fontSize = 30.0;
          _captionStyle.xPosition = 0.50;
          _captionStyle.yPosition = 0.87;
          _activeCaptionPresetByTrack['C1'] = 'cinematic_dual';

          // Secondary C2 & C3 (if active): Auto-stacked non-overlapping Cinema layout!
          for (final extra in _extraCaptionTracks) {
            final isC3 = extra.id == 'C3';
            final eRtl = extra.style.isRtl ||
                AiToolsService.isRtlLanguage(extra.languageCode);
            extra.style.isRtl = eRtl;
            _applyPresetFontCascade(
              extra.style,
              eRtl
                  ? [
                      'Amiri Bold (Urdu/Arabic)',
                      'Noto Nastaliq Urdu',
                      'Tahoma (Urdu/Arabic)',
                    ]
                  : [
                      'Inter Bold (Clean UI)',
                      'Montserrat Bold',
                      'Arial Bold',
                    ],
              fallbackName: eRtl ? 'Tahoma (Urdu/Arabic)' : 'Arial Bold',
            );
            extra.style.animationTemplate = 'fade';
            extra.style.textColorHex = isC3 ? '#BAE6FD' : '#FDE047';
            extra.style.karaokeHighlightColorHex =
                isC3 ? '#38BDF8' : '#FFFFFF';
            extra.style.isBold = true;
            extra.style.hasStroke = true;
            extra.style.strokeColorHex = '#000000';
            extra.style.strokeWidth = 1.5;
            extra.style.hasBackgroundBox = true;
            extra.style.bgColorHex = '#000000';
            extra.style.bgOpacity = 0.55;
            extra.style.fontSize = isC3 ? 22.0 : 24.0;
            extra.style.xPosition = 0.50;
            extra.style.yPosition = isC3 ? 0.12 : 0.74;
            _activeCaptionPresetByTrack[extra.id] = 'cinematic_dual';
          }
          break;

        case 'mrbeast_pop':
          appliedLabel = 'MrBeast Pop';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Cairo Black (Modern Arabic)',
            'Luckiest Guy (MrBeast Style)',
            'Anton (Thumbnail / Reels)',
            'Bangers (Comic Viral)',
            'Impact',
          ]);
          st.animationTemplate = 'word_box';
          st.textColorHex = '#FACC15';
          st.karaokeHighlightColorHex = '#EF4444';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 4.5;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 44.0;
          st.xPosition = 0.50;
          st.yPosition = 0.74;
          if (tid == 'C1') _karaokeHighlightColor = '#EF4444';
          break;

        case 'podcast_pill':
          appliedLabel = 'Highlight Pill';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Tajawal Bold',
            'Montserrat Bold',
            'Poppins ExtraBold (CapCut)',
            'Arial Bold',
          ]);
          st.animationTemplate = 'highlight_pill';
          st.textColorHex = '#0B1120';
          st.karaokeHighlightColorHex = '#FACC15';
          st.isBold = true;
          st.hasStroke = false;
          st.strokeWidth = 0.0;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#FACC15';
          st.bgOpacity = 0.95;
          st.fontSize = 32.0;
          st.xPosition = 0.50;
          st.yPosition = 0.84;
          break;

        case 'glitch_tech':
          appliedLabel = 'Glitch Tech';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Reem Kufi Bold',
            'Orbitron Bold (Sci-Fi)',
            'Space Grotesk Bold',
            'Montserrat Bold',
          ]);
          st.animationTemplate = 'glitch_flicker';
          st.textColorHex = '#E0F2FE';
          st.karaokeHighlightColorHex = '#EC4899';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.5;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#090E1A';
          st.bgOpacity = 0.65;
          st.fontSize = 34.0;
          st.xPosition = 0.50;
          st.yPosition = 0.82;
          if (tid == 'C1') _karaokeHighlightColor = '#EC4899';
          break;

        case 'minimal_clean':
        default:
          appliedLabel = 'Minimal Clean';
          final isRtl = st.isRtl || AiToolsService.isRtlLanguage(lang);
          _applyPresetFontCascade(
            st,
            isRtl
                ? ['Tajawal Bold', 'Amiri Bold (Urdu/Arabic)', 'Tahoma (Urdu/Arabic)']
                : ['Inter Bold (Clean UI)', 'Montserrat Bold', 'Segoe UI'],
          );
          st.animationTemplate = 'slide_up';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#38BDF8';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 1.8;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 30.0;
          st.xPosition = 0.50;
          st.yPosition = 0.86;
          break;
      }

      final dualHint = (presetId == 'cinematic_dual' &&
              _extraCaptionTracks.isEmpty)
          ? ' (add +C2 to auto-stack dual languages!)'
          : '';
      final fontPackHint = !StudioFontManager.isProPackFullyDownloaded
          ? ' • Tip: Download Pro Font Pack for exact viral fonts'
          : '';
      _statusMessage =
          'Applied "$appliedLabel" preset to ${styleAllDual && _extraCaptionTracks.isNotEmpty ? "C1+${_extraCaptionTracks.map((t) => t.id).join("+")}" : tid}$dualHint$fontPackHint';
      _showStatusCard = true;
    });

    await _syncCaptionFontPreview(trackId: styleAllDual ? null : tid);
  }


  String get _customCaptionPresetsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'custom_caption_presets.json');
  }

  void _loadCustomCaptionPresets() {
    try {
      final f = File(_customCaptionPresetsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is List) {
        final loaded = <_CustomCaptionPreset>[];
        for (final item in decoded) {
          if (item is Map) {
            loaded.add(_CustomCaptionPreset.fromJson(
                Map<String, dynamic>.from(item)));
          }
        }
        if (mounted) {
          setState(() {
            _customCaptionPresets
              ..clear()
              ..addAll(loaded);
          });
        } else {
          _customCaptionPresets
            ..clear()
            ..addAll(loaded);
        }
      }
    } catch (_) {}
  }

  void _persistCustomCaptionPresets() {
    try {
      final f = File(_customCaptionPresetsFilePath);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(_customCaptionPresets.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  Future<void> _showSaveCustomCaptionPresetDialog() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final curStyle = _editingCaptionStyle;
    final nameCtrl = TextEditingController(
      text: 'My $tid Style ${_customCaptionPresets.length + 1}',
    );
    final boxOn = curStyle.hasBackgroundBox && curStyle.bgOpacity > 0.02;

    final savedName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151E32),
        title: Row(
          children: [
            const Icon(Icons.bookmark_add_rounded,
                size: 17, color: Color(0xFF06B6D4)),
            const SizedBox(width: 7),
            Text('Save $tid Custom Style Preset',
                style: const TextStyle(fontSize: 13)),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live summary of what is being saved
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        padding: boxOn
                            ? const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4)
                            : EdgeInsets.zero,
                        decoration: boxOn
                            ? BoxDecoration(
                                color: ColorUtils.parseColor(
                                        curStyle.bgColorHex,
                                        fallback: Colors.black)
                                    .withOpacity(
                                        curStyle.bgOpacity.clamp(0.0, 1.0)),
                                borderRadius: BorderRadius.circular(6),
                              )
                            : null,
                        child: Text(
                          curStyle.isRtl
                              ? 'یہ آپ کا کسٹم اسٹائل ہے'
                              : 'Sample Custom Style',
                          textDirection: curStyle.isRtl
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: curStyle.isBold
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontStyle: curStyle.isItalic
                                ? FontStyle.italic
                                : FontStyle.normal,
                            fontFamily: _editingCaptionFontFamily,
                            color: ColorUtils.parseColor(curStyle.textColorHex,
                                fallback: Colors.white),
                            shadows: curStyle.hasShadow
                                ? [
                                    Shadow(
                                      color: ColorUtils.parseColor(
                                              curStyle.shadowColorHex,
                                              fallback: Colors.black)
                                          .withOpacity(curStyle.shadowOpacity
                                              .clamp(0.0, 1.0)),
                                      blurRadius: curStyle.shadowBlur,
                                      offset: Offset(curStyle.shadowDistance,
                                          curStyle.shadowDistance),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Font: ${curStyle.fontPresetName} • ${curStyle.fontSize.round()}px '
                      '${curStyle.isBold ? "[B]" : ""}${curStyle.isItalic ? "[I]" : ""}\n'
                      'Anim: ${CaptionTrackStyle.animationTemplates[curStyle.animationTemplate] ?? curStyle.animationTemplate}\n'
                      'BG Box: ${boxOn ? "ON (${(curStyle.bgOpacity * 100).round()}%)" : "OFF"} • '
                      'Shadow: ${curStyle.hasShadow ? "ON" : "OFF"} • '
                      'Stroke: ${curStyle.hasStroke ? "ON" : "OFF"}',
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: Colors.white60,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Preset Name (e.g. Trailer Clean, My Urdu Reels)',
                  isDense: true,
                ),
                onSubmitted: (v) {
                  final clean = v.trim();
                  if (clean.isNotEmpty) Navigator.pop(ctx, clean);
                },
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
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isEmpty) return;
              Navigator.pop(ctx, clean);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Preset'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty || !mounted) return;

    final existingIdx = _customCaptionPresets.indexWhere(
        (p) => p.name.toLowerCase() == savedName.toLowerCase());
    final snapshotStyle = curStyle.copy();
    late String presetId;

    setState(() {
      if (existingIdx != -1) {
        presetId = _customCaptionPresets[existingIdx].id;
        _customCaptionPresets[existingIdx]
          ..name = savedName
          ..style = snapshotStyle;
      } else {
        presetId = 'custom_${DateTime.now().microsecondsSinceEpoch}';
        _customCaptionPresets.add(_CustomCaptionPreset(
          id: presetId,
          name: savedName,
          style: snapshotStyle,
        ));
      }
      _activeCaptionPresetByTrack[tid] = presetId;
      _statusMessage = 'Saved Custom Caption Preset: "$savedName"';
      _showStatusCard = true;
    });
    _persistCustomCaptionPresets();
  }

  Future<void> _applyCustomCaptionPreset(_CustomCaptionPreset preset) async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final dst = _editingCaptionStyle;
    final src = preset.style;

    _pushHistory();
    setState(() {
      dst.fontPresetName = src.fontPresetName;
      dst.customFontPath = src.customFontPath;
      dst.fontSize = src.fontSize;
      dst.textColorHex = src.textColorHex;
      dst.isBold = src.isBold;
      dst.isItalic = src.isItalic;
      dst.hasShadow = src.hasShadow;
      dst.shadowColorHex = src.shadowColorHex;
      dst.shadowOpacity = src.shadowOpacity;
      dst.shadowBlur = src.shadowBlur;
      dst.shadowDistance = src.shadowDistance;
      dst.hasStroke = src.hasStroke;
      dst.strokeColorHex = src.strokeColorHex;
      dst.strokeWidth = src.strokeWidth;
      dst.hasBackgroundBox = src.hasBackgroundBox;
      dst.bgColorHex = src.bgColorHex;
      dst.bgOpacity = src.bgOpacity;
      dst.animationTemplate = src.animationTemplate;
      dst.karaokeHighlightColorHex = src.karaokeHighlightColorHex;
      dst.isRtl = src.isRtl;
      dst.xPosition = src.xPosition;
      dst.yPosition = src.yPosition;
      if (tid == 'C1') {
        _karaokeHighlightColor = src.karaokeHighlightColorHex;
      }
      _activeCaptionPresetByTrack[tid] = preset.id;
      _statusMessage = 'Applied custom preset "${preset.name}" to $tid';
      _showStatusCard = true;
    });
    await _syncCaptionFontPreview(trackId: tid);
  }

  void _deleteCustomCaptionPreset(_CustomCaptionPreset preset) {
    setState(() {
      _customCaptionPresets.removeWhere((p) => p.id == preset.id);
      _activeCaptionPresetByTrack.removeWhere((_, v) => v == preset.id);
      _statusMessage = 'Deleted custom preset "${preset.name}"';
    });
    _persistCustomCaptionPresets();
  }

  /// Builds a safe, Unicode/Urdu-aware RegExp for Caption Bulk Find & Replace
  RegExp? _buildCaptionSearchRegex(String rawQuery) {
    if (rawQuery.isEmpty) return null;
    final escaped = RegExp.escape(rawQuery);
    if (!_capFindWholeWord) {
      return RegExp(escaped, caseSensitive: _capFindCaseSensitive, unicode: true);
    }
    const boundary = r'[\s\.,!?;:\-\u2014\u2013\(\)\[\]\{\}،۔؟«»"\x27]';
    try {
      return RegExp(
        '(?:^|(?<=$boundary))$escaped(?=\$|$boundary)',
        caseSensitive: _capFindCaseSensitive,
        unicode: true,
      );
    } catch (_) {
      return RegExp(escaped, caseSensitive: _capFindCaseSensitive);
    }
  }

  /// Collects all caption blocks (with track ID) matching the current Find query
  List<({String trackId, CaptionItem cap, int count})> _findCaptionMatches() {
    final rx = _buildCaptionSearchRegex(_capFindController.text);
    if (rx == null) return const [];
    final results = <({String trackId, CaptionItem cap, int count})>[];

    void scan(String tid, List<CaptionItem> list) {
      for (final cap in list) {
        final cnt = rx.allMatches(cap.text).length;
        if (cnt > 0) {
          results.add((trackId: tid, cap: cap, count: cnt));
        }
      }
    }

    if (_capFindAllTracks && _extraCaptionTracks.isNotEmpty) {
      scan('C1', _captions);
      for (final t in _extraCaptionTracks) {
        scan(t.id, t.captions);
      }
    } else {
      scan(_activeCaptionTrackId, _editingCaptions);
    }
    return results;
  }

  /// Jumps playhead & selection to Previous (-1) or Next (+1) matching caption block
  void _jumpCaptionSearchMatch(int delta) {
    final matches = _findCaptionMatches();
    if (matches.isEmpty) {
      _setStatus('No matching captions found for "${_capFindController.text}".');
      return;
    }
    int curIdx = matches.indexWhere((m) => m.cap.id == _selectedCaptionId);
    int nextIdx;
    if (curIdx == -1) {
      nextIdx = delta >= 0 ? 0 : matches.length - 1;
    } else {
      nextIdx = (curIdx + delta) % matches.length;
      if (nextIdx < 0) nextIdx += matches.length;
    }
    final target = matches[nextIdx];
    _selectCaption(target.cap, trackId: target.trackId);
    _seekToSeconds(target.cap.startSec + 0.05);
    setState(() {
      _statusMessage =
          'Match ${nextIdx + 1}/${matches.length} (${target.trackId} • ${target.cap.timecode})';
    });
  }

  String _applyCaptionReplacement(String source, RegExp rx, String replacement) {
    String updated = source.replaceAllMapped(rx, (_) => replacement);
    if (replacement.isEmpty) {
      updated = updated.replaceAll(RegExp(r' {2,}'), ' ').trim();
    }
    return updated;
  }

  /// Replaces matches in the currently selected (or first matching) caption block, then advances to the next match
  void _replaceCurrentCaptionMatch() {
    if (_isAnyBusy) return;
    final query = _capFindController.text;
    final rx = _buildCaptionSearchRegex(query);
    if (rx == null) return;
    final matches = _findCaptionMatches();
    if (matches.isEmpty) {
      _setStatus('No matches found for "$query".');
      return;
    }

    int idx = matches.indexWhere((m) => m.cap.id == _selectedCaptionId);
    if (idx == -1) idx = 0;
    final target = matches[idx];
    final replacement = _capReplaceController.text;

    _pushHistory();
    setState(() {
      target.cap.text =
          _applyCaptionReplacement(target.cap.text, rx, replacement);
      // Keep raw base captions synchronized so live Words/Line switching preserves the edit
      final extra = target.trackId == 'C1'
          ? null
          : _findExtraCaptionTrack(target.trackId);
      final targetCaps = extra?.captions ?? _captions;
      final targetRaw = extra?.rawCaptions ?? _rawCaptions;
      targetRaw
        ..clear()
        ..addAll(_buildRawBaseCaptions(targetCaps));
      _captionListRev++;
      _statusMessage =
          'Replaced ${target.count} match(es) in ${target.trackId} block (Ctrl+Z to Undo)';
      _showStatusCard = true;
    });

    final srtOut = target.trackId == 'C1'
        ? _activeSrtPath
        : _findExtraCaptionTrack(target.trackId)?.srtPath;
    if (srtOut != null) {
      final list = target.trackId == 'C1'
          ? _captions
          : (_findExtraCaptionTrack(target.trackId)?.captions ?? _captions);
      AiToolsService.saveCaptionsToSrt(srtOut, list).catchError((_) {});
    }

    // Automatically jump to the next remaining match if any exist
    final remaining = _findCaptionMatches();
    if (remaining.isNotEmpty) {
      final nextTarget = remaining[idx.clamp(0, remaining.length - 1)];
      _selectCaption(nextTarget.cap, trackId: nextTarget.trackId);
      _seekToSeconds(nextTarget.cap.startSec + 0.05);
    }
  }

  /// 1-Click Bulk Replace All across active caption track (or ALL C1/C2/C3 tracks!)
  void _replaceAllCaptionMatches() {
    if (_isAnyBusy) return;
    final query = _capFindController.text;
    final rx = _buildCaptionSearchRegex(query);
    if (rx == null) {
      _setStatus('Enter a word or phrase to Find first.');
      return;
    }

    final replacement = _capReplaceController.text;
    final tracksToProcess = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capFindAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToProcess.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToProcess.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToProcess.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    int totalReplacements = 0;
    int affectedBlocks = 0;
    final touchedTracks = <String>{};

    // Dry-check before pushing Undo history
    for (final tr in tracksToProcess) {
      for (final cap in tr.caps) {
        final cnt = rx.allMatches(cap.text).length;
        if (cnt > 0) {
          totalReplacements += cnt;
          affectedBlocks++;
          touchedTracks.add(tr.id);
        }
      }
    }

    if (totalReplacements == 0) {
      _setStatus('No occurrences of "$query" found.');
      return;
    }

    _pushHistory();
    setState(() {
      for (final tr in tracksToProcess) {
        if (!touchedTracks.contains(tr.id)) continue;
        for (final cap in tr.caps) {
          if (rx.hasMatch(cap.text)) {
            cap.text = _applyCaptionReplacement(cap.text, rx, replacement);
          }
        }
        // Also replace in raw base captions so Words/Line switching stays 100% synced
        if (tr.raw.isNotEmpty) {
          for (final rc in tr.raw) {
            if (rx.hasMatch(rc.text)) {
              rc.text = _applyCaptionReplacement(rc.text, rx, replacement);
            }
          }
        } else {
          tr.raw.addAll(_buildRawBaseCaptions(tr.caps));
        }
      }
      _captionListRev++;
      final scopeLabel = touchedTracks.join('+');
      final actionDesc = replacement.isEmpty
          ? 'Removed "$query"'
          : 'Replaced "$query" -> "$replacement"';
      _statusMessage =
          '$actionDesc: $totalReplacements fix(es) across $affectedBlocks block(s) in $scopeLabel (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in tracksToProcess) {
      if (touchedTracks.contains(tr.id) && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }


  /// Shifts all captions in the active track (or C1+C2+C3 together) by [deltaSec] seconds.
  /// Keeps durations valid, syncs raw base captions, supports Ctrl+Z Undo & auto-saves SRT.
  void _shiftCaptionTimings(double deltaSec, {String? customReason}) {
    if (_isAnyBusy) return;
    if (deltaSec.abs() < 0.001) {
      _setStatus('Offset is 0.00s — no timing change needed.');
      return;
    }

    final tracksToShift = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capShiftAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToShift.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToShift.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToShift.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    int totalBlocks = 0;
    final touchedTracks = <String>[];
    for (final tr in tracksToShift) {
      if (tr.caps.isNotEmpty) {
        totalBlocks += tr.caps.length;
        touchedTracks.add(tr.id);
      }
    }
    if (totalBlocks == 0) {
      _setStatus('No captions available to shift.');
      return;
    }

    void shiftList(List<CaptionItem> list) {
      for (final cap in list) {
        final origDur = (cap.endSec - cap.startSec).clamp(0.10, 99999.0);
        final rawStart = cap.startSec + deltaSec;
        final rawEnd = cap.endSec + deltaSec;
        if (rawStart < 0.0) {
          cap.startSec = 0.0;
          cap.endSec = rawEnd > 0.12 ? rawEnd : math.min(origDur, 0.25);
        } else {
          cap.startSec = rawStart;
          cap.endSec = rawEnd > rawStart + 0.08 ? rawEnd : (rawStart + origDur);
        }
      }
    }

    _pushHistory();
    setState(() {
      for (final tr in tracksToShift) {
        if (tr.caps.isEmpty) continue;
        shiftList(tr.caps);
        if (tr.raw.isNotEmpty) {
          shiftList(tr.raw);
        }
      }
      _captionListRev++;
      final signStr = deltaSec >= 0 ? '+' : '';
      final deltaStr = '$signStr${deltaSec.toStringAsFixed(2)}s';
      final scopeStr = touchedTracks.join('+');
      _statusMessage = customReason != null
          ? '$customReason ($deltaStr on $scopeStr • $totalBlocks blocks • Ctrl+Z Undo)'
          : 'Shifted $scopeStr by $deltaStr ($totalBlocks blocks • Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in tracksToShift) {
      if (tr.caps.isNotEmpty && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }

  void _applyCustomCaptionShift({double? multiplier}) {
    final cleaned = _capShiftController.text
        .trim()
        .replaceAll('s', '')
        .replaceAll('S', '')
        .replaceAll(',', '.')
        .trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null) {
      _setStatus('Enter a valid number of seconds (e.g. -0.35 or +0.50).');
      return;
    }
    final delta = multiplier != null ? (parsed.abs() * multiplier) : parsed;
    _shiftCaptionTimings(delta);
  }

  /// Aligns the selected caption (or first caption) to start at the current Playhead position
  void _snapCaptionTrackToPlayhead() {
    if (_isAnyBusy) return;
    final caps = _editingCaptions;
    if (caps.isEmpty) return;
    CaptionItem anchor = caps.first;
    if (_selectedCaptionId != null) {
      for (final c in caps) {
        if (c.id == _selectedCaptionId) {
          anchor = c;
          break;
        }
      }
    }
    final delta = _currentSec - anchor.startSec;
    _shiftCaptionTimings(
      delta,
      customReason: 'Snapped to playhead ${_currentSec.toStringAsFixed(2)}s',
    );
  }


  /// Finds the target caption block in the active track:
  /// Priority: explicit [cap] -> caption at current Playhead -> currently selected caption -> first caption
  CaptionItem? _resolveCaptionForSplitOrMerge({CaptionItem? explicitCap}) {
    if (explicitCap != null) return explicitCap;
    final caps = _editingCaptions;
    if (caps.isEmpty) return null;
    final t = _currentSec;
    for (final c in caps) {
      if (t >= c.startSec && t <= c.endSec) return c;
    }
    if (_selectedCaptionId != null) {
      for (final c in caps) {
        if (c.id == _selectedCaptionId) return c;
      }
    }
    return caps.first;
  }

  /// 1-Click Split Caption Block at Playhead (or midpoint if playhead is outside the block).
  /// Proportionally splits words (Urdu/Arabic/English safe), preserves Ctrl+Z Undo & auto-saves SRT.
  void _splitCaptionAtPlayhead({CaptionItem? targetCap}) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final caps = extra?.captions ?? _captions;
    final rawCaps = extra?.rawCaptions ?? _rawCaptions;
    if (caps.isEmpty) {
      _setStatus('No captions on $tid to split.');
      return;
    }

    final cap = _resolveCaptionForSplitOrMerge(explicitCap: targetCap);
    if (cap == null) return;
    final idx = caps.indexWhere((c) => c.id == cap.id);
    if (idx == -1) return;

    final dur = cap.endSec - cap.startSec;
    if (dur < 0.24) {
      _setStatus('Caption block is too short (${dur.toStringAsFixed(2)}s) to split.');
      return;
    }

    // Use exact Playhead position if it lies inside this caption; otherwise split cleanly at midpoint
    final playheadInside =
        _currentSec >= (cap.startSec + 0.10) && _currentSec <= (cap.endSec - 0.10);
    final splitSec = playheadInside
        ? _currentSec
        : (cap.startSec + (dur / 2.0));
    final ratio = ((splitSec - cap.startSec) / dur).clamp(0.15, 0.85);

    final words = cap.text
        .replaceAll('\n', ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    String leftText;
    String rightText;
    if (words.length >= 2) {
      // Character-weighted proportional split matching the exact time ratio
      final weights = [for (final w in words) (w.length + 1).toDouble()];
      final totalW = weights.fold<double>(0.0, (a, b) => a + b);
      final targetW = totalW * ratio;
      double acc = 0.0;
      int splitWordIdx = 1;
      double bestDiff = double.infinity;
      for (int i = 1; i < words.length; i++) {
        acc += weights[i - 1];
        final diff = (acc - targetW).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          splitWordIdx = i;
        }
      }
      leftText = words.sublist(0, splitWordIdx).join(' ');
      rightText = words.sublist(splitWordIdx).join(' ');
    } else {
      leftText = cap.text.trim();
      rightText = cap.text.trim();
    }

    final origEnd = cap.endSec;
    final newSecond = CaptionItem(
      id: 'cap_${tid}_sp_${DateTime.now().microsecondsSinceEpoch}',
      startSec: splitSec,
      endSec: origEnd,
      text: rightText,
    );

    _pushHistory();
    setState(() {
      cap.endSec = splitSec;
      cap.text = leftText;
      caps.insert(idx + 1, newSecond);
      rawCaps
        ..clear()
        ..addAll(_buildRawBaseCaptions(caps));
      _selectedCaptionId = newSecond.id;
      _captionListRev++;
      final whereLabel = playheadInside
          ? 'at Playhead ${splitSec.toStringAsFixed(2)}s'
          : 'at Midpoint ${splitSec.toStringAsFixed(2)}s';
      _statusMessage =
          'Split $tid #${idx + 1} $whereLabel -> 2 blocks (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, caps).catchError((_) {});
    }
  }

  /// 1-Click Merge Caption Block with the immediately following block (#i + #i+1 -> 1 block).
  /// Preserves full timing span, combines text cleanly, supports Ctrl+Z Undo & auto-saves SRT.
  void _mergeCaptionWithNext({CaptionItem? targetCap}) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final caps = extra?.captions ?? _captions;
    final rawCaps = extra?.rawCaptions ?? _rawCaptions;
    if (caps.length < 2) {
      _setStatus('Need at least 2 caption blocks on $tid to merge.');
      return;
    }

    final cap = _resolveCaptionForSplitOrMerge(explicitCap: targetCap);
    if (cap == null) return;
    int idx = caps.indexWhere((c) => c.id == cap.id);
    if (idx == -1) return;

    // If the user selected the very last block, automatically merge it with the previous block!
    if (idx >= caps.length - 1) {
      idx = caps.length - 2;
    }
    final first = caps[idx];
    final second = caps[idx + 1];

    final t1 = first.text.trim();
    final t2 = second.text.trim();
    final mergedText = (t1.isNotEmpty && t2.isNotEmpty)
        ? '$t1 $t2'
        : (t1.isNotEmpty ? t1 : t2);

    _pushHistory();
    setState(() {
      first.startSec = math.min(first.startSec, second.startSec);
      first.endSec = math.max(first.endSec, second.endSec);
      first.text = mergedText;
      caps.removeAt(idx + 1);
      rawCaps
        ..clear()
        ..addAll(_buildRawBaseCaptions(caps));
      _selectedCaptionId = first.id;
      _captionListRev++;
      _statusMessage =
          'Merged $tid #${idx + 1} + #${idx + 2} into 1 block (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, caps).catchError((_) {});
    }
  }


  /// Scans a caption list for Overlaps, Tiny Micro-Gaps (<= 0.30s), Empty/Short/Unsorted blocks
  ({int overlaps, int tinyGaps, int badBlocks, int total})
      _analyzeCaptionTrackIssues(List<CaptionItem> list) {
    if (list.isEmpty) {
      return (overlaps: 0, tinyGaps: 0, badBlocks: 0, total: 0);
    }
    int overlaps = 0;
    int tinyGaps = 0;
    int badBlocks = 0;
    const double tinyGapMaxSec = 0.30;

    for (int i = 0; i < list.length; i++) {
      final c = list[i];
      if (c.text.trim().isEmpty || c.startSec < 0.0 || (c.endSec - c.startSec) < 0.20) {
        badBlocks++;
      }
      if (i + 1 < list.length) {
        final next = list[i + 1];
        if (next.startSec < c.startSec - 0.005) {
          badBlocks++;
        }
        final gap = next.startSec - c.endSec;
        if (gap < -0.005) {
          overlaps++;
        } else if (gap > 0.005 && gap <= tinyGapMaxSec) {
          tinyGaps++;
        }
      }
    }
    return (
      overlaps: overlaps,
      tinyGaps: tinyGaps,
      badBlocks: badBlocks,
      total: overlaps + tinyGaps + badBlocks,
    );
  }

  /// Aggregates live issue counts across active track or all C1/C2/C3 tracks
  ({int overlaps, int tinyGaps, int badBlocks, int total})
      _analyzeActiveCleanupScope() {
    if (_capCleanupAllTracks && _extraCaptionTracks.isNotEmpty) {
      int ov = 0, gp = 0, bd = 0;
      final c1 = _analyzeCaptionTrackIssues(_captions);
      ov += c1.overlaps;
      gp += c1.tinyGaps;
      bd += c1.badBlocks;
      for (final t in _extraCaptionTracks) {
        final st = _analyzeCaptionTrackIssues(t.captions);
        ov += st.overlaps;
        gp += st.tinyGaps;
        bd += st.badBlocks;
      }
      return (overlaps: ov, tinyGaps: gp, badBlocks: bd, total: ov + gp + bd);
    }
    return _analyzeCaptionTrackIssues(_editingCaptions);
  }

  /// 1-Click Auto-Cleanup: Removes empty blocks, sorts chronologically, fixes ultra-short
  /// durations, eliminates all overlaps, and closes tiny flicker gaps (<= 0.30s) cleanly!
  void _autoCleanupCaptionOverlapsAndGaps() {
    if (_isAnyBusy) return;

    final tracksToClean = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capCleanupAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToClean.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToClean.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToClean.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    final nonEmptyTracks =
        tracksToClean.where((t) => t.caps.isNotEmpty).toList();
    if (nonEmptyTracks.isEmpty) {
      _setStatus('No captions available to clean up.');
      return;
    }

    const double minDurSec = 0.25;
    const double tinyGapMaxSec = 0.30;

    int totalOverlapsFixed = 0;
    int totalGapsClosed = 0;
    int totalEmptyRemoved = 0;
    int totalDurationFixed = 0;
    int totalReordered = 0;
    final touchedTracks = <String>[];

    // Pre-compute cleaned copies so we only push Undo history if something actually changed
    final cleanedResults = <String, List<CaptionItem>>{};

    for (final tr in nonEmptyTracks) {
      final orig = tr.caps;
      final working = <CaptionItem>[];
      int emptyRemoved = 0;
      int durFixed = 0;
      int reordered = 0;
      int overlapsFixed = 0;
      int gapsClosed = 0;

      // 1. Remove empty blocks & sanitize whitespace / negative starts
      for (final c in orig) {
        final cleanedText = c.text
            .replaceAll('\r\n', '\n')
            .split('\n')
            .map((ln) => ln.trim().replaceAll(RegExp(r' {2,}'), ' '))
            .where((ln) => ln.isNotEmpty)
            .join('\n');
        if (cleanedText.isEmpty) {
          emptyRemoved++;
          continue;
        }
        final copy = c.copy();
        copy.text = cleanedText;
        if (copy.startSec < 0.0) {
          copy.startSec = 0.0;
          durFixed++;
        }
        if (copy.endSec <= copy.startSec + 0.05) {
          copy.endSec = copy.startSec + minDurSec;
          durFixed++;
        }
        working.add(copy);
      }

      // 2. Check chronological order & sort
      for (int i = 0; i + 1 < working.length; i++) {
        if (working[i + 1].startSec < working[i].startSec - 0.005) {
          reordered++;
        }
      }
      working.sort((a, b) {
        final cmp = a.startSec.compareTo(b.startSec);
        return cmp != 0 ? cmp : a.endSec.compareTo(b.endSec);
      });

      // 3. Fix overlaps, ultra-short durations & tiny micro-gaps (<= 0.30s)
      for (int i = 0; i < working.length; i++) {
        final cur = working[i];
        if (i + 1 < working.length) {
          final next = working[i + 1];
          final gap = next.startSec - cur.endSec;

          if (gap < -0.005) {
            // Overlap detected!
            overlapsFixed++;
            if (next.startSec - cur.startSec >= minDurSec) {
              // Trim current end exactly to next start (zero overlap, exact cut)
              cur.endSec = next.startSec;
            } else {
              // Both captions start nearly simultaneously: split their combined span cleanly
              final combinedEnd =
                  math.max(cur.endSec, next.endSec);
              final span = combinedEnd - cur.startSec;
              if (span >= minDurSec * 2) {
                final mid = cur.startSec + (span / 2.0);
                cur.endSec = mid;
                next.startSec = mid;
              } else {
                cur.endSec = cur.startSec + minDurSec;
                next.startSec = cur.endSec;
                if (next.endSec < next.startSec + minDurSec) {
                  next.endSec = next.startSec + minDurSec;
                }
              }
            }
          } else if (gap > 0.005 && gap <= tinyGapMaxSec) {
            // Tiny micro-gap (flicker/blink between captions) -> snap smoothly!
            cur.endSec = next.startSec;
            gapsClosed++;
          }

          // Ensure current duration isn't ultra-short (< 0.20s) if room exists before next
          if ((cur.endSec - cur.startSec) < 0.20) {
            final roomEnd = math.min(cur.startSec + minDurSec, next.startSec);
            if (roomEnd > cur.endSec + 0.005) {
              cur.endSec = roomEnd;
              durFixed++;
            }
          }
        } else {
          // Very last block: ensure minimum readable duration
          if ((cur.endSec - cur.startSec) < 0.20) {
            cur.endSec = cur.startSec + minDurSec;
            durFixed++;
          }
        }
      }

      final trackFixes =
          overlapsFixed + gapsClosed + emptyRemoved + durFixed + reordered;
      if (trackFixes > 0) {
        cleanedResults[tr.id] = working;
        touchedTracks.add(tr.id);
        totalOverlapsFixed += overlapsFixed;
        totalGapsClosed += gapsClosed;
        totalEmptyRemoved += emptyRemoved;
        totalDurationFixed += durFixed;
        totalReordered += reordered;
      }
    }

    if (cleanedResults.isEmpty) {
      final scopeName = nonEmptyTracks.map((t) => t.id).join('+');
      _setStatus(
          '$scopeName track is already clean — 0 overlaps, 0 tiny gaps!');
      return;
    }

    _pushHistory();
    setState(() {
      for (final tr in nonEmptyTracks) {
        final updated = cleanedResults[tr.id];
        if (updated == null) continue;
        tr.caps
          ..clear()
          ..addAll(updated);
        tr.raw
          ..clear()
          ..addAll(_buildRawBaseCaptions(updated));
      }
      if (_selectedCaptionId != null && _selectedCaption == null) {
        final curList = _editingCaptions;
        _selectedCaptionId = curList.isNotEmpty ? curList.first.id : null;
      }
      _captionListRev++;

      final details = <String>[
        if (totalOverlapsFixed > 0) '$totalOverlapsFixed overlap(s) fixed',
        if (totalGapsClosed > 0) '$totalGapsClosed tiny gap(s) closed',
        if (totalEmptyRemoved > 0) '$totalEmptyRemoved empty removed',
        if (totalDurationFixed > 0) '$totalDurationFixed timing(s) fixed',
        if (totalReordered > 0) '$totalReordered reordered',
      ];
      _statusMessage =
          'Auto-Cleanup (${touchedTracks.join("+")}): ${details.join(", ")} (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in nonEmptyTracks) {
      if (cleanedResults.containsKey(tr.id) && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }

  Widget _buildCaptionFindReplacePanel({
    required String activeTrackId,
    required CaptionTrackStyle editStyle,
    required Color trackAccent,
    required int totalBlocks,
  }) {
    final hasQuery = _capFindController.text.isNotEmpty;
    final List<({String trackId, CaptionItem cap, int count})> matches =
        hasQuery ? _findCaptionMatches() : const [];
    final totalOccurrences = matches.fold<int>(0, (s, m) => s + m.count);
    final dir = editStyle.isRtl ? TextDirection.rtl : TextDirection.ltr;

    Widget optChip({
      required String label,
      required String tooltip,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: _isAnyBusy ? null : onTap,
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: active
                  ? trackAccent.withAlpha(36)
                  : StudioTheme.current.bgInput,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? trackAccent : StudioTheme.current.border,
                width: active ? 1.15 : 0.85,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 8.8,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? Colors.white : Colors.white60,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InkWell(
              onTap: () => setState(() {
                _showCaptionFindReplace = !_showCaptionFindReplace;
                if (_showCaptionFindReplace) _showCaptionTimingShift = false;
              }),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                decoration: BoxDecoration(
                  color: _showCaptionFindReplace
                      ? trackAccent.withAlpha(34)
                      : StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _showCaptionFindReplace
                        ? trackAccent
                        : StudioTheme.current.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.find_replace_rounded,
                      size: 11.5,
                      color: _showCaptionFindReplace
                          ? trackAccent
                          : Colors.white70,
                    ),
                    const SizedBox(width: 3.5),
                    Text(
                      'Find',
                      style: TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.bold,
                        color: _showCaptionFindReplace
                            ? Colors.white
                            : Colors.white70,
                      ),
                    ),
                    Icon(
                      _showCaptionFindReplace
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 12.5,
                      color: Colors.white54,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 5),
            Tooltip(
              message:
                  '1-Click Global Timing Shift (+0.1s / -0.1s / Custom Offset / Snap to Playhead)',
              child: InkWell(
                onTap: () => setState(() {
                  _showCaptionTimingShift = !_showCaptionTimingShift;
                  if (_showCaptionTimingShift) _showCaptionFindReplace = false;
                }),
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                  decoration: BoxDecoration(
                    color: _showCaptionTimingShift
                        ? const Color(0xFF06B6D4).withAlpha(36)
                        : StudioTheme.current.bgInput,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: _showCaptionTimingShift
                          ? const Color(0xFF06B6D4)
                          : StudioTheme.current.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 11.5,
                        color: _showCaptionTimingShift
                            ? const Color(0xFF22D3EE)
                            : Colors.white70,
                      ),
                      const SizedBox(width: 3.5),
                      Text(
                        'Sync / Shift',
                        style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.bold,
                          color: _showCaptionTimingShift
                              ? Colors.white
                              : Colors.white70,
                        ),
                      ),
                      Icon(
                        _showCaptionTimingShift
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 12.5,
                        color: Colors.white54,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            if (hasQuery)
              Container(
                margin: const EdgeInsets.only(right: 5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                decoration: BoxDecoration(
                  color: matches.isNotEmpty
                      ? const Color(0xFF22C55E).withAlpha(34)
                      : Colors.redAccent.withAlpha(30),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  matches.isNotEmpty
                      ? '$totalOccurrences in ${matches.length}'
                      : '0 matches',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    color: matches.isNotEmpty
                        ? const Color(0xFF4ADE80)
                        : Colors.redAccent,
                  ),
                ),
              ),
            Text(
              '$totalBlocks blocks',
              style: const TextStyle(
                fontSize: 9,
                fontFamily: 'Consolas',
                color: Colors.white38,
              ),
            ),
          ],
        ),
        if (_showCaptionFindReplace) ...[
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1120),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: trackAccent.withAlpha(90)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // FIND INPUT + PREV/NEXT JUMP BUTTONS
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _capFindController,
                        enabled: !_isAnyBusy,
                        textDirection: dir,
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: editStyle.isRtl
                              ? 'غلط لفظ تلاش کریں...'
                              : 'Find word or name...',
                          hintStyle: const TextStyle(
                              fontSize: 10, color: Colors.white38),
                          prefixIcon: const Icon(Icons.search_rounded,
                              size: 14, color: Colors.white54),
                          prefixIconConstraints:
                              const BoxConstraints(minWidth: 26, minHeight: 26),
                          suffixIcon: hasQuery
                              ? InkWell(
                                  onTap: () {
                                    _capFindController.clear();
                                    setState(() =>
                                        _capFindFilterOnlyMatches = false);
                                  },
                                  child: const Icon(Icons.close_rounded,
                                      size: 13.5, color: Colors.white54),
                                )
                              : null,
                          suffixIconConstraints:
                              const BoxConstraints(minWidth: 24, minHeight: 24),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 6),
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _jumpCaptionSearchMatch(1),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Previous Match',
                      child: InkWell(
                        onTap: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : () => _jumpCaptionSearchMatch(-1),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 24,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: Icon(Icons.keyboard_arrow_up_rounded,
                              size: 16,
                              color: matches.isNotEmpty
                                  ? Colors.white
                                  : Colors.white24),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Tooltip(
                      message: 'Next Match',
                      child: InkWell(
                        onTap: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : () => _jumpCaptionSearchMatch(1),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 24,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: Icon(Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: matches.isNotEmpty
                                  ? Colors.white
                                  : Colors.white24),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                // REPLACE INPUT
                TextField(
                  controller: _capReplaceController,
                  enabled: !_isAnyBusy,
                  textDirection: dir,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: editStyle.isRtl
                        ? 'درست لفظ لکھیں (خالی = ڈیلیٹ)...'
                        : 'Replace with (empty = remove)...',
                    hintStyle:
                        const TextStyle(fontSize: 10, color: Colors.white38),
                    prefixIcon: const Icon(Icons.edit_rounded,
                        size: 13.5, color: Colors.white54),
                    prefixIconConstraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                    suffixIcon: _capReplaceController.text.isNotEmpty
                        ? InkWell(
                            onTap: () {
                              _capReplaceController.clear();
                              setState(() {});
                            },
                            child: const Icon(Icons.close_rounded,
                                size: 13.5, color: Colors.white54),
                          )
                        : null,
                    suffixIconConstraints:
                        const BoxConstraints(minWidth: 24, minHeight: 24),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _replaceAllCaptionMatches(),
                ),
                const SizedBox(height: 6),
                // OPTIONS CHIPS
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    optChip(
                      label: 'Aa',
                      tooltip: 'Case Sensitive (Exact Upper/Lowercase)',
                      active: _capFindCaseSensitive,
                      onTap: () => setState(() =>
                          _capFindCaseSensitive = !_capFindCaseSensitive),
                    ),
                    optChip(
                      label: 'Whole Word',
                      tooltip:
                          'Match complete words only (Urdu & English safe)',
                      active: _capFindWholeWord,
                      onTap: () => setState(
                          () => _capFindWholeWord = !_capFindWholeWord),
                    ),
                    optChip(
                      label: 'Filter List',
                      tooltip: 'Show only matching caption blocks in list below',
                      active: _capFindFilterOnlyMatches,
                      onTap: () => setState(() => _capFindFilterOnlyMatches =
                          !_capFindFilterOnlyMatches),
                    ),
                    if (_extraCaptionTracks.isNotEmpty)
                      optChip(
                        label: 'All Tracks',
                        tooltip:
                            'Search & Replace across C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")} together',
                        active: _capFindAllTracks,
                        onTap: () => setState(
                            () => _capFindAllTracks = !_capFindAllTracks),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // ACTION BUTTONS: REPLACE ONE + REPLACE ALL (1-CLICK)
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: (_isAnyBusy || matches.isEmpty)
                          ? null
                          : _replaceCurrentCaptionMatch,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        minimumSize: const Size(0, 26),
                      ),
                      child:
                          const Text('Replace', style: TextStyle(fontSize: 10)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : _replaceAllCaptionMatches,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: trackAccent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.done_all_rounded, size: 13),
                        label: Text(
                          matches.isEmpty
                              ? 'Replace All'
                              : 'Replace All ($totalOccurrences)',
                          style: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (_showCaptionTimingShift) ...[
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1120),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                  color: const Color(0xFF06B6D4).withAlpha(110)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.sync_alt_rounded,
                        size: 12, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _capShiftAllTracks && _extraCaptionTracks.isNotEmpty
                            ? 'Global Shift (All Tracks)'
                            : 'Global Shift ($activeTrackId)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (_extraCaptionTracks.isNotEmpty)
                      optChip(
                        label: 'All Tracks',
                        tooltip:
                            'Shift C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")} together in sync',
                        active: _capShiftAllTracks,
                        onTap: () => setState(
                            () => _capShiftAllTracks = !_capShiftAllTracks),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // 1-Click Quick Nudge Row: -1s | -0.5s | -0.1s | +0.1s | +0.5s | +1s
                Row(
                  children: [
                    for (final step in const [
                      (label: '-1s', delta: -1.0, neg: true),
                      (label: '-0.5s', delta: -0.5, neg: true),
                      (label: '-0.1s', delta: -0.1, neg: true),
                      (label: '+0.1s', delta: 0.1, neg: false),
                      (label: '+0.5s', delta: 0.5, neg: false),
                      (label: '+1s', delta: 1.0, neg: false),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _shiftCaptionTimings(step.delta),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: step.neg
                                    ? const Color(0xFFF97316).withAlpha(28)
                                    : const Color(0xFF06B6D4).withAlpha(32),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: step.neg
                                      ? const Color(0xFFF97316).withAlpha(115)
                                      : const Color(0xFF06B6D4).withAlpha(120),
                                  width: 0.9,
                                ),
                              ),
                              child: Text(
                                step.label,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Consolas',
                                  color: step.neg
                                      ? const Color(0xFFFDBA74)
                                      : const Color(0xFF67E8F9),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // Custom Offset Input + Apply Button
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _capShiftController,
                        enabled: !_isAnyBusy,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                          decimal: true,
                        ),
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'Consolas',
                          color: Colors.white,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Offset sec (e.g. -0.35 or +1.2)',
                          hintStyle:
                              TextStyle(fontSize: 9.5, color: Colors.white38),
                          prefixIcon: Icon(Icons.tune_rounded,
                              size: 13.5, color: Colors.white54),
                          prefixIconConstraints:
                              BoxConstraints(minWidth: 26, minHeight: 26),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        ),
                        onSubmitted: (_) => _applyCustomCaptionShift(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Shift Earlier by Custom Amount (-)',
                      child: OutlinedButton(
                        onPressed: _isAnyBusy
                            ? null
                            : () => _applyCustomCaptionShift(multiplier: -1.0),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFDBA74),
                          side: BorderSide(
                              color: const Color(0xFFF97316).withAlpha(120)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text('-',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Tooltip(
                      message: 'Shift Later by Custom Amount (+)',
                      child: OutlinedButton(
                        onPressed: _isAnyBusy
                            ? null
                            : () => _applyCustomCaptionShift(multiplier: 1.0),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF67E8F9),
                          side: BorderSide(
                              color: const Color(0xFF06B6D4).withAlpha(125)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text('+',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    ElevatedButton(
                      onPressed:
                          _isAnyBusy ? null : () => _applyCustomCaptionShift(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        minimumSize: const Size(0, 28),
                      ),
                      child: const Text('Apply',
                          style: TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                // 1-Click Snap Selected/First Caption to Current Playhead!
                OutlinedButton.icon(
                  onPressed: _isAnyBusy ? null : _snapCaptionTrackToPlayhead,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFACC15),
                    side: BorderSide(
                        color: const Color(0xFFFACC15).withAlpha(115)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    minimumSize: const Size(0, 26),
                  ),
                  icon: const Icon(Icons.my_location_rounded, size: 12.5),
                  label: Text(
                    'Snap ${_selectedCaption != null ? "Selected" : "#1"} Start -> Playhead (${_currentSec.toStringAsFixed(2)}s)',
                    style: const TextStyle(
                        fontSize: 9.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }


  Widget _buildViralCaptionPresetsGrid(String activeTrackId) {
    final activePreset = _activeCaptionPresetByTrack[activeTrackId];
    const presets = <({
      String id,
      String title,
      String sample,
      String sampleAccent,
      Color textCol,
      Color accentCol,
      Color? boxCol,
      bool glow,
      bool isDual,
      bool isRtl,
    })>[
      (
        id: 'hormozi',
        title: 'Hormozi',
        sample: 'MAKE IT ',
        sampleAccent: 'VIRAL',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF22C55E),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'capcut_neon',
        title: 'CapCut Neon',
        sample: 'GLOW ',
        sampleAccent: 'NEON',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF06B6D4),
        boxCol: null,
        glow: true,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'urdu_nastaleeq',
        title: 'Urdu Box',
        sample: 'خوبصورت ',
        sampleAccent: 'اردو',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFFFACC15),
        boxCol: Color(0xCC000000),
        glow: false,
        isDual: false,
        isRtl: true,
      ),
      (
        id: 'cinematic_dual',
        title: 'Cinematic Dual',
        sample: 'English Line',
        sampleAccent: 'اردو ترجمہ',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFFFDE047),
        boxCol: Color(0x99000000),
        glow: false,
        isDual: true,
        isRtl: false,
      ),
      (
        id: 'mrbeast_pop',
        title: 'MrBeast Pop',
        sample: 'EPIC ',
        sampleAccent: 'WIN!',
        textCol: Color(0xFFFACC15),
        accentCol: Color(0xFFEF4444),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'podcast_pill',
        title: 'Highlight Pill',
        sample: 'PODCAST ',
        sampleAccent: 'PILL',
        textCol: Color(0xFF0B1120),
        accentCol: Color(0xFF0B1120),
        boxCol: Color(0xFFFACC15),
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'glitch_tech',
        title: 'Glitch Tech',
        sample: 'CYBER ',
        sampleAccent: 'AI',
        textCol: Color(0xFFE0F2FE),
        accentCol: Color(0xFFEC4899),
        boxCol: Color(0xB3090E1A),
        glow: true,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'minimal_clean',
        title: 'Minimal Clean',
        sample: 'Clean ',
        sampleAccent: 'Slide',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF38BDF8),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_fix_high_rounded,
                size: 12, color: Color(0xFFFACC15)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'Style Presets ($activeTrackId)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.white70,
                ),
              ),
            ),
            Tooltip(
              message:
                  'Save current $activeTrackId caption font, colors, box & position as a reusable 1-Click Custom Preset',
              child: InkWell(
                onTap: _isAnyBusy ? null : _showSaveCustomCaptionPresetDialog,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(32),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                        color: const Color(0xFF06B6D4).withAlpha(140)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bookmark_add_rounded,
                          size: 10.5, color: Color(0xFF22D3EE)),
                      SizedBox(width: 3),
                      Text(
                        '+ Save Style',
                        style: TextStyle(
                          fontSize: 8.8,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF22D3EE),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: presets.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: 2.75,
          ),
          itemBuilder: (ctx, i) {
            final pr = presets[i];
            final isSel = activePreset == pr.id;
            return InkWell(
              onTap: _isAnyBusy ? null : () => _applyViralCaptionPreset(pr.id),
              borderRadius: BorderRadius.circular(7),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: isSel
                      ? pr.accentCol.withAlpha(32)
                      : StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: isSel ? pr.accentCol : StudioTheme.current.border,
                    width: isSel ? 1.4 : 0.9,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: pr.boxCol != null
                            ? const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1)
                            : EdgeInsets.zero,
                        decoration: pr.boxCol != null
                            ? BoxDecoration(
                                color: pr.boxCol,
                                borderRadius: BorderRadius.circular(
                                    pr.id == 'podcast_pill' ? 10 : 4),
                              )
                            : null,
                        child: pr.isDual
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    pr.sampleAccent,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.bold,
                                      color: pr.accentCol,
                                      height: 1.05,
                                    ),
                                  ),
                                  Text(
                                    pr.sample,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w600,
                                      color: pr.textCol,
                                      height: 1.05,
                                    ),
                                  ),
                                ],
                              )
                            : RichText(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: pr.isRtl
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                text: TextSpan(
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: pr.textCol,
                                    shadows: pr.glow
                                        ? [
                                            Shadow(
                                              color: pr.accentCol,
                                              blurRadius: 8,
                                            ),
                                          ]
                                        : const [
                                            Shadow(
                                              color: Colors.black,
                                              blurRadius: 2,
                                            ),
                                          ],
                                  ),
                                  children: [
                                    TextSpan(text: pr.sample),
                                    TextSpan(
                                      text: pr.sampleAccent,
                                      style: TextStyle(
                                        color: pr.id == 'mrbeast_pop'
                                            ? Colors.white
                                            : pr.accentCol,
                                        backgroundColor: pr.id == 'mrbeast_pop'
                                            ? pr.accentCol
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isSel) ...[
                          Icon(Icons.check_circle_rounded,
                              size: 9.5, color: pr.accentCol),
                          const SizedBox(width: 3),
                        ],
                        Flexible(
                          child: Text(
                            pr.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight:
                                  isSel ? FontWeight.bold : FontWeight.w500,
                              color: isSel ? Colors.white : Colors.white60,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (_customCaptionPresets.isNotEmpty) ...[
          const SizedBox(height: 7),
          Row(
            children: [
              const Icon(Icons.bookmarks_rounded,
                  size: 11.5, color: Color(0xFF22D3EE)),
              const SizedBox(width: 4),
              Text(
                'My Custom Presets (${_customCaptionPresets.length})',
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22D3EE),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final cp in _customCaptionPresets)
                () {
                  final isSel = activePreset == cp.id;
                  final tCol = ColorUtils.parseColor(cp.style.textColorHex,
                      fallback: Colors.white);
                  final hiCol = ColorUtils.parseColor(
                      cp.style.karaokeHighlightColorHex,
                      fallback: const Color(0xFF06B6D4));
                  final hasBox =
                      cp.style.hasBackgroundBox && cp.style.bgOpacity > 0.02;
                  final bCol = ColorUtils.parseColor(cp.style.bgColorHex,
                          fallback: Colors.black)
                      .withOpacity(cp.style.bgOpacity.clamp(0.15, 1.0));
                  return InkWell(
                    onTap: _isAnyBusy
                        ? null
                        : () => _applyCustomCaptionPreset(cp),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(7, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: isSel
                            ? hiCol.withAlpha(32)
                            : StudioTheme.current.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel ? hiCol : StudioTheme.current.border,
                          width: isSel ? 1.3 : 0.9,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: hasBox ? bCol : Colors.transparent,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: hasBox
                                    ? Colors.white24
                                    : Colors.white.withAlpha(30),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              'Aa',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: tCol,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              cp.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Tooltip(
                            message: 'Delete "${cp.name}"',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => _deleteCustomCaptionPreset(cp),
                              borderRadius: BorderRadius.circular(10),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.close_rounded,
                                    size: 11, color: Colors.white54),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ],
      ],
    );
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
        includeEmojis: _autoEmojis,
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
              _pushHistory();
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
    _pushHistory();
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
    if (_autoEmojis) {
      for (final c in rechunked) {
        c.text = AiToolsService.stripEmojisFromLine(c.text);
      }
      AiToolsService.applySmartEmojisToCaptions(
        rechunked,
        density: _autoEmojiDensity,
      );
    }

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
    _loadCustomCaptionPresets();
    _loadCustomColorPresets();
    _syncCaptionFontPreview();
    _syncTextFontPreview();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncHistoryBaseline();
    });
    AiToolsService.loadGeminiSettings();
    _geminiProofread = AiToolsService.enableGeminiProofread;
    _autoEmojis = AiToolsService.enableAutoEmojis;
    _autoEmojiDensity = AiToolsService.autoEmojiDensity;
    _geminiKeyController.text = AiToolsService.geminiApiKey;

    _posSub = _player.stream.position.listen((pos) {
      if (!mounted) return;
      if (_isSwitchingClip) return;
      if (DateTime.now().isBefore(_seekLockUntil)) return;
      if (_virtualPlayTimer != null && _virtualPlayTimer!.isActive) return;
      if (!_isPlaying) return;

      if (_clips.isNotEmpty) {
        final curClip = _currentPlayingClip();
        if (curClip != null) {
          final localSec = pos.inMilliseconds / 1000.0;
          final globalSec =
              (curClip.startSec + (localSec - curClip.trimStartSec))
                  .clamp(curClip.startSec, curClip.endSec)
                  .toDouble();
          setState(() {
            _currentPos = Duration(milliseconds: (globalSec * 1000).round());
          });
          if (globalSec >= curClip.endSec - 0.06) {
            _advancePlaybackAfterClip(curClip);
          }
          return;
        }
      }
      setState(() => _currentPos = pos);
    });
    _durSub = _player.stream.duration.listen((dur) {
      if (mounted && dur.inMilliseconds > 0) setState(() => _totalDur = dur);
    });
    _playSub = _player.stream.playing.listen((playing) {
      if (!mounted) return;
      if (_isSwitchingClip) return;
      if (!playing &&
          _virtualPlayTimer != null &&
          _virtualPlayTimer!.isActive) {
        return;
      }
      setState(() => _isPlaying = playing);
    });
    _compSub = _player.stream.completed.listen((completed) {
      if (!mounted || !completed || !_isPlaying || _isSwitchingClip) return;
      if (_clips.isNotEmpty) {
        final curClip = _currentPlayingClip();
        if (curClip != null) {
          _advancePlaybackAfterClip(curClip);
        }
      }
    });
  }

  @override
  void dispose() {
    AiToolsService.cancelActiveTask();
    HyperFramesService.cancelActiveTask();
    _historyCoalesceTimer?.cancel();
    _spinCtrl.dispose();
    _virtualPlayTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();
    _compSub?.cancel();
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
    _capFindController.dispose();
    _capReplaceController.dispose();
    _capShiftController.dispose();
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

    _flushPendingHistory();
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
    _syncHistoryBaseline();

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
          if (_markers.isNotEmpty)
            Tooltip(
              message:
                  '1-Click YouTube Chapters Preview, Copy & Export .TXT (${_markers.length} markers)',
              child: InkWell(
                onTap: _isAnyBusy ? null : _showYouTubeChaptersDialog,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  margin: const EdgeInsets.only(left: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withAlpha(32),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: const Color(0xFFEF4444).withAlpha(125)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bookmarks_rounded,
                          size: 11, color: Color(0xFFFCA5A5)),
                      const SizedBox(width: 3),
                      Text(
                        'YT Chapters (${_markers.length})',
                        style: const TextStyle(
                          fontSize: 8.8,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFECACA),
                        ),
                      ),
                    ],
                  ),
                ),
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
    _flushPendingHistory();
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
      _hasPendingHistoryChange = false;
      _historyCoalesceTimer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncHistoryBaseline();
      });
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
      rawCaptions: _rawCaptions.map((c) => c.copy()).toList(),
      captionStyle: _captionStyle.copy(),
      extraCaptionTracks: _extraCaptionTracks.map((t) => t.copy()).toList(),
      activeCaptionTrackId: _activeCaptionTrackId,
      markers: _markers.map((m) => m.copy()).toList(),
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      selectedColorPreset: _selectedColorPreset,
      aspectRatioMode: _aspectRatioMode,
      aspectFitMode: _aspectFitMode,
      autoDucking: _autoDucking,
      maxWordsPerCaption: _maxWordsPerCaption,
    );
  }

  void _syncHistoryBaseline() {
    _historyCoalesceTimer?.cancel();
    final snap = _captureSnapshot();
    _committedBaseline = snap;
    _committedSig = snap.signatureJson();
    _hasPendingHistoryChange = false;
  }

  /// Records ANY small or continuous edit (slider drag, opacity, position, font, color,
  /// toggle, text typing, canvas drag, timeline trim) cleanly into Undo/Redo with smart
  /// 350ms coalescing so 1 drag = 1 crisp Undo step!
  void _markHistoryDirty({bool immediate = false}) {
    if (_isRestoringHistory) return;
    if (_committedBaseline == null) {
      _syncHistoryBaseline();
      return;
    }
    if (!_hasPendingHistoryChange) {
      _hasPendingHistoryChange = true;
    }
    _historyCoalesceTimer?.cancel();
    if (immediate) {
      _flushPendingHistory();
    } else {
      _historyCoalesceTimer = Timer(
        const Duration(milliseconds: 350),
        _flushPendingHistory,
      );
    }
  }

  void _flushPendingHistory() {
    _historyCoalesceTimer?.cancel();
    if (_isRestoringHistory) return;
    final current = _captureSnapshot();
    final curSig = current.signatureJson();
    if (_committedBaseline != null && curSig != _committedSig) {
      _undoStack.add(_committedBaseline!);
      if (_undoStack.length > 100) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
      _committedBaseline = current;
      _committedSig = curSig;
      _hasPendingHistoryChange = false;
      if (mounted) setState(() {});
    } else {
      _committedBaseline ??= current;
      if (_committedSig.isEmpty) _committedSig = curSig;
      if (_hasPendingHistoryChange) {
        _hasPendingHistoryChange = false;
        if (mounted) setState(() {});
      }
    }
  }

  void _pushHistory() {
    if (_isRestoringHistory) return;
    // Commit any preceding slider/position/opacity edit as its own Undo step first!
    _flushPendingHistory();
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _hasPendingHistoryChange = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isRestoringHistory && !_hasPendingHistoryChange) {
        _syncHistoryBaseline();
      }
    });
  }

  void _restoreSnapshot(ProjectSnapshot snap) {
    _isRestoringHistory = true;
    _historyCoalesceTimer?.cancel();
    try {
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
        _rawCaptions
          ..clear()
          ..addAll(snap.rawCaptions.map((c) => c.copy()));
        _captionListRev++;
        _captionStyle = snap.captionStyle.copy();
        _extraCaptionTracks
          ..clear()
          ..addAll(snap.extraCaptionTracks.map((t) => t.copy()));
        _activeCaptionTrackId = snap.activeCaptionTrackId;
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
        _selectedColorPreset = snap.selectedColorPreset;
        _aspectRatioMode = snap.aspectRatioMode;
        _aspectFitMode = snap.aspectFitMode;
        _autoDucking = snap.autoDucking;
        _maxWordsPerCaption = snap.maxWordsPerCaption;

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
        // Keep Properties text field synchronized with undone caption/layer text
        if (_selectedCaption != null) {
          _propTextController.text = _selectedCaption!.text;
        } else if (_selectedLayer != null && _selectedLayer!.type == 'text') {
          _propTextController.text = _selectedLayer!.content;
        }
      });

      final c = _selectedClip;
      if (c != null) {
        _player.setVolume(
            (!c.hasAudio || c.isAudioMuted) ? 0.0 : _volume * c.volume);
        _player.setRate(c.speed);
      }
      _syncHistoryBaseline();
      _syncCaptionFontPreview();
    } finally {
      _isRestoringHistory = false;
    }
  }

  void _undo() {
    if (_isProcessing) return;
    // Flush any active slider/drag edit immediately so Ctrl+Z undoes THAT edit (not whole captions!)
    _flushPendingHistory();
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    if (_redoStack.length > 100) {
      _redoStack.removeAt(0);
    }
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
    _setStatus('Undo applied (${_undoStack.length} left).');
  }

  void _redo() {
    if (_isProcessing) return;
    _flushPendingHistory();
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
    _setStatus('Redo applied (${_redoStack.length} left).');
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

  /// Adds 1 or MANY media files (Images, Videos, Audio, SRT) sequentially to the Timeline!
  /// Images & Videos line up cleanly in sequence on V1 so Drag & Drop Transitions work immediately!
  Future<void> _addMultipleMediaToTimeline(
    List<String> paths, {
    bool autoPlay = false,
  }) async {
    final validPaths =
        paths.where((pth) => pth.isNotEmpty && File(pth).existsSync()).toList();
    if (validPaths.isEmpty) return;

    if (validPaths.length == 1) {
      await _addMediaToTimeline(validPaths.first, autoPlay: autoPlay);
      return;
    }

    _pushHistory();
    double v1Cursor = 0.0;
    for (final c in _clips) {
      if (c.endSec > v1Cursor) v1Cursor = c.endSec;
    }
    if (_currentSec > v1Cursor + 0.05) {
      v1Cursor = _currentSec;
    }
    double audioCursor = _currentSec;

    VideoClipItem? firstAddedClip;
    int addedCount = 0;

    for (final path in validPaths) {
      _addFileToMediaPool(path);
      final ext = p.extension(path).toLowerCase();
      const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};

      if (ext == '.srt') {
        await _loadSrtIntoCaptionsTrack(path);
        addedCount++;
        continue;
      }

      if (audioExts.contains(ext)) {
        final dur = await ClipService.probeDurationSec(path);
        final targetLane = _clips.isEmpty ? 'a1' : 'a2';
        final newLayer = TimelineLayer(
          id: 'aud_${DateTime.now().microsecondsSinceEpoch}_$addedCount',
          type: 'audio',
          name: p.basename(path),
          content: path,
          startSec: audioCursor,
          endSec: audioCursor + dur,
          position: targetLane,
          trackLane: 0,
        )..sourceDurationSec = dur;
        audioCursor += dur;
        setState(() {
          _layers.add(newLayer);
          _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        });
        addedCount++;
        continue;
      }

      final isImg = _isImagePath(path);
      final baseLower = p.basename(path).toLowerCase();
      final isBlackMatte = !isImg &&
          (baseLower.startsWith('black_video_') ||
              baseLower.startsWith('color_matte_') ||
              _mediaPool.any((m) => m.path == path && m.kind == 'black_video'));

      final double initialDur;
      final double maxStretchDur;
      if (isImg) {
        initialDur = 5.0;
        maxStretchDur = 36000.0;
      } else {
        final probedDur = await ClipService.probeDurationSec(path);
        initialDur = isBlackMatte ? math.max(probedDur, 30.0) : probedDur;
        maxStretchDur = isBlackMatte ? 36000.0 : probedDur;
      }

      final newClip = VideoClipItem(
        id: 'clip_${DateTime.now().microsecondsSinceEpoch}_$addedCount',
        path: path,
        name: isBlackMatte ? 'Black Video' : p.basename(path),
        startSec: v1Cursor,
        durationSec: initialDur,
        sourceDurationSec: maxStretchDur,
        hasAudio: !isImg && !isBlackMatte,
        isAudioLinked: !isImg && !isBlackMatte,
      );
      v1Cursor += initialDur;
      firstAddedClip ??= newClip;
      setState(() {
        _clips.add(newClip);
      });
      addedCount++;
    }

    if (firstAddedClip != null) {
      setState(() {
        _selectedClipId = firstAddedClip!.id;
        _playingClipId = firstAddedClip.id;
        _selectedClipTarget = 'video';
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _currentPos =
            Duration(milliseconds: (firstAddedClip.startSec * 1000).round());
        _statusMessage =
            'Added $addedCount items sequentially onto V1! Drop Transitions between any two clips.';
        _showStatusCard = true;
      });
      await _loadPreview(
        firstAddedClip.path,
        autoPlay: autoPlay,
        clipId: firstAddedClip.id,
      );
    }
  }

  Future<void> _addMediaToTimeline(String path, {bool autoPlay = false}) async {
    if (path.startsWith('multi:')) {
      try {
        final decoded = (jsonDecode(path.substring(6)) as List)
            .map((e) => e.toString())
            .toList();
        await _addMultipleMediaToTimeline(decoded, autoPlay: autoPlay);
      } catch (_) {}
      return;
    }

    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};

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
        trackLane: 0,
      )..sourceDurationSec = dur;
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

    final isImg = _isImagePath(path);
    final baseLower = p.basename(path).toLowerCase();
    final isBlackMatte = !isImg &&
        (baseLower.startsWith('black_video_') ||
            baseLower.startsWith('color_matte_') ||
            _mediaPool.any((m) => m.path == path && m.kind == 'black_video'));

    final double initialDur;
    final double maxStretchDur;
    if (isImg) {
      initialDur = 5.0;
      maxStretchDur = 36000.0; // Drag right edge to stretch image duration freely!
    } else {
      final probedDur = await ClipService.probeDurationSec(path);
      initialDur = isBlackMatte ? math.max(probedDur, 30.0) : probedDur;
      maxStretchDur = isBlackMatte ? 36000.0 : probedDur;
    }

    double maxEnd = 0.0;
    for (final c in _clips) {
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }
    // Place at Playhead if Playhead is beyond existing V1 clips; otherwise append cleanly in sequence!
    final startAt = _clips.isEmpty
        ? (_currentSec >= 0.05 ? _currentSec : 0.0)
        : (_currentSec > maxEnd + 0.05 ? _currentSec : maxEnd);

    final newClip = VideoClipItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      path: path,
      name: isBlackMatte ? 'Black Video' : p.basename(path),
      startSec: startAt,
      durationSec: initialDur,
      sourceDurationSec: maxStretchDur,
      hasAudio: !isImg && !isBlackMatte,
      isAudioLinked: !isImg && !isBlackMatte,
    );

    setState(() {
      _clips.add(newClip);
      _selectedClipId = newClip.id;
      _playingClipId = newClip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _currentPos = Duration(milliseconds: (newClip.startSec * 1000).round());
      _statusMessage = isImg
          ? 'Added Image to V1 (${initialDur.round()}s): ${newClip.name} — drag right edge to resize or add more for Transitions!'
          : 'Added to Timeline (V1 + A1): ${newClip.name}';
    });

    await _loadPreview(path, autoPlay: autoPlay, clipId: newClip.id);
  }

  /// Replaces an existing V1 clip IN-PLACE with a newly processed video (e.g. Punch Zoom,
  /// Ken Burns, Freeze Frame, Auto Jump-Cut) while keeping BOTH original & new clips in Resources,
  /// shifting any following clips cleanly, and preserving 1-Click Ctrl+Z Undo!
  Future<void> _replaceClipInTimeline(
    VideoClipItem targetClip,
    String newPath, {
    bool autoPlay = true,
  }) async {
    if (!File(newPath).existsSync()) return;
    _addFileToMediaPool(newPath);

    final newDur = await ClipService.probeDurationSec(newPath);
    if (!mounted) return;

    final idx = _clips.indexWhere((c) => c.id == targetClip.id);
    if (idx == -1) {
      await _addMediaToTimeline(newPath, autoPlay: autoPlay);
      return;
    }

    _pushHistory();
    final oldEnd = targetClip.endSec;
    final deltaDur = newDur - targetClip.durationSec;

    setState(() {
      final clip = _clips[idx];
      clip.path = newPath;
      clip.name = p.basename(newPath);
      clip.trimStartSec = 0.0;
      clip.durationSec = newDur;
      clip.sourceDurationSec = newDur;

      // Shift subsequent clips cleanly so there is never an overlap or broken gap
      if (deltaDur.abs() > 0.02) {
        for (int i = 0; i < _clips.length; i++) {
          if (i == idx) continue;
          if (_clips[i].startSec >= oldEnd - 0.05) {
            _clips[i].startSec =
                (_clips[i].startSec + deltaDur).clamp(0.0, 99999.0);
          }
        }
      }

      _selectedClipId = clip.id;
      _playingClipId = clip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _currentPos = Duration(milliseconds: (clip.startSec * 1000).round());
    });

    await _loadPreview(newPath, autoPlay: autoPlay, clipId: targetClip.id);
  }

  /// Adds a HyperFrames rendered MP4 to Timeline:
  /// - If Green Screen is ON and V1 already has video, places it directly on V2 at Playhead
  ///   with Chroma Key (#00FF00 + Despill) automatically enabled!
  /// - Otherwise adds normally onto V1.
  Future<void> _addHyperFramesGraphicToTimeline(
    String path, {
    required bool isGreenScreen,
  }) async {
    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    if (!isGreenScreen || _clips.isEmpty) {
      await _addMediaToTimeline(path, autoPlay: true);
      if (isGreenScreen && _clips.isNotEmpty) {
        final clip = _clips.last;
        final fx = EffectsStore.of(clip.id);
        setState(() {
          fx.chromaKeyEnabled = true;
          fx.chromaKeyColor = 'green';
          fx.chromaSimilarity = 0.28;
          fx.chromaBlend = 0.08;
          fx.chromaDespill = true;
        });
      }
      return;
    }

    final dur = await ClipService.probeDurationSec(path);
    if (!mounted) return;
    _pushHistory();
    final layerId = 'hf_v2_${DateTime.now().microsecondsSinceEpoch}';
    final startAt = _currentSec.clamp(0.0, 99999.0).toDouble();
    final newLayer = TimelineLayer(
      id: layerId,
      type: 'video',
      name: p.basename(path),
      content: path,
      startSec: startAt,
      endSec: startAt + dur,
      position: 'center',
      size: 500,
      trackLane: 0,
    )..sourceDurationSec = dur;

    final fx = EffectsStore.of(layerId);
    fx.chromaKeyEnabled = true;
    fx.chromaKeyColor = 'green';
    fx.chromaSimilarity = 0.28;
    fx.chromaBlend = 0.08;
    fx.chromaDespill = true;

    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = LayerStyle();
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage =
          'Added "${newLayer.name}" on V2 (${startAt.toStringAsFixed(1)}s–${(startAt + dur).toStringAsFixed(1)}s) with Auto Chroma Key ON!';
      _showStatusCard = true;
    });
  }

  /// Joins multiple rendered HyperFrames 2D Cartoon scenes sequentially onto V1 Timeline
  /// and optionally applies smooth 0.5s Dissolve transitions between every scene cut!
  Future<void> _addHyperFramesCartoonScenesToTimeline(
    List<String> paths, {
    bool autoTransitions = true,
  }) async {
    final valid =
        paths.where((pth) => pth.isNotEmpty && File(pth).existsSync()).toList();
    if (valid.isEmpty) return;

    final startClipIndex = _clips.length;
    await _addMultipleMediaToTimeline(valid, autoPlay: true);
    if (!mounted) return;

    if (autoTransitions && valid.length >= 2) {
      setState(() {
        final firstCut = startClipIndex;
        final lastCut = startClipIndex + valid.length - 2;
        for (int cut = firstCut; cut <= lastCut; cut++) {
          _perCutTransitions[cut] = 'dissolve';
          _perCutDurations[cut] = 0.5;
        }
        _statusMessage =
            'Joined ${valid.length} 2D Cartoon Scenes on V1 with smooth Dissolve transitions!';
        _showStatusCard = true;
      });
    }
  }

  /// Moves a V1 clip (Video or Image) up to V2, or an A1 clip audio down to A2
  void _handleMoveClipTrack(VideoClipItem clip, String target, int direction) {
    _pushHistory();
    if (target == 'video' && direction < 0) {
      final isImg = _isImageClip(clip);
      final newLayer = TimelineLayer(
        id: 'v2_${DateTime.now().microsecondsSinceEpoch}',
        type: isImg ? 'image' : 'video',
        name: clip.name,
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'center',
        size: isImg ? 500 : 320,
        trackLane: 0,
      );
      setState(() {
        _clips.removeWhere((c) => c.id == clip.id);
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle(
          scale: clip.scale,
          rotation: clip.rotation,
          opacity: clip.opacity,
        );
        _selectedClipId = null;
        _selectedLayerId = newLayer.id;
        _statusMessage = 'Moved "${clip.name}" from V1 → V2';
      });
    } else if (target == 'audio' && direction > 0 && clip.hasAudio) {
      final newAudio = TimelineLayer(
        id: 'a2_${DateTime.now().microsecondsSinceEpoch}',
        type: 'audio',
        name: '${clip.name} (Audio)',
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'a2',
        trackLane: 0,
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

  /// Directly moves an audio layer to track A1, A2, A3, or A4 without displacing other clips!
  void _handleMoveLayerToAudioTrack(int idx, int targetTrackNum) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    if (layer.type != 'audio') return;

    _pushHistory();
    setState(() {
      if (targetTrackNum <= 1) {
        layer.position = 'a1';
        layer.trackLane = 0;
        _statusMessage = 'Moved "${layer.name}" → A1';
      } else {
        layer.position = 'a2';
        layer.trackLane = (targetTrackNum - 2).clamp(0, 8).toInt();
        _statusMessage = 'Moved "${layer.name}" → A$targetTrackNum';
      }
    });
  }

  /// Moves a layer cleanly between tracks (V1 <-> V2 <-> V3 <-> V4 / A1 <-> A2 <-> A3)
  /// WITHOUT swapping or pushing other layers on the target track!
  void _handleMoveLayerTrack(int idx, int direction) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    final isAudio = layer.type == 'audio' || layer.type == 'empty_audio';

    if (isAudio) {
      if (layer.type == 'audio' && layer.position == 'a1' && direction > 0) {
        _pushHistory();
        setState(() {
          layer.position = 'a2';
          layer.trackLane = 0;
          _statusMessage = 'Moved "${layer.name}" from A1 → A2';
        });
        return;
      }
      if (direction > 0) {
        if (layer.trackLane < 6) {
          _pushHistory();
          setState(() {
            layer.trackLane = layer.trackLane + 1;
            _statusMessage = 'Moved "${layer.name}" → A${layer.trackLane + 2}';
          });
        }
        return;
      }
      if (direction < 0) {
        _pushHistory();
        setState(() {
          if (layer.trackLane > 0) {
            layer.trackLane = layer.trackLane - 1;
            _statusMessage = 'Moved "${layer.name}" → A${layer.trackLane + 2}';
          } else if (layer.type == 'audio') {
            layer.position = 'a1';
            _statusMessage = 'Moved "${layer.name}" from A2 → A1';
          }
        });
        return;
      }
      return;
    }

    // Visual layers (V2, V3, V4...): drag UP increments trackLane, drag DOWN decrements trackLane!
    if (direction < 0) {
      if (layer.trackLane < 6) {
        _pushHistory();
        setState(() {
          layer.trackLane = layer.trackLane + 1;
          _statusMessage = 'Moved "${layer.name}" → V${layer.trackLane + 2}';
        });
      }
      return;
    }

    if (direction > 0) {
      if (layer.trackLane > 0) {
        _pushHistory();
        setState(() {
          layer.trackLane = layer.trackLane - 1;
          _statusMessage = 'Moved "${layer.name}" → V${layer.trackLane + 2}';
        });
        return;
      }

      // Already on V2 (trackLane == 0) & dragged DOWN -> move Video OR Image onto V1!
      if (layer.type == 'video' || layer.type == 'image') {
        _pushHistory();
        final dur = (layer.endSec - layer.startSec).clamp(0.5, 99999.0).toDouble();
        final isImg = layer.type == 'image' || _isImagePath(layer.content);
        final prevStyle = _layerStyles[layer.id];
        final restoredClip = VideoClipItem(
          id: 'v1_${DateTime.now().microsecondsSinceEpoch}',
          path: layer.content,
          name: layer.name,
          startSec: layer.startSec,
          durationSec: dur,
          sourceDurationSec: isImg ? 36000.0 : dur,
          hasAudio: !isImg,
          isAudioLinked: !isImg,
          scale: prevStyle?.scale ?? 1.0,
          rotation: prevStyle?.rotation ?? 0.0,
          opacity: prevStyle?.opacity ?? 1.0,
        );
        setState(() {
          _layers.removeAt(idx);
          _layerStyles.remove(layer.id);
          _clips.add(restoredClip);
          _selectedLayerId = null;
          _selectedClipId = restoredClip.id;
          _selectedClipTarget = 'video';
          _statusMessage = 'Moved "${layer.name}" from V2 → V1';
        });
      }
    }
  }

  void _handleAddLayerAction(String type) {
    if (type == 'video_track') {
      final usedLanes = _layers
          .where((l) => l.type != 'audio' && l.type != 'empty_audio')
          .map((l) => l.trackLane)
          .toSet();
      int nextLane = 0;
      while (usedLanes.contains(nextLane)) {
        nextLane++;
      }
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_v_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_video',
          name: 'Open Video Layer',
          content: '',
          startSec: 0,
          endSec: 5,
          trackLane: nextLane,
        ));
        _statusMessage = 'Added Video Layer (V${nextLane + 2})';
      });
      return;
    }
    if (type == 'audio_track') {
      final usedLanes = _layers
          .where((l) =>
              (l.type == 'audio' && l.position != 'a1') ||
              l.type == 'empty_audio')
          .map((l) => l.trackLane)
          .toSet();
      int nextLane = 0;
      while (usedLanes.contains(nextLane)) {
        nextLane++;
      }
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
          trackLane: nextLane,
        ));
        _statusMessage = 'Added Audio Layer (A${nextLane + 2})';
      });
      return;
    }
    _showAddLayerDialog(type);
  }

  Future<void> _populateEmptyTrack(int idx, String itemType) async {
    if (idx < 0 || idx >= _layers.length) return;
    final id = _layers[idx].id;
    final lane = _layers[idx].trackLane;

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
        trackLane: lane,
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
        size: 500,
        trackLane: lane,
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
    final playheadInside =
        _currentSec >= clip.startSec - 0.05 && _currentSec <= clip.endSec + 0.05;
    final targetGlobal = playheadInside ? _currentSec : clip.startSec;
    final localSec =
        (targetGlobal - clip.startSec + clip.trimStartSec)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble();
    if (!playheadInside && mounted) {
      setState(() {
        _currentPos = Duration(milliseconds: (targetGlobal * 1000).round());
      });
    }
    if (_isImageClip(clip)) {
      await _player.pause();
      await _loadPreview(clip.path, autoPlay: false, clipId: clip.id);
      return;
    }
    if (_previewPath != clip.path || _playingClipId != clip.id) {
      await _loadPreview(
        clip.path,
        autoPlay: false,
        clipId: clip.id,
        seekLocalSec: localSec,
      );
    } else if (playheadInside) {
      _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
      await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
    }
    _player.setVolume(
        (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : (_volume * clip.volume).clamp(0.0, 100.0).toDouble());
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

  void _copyEffectsTo(String srcId, String dstId) {
    final srcFx = EffectsStore.of(srcId);
    final dstFx = EffectsStore.of(dstId);
    dstFx.blurType = srcFx.blurType;
    dstFx.blurStrength = srcFx.blurStrength;
    dstFx.maskType = srcFx.maskType;
    dstFx.maskSize = srcFx.maskSize;
    dstFx.maskX = srcFx.maskX;
    dstFx.maskY = srcFx.maskY;
    dstFx.maskInvert = srcFx.maskInvert;
    dstFx.blendMode = srcFx.blendMode;
    dstFx.easing = srcFx.easing;
    dstFx.chromaKeyEnabled = srcFx.chromaKeyEnabled;
    dstFx.chromaKeyColor = srcFx.chromaKeyColor;
    dstFx.chromaSimilarity = srcFx.chromaSimilarity;
    dstFx.chromaBlend = srcFx.chromaBlend;
    dstFx.chromaDespill = srcFx.chromaDespill;
  }

  TimelineLayer _cloneLayerObject(
    TimelineLayer src, {
    required String newId,
    required double newStartSec,
  }) {
    final dur = (src.endSec - src.startSec).clamp(0.4, 99999.0).toDouble();
    final clonedChildren = src.nestedChildren.map((child) {
      final cid = 'ch_${DateTime.now().microsecondsSinceEpoch}_${child.id.hashCode}';
      final childCopy = _cloneLayerObject(
        child,
        newId: cid,
        newStartSec: child.startSec + (newStartSec - src.startSec),
      );
      return childCopy;
    }).toList();
    final cloned = TimelineLayer(
      id: newId,
      type: src.type,
      name: src.name,
      content: src.content,
      startSec: newStartSec,
      endSec: newStartSec + dur,
      position: src.position,
      xPos: src.xPos,
      yPos: src.yPos,
      size: src.size,
      color: src.color,
      fontPath: src.fontPath,
      isVisible: src.isVisible,
      align: src.align,
      textCase: src.textCase,
      letterSpacing: src.letterSpacing,
      lineSpacing: src.lineSpacing,
      bgOpacity: src.bgOpacity,
      isBold: src.isBold,
      trackLane: src.trackLane,
      nestedChildren: clonedChildren,
    );
    cloned.sourceOffsetSec = src.sourceOffsetSec;
    cloned.sourceDurationSec = src.sourceDurationSec;
    return cloned;
  }

  void _copySelected() {
    if (_selectedClip != null) {
      final c = _selectedClip!;
      setState(() {
        _copiedClip = c.copy();
        _copiedClipFx = EffectsStore.of(c.id);
        _copiedLayer = null;
        _copiedLayerStyle = null;
        _copiedLayerFx = null;
        _copiedCaption = null;
        _statusMessage = 'Copied "${c.name}" (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    if (_selectedLayer != null &&
        _selectedLayer!.type != 'empty_video' &&
        _selectedLayer!.type != 'empty_audio') {
      final l = _selectedLayer!;
      setState(() {
        _copiedLayer = _cloneLayerObject(l, newId: l.id, newStartSec: l.startSec);
        _copiedLayerStyle = (_layerStyles[l.id] ?? LayerStyle()).copy();
        _copiedLayerFx = EffectsStore.of(l.id);
        _copiedClip = null;
        _copiedClipFx = null;
        _copiedCaption = null;
        _statusMessage = 'Copied layer "${l.name}" (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    if (_selectedCaption != null) {
      final cap = _selectedCaption!;
      setState(() {
        _copiedCaption = cap.copy();
        _copiedClip = null;
        _copiedLayer = null;
        _statusMessage = 'Copied caption (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    _setStatus('Select a clip, image, layer, or caption first to copy (Ctrl+C).');
  }

  void _pasteAtPlayhead() {
    if (_isProcessing) return;

    if (_copiedClip != null) {
      final src = _copiedClip!;
      _pushHistory();
      final newId = 'paste_${DateTime.now().microsecondsSinceEpoch}';
      final pasted = src.copy(newId: newId, newStartSec: _currentSec);
      if (_copiedClipFx != null) {
        _copyEffectsTo(src.id, newId);
      }
      setState(() {
        _clips.add(pasted);
        _selectedClipId = pasted.id;
        _selectedClipTarget = 'video';
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _currentPos =
            Duration(milliseconds: (pasted.endSec * 1000).round());
        _statusMessage =
            'Pasted "${pasted.name}" on V1 at ${pasted.startSec.toStringAsFixed(1)}s (Press Ctrl+V again to chain!)';
        _showStatusCard = true;
      });
      return;
    }

    if (_copiedLayer != null) {
      final src = _copiedLayer!;
      _pushHistory();
      final newId = 'pastel_${DateTime.now().microsecondsSinceEpoch}';
      final pasted = _cloneLayerObject(src, newId: newId, newStartSec: _currentSec);
      if (_copiedLayerFx != null) {
        _copyEffectsTo(src.id, newId);
      }
      setState(() {
        _layers.add(pasted);
        _layerStyles[newId] = (_copiedLayerStyle ?? LayerStyle()).copy();
        final fam = _layerFontFamilies[src.id];
        if (fam != null) _layerFontFamilies[newId] = fam;
        _selectedLayerId = pasted.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _currentPos =
            Duration(milliseconds: (pasted.endSec * 1000).round());
        _statusMessage =
            'Pasted "${pasted.name}" on V${pasted.trackLane + 2} at ${pasted.startSec.toStringAsFixed(1)}s';
        _showStatusCard = true;
      });
      return;
    }

    if (_copiedCaption != null) {
      final src = _copiedCaption!;
      final dur = (src.endSec - src.startSec).clamp(0.4, 999.0).toDouble();
      final pasted = CaptionItem(
        id: 'cap_p_${DateTime.now().microsecondsSinceEpoch}',
        startSec: _currentSec,
        endSec: _currentSec + dur,
        text: src.text,
      );
      _pushHistory();
      final list = _editingCaptions;
      setState(() {
        list.add(pasted);
        list.sort((a, b) => a.startSec.compareTo(b.startSec));
        _selectedCaptionId = pasted.id;
        _currentPos = Duration(milliseconds: (pasted.endSec * 1000).round());
        _captionListRev++;
        _statusMessage = 'Pasted caption at ${pasted.startSec.toStringAsFixed(1)}s';
      });
      return;
    }

    _setStatus('Clipboard is empty — select any item and press Ctrl+C first.');
  }

  void _duplicateSelected() {
    if (_isProcessing) return;
    if (_selectedClip != null) {
      _duplicateClip(_selectedClip!);
      return;
    }
    if (_selectedLayer != null) {
      final idx = _layers.indexWhere((l) => l.id == _selectedLayer!.id);
      if (idx != -1) _duplicateLayer(idx);
      return;
    }
    if (_selectedCaption != null) {
      _copySelected();
      _seekToSeconds(_selectedCaption!.endSec);
      _pasteAtPlayhead();
    }
  }

  void _duplicateClip(VideoClipItem clip) {
    _pushHistory();
    final newId = 'dup_${DateTime.now().microsecondsSinceEpoch}';
    final dup = clip.copy(
      newId: newId,
      newStartSec: clip.endSec,
    );
    _copyEffectsTo(clip.id, newId);
    setState(() {
      _clips.add(dup);
      _selectedClipId = dup.id;
      _statusMessage = 'Duplicated "${clip.name}" right after on V1';
      _showStatusCard = true;
    });
  }

  void _duplicateLayer(int idx) {
    if (idx < 0 || idx >= _layers.length) return;
    final src = _layers[idx];
    if (src.type == 'empty_video' || src.type == 'empty_audio') return;
    _pushHistory();
    final newId = 'dupl_${DateTime.now().microsecondsSinceEpoch}';
    final dup = _cloneLayerObject(src, newId: newId, newStartSec: src.endSec);
    _copyEffectsTo(src.id, newId);
    setState(() {
      _layers.add(dup);
      _layerStyles[newId] = (_layerStyles[src.id] ?? LayerStyle()).copy();
      final fam = _layerFontFamilies[src.id];
      if (fam != null) _layerFontFamilies[newId] = fam;
      _selectedLayerId = dup.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _statusMessage = 'Duplicated "${src.name}" on same track';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style Audio & Video Synchronization:
  /// - 'audio': Offline FFmpeg PCM + 3-Stage Cross-Correlation Waveform Match (2ms precision!)
  /// - 'start': Aligns selected audio/video clips to exact same start timestamp
  /// - 'end': Aligns selected audio/video clips to exact same end timestamp
  Future<void> _handleTimelineSynchronize(
    List<String> selectedClipIds,
    List<String> selectedLayerIds, {
    String? mode,
  }) async {
    if (_isAnyBusy) return;

    // Resolve target clips & layers: use selection if 2+ items selected, else include all V1 clips + audio layers!
    final selClips = _clips
        .where((c) => selectedClipIds.contains(c.id))
        .toList();
    final selLayers = _layers
        .where((l) =>
            selectedLayerIds.contains(l.id) &&
            l.type != 'empty_video' &&
            l.type != 'empty_audio')
        .toList();

    final useSelection = (selClips.length + selLayers.length) >= 2;
    final targetClips = useSelection ? selClips : List<VideoClipItem>.from(_clips);
    final targetLayers = useSelection
        ? selLayers
        : _layers
            .where((l) => l.type == 'audio')
            .toList();

    final totalItems = targetClips.length + targetLayers.length;
    if (totalItems < 2) {
      _setStatus(
        'Synchronize ke liye Timeline par kam az kam 1 Video + 1 Audio (ya 2 clips) hona zaroori hai.',
      );
      return;
    }

    String chosenMode = mode ?? 'audio';
    bool muteScratchV1 = false;
    String refClipId = targetClips.isNotEmpty
        ? targetClips.first.id
        : (targetLayers.isNotEmpty ? targetLayers.first.id : '');

    // If opened via "Synchronize..." menu / dialog, show clean Premiere Pro-style Synchronize Dialog
    if (mode == null) {
      final audioLayersCount =
          targetLayers.where((l) => l.type == 'audio').length;
      final defaultMode =
          (targetClips.isNotEmpty && audioLayersCount > 0) ? 'audio' : 'start';
      chosenMode = defaultMode;

      final picked = await showDialog<
          ({String mode, String refId, bool muteV1})?>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final th = StudioTheme.current;
            return AlertDialog(
              backgroundColor: th.bgPanel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: th.borderStrong),
              ),
              title: const Row(
                children: [
                  Icon(Icons.sync_rounded, size: 18, color: Color(0xFF22D3EE)),
                  SizedBox(width: 8),
                  Text('Synchronize Audio & Video',
                      style: TextStyle(fontSize: 13.5)),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(20),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(80)),
                      ),
                      child: Text(
                        'Items to Sync: ${targetClips.length} Video Clip(s) + ${targetLayers.length} Track Layer(s)',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF67E8F9),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (targetClips.length > 1) ...[
                      DropdownButtonFormField<String>(
                        value: refClipId,
                        isDense: true,
                        dropdownColor: const Color(0xFF0F172A),
                        style:
                            const TextStyle(fontSize: 11.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Reference Video (Anchor)',
                          isDense: true,
                        ),
                        items: [
                          for (final c in targetClips)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '${c.name} (${c.startSec.toStringAsFixed(1)}s)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => refClipId = v);
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    const Text(
                      'Synchronize Point:',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white70),
                    ),
                    const SizedBox(height: 6),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFF22D3EE),
                      value: 'audio',
                      groupValue: chosenMode,
                      title: const Text(
                        'Audio Waveform (Auto Match — Premiere Style)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Matches camera audio & external mic/voiceover waveform to exact millisecond',
                        style: TextStyle(fontSize: 9.5, color: Colors.white54),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'audio'),
                    ),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFF4ADE80),
                      value: 'start',
                      groupValue: chosenMode,
                      title: const Text(
                        'Clip Start (Snap Directly Under Each Other)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Aligns all selected video & audio tracks to exact same start time',
                        style: TextStyle(fontSize: 9.5, color: Colors.white54),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'start'),
                    ),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFFA855F7),
                      value: 'end',
                      groupValue: chosenMode,
                      title: const Text(
                        'Clip End (Align Endings Together)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'end'),
                    ),
                    if (chosenMode == 'audio' && targetClips.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      StudioCompactToggle(
                        label: 'Mute V1 Camera Audio after Sync',
                        subtitle:
                            'Keeps only your clean external synced audio audible',
                        value: muteScratchV1,
                        activeColor: const Color(0xFF22D3EE),
                        boxed: true,
                        onChanged: (v) =>
                            setDialogState(() => muteScratchV1 = v),
                      ),
                    ],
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
                      mode: chosenMode,
                      refId: refClipId,
                      muteV1: muteScratchV1,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06B6D4),
                    foregroundColor: Colors.black,
                  ),
                  icon: const Icon(Icons.sync_rounded, size: 15),
                  label: const Text('Synchronize'),
                ),
              ],
            );
          },
        ),
      );
      if (picked == null) return;
      chosenMode = picked.mode;
      refClipId = picked.refId;
      muteScratchV1 = picked.muteV1;
    }

    // -------------------------------------------------------------------------
    // MODE 1: Instant Clip Start Alignment (Stack Video & Audio Under Each Other)
    // -------------------------------------------------------------------------
    if (chosenMode == 'start') {
      final VideoClipItem? anchorClip = targetClips.isNotEmpty
          ? targetClips.firstWhere(
              (c) => c.id == refClipId,
              orElse: () => targetClips.first,
            )
          : null;
      final double anchorStart = anchorClip != null
          ? anchorClip.startSec
          : targetLayers.first.startSec;

      _pushHistory();
      setState(() {
        for (final c in targetClips) {
          c.startSec = anchorStart;
        }
        for (final l in targetLayers) {
          final dur = (l.endSec - l.startSec).clamp(0.4, 99999.0).toDouble();
          if (l.type == 'nest') {
            l.shiftTiming(anchorStart - l.startSec);
          } else {
            l.startSec = anchorStart;
            l.endSec = anchorStart + dur;
          }
        }
        _statusMessage =
            'Aligned $totalItems item(s) to exact start ${anchorStart.toStringAsFixed(2)}s (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      return;
    }

    // -------------------------------------------------------------------------
    // MODE 2: Instant Clip End Alignment
    // -------------------------------------------------------------------------
    if (chosenMode == 'end') {
      final VideoClipItem? anchorClip = targetClips.isNotEmpty
          ? targetClips.firstWhere(
              (c) => c.id == refClipId,
              orElse: () => targetClips.first,
            )
          : null;
      final double anchorEnd = anchorClip != null
          ? anchorClip.endSec
          : targetLayers.first.endSec;

      _pushHistory();
      double minStart = 0.0;
      setState(() {
        for (final c in targetClips) {
          final nextStart = anchorEnd - c.durationSec;
          if (nextStart < minStart) minStart = nextStart;
          c.startSec = nextStart;
        }
        for (final l in targetLayers) {
          final dur = (l.endSec - l.startSec).clamp(0.4, 99999.0).toDouble();
          final nextStart = anchorEnd - dur;
          if (nextStart < minStart) minStart = nextStart;
          if (l.type == 'nest') {
            l.shiftTiming(nextStart - l.startSec);
          } else {
            l.startSec = nextStart;
            l.endSec = anchorEnd;
          }
        }
        if (minStart < 0.0) {
          final shiftRight = -minStart;
          for (final c in targetClips) {
            c.startSec += shiftRight;
          }
          for (final l in targetLayers) {
            if (l.type == 'nest') {
              l.shiftTiming(shiftRight);
            } else {
              l.startSec += shiftRight;
              l.endSec += shiftRight;
            }
          }
        }
        _statusMessage =
            'Aligned $totalItems item(s) to exact end (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      return;
    }

    // -------------------------------------------------------------------------
    // MODE 3: Audio Waveform Auto-Synchronization (FFmpeg Cross-Correlation!)
    // -------------------------------------------------------------------------
    final audioLayersToSync = targetLayers
        .where((l) =>
            (l.type == 'audio' || l.type == 'video') &&
            File(l.content).existsSync())
        .toList();

    final VideoClipItem? refClip = targetClips.isNotEmpty
        ? targetClips.firstWhere(
            (c) => c.id == refClipId && !_isImageClip(c),
            orElse: () => targetClips.first,
          )
        : null;

    if (refClip == null || _isImageClip(refClip) || audioLayersToSync.isEmpty) {
      // Fallback: if no audio-bearing video clip + external audio pair, align starts cleanly!
      await _handleTimelineSynchronize(
        selectedClipIds,
        selectedLayerIds,
        mode: 'start',
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage =
          'Analyzing audio waveforms to sync ${audioLayersToSync.length} track(s) with "${refClip.name}"...';
    });
    _syncSpinner();

    try {
      final plannedStarts = <TimelineLayer, double>{};
      final confidences = <double>[];
      bool missingRefAudio = false;

      for (int i = 0; i < audioLayersToSync.length; i++) {
        final aud = audioLayersToSync[i];
        final res = await FFmpegService.findAudioSyncOffsetSec(
          refClip.path,
          aud.content,
          onProgress: (pVal) {
            if (mounted) {
              setState(() {
                _progress = ((i + pVal) / audioLayersToSync.length)
                    .clamp(0.05, 0.98)
                    .toDouble();
              });
            }
          },
        );

        if (!res.hasReferenceAudio) {
          missingRefAudio = true;
          break;
        }
        if (!res.hasTargetAudio) continue;

        final targetStart =
            refClip.startSec - refClip.trimStartSec + res.offsetSec;
        plannedStarts[aud] = targetStart;
        confidences.add(res.confidence);
      }

      if (!mounted) return;

      if (missingRefAudio || plannedStarts.isEmpty) {
        // Video has no scratch audio -> snap starts directly underneath each other cleanly!
        _pushHistory();
        setState(() {
          for (final aud in audioLayersToSync) {
            final dur = (aud.endSec - aud.startSec).clamp(0.4, 99999.0).toDouble();
            aud.startSec = refClip.startSec;
            aud.endSec = refClip.startSec + dur;
          }
          _statusMessage =
              'Reference video has no scratch audio — snapped ${audioLayersToSync.length} audio track(s) to exact start of "${refClip.name}" (Ctrl+Z Undo)';
          _showStatusCard = true;
        });
        return;
      }

      // If external audio started BEFORE the video (negative start), shift BOTH forward so nothing clips < 0s!
      double minPlanned = refClip.startSec;
      for (final st in plannedStarts.values) {
        if (st < minPlanned) minPlanned = st;
      }
      final globalShift = minPlanned < 0.0 ? -minPlanned : 0.0;

      _pushHistory();
      setState(() {
        if (globalShift > 0.001) {
          refClip.startSec += globalShift;
        }
        for (final entry in plannedStarts.entries) {
          final aud = entry.key;
          final dur = (aud.endSec - aud.startSec).clamp(0.4, 99999.0).toDouble();
          final newStart = (entry.value + globalShift).clamp(0.0, 99999.0).toDouble();
          aud.startSec = newStart;
          aud.endSec = newStart + dur;
        }
        if (muteScratchV1 && refClip.hasAudio) {
          refClip.isAudioMuted = true;
          if (_activePreviewClip?.id == refClip.id) {
            _player.setVolume(0.0);
          }
        }
        final avgConf = confidences.isEmpty
            ? 0
            : ((confidences.reduce((a, b) => a + b) / confidences.length) * 100)
                .round();
        final firstAud = plannedStarts.keys.first;
        _statusMessage =
            'Synced "${firstAud.name}" with "${refClip.name}" @ ${firstAud.startSec.toStringAsFixed(2)}s ($avgConf% waveform match • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('Synchronize Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// Premiere Pro Alt+Drag Duplicate: leaves an exact stationary copy behind while user drags the clip!
  void _altDuplicateClip(VideoClipItem clip) {
    _pushHistory();
    final cloneId = 'altc_${DateTime.now().microsecondsSinceEpoch}';
    final stationaryCopy = clip.copy(newId: cloneId, newStartSec: clip.startSec);
    _copyEffectsTo(clip.id, cloneId);
    setState(() {
      _clips.add(stationaryCopy);
      _selectedClipId = clip.id;
      _statusMessage = 'Alt+Drag Duplicated "${clip.name}"';
    });
  }

  /// Premiere Pro Alt+Drag Duplicate for V2+/A1+ Layers: leaves a stationary copy behind on same trackLane!
  void _altDuplicateLayer(TimelineLayer layer) {
    _pushHistory();
    final cloneId = 'altl_${DateTime.now().microsecondsSinceEpoch}';
    final stationaryCopy =
        _cloneLayerObject(layer, newId: cloneId, newStartSec: layer.startSec);
    _copyEffectsTo(layer.id, cloneId);
    setState(() {
      _layers.add(stationaryCopy);
      _layerStyles[cloneId] = (_layerStyles[layer.id] ?? LayerStyle()).copy();
      final fam = _layerFontFamilies[layer.id];
      if (fam != null) _layerFontFamilies[cloneId] = fam;
      _selectedLayerId = layer.id;
      _statusMessage = 'Alt+Drag Duplicated "${layer.name}"';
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

  List<double> _multiplyColorMatrices(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0.0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        out[row * 5 + col] = a[row * 5 + 0] * b[0 * 5 + col] +
            a[row * 5 + 1] * b[1 * 5 + col] +
            a[row * 5 + 2] * b[2 * 5 + col] +
            a[row * 5 + 3] * b[3 * 5 + col];
      }
      out[row * 5 + 4] = a[row * 5 + 0] * b[4] +
          a[row * 5 + 1] * b[9] +
          a[row * 5 + 2] * b[14] +
          a[row * 5 + 3] * b[19] +
          a[row * 5 + 4];
    }
    return out;
  }

  List<double> _buildColorMatrix() {
    const identity = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    if (_colorBeforeAfter) return identity;

    final s = _saturation, c = _contrast, b = _brightness * 255.0;
    final sr = (1.0 - s) * 0.2126,
        sg = (1.0 - s) * 0.7152,
        sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - c) + b;
    final wShift = _colorWarmth * 28.0;
    final baseMat = <double>[
      (sr + s) * c, sg * c, sb * c, 0, t + wShift,
      sr * c, (sg + s) * c, sb * c, 0, t + (wShift * 0.15),
      sr * c, sg * c, (sb + s) * c, 0, t - wShift,
      0, 0, 0, 1, 0,
    ];

    final lutMat = _activeLutPreviewMatrix;
    if (lutMat == null || lutMat.length != 20) return baseMat;

    final alpha = _lutIntensity.clamp(0.0, 1.0);
    final blendedLut = List<double>.generate(
      20,
      (i) => identity[i] * (1.0 - alpha) + lutMat[i] * alpha,
    );
    return _multiplyColorMatrices(blendedLut, baseMat);
  }


  /// Extracts & caches a fast still frame from a video clip's start or end seam
  /// so even Video-to-Video transitions play smoothly in real-time Live Preview!
  void _ensureVideoSeamFrame(VideoClipItem clip, {required bool isEndFrame}) {
    if (_isImageClip(clip) || !File(clip.path).existsSync()) return;
    final sampleSec = isEndFrame
        ? (clip.trimStartSec + clip.durationSec - 0.08)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble()
        : clip.trimStartSec.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)).toDouble();
    final key = '${clip.id}_${isEndFrame ? "end" : "start"}_${sampleSec.toStringAsFixed(2)}';
    if (_transitionSeamFrameCache.containsKey(key) ||
        _transitionSeamFrameLoading.contains(key)) {
      return;
    }
    _transitionSeamFrameLoading.add(key);
    () async {
      try {
        final cacheDir = Directory(
          p.join(Directory.systemTemp.path, 'ff_studio_tr_frames'),
        );
        if (!cacheDir.existsSync()) cacheDir.createSync(recursive: true);
        final outFile = p.join(
          cacheDir.path,
          'tr_${key.hashCode.abs()}.jpg',
        );
        final res = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          sampleSec.toStringAsFixed(3),
          '-i',
          clip.path,
          '-frames:v',
          '1',
          '-vf',
          'scale=720:-2:flags=bilinear',
          '-q:v',
          '4',
          outFile,
        ]).timeout(const Duration(seconds: 6));
        if (res.exitCode == 0 && File(outFile).existsSync()) {
          _transitionSeamFrameCache[key] = outFile;
          if (mounted) setState(() {});
        }
      } catch (_) {
      } finally {
        _transitionSeamFrameLoading.remove(key);
      }
    }();
  }

  /// Detects if playhead [t] is currently inside an assigned Cut Transition zone between two V1 clips!
  ({
    int cutIdx,
    VideoClipItem clipA,
    VideoClipItem clipB,
    String trId,
    double progress,
  })? _activeTransitionAtTime(double t) {
    if (_clips.length < 2 || _perCutTransitions.isEmpty) return null;
    final sorted = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    for (int i = 0; i < sorted.length - 1; i++) {
      final trId = _perCutTransitions[i];
      if (trId == null || trId.isEmpty || trId == 'none') continue;
      final clipA = sorted[i];
      final clipB = sorted[i + 1];
      final gapSec = clipB.startSec - clipA.endSec;
      if (gapSec > 2.5 || gapSec < -0.5) continue;

      final seamSec = (gapSec >= -0.2 && gapSec <= 2.5)
          ? ((clipA.endSec + clipB.startSec) / 2.0)
          : clipA.endSec;
      final rawDur = _perCutDurations[i] ?? _transitionDuration;
      final maxAllowed =
          math.min(clipA.durationSec, clipB.durationSec) * 0.90;
      final dur = rawDur.clamp(0.15, maxAllowed.clamp(0.15, 4.0)).toDouble();
      final start = seamSec - (dur / 2.0);
      final end = seamSec + (dur / 2.0);

      if (t >= start && t <= end) {
        final pVal = ((t - start) / dur).clamp(0.0, 1.0).toDouble();
        return (
          cutIdx: i,
          clipA: clipA,
          clipB: clipB,
          trId: trId,
          progress: pVal,
        );
      }
    }
    return null;
  }

  /// Builds a single V1 media widget (Image or active Video / cached seam still) for live transition compositing
  Widget _buildTransitionMediaSide(
    VideoClipItem clip,
    BoxFit fitMode, {
    required bool isEndFrame,
  }) {
    if (!File(clip.path).existsSync()) {
      return const ColoredBox(color: Colors.black);
    }
    if (_isImageClip(clip)) {
      return SizedBox.expand(
        child: Image.file(
          File(clip.path),
          fit: fitMode,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    if (_playingClipId == clip.id && _previewPath == clip.path) {
      return SizedBox.expand(
        child: Video(
          controller: _videoController,
          fit: fitMode,
          controls: (state) => const SizedBox.shrink(),
        ),
      );
    }
    final sampleSec = isEndFrame
        ? (clip.trimStartSec + clip.durationSec - 0.08)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble()
        : clip.trimStartSec
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble();
    final key =
        '${clip.id}_${isEndFrame ? "end" : "start"}_${sampleSec.toStringAsFixed(2)}';
    final cachedPath = _transitionSeamFrameCache[key];
    if (cachedPath != null && File(cachedPath).existsSync()) {
      return SizedBox.expand(
        child: Image.file(
          File(cachedPath),
          fit: fitMode,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    _ensureVideoSeamFrame(clip, isEndFrame: isEndFrame);
    return const ColoredBox(color: Colors.black);
  }

  /// Renders REAL-TIME 60 FPS GPU Live Transition Preview for ALL 44 FFmpeg xfade transition types!
  Widget _buildLiveTransitionPreview({
    required VideoClipItem clipA,
    required VideoClipItem clipB,
    required String trId,
    required double progress,
    required BoxFit fitMode,
  }) {
    final pRaw = progress.clamp(0.0, 1.0).toDouble();
    final pSmooth = pRaw * pRaw * (3.0 - 2.0 * pRaw); // cubic ease-in-out
    final widgetA = _buildTransitionMediaSide(clipA, fitMode, isEndFrame: true);
    final widgetB = _buildTransitionMediaSide(clipB, fitMode, isEndFrame: false);

    // 1. Fade Black / White / Grays (2-phase dip through color)
    if (trId == 'fadeblack' || trId == 'fadewhite' || trId == 'fadegrays') {
      final dipColor = trId == 'fadewhite'
          ? Colors.white
          : (trId == 'fadegrays' ? const Color(0xFF808080) : Colors.black);
      final showB = pRaw >= 0.5;
      final dipAlpha = showB
          ? ((1.0 - ((pRaw - 0.5) * 2.0)).clamp(0.0, 1.0))
          : ((pRaw * 2.0).clamp(0.0, 1.0));
      return Stack(
        fit: StackFit.expand,
        children: [
          showB ? widgetB : widgetA,
          ColoredBox(color: dipColor.withOpacity(dipAlpha)),
        ],
      );
    }

    // 2. Slides & Smooth Slides (Dual-Clip FractionalTranslation)
    if (trId == 'slideleft' ||
        trId == 'slideright' ||
        trId == 'slideup' ||
        trId == 'slidedown' ||
        trId == 'smoothleft' ||
        trId == 'smoothright' ||
        trId == 'smoothup' ||
        trId == 'smoothdown') {
      final isSmooth = trId.startsWith('smooth');
      final t = isSmooth ? pSmooth : pRaw;
      late Offset offA;
      late Offset offB;
      if (trId.endsWith('left')) {
        offA = Offset(-t, 0);
        offB = Offset(1.0 - t, 0);
      } else if (trId.endsWith('right')) {
        offA = Offset(t, 0);
        offB = Offset(t - 1.0, 0);
      } else if (trId.endsWith('up')) {
        offA = Offset(0, -t);
        offB = Offset(0, 1.0 - t);
      } else {
        offA = Offset(0, t);
        offB = Offset(0, t - 1.0);
      }
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            FractionalTranslation(translation: offA, child: widgetA),
            FractionalTranslation(translation: offB, child: widgetB),
          ],
        ),
      );
    }

    // 3. Zoom In Punch
    if (trId == 'zoomin') {
      final scaleA = 1.0 + (pSmooth * 0.45);
      final scaleB = 1.25 - (pSmooth * 0.25);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.scale(scale: scaleA, child: widgetA),
            Opacity(
              opacity: pSmooth,
              child: Transform.scale(scale: scaleB, child: widgetB),
            ),
          ],
        ),
      );
    }

    // 4. Blur Morph / Pixelize / Distance
    if (trId == 'hblur' || trId == 'pixelize' || trId == 'distance') {
      final sigma = (math.sin(pRaw * math.pi) * (trId == 'hblur' ? 16.0 : 10.0))
          .clamp(0.0, 20.0);
      return ClipRect(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: trId == 'hblur' ? (sigma * 0.25) : sigma,
            tileMode: TileMode.clamp,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              widgetA,
              Opacity(opacity: pSmooth, child: widgetB),
            ],
          ),
        ),
      );
    }

    // 5. Squeeze Horizontal / Vertical
    if (trId == 'squeezeh' || trId == 'squeezev') {
      final isH = trId == 'squeezeh';
      final sA = (1.0 - pSmooth).clamp(0.01, 1.0);
      final sB = pSmooth.clamp(0.01, 1.0);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform(
              alignment: isH ? Alignment.centerLeft : Alignment.topCenter,
              transform: Matrix4.diagonal3Values(
                isH ? sA : 1.0,
                isH ? 1.0 : sA,
                1.0,
              ),
              child: widgetA,
            ),
            Transform(
              alignment: isH ? Alignment.centerRight : Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(
                isH ? sB : 1.0,
                isH ? 1.0 : sB,
                1.0,
              ),
              child: widgetB,
            ),
          ],
        ),
      );
    }

    // 6. All Geometric Wipes, Diagonals, Circles, Barn Doors, Slices & Radial Clock Wipe!
    const clippedModes = {
      'wipeleft', 'wiperight', 'wipeup', 'wipedown',
      'wipetl', 'wipetr', 'wipebl', 'wipebr',
      'diagtl', 'diagtr', 'diagbl', 'diagbr',
      'hlslice', 'hrslice', 'hlwind', 'hrwind',
      'horzopen', 'horzclose', 'vertopen', 'vertclose',
      'circleopen', 'circleclose', 'circlecrop', 'rectcrop', 'radial',
    };
    if (clippedModes.contains(trId)) {
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            widgetA,
            ClipPath(
              clipper: _TransitionClipper(trId: trId, progress: pSmooth),
              child: widgetB,
            ),
          ],
        ),
      );
    }

    // Default: Smooth Crossfade / Dissolve
    return Stack(
      fit: StackFit.expand,
      children: [
        widgetA,
        Opacity(opacity: pSmooth, child: widgetB),
      ],
    );
  }

  VideoClipItem? _clipAtTime(double t) {
    for (final c in _clips) {
      if (t >= c.startSec - 0.02 && t < c.endSec - 0.01) {
        return c;
      }
    }
    for (final c in _clips) {
      if (t >= c.startSec - 0.02 && t <= c.endSec + 0.02) {
        return c;
      }
    }
    return null;
  }

  VideoClipItem? _currentPlayingClip() {
    if (_playingClipId != null) {
      for (final c in _clips) {
        if (c.id == _playingClipId) return c;
      }
    }
    final atPlayhead = _clipAtTime(_currentSec);
    if (atPlayhead != null) return atPlayhead;
    if (_previewPath != null) {
      for (final c in _clips) {
        if (c.path == _previewPath) return c;
      }
    }
    return _clips.isNotEmpty ? _clips.first : null;
  }

  VideoClipItem? _nextClipAfter(double afterSec, {String? excludeId}) {
    final sorted = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    for (final c in sorted) {
      if (excludeId != null && c.id == excludeId) continue;
      if (c.startSec >= afterSec - 0.08) return c;
    }
    return null;
  }

  Future<void> _advancePlaybackAfterClip(VideoClipItem finishedClip) async {
    if (_isSwitchingClip || !mounted || !_isPlaying) return;
    final nextClip = _nextClipAfter(finishedClip.endSec, excludeId: finishedClip.id);
    if (nextClip != null) {
      // Seamless handoff if next clip sits immediately after finishedClip
      if (nextClip.startSec <= finishedClip.endSec + 0.15) {
        setState(() {
          _currentPos =
              Duration(milliseconds: (nextClip.startSec * 1000).round());
        });
        await _loadPreview(
          nextClip.path,
          autoPlay: true,
          clipId: nextClip.id,
          seekLocalSec: nextClip.trimStartSec,
        );
        return;
      }
      // Gap between clips -> pause video and let virtual timer cross the gap into nextClip
      await _player.pause();
      setState(() {
        _currentPos =
            Duration(milliseconds: (finishedClip.endSec * 1000).round());
      });
      _startVirtualPlayback();
      return;
    }

    // No more clips on V1 -> if captions/layers extend further, finish with virtual timer
    final endSec = _playableTimelineEndSec;
    if (endSec > finishedClip.endSec + 0.25) {
      await _player.pause();
      _startVirtualPlayback();
      return;
    }

    _stopVirtualPlayback();
    await _player.pause();
    if (mounted) {
      setState(() {
        _currentPos =
            Duration(milliseconds: (finishedClip.endSec * 1000).round());
        _isPlaying = false;
      });
    }
  }

  Future<void> _loadPreview(
    String path, {
    bool autoPlay = false,
    String? clipId,
    double seekLocalSec = 0.0,
  }) async {
    if (!File(path).existsSync()) return;
    final wasEmpty = _previewPath == null;
    _isSwitchingClip = true;
    _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 450));
    setState(() {
      _previewPath = path;
      if (clipId != null) {
        _playingClipId = clipId;
      } else {
        for (final c in _clips) {
          if (c.path == path) {
            _playingClipId = c.id;
            break;
          }
        }
      }
    });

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

    if (_isImagePath(path)) {
      try {
        await _player.pause();
        if (autoPlay && mounted) {
          _startVirtualPlayback();
        }
      } finally {
        _isSwitchingClip = false;
      }
      return;
    }

    try {
      await WidgetsBinding.instance.endOfFrame;
      if (wasEmpty) {
        await Future.delayed(const Duration(milliseconds: 120));
      }
      if (!mounted || _previewPath != path) return;

      await _player.open(Media(path), play: autoPlay);
      final activeClip = _currentPlayingClip();
      final effVol = (activeClip != null &&
              (!activeClip.hasAudio || activeClip.isAudioMuted))
          ? 0.0
          : (_volume * (activeClip?.volume ?? 1.0)).clamp(0.0, 100.0).toDouble();
      await _player.setVolume(effVol);
      if (activeClip != null && (activeClip.speed - 1.0).abs() > 0.01) {
        await _player.setRate(activeClip.speed);
      }
      if (seekLocalSec > 0.05) {
        await Future.delayed(const Duration(milliseconds: 60));
        if (!mounted || _previewPath != path) return;
        await _player.seek(Duration(milliseconds: (seekLocalSec * 1000).round()));
      }
      if (autoPlay && mounted) {
        setState(() => _isPlaying = true);
      }
    } finally {
      _isSwitchingClip = false;
    }
  }

  void _stopVirtualPlayback() {
    _virtualPlayTimer?.cancel();
    _virtualPlayTimer = null;
  }

  double get _playableTimelineEndSec {
    double maxEnd = (_clips.isEmpty && _previewPath != null)
        ? (_totalDur.inMilliseconds / 1000.0)
        : 0.0;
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
    for (final tr in _extraCaptionTracks) {
      for (final cap in tr.captions) {
        if (cap.endSec > maxEnd) maxEnd = cap.endSec;
      }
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
      final nextSec = nextMs / 1000.0;
      final maxMs = (endSec * 1000).round();

      // Hand off to real video player when entering a V1 VIDEO clip; keep virtual timer for V1 IMAGE / Black Video clips!
      if (_clips.isNotEmpty && !_isSwitchingClip) {
        final enteredClip = _clipAtTime(nextSec);
        if (enteredClip != null) {
          if (_isImageClip(enteredClip) || _isBlackVideoClip(enteredClip)) {
            if (_playingClipId != enteredClip.id || _previewPath != enteredClip.path) {
              _playingClipId = enteredClip.id;
              _previewPath = enteredClip.path;
            }
          } else if (enteredClip.sourceDurationSec >= enteredClip.durationSec - 0.15) {
            timer.cancel();
            _virtualPlayTimer = null;
            setState(() => _currentPos = Duration(milliseconds: nextMs));
            final localSec = (nextSec - enteredClip.startSec + enteredClip.trimStartSec)
                .clamp(0.0, math.max<double>(0.0, enteredClip.sourceDurationSec - 0.05))
                .toDouble();
            _loadPreview(
              enteredClip.path,
              autoPlay: true,
              clipId: enteredClip.id,
              seekLocalSec: localSec,
            );
            return;
          }
        }
      }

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

    // 1. Multi-Clip V1 Timeline Playback (Handles 1, 2, or N sequential clips + gaps!)
    if (_clips.isNotEmpty) {
      final endSec = _playableTimelineEndSec;
      double playAtSec = _currentSec;
      if (playAtSec >= endSec - 0.08) {
        playAtSec = 0.0;
        setState(() => _currentPos = Duration.zero);
      }

      final clip = _clipAtTime(playAtSec);
      if (clip != null) {
        if (_isImageClip(clip)) {
          await _player.pause();
          setState(() {
            _playingClipId = clip.id;
            _previewPath = clip.path;
          });
          _startVirtualPlayback();
          return;
        }
        final isStretchedBlack =
            clip.durationSec > clip.sourceDurationSec + 0.35;
        final rawLocal = playAtSec - clip.startSec + clip.trimStartSec;
        final localSec = (isStretchedBlack && clip.sourceDurationSec > 0.2
            ? (rawLocal % clip.sourceDurationSec)
            : rawLocal.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)))
            .toDouble();

        final needsSwitch = _previewPath != clip.path ||
            _playingClipId != clip.id ||
            _player.state.playlist.medias.isEmpty;

        if (isStretchedBlack) {
          _startVirtualPlayback();
        }
        if (needsSwitch) {
          await _loadPreview(
            clip.path,
            autoPlay: true,
            clipId: clip.id,
            seekLocalSec: localSec,
          );
        } else {
          _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
          await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
          final effVol = (!clip.hasAudio || clip.isAudioMuted)
              ? 0.0
              : (_volume * clip.volume).clamp(0.0, 100.0).toDouble();
          await _player.setVolume(effVol);
          await _player.setRate(clip.speed);
          setState(() => _isPlaying = true);
          await _player.play();
        }
        return;
      }

      // Playhead is in a gap between clips -> run virtual timer until next clip
      _startVirtualPlayback();
      return;
    }

    // 2. Fallback: Audio-only or single preview file without V1 clips
    String? targetPath = _previewPath;
    if (targetPath == null) {
      for (final l in _layers) {
        if (l.type == 'audio' && File(l.content).existsSync()) {
          targetPath = l.content;
          break;
        }
      }
    }
    if (targetPath == null || !File(targetPath).existsSync()) {
      if (_hasTimelineContent) {
        _startVirtualPlayback();
      }
      return;
    }

    final hasLoadedMedia = _player.state.playlist.medias.isNotEmpty;
    if (!hasLoadedMedia) {
      await _loadPreview(targetPath, autoPlay: true);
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
    final wasPlaying = _isPlaying;
    _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 350));
    if (mounted) {
      setState(() {
        _currentPos = Duration(milliseconds: (clamped * 1000).round());
      });
    }

    if (_clips.isNotEmpty) {
      final clip = _clipAtTime(clamped);
      if (clip != null) {
        if (_isImageClip(clip)) {
          await _player.pause();
          if (mounted) {
            setState(() {
              _playingClipId = clip.id;
              _previewPath = clip.path;
            });
          }
          return;
        }
        final rawLocal = clamped - clip.startSec + clip.trimStartSec;
        final localSec = ((clip.durationSec > clip.sourceDurationSec + 0.35 &&
                clip.sourceDurationSec > 0.2)
            ? (rawLocal % clip.sourceDurationSec)
            : rawLocal.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)))
            .toDouble();

        if (_previewPath != clip.path ||
            _playingClipId != clip.id ||
            _player.state.playlist.medias.isEmpty) {
          await _loadPreview(
            clip.path,
            autoPlay: wasPlaying,
            clipId: clip.id,
            seekLocalSec: localSec,
          );
        } else {
          await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
        }
        return;
      } else {
        await _player.pause();
        return;
      }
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
    if (_previewPath == null && !_hasTimelineContent) return;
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

  /// Instant 0-Second Non-Destructive Split at current Playhead (`Ctrl+B` or Toolbar Split)!
  Future<void> _runBladeSplit() async {
    if (_isProcessing) return;
    final splitSec = _currentSec;
    if (_selectedLayer != null &&
        _selectedLayer!.type != 'empty_video' &&
        _selectedLayer!.type != 'empty_audio' &&
        splitSec > _selectedLayer!.startSec + 0.15 &&
        splitSec < _selectedLayer!.endSec - 0.15) {
      _handleRazorSplitAt(splitSec, targetLayerId: _selectedLayer!.id);
      return;
    }
    if (_selectedCaption != null &&
        splitSec > _selectedCaption!.startSec + 0.15 &&
        splitSec < _selectedCaption!.endSec - 0.15) {
      _handleRazorSplitAt(splitSec, targetCaptionId: _selectedCaption!.id);
      return;
    }
    VideoClipItem? targetClip;
    if (_selectedClip != null &&
        splitSec > _selectedClip!.startSec + 0.15 &&
        splitSec < _selectedClip!.endSec - 0.15) {
      targetClip = _selectedClip;
    } else {
      for (final c in _clips) {
        if (splitSec > c.startSec + 0.15 && splitSec < c.endSec - 0.15) {
          targetClip = c;
          break;
        }
      }
    }
    if (targetClip != null) {
      _handleRazorSplitAt(splitSec, targetClipId: targetClip.id);
      return;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          splitSec > l.startSec + 0.15 &&
          splitSec < l.endSec - 0.15) {
        _handleRazorSplitAt(splitSec, targetLayerId: l.id);
        return;
      }
    }
    _setStatus(
      'Move Playhead inside a clip (or select Razor Tool [C] and click anywhere on a clip to cut instantly!).',
    );
  }

  /// Premiere Pro-Style Instant 0-Second Non-Destructive Razor Split!
  void _handleRazorSplitAt(
    double splitSec, {
    String? targetClipId,
    String? targetLayerId,
    String? targetCaptionId,
    bool cutAllTracks = false,
  }) {
    if (_isProcessing) return;
    const minSlice = 0.15;
    int cutCount = 0;
    String? newlySelectedClipId;
    String? newlySelectedLayerId;

    final clipsToCut = _clips.where((c) {
      if (!cutAllTracks && targetClipId != null && c.id != targetClipId) {
        return false;
      }
      if (!cutAllTracks && targetClipId == null) return false;
      return splitSec > (c.startSec + minSlice) &&
          splitSec < (c.endSec - minSlice);
    }).toList();

    final layersToCut = _layers.where((l) {
      if (l.type == 'empty_video' || l.type == 'empty_audio' || l.type == 'nest') {
        return false;
      }
      if (!cutAllTracks && targetLayerId != null && l.id != targetLayerId) {
        return false;
      }
      if (!cutAllTracks && targetLayerId == null) return false;
      return splitSec > (l.startSec + minSlice) &&
          splitSec < (l.endSec - minSlice);
    }).toList();

    final capsToCut = <({List<CaptionItem> list, CaptionItem cap})>[];
    void scanCapList(List<CaptionItem> list) {
      for (final cap in list) {
        if (!cutAllTracks &&
            targetCaptionId != null &&
            cap.id != targetCaptionId) {
          continue;
        }
        if (!cutAllTracks && targetCaptionId == null) continue;
        if (splitSec > (cap.startSec + 0.12) &&
            splitSec < (cap.endSec - 0.12)) {
          capsToCut.add((list: list, cap: cap));
        }
      }
    }
    scanCapList(_captions);
    for (final tr in _extraCaptionTracks) {
      scanCapList(tr.captions);
    }

    if (clipsToCut.isEmpty && layersToCut.isEmpty && capsToCut.isEmpty) {
      _setStatus(
        'Click further inside the clip (at least 0.15s away from clip edges) to split.',
      );
      return;
    }

    _pushHistory();
    final stamp = DateTime.now().microsecondsSinceEpoch;

    setState(() {
      for (int i = 0; i < clipsToCut.length; i++) {
        final orig = clipsToCut[i];
        final idx = _clips.indexWhere((c) => c.id == orig.id);
        if (idx == -1) continue;

        final leftDur = (splitSec - orig.startSec)
            .clamp(0.1, orig.durationSec - 0.1)
            .toDouble();
        final rightDur = (orig.durationSec - leftDur)
            .clamp(0.1, 99999.0)
            .toDouble();
        final isImgOrBlack = _isImageClip(orig) || _isBlackVideoClip(orig);

        final rightId = '${orig.id}_r_${stamp}_$i';
        final rightClip = orig.copy(
          newId: rightId,
          newStartSec: splitSec,
        );
        rightClip.durationSec = rightDur;
        rightClip.trimStartSec = isImgOrBlack
            ? 0.0
            : (orig.trimStartSec + leftDur)
                .clamp(0.0, math.max<double>(0.0, orig.sourceDurationSec - 0.1))
                .toDouble();
        rightClip.sourceDurationSec = orig.sourceDurationSec;

        orig.durationSec = leftDur;
        _copyEffectsTo(orig.id, rightId);
        _clips.insert(idx + 1, rightClip);
        newlySelectedClipId = rightId;
        cutCount++;
      }

      for (int i = 0; i < layersToCut.length; i++) {
        final orig = layersToCut[i];
        final idx = _layers.indexWhere((l) => l.id == orig.id);
        if (idx == -1) continue;

        final origEnd = orig.endSec;
        final leftDur = (splitSec - orig.startSec).clamp(0.05, 99999.0).toDouble();
        final rightId = '${orig.id}_lr_${stamp}_$i';
        final rightLayer = _cloneLayerObject(
          orig,
          newId: rightId,
          newStartSec: splitSec,
        );
        rightLayer.startSec = splitSec;
        rightLayer.endSec = origEnd;
        rightLayer.sourceOffsetSec = orig.sourceOffsetSec + leftDur;
        rightLayer.sourceDurationSec = orig.sourceDurationSec;
        orig.endSec = splitSec;

        _layerStyles[rightId] = (_layerStyles[orig.id] ?? LayerStyle()).copy();
        final fam = _layerFontFamilies[orig.id];
        if (fam != null) _layerFontFamilies[rightId] = fam;
        _copyEffectsTo(orig.id, rightId);

        _layers.insert(idx + 1, rightLayer);
        newlySelectedLayerId = rightId;
        cutCount++;
      }

      for (int i = 0; i < capsToCut.length; i++) {
        final item = capsToCut[i];
        final cap = item.cap;
        final list = item.list;
        final idx = list.indexWhere((c) => c.id == cap.id);
        if (idx == -1) continue;

        final dur = (cap.endSec - cap.startSec).clamp(0.1, 99999.0);
        final ratio = ((splitSec - cap.startSec) / dur).clamp(0.15, 0.85);
        final words = cap.text
            .replaceAll('\n', ' ')
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        String leftText = cap.text.trim();
        String rightText = cap.text.trim();
        if (words.length >= 2) {
          final splitW = (words.length * ratio).round().clamp(1, words.length - 1);
          leftText = words.sublist(0, splitW).join(' ');
          rightText = words.sublist(splitW).join(' ');
        }
        final origEnd = cap.endSec;
        cap.endSec = splitSec;
        cap.text = leftText;
        list.insert(
          idx + 1,
          CaptionItem(
            id: 'cap_rz_${stamp}_$i',
            startSec: splitSec,
            endSec: origEnd,
            text: rightText,
          ),
        );
        _captionListRev++;
        cutCount++;
      }

      if (newlySelectedClipId != null) {
        _selectedClipId = newlySelectedClipId;
        _selectedLayerId = null;
        _selectedCaptionId = null;
      } else if (newlySelectedLayerId != null) {
        _selectedLayerId = newlySelectedLayerId;
        _selectedClipId = null;
        _selectedCaptionId = null;
      }

      final tStr = _formatDuration(
        Duration(milliseconds: (splitSec * 1000).round()),
      );
      _statusMessage = cutAllTracks
          ? 'Razor Split ALL Tracks: $cutCount cut(s) at $tStr (Instant • Ctrl+Z Undo)'
          : 'Instant Non-Destructive Split at $tStr ($cutCount cut • Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style Ripple Delete for V1 Clip (removes clip & closes gap across downstream tracks!)
  void _rippleDeleteClip(VideoClipItem clip) {
    if (_isProcessing) return;
    final idx = _clips.indexWhere((c) => c.id == clip.id);
    if (idx == -1) return;

    final delStart = clip.startSec;
    final delEnd = clip.endSec;
    final shiftDur = (delEnd - delStart).clamp(0.0, 99999.0).toDouble();

    _pushHistory();
    setState(() {
      _clips.removeAt(idx);
      for (final c in _clips) {
        if (c.startSec >= delEnd - 0.05) {
          c.startSec = (c.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      for (final l in _layers) {
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        if (l.startSec >= delEnd - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      void shiftCaps(List<CaptionItem> list) {
        for (final cap in list) {
          if (cap.startSec >= delEnd - 0.05) {
            final dur = cap.endSec - cap.startSec;
            cap.startSec =
                (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            cap.endSec = cap.startSec + dur;
          }
        }
      }
      shiftCaps(_captions);
      for (final tr in _extraCaptionTracks) {
        shiftCaps(tr.captions);
      }
      for (final mk in _markers) {
        if (mk.timeSec >= delEnd - 0.05) {
          mk.timeSec = (mk.timeSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }

      if (_selectedClipId == clip.id) {
        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
      }
      if (_clips.isEmpty) {
        _previewPath = null;
        _videoResolutionBadge = '';
        _player.stop();
      }
      _captionListRev++;
      _statusMessage =
          'Ripple Deleted "${clip.name}" — closed ${shiftDur.toStringAsFixed(1)}s gap (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style Ripple Delete for V2+/A1/A2+ Layer
  void _rippleDeleteLayer(int idx) {
    if (_isProcessing || idx < 0 || idx >= _layers.length) return;
    final target = _layers[idx];
    if (target.type == 'empty_video' || target.type == 'empty_audio') return;

    final delEnd = target.endSec;
    final shiftDur = (target.endSec - target.startSec).clamp(0.0, 99999.0).toDouble();
    final isAudio = target.type == 'audio';
    final isA1 = isAudio && target.position == 'a1';
    final lane = target.trackLane;

    _pushHistory();
    setState(() {
      _layers.removeAt(idx);
      _layerStyles.remove(target.id);
      _layerFontFamilies.remove(target.id);
      if (_selectedLayerId == target.id) _selectedLayerId = null;

      for (final l in _layers) {
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        final lIsAudio = l.type == 'audio';
        final lIsA1 = lIsAudio && l.position == 'a1';
        final sameTrack = (isA1 && lIsA1) ||
            (!isA1 && !lIsA1 && lIsAudio == isAudio && l.trackLane == lane);
        if (sameTrack && l.startSec >= delEnd - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      _statusMessage =
          'Ripple Deleted "${target.name}" — closed ${shiftDur.toStringAsFixed(1)}s gap (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style "Ripple Delete Gap" — right-click empty gap on V1 to close it instantly!
  void _rippleDeleteGap(double gapStartSec, double gapEndSec) {
    if (_isProcessing) return;
    final shiftDur = (gapEndSec - gapStartSec).clamp(0.0, 99999.0).toDouble();
    if (shiftDur < 0.05) return;

    _pushHistory();
    setState(() {
      for (final c in _clips) {
        if (c.startSec >= gapEndSec - 0.05) {
          c.startSec = (c.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      for (final l in _layers) {
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        if (l.startSec >= gapEndSec - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      for (final cap in _captions) {
        if (cap.startSec >= gapEndSec - 0.05) {
          final dur = cap.endSec - cap.startSec;
          cap.startSec =
              (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
          cap.endSec = cap.startSec + dur;
        }
      }
      for (final tr in _extraCaptionTracks) {
        for (final cap in tr.captions) {
          if (cap.startSec >= gapEndSec - 0.05) {
            final dur = cap.endSec - cap.startSec;
            cap.startSec =
                (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            cap.endSec = cap.startSec + dur;
          }
        }
      }
      for (final mk in _markers) {
        if (mk.timeSec >= gapEndSec - 0.05) {
          mk.timeSec = (mk.timeSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      _captionListRev++;
      _statusMessage =
          'Closed ${shiftDur.toStringAsFixed(1)}s empty gap on Timeline (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }


  /// Premiere Pro-Style Ripple Edit Shift (Tool [B]):
  /// Shifts all downstream clips/layers/captions/markers by [deltaSec] when trimming in Ripple Edit mode!
  void _rippleShiftDownstream(
    double afterSec,
    double deltaSec, {
    String? excludeClipId,
    String? excludeLayerId,
    String? excludeCaptionId,
    bool rippleAllTracks = true,
  }) {
    if (deltaSec.abs() < 0.0005) return;
    setState(() {
      if (rippleAllTracks || excludeClipId != null) {
        for (final c in _clips) {
          if (c.id == excludeClipId) continue;
          if (c.startSec >= afterSec - 0.06) {
            c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          }
        }
      }
      for (final l in _layers) {
        if (l.id == excludeLayerId ||
            l.type == 'empty_video' ||
            l.type == 'empty_audio') {
          continue;
        }
        if (rippleAllTracks && l.startSec >= afterSec - 0.06) {
          if (l.type == 'nest') {
            l.shiftTiming(deltaSec);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      if (rippleAllTracks || excludeCaptionId != null) {
        void shiftCaps(List<CaptionItem> list) {
          for (final cap in list) {
            if (cap.id == excludeCaptionId) continue;
            if (cap.startSec >= afterSec - 0.06) {
              final dur = cap.endSec - cap.startSec;
              cap.startSec =
                  (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
              cap.endSec = cap.startSec + dur;
            }
          }
        }
        shiftCaps(_captions);
        for (final tr in _extraCaptionTracks) {
          shiftCaps(tr.captions);
        }
      }
      if (rippleAllTracks) {
        for (final mk in _markers) {
          if (mk.timeSec >= afterSec - 0.06) {
            mk.timeSec = (mk.timeSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          }
        }
      }
    });
    _markHistoryDirty();
  }

  /// Drops a fresh Text Layer right at [atSec] when clicking with the Type Tool (T)
  void _addTextLayerAtTime(double atSec) {
    if (_isProcessing) return;
    _pushHistory();
    final defaultTxt = _textController.text.trim().isEmpty
        ? 'New Title Text'
        : _textController.text.trim();
    final newLayer = TimelineLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      type: 'text',
      name: defaultTxt,
      content: defaultTxt,
      startSec: atSec.clamp(0.0, 99999.0).toDouble(),
      endSec: (atSec + 4.0).clamp(0.5, 99999.0).toDouble(),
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
      _statusMessage =
          'Added Text "$defaultTxt" at ${atSec.toStringAsFixed(1)}s';
    });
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
    double size = type == 'image' ? 500 : 48;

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
                      Text(type == 'image' ? 'Size (500 = Full Frame):' : 'Font Size:',
                          style: const TextStyle(fontSize: 11)),
                      Text('${size.round()}',
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  Slider(
                    value: size,
                    min: type == 'image' ? 50 : 20,
                    max: type == 'image' ? 2000 : 120,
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
                () {
                  final activeEditFx = <String>[
                    if (_brightness.abs() > 0.005 ||
                        (_contrast - 1.0).abs() > 0.005 ||
                        (_saturation - 1.0).abs() > 0.005 ||
                        _colorWarmth.abs() > 0.01 ||
                        _colorVignette > 0.01 ||
                        _colorSharpen > 0.01)
                      'Pro Color Grade',
                    if (_customLutPath != null)
                      'LUT (${(_lutIntensity * 100).round()}%)',
                    if (_filmGrain > 0.02 || _softGlow > 0.02 || _rgbSplit > 0.02)
                      'Cinematic Film FX',
                    if (_cinematicBarsEnabled)
                      'Cinematic Bars (${(_cinematicBarsRatio * 100).round()}%)',
                    if (_fadeInSec > 0.05 || _fadeOutSec > 0.05)
                      'Fade In/Out',
                    if (_clips.length >= 2 && _perCutTransitions.isNotEmpty)
                      '${_perCutTransitions.length} Transition(s)',
                  ];
                  if (activeEditFx.isEmpty) return const SizedBox.shrink();
                  return Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(24),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: const Color(0xFF06B6D4).withAlpha(110)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            size: 13.5, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Auto-Included: ${activeEditFx.join(' • ')}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFA5F3FC),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }(),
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
      _statusMessage = _clips.length > 1
          ? 'Stitching ${_clips.length} V1 clips + transitions...'
          : 'Exporting ($resLabel)...';
    });
    _syncSpinner();
    Directory? tempStitchDir;
    try {
      String baseVideoPath = activeClip.path;
      double? baseDurOverride = activeClip.durationSec;
      double baseTrimStartOverride = activeClip.trimStartSec;

      if (_clips.length >= 2) {
        final sortedClips = List<VideoClipItem>.from(_clips)
          ..sort((a, b) => a.startSec.compareTo(b.startSec));
        final cutCount = sortedClips.length - 1;
        final cutTransList = [
          for (int i = 0; i < cutCount; i++) _perCutTransitions[i] ?? 'none'
        ];
        final cutDurList = [
          for (int i = 0; i < cutCount; i++)
            _perCutDurations[i] ?? _transitionDuration
        ];
        tempStitchDir = await Directory.systemTemp.createTemp('ff_stitch_');
        final tempStitchedPath = p.join(tempStitchDir.path, 'stitched_v1.mp4');
        baseVideoPath = await FFmpegService.mergeWithTransition(
          sortedClips.map((c) => c.path).toList(),
          transition: 'none',
          duration: _transitionDuration,
          perCutTransitions: cutTransList,
          perCutDurations: cutDurList,
          clipDurations: sortedClips.map((c) => c.durationSec).toList(),
          clipTrimStarts: sortedClips.map((c) => c.trimStartSec).toList(),
          clipAudioMuted: sortedClips
              .map((c) => !c.hasAudio || c.isAudioMuted)
              .toList(),
          customOutputPath: tempStitchedPath,
          onProgress: (val) {
            if (mounted) {
              setState(() {
                _progress = (val * 0.45).clamp(0.0, 0.45);
                _statusMessage =
                    'Rendering ${sortedClips.length} clips + transitions (${(val * 100).round()}%)...';
              });
            }
          },
        );
        baseDurOverride = null;
        baseTrimStartOverride = 0.0;
        if (mounted) {
          setState(() => _statusMessage = 'Finalizing Export ($resLabel)...');
        }
      }

      // Always write final exported MP4 to user's output folder (or source clip's folder), NEVER inside tempStitchDir!
      final exportDir = FFmpegService.customOutputDir ?? p.dirname(activeClip.path);
      final exportBase = p.basenameWithoutExtension(activeClip.path);
      final exportRatioTag = chosenRatio != 'auto'
          ? '_${chosenRatio.replaceAll(':', 'x')}'
          : '';
      final exportResTag = targetHeight != null
          ? '_timeline${exportRatioTag}_${targetHeight}p'
          : '_timeline$exportRatioTag';
      final finalExportPath = p.join(exportDir, '$exportBase$exportResTag.mp4');

      final out = await FFmpegService.exportTimeline(
        baseVideoPath,
        activeLayers,
        layerStyles: _layerStyles,
        captions: _captions,
        captionStyle: _captionStyle,
        extraCaptionTracks: _extraCaptionTracks,
        autoDucking: _autoDucking,
        targetHeight: targetHeight,
        aspectRatioMode: chosenRatio,
        aspectFitMode: chosenFit,
        baseClipDurationSec: baseDurOverride,
        baseClipTrimStartSec: baseTrimStartOverride,
        baseAudioMuted: _clips.length == 1 &&
            (!activeClip.hasAudio || activeClip.isAudioMuted),
        clipEffects: activeFx,
        brightness: _brightness,
        contrast: _contrast,
        saturation: _saturation,
        warmth: _colorWarmth,
        vignette: _colorVignette,
        sharpen: _colorSharpen,
        lutPath: _customLutPath,
        lutIntensity: _lutIntensity,
        cinematicBars: _cinematicBarsEnabled,
        cinematicBarHeight: _cinematicBarsRatio,
        cinematicBarFocus: _cinematicBarsFocus,
        filmGrain: _filmGrain,
        softGlow: _softGlow,
        rgbSplit: _rgbSplit,
        fadeInSec: _fadeInSec,
        fadeOutSec: _fadeOutSec,
        fadeColor: _fadeColor,
        customOutputPath: finalExportPath,
        onProgress: (val) => setState(() => _progress =
            _clips.length >= 2 ? (0.45 + val * 0.55).clamp(0.45, 1.0) : val),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Exported ($resLabel): ${p.basename(out)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      try {
        if (tempStitchDir != null && tempStitchDir.existsSync()) {
          tempStitchDir.deleteSync(recursive: true);
        }
      } catch (_) {}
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
    final sortedClips = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final sortedPaths = sortedClips.map((c) => c.path).toList();
    final cutCount = math.max(0, sortedClips.length - 1);
    final hasAnyAssigned = _perCutTransitions.values
        .any((v) => v.isNotEmpty && v != 'none');
    final cutTransList = withTransition && cutCount > 0
        ? [
            for (int i = 0; i < cutCount; i++)
              hasAnyAssigned
                  ? (_perCutTransitions[i] ?? 'none')
                  : _selectedTransition
          ]
        : null;
    final cutDurList = withTransition && cutCount > 0
        ? [
            for (int i = 0; i < cutCount; i++)
              _perCutDurations[i] ?? _transitionDuration
          ]
        : null;
    final activeTrCount = cutTransList == null
        ? 0
        : cutTransList.where((t) => t != 'none').length;

    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = withTransition
          ? 'Rendering ${sortedClips.length} clips with $activeTrCount transition(s)...'
          : 'Merging ${sortedClips.length} videos...';
    });
    _syncSpinner();
    try {
      final clipDurs = sortedClips.map((c) => c.durationSec).toList();
      final clipTrims = sortedClips.map((c) => c.trimStartSec).toList();
      final output = withTransition
          ? await FFmpegService.mergeWithTransition(
              sortedPaths,
              transition: _selectedTransition,
              duration: _transitionDuration,
              perCutTransitions: cutTransList,
              perCutDurations: cutDurList,
              clipDurations: clipDurs,
              clipTrimStarts: clipTrims,
              onProgress: (val) => setState(() => _progress = val),
            )
          : await FFmpegService.mergeVideos(
              sortedPaths,
              clipDurations: clipDurs,
              clipTrimStarts: clipTrims,
              onProgress: (val) => setState(() => _progress = val),
            );
      _addFileToMediaPool(output);
      setState(() {
        _lastOutputPath = output;
        _statusMessage =
            'Done! Saved & added to Resources: ${p.basename(output)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
      _syncSpinner();
    }
  }

  String get _customColorPresetsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'custom_color_presets.json');
  }

  void _loadCustomColorPresets() {
    try {
      final f = File(_customColorPresetsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is List) {
        final loaded = <_CustomColorGradePreset>[];
        for (final item in decoded) {
          if (item is Map) {
            loaded.add(_CustomColorGradePreset.fromJson(
              Map<String, dynamic>.from(item),
            ));
          }
        }
        if (mounted) {
          setState(() {
            _customColorPresets
              ..clear()
              ..addAll(loaded);
          });
        } else {
          _customColorPresets
            ..clear()
            ..addAll(loaded);
        }
      }
    } catch (_) {}
  }

  void _persistCustomColorPresets() {
    try {
      final f = File(_customColorPresetsFilePath);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(_customColorPresets.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  Future<void> _showSaveCustomColorPresetDialog() async {
    if (_isAnyBusy) return;
    final nameCtrl = TextEditingController(
      text: 'My Grade ${_customColorPresets.length + 1}',
    );
    final savedName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151E32),
        title: const Row(
          children: [
            Icon(Icons.bookmark_add_rounded,
                size: 17, color: Color(0xFF06B6D4)),
            SizedBox(width: 7),
            Text('Save Custom Color Grade Preset',
                style: TextStyle(fontSize: 13)),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Text(
                  'Bright: ${_brightness.toStringAsFixed(2)} • Contrast: ${_contrast.toStringAsFixed(2)} • Sat: ${_saturation.toStringAsFixed(2)}\n'
                  'Warmth: ${(_colorWarmth * 100).round()}% • Vignette: ${(_colorVignette * 100).round()}% • Sharpen: ${_colorSharpen.toStringAsFixed(2)}\n'
                  'Film FX: Grain ${(_filmGrain * 100).round()}% • Glow ${(_softGlow * 100).round()}% • RGB ${(_rgbSplit * 100).round()}%\n'
                  'LUT: ${_customLutPath != null ? "${p.basename(_customLutPath!)} (${(_lutIntensity * 100).round()}%)" : "None"}',
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: Colors.white70,
                    height: 1.4,
                    fontFamily: 'Consolas',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Grade Name (e.g. Channel Look, Dark Mystery)',
                  isDense: true,
                ),
                onSubmitted: (v) {
                  final clean = v.trim();
                  if (clean.isNotEmpty) Navigator.pop(ctx, clean);
                },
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
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isEmpty) return;
              Navigator.pop(ctx, clean);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Grade'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty || !mounted) return;

    final existingIdx = _customColorPresets.indexWhere(
      (p) => p.name.toLowerCase() == savedName.toLowerCase(),
    );
    late String presetId;
    final item = _CustomColorGradePreset(
      id: existingIdx != -1
          ? _customColorPresets[existingIdx].id
          : 'cgrade_${DateTime.now().microsecondsSinceEpoch}',
      name: savedName,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      warmth: _colorWarmth,
      vignette: _colorVignette,
      sharpen: _colorSharpen,
      filmGrain: _filmGrain,
      softGlow: _softGlow,
      rgbSplit: _rgbSplit,
      lutPath: _customLutPath,
      builtInLutId: _selectedBuiltInLutId,
      lutIntensity: _lutIntensity,
    );
    presetId = item.id;

    setState(() {
      if (existingIdx != -1) {
        _customColorPresets[existingIdx] = item;
      } else {
        _customColorPresets.add(item);
      }
      _activeCustomColorPresetId = presetId;
      _statusMessage = 'Saved Custom Color Grade: "$savedName"';
      _showStatusCard = true;
    });
    _persistCustomColorPresets();
  }

  Future<void> _applyCustomColorPreset(_CustomColorGradePreset pr) async {
    if (_isProcessing) return;
    String? resolvedLut = pr.lutPath;
    if (pr.builtInLutId != null && pr.builtInLutId!.isNotEmpty) {
      try {
        resolvedLut = await FFmpegService.ensureBuiltInLutFile(pr.builtInLutId!);
      } catch (_) {}
    }
    List<double>? mat;
    if (resolvedLut != null &&
        resolvedLut.isNotEmpty &&
        File(resolvedLut).existsSync()) {
      mat = await FFmpegService.parseCubeLutPreviewMatrix(resolvedLut);
    } else {
      resolvedLut = null;
    }
    if (!mounted) return;
    _pushHistory();
    setState(() {
      _activeCustomColorPresetId = pr.id;
      _selectedColorPreset = 'Default (Reset)';
      _brightness = pr.brightness;
      _contrast = pr.contrast;
      _saturation = pr.saturation;
      _colorWarmth = pr.warmth;
      _colorVignette = pr.vignette;
      _colorSharpen = pr.sharpen;
      _filmGrain = pr.filmGrain;
      _softGlow = pr.softGlow;
      _rgbSplit = pr.rgbSplit;
      _customLutPath = resolvedLut;
      _selectedBuiltInLutId = pr.builtInLutId;
      _activeLutPreviewMatrix = mat;
      _lutIntensity = pr.lutIntensity;
      _colorBeforeAfter = false;
      _statusMessage = 'Applied Custom Grade "${pr.name}" (Live Preview + Export Ready)';
      _showStatusCard = true;
    });
  }

  void _deleteCustomColorPreset(_CustomColorGradePreset pr) {
    setState(() {
      _customColorPresets.removeWhere((e) => e.id == pr.id);
      if (_activeCustomColorPresetId == pr.id) {
        _activeCustomColorPresetId = null;
      }
      _statusMessage = 'Deleted Custom Grade "${pr.name}"';
    });
    _persistCustomColorPresets();
  }

  Future<void> _handleApplyRetentionPunchZoom() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage =
          'Applying Auto Retention Punch-In (${_punchZoomIntervalSec.round()}s • +${_punchZoomPercent.round()}%)...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.applyRetentionPunchZoom(
        activeClip.path,
        intervalSec: _punchZoomIntervalSec,
        zoomPercent: _punchZoomPercent,
        smooth: _punchZoomSmooth,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Retention Punch-In applied: ${p.basename(out)} (Original kept in Resources • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Retention Punch-In Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  double _computeLiveFadeOpacity() {
    final dur = _clips.isNotEmpty
        ? _playableTimelineEndSec
        : (_totalDur.inMilliseconds / 1000.0);
    if (dur <= 0.1) return 0.0;
    double fadeOp = 0.0;
    if (_fadeInSec > 0.05 && _currentSec < _fadeInSec) {
      fadeOp = math.max(fadeOp, (1.0 - (_currentSec / _fadeInSec)).clamp(0.0, 1.0));
    }
    if (_fadeOutSec > 0.05 && dur > _fadeOutSec && _currentSec > (dur - _fadeOutSec)) {
      fadeOp = math.max(
        fadeOp,
        ((_currentSec - (dur - _fadeOutSec)) / _fadeOutSec).clamp(0.0, 1.0),
      );
    }
    return fadeOp;
  }

  Future<void> _handleAutoColorEnhance() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy || _isAutoAnalyzingColor) return;
    setState(() {
      _isAutoAnalyzingColor = true;
      _statusMessage = 'Analyzing clip exposure, contrast, saturation & white balance...';
      _showStatusCard = true;
    });
    try {
      final res = await FFmpegService.analyzeAutoColorGrade(activeClip.path);
      if (!mounted) return;
      _pushHistory();
      setState(() {
        _selectedColorPreset = 'Default (Reset)';
        _brightness = res.brightness;
        _contrast = res.contrast;
        _saturation = res.saturation;
        _colorWarmth = res.warmth;
        _colorSharpen = res.sharpen;
        _colorBeforeAfter = false;
        _autoColorDiagnosis = res.summary;
        _statusMessage = 'Auto Color Enhanced! ${res.summary} (Preview updated live)';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('Auto Color Enhance Error: $e');
    } finally {
      if (mounted) setState(() => _isAutoAnalyzingColor = false);
    }
  }

  Future<void> _handlePickCustomLut() async {
    if (_isProcessing) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Custom Color LUT (.cube / .3dl)',
      type: FileType.custom,
      allowedExtensions: ['cube', '3dl'],
    );
    if (res == null || res.files.single.path == null) return;
    final lut = res.files.single.path!;
    final mat = await FFmpegService.parseCubeLutPreviewMatrix(lut);
    if (!mounted) return;
    setState(() {
      _customLutPath = lut;
      _selectedBuiltInLutId = null;
      _activeLutPreviewMatrix = mat;
      _colorBeforeAfter = false;
      _statusMessage = mat != null
          ? 'Live LUT Preview Active: ${p.basename(lut)} (Auto-included in Export!)'
          : 'Loaded LUT: ${p.basename(lut)} (Auto-included in Export!)';
      _showStatusCard = true;
    });
  }

  Future<void> _handleSelectBuiltInLut(String lutId, String lutName) async {
    if (_isProcessing) return;
    if (_selectedBuiltInLutId == lutId) {
      setState(() {
        _selectedBuiltInLutId = null;
        _customLutPath = null;
        _activeLutPreviewMatrix = null;
        _statusMessage = 'Cleared built-in LUT.';
      });
      return;
    }
    try {
      final path = await FFmpegService.ensureBuiltInLutFile(lutId);
      final mat = await FFmpegService.parseCubeLutPreviewMatrix(path);
      if (!mounted) return;
      setState(() {
        _selectedBuiltInLutId = lutId;
        _customLutPath = path;
        _activeLutPreviewMatrix = mat;
        _colorBeforeAfter = false;
        _statusMessage =
            'Live LUT Preview: "$lutName" • Adjust Strength & hit Export when ready!';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('LUT Error: $e');
    }
  }

  Future<void> _handleApplyKenBurnsZoom() async {
    if (_isAnyBusy) return;
    final imgLayer = _activeKenBurnsImageLayer;
    final activeClip = _activePreviewClip;
    if (imgLayer == null && activeClip == null) return;

    // 1. IMAGE KEN BURNS (Turns any static Image Layer into a smooth 30fps animated MP4 clip!)
    if (imgLayer != null) {
      final targetDur =
          (imgLayer.endSec - imgLayer.startSec).clamp(1.0, 60.0).toDouble();
      final canvas = FFmpegService.resolveTargetCanvas(
        1080,
        _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode,
      );
      final outW = canvas?.width ?? 1920;
      final outH = canvas?.height ?? 1080;

      setState(() {
        _isProcessing = true;
        _showStatusCard = true;
        _progress = 0.05;
        _statusMessage =
            'Animating Image "${imgLayer.name}" ($_kenBurnsMode • ${targetDur.toStringAsFixed(1)}s)...';
      });
      _syncSpinner();
      try {
        final out = await FFmpegService.applyKenBurnsToImage(
          imgLayer.content,
          durationSec: targetDur,
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          width: outW,
          height: outH,
          fps: 30,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
        if (!mounted) return;
        _addFileToMediaPool(out);

        // Remove the static Image layer and place/replace the animated Ken Burns MP4 on V1!
        final singleBlackClip =
            (_clips.length == 1 && _isBlackVideoClip(_clips.first))
                ? _clips.first
                : null;
        final imgStart = imgLayer.startSec;

        _pushHistory();
        setState(() {
          _layers.removeWhere((l) => l.id == imgLayer.id);
          _layerStyles.remove(imgLayer.id);
          if (_selectedLayerId == imgLayer.id) _selectedLayerId = null;
          _lastOutputPath = out;
          _statusMessage =
              'Image Ken Burns Ready (${targetDur.toStringAsFixed(1)}s): ${p.basename(out)} (Ctrl+Z Undo)';
          _showStatusCard = true;
        });

        if (singleBlackClip != null) {
          await _replaceClipInTimeline(singleBlackClip, out, autoPlay: true);
        } else {
          final probedDur = await ClipService.probeDurationSec(out);
          final newClip = VideoClipItem(
            id: 'kbimg_${DateTime.now().microsecondsSinceEpoch}',
            path: out,
            name: p.basename(out),
            startSec: _clips.isEmpty
                ? imgStart
                : _clips.fold<double>(
                    0.0, (m, c) => c.endSec > m ? c.endSec : m),
            durationSec: probedDur,
            sourceDurationSec: probedDur,
            hasAudio: false,
            isAudioLinked: false,
          );
          setState(() {
            _clips.add(newClip);
            _selectedClipId = newClip.id;
            _playingClipId = newClip.id;
            _selectedClipTarget = 'video';
            _currentPos =
                Duration(milliseconds: (newClip.startSec * 1000).round());
          });
          await _loadPreview(out, autoPlay: true, clipId: newClip.id);
        }
      } catch (e) {
        if (mounted) _setStatus('Image Ken Burns Error: $e');
      } finally {
        if (mounted) {
          setState(() => _isProcessing = false);
          _syncSpinner();
        }
      }
      return;
    }

    // 2. V1 IMAGE CLIP OR VIDEO CLIP KEN BURNS!
    if (activeClip == null) return;
    if (_isBlackVideoClip(activeClip)) {
      _setStatus(
        'Select an Image or real Video clip first — Ken Burns on a blank Black Video stays black!',
      );
      return;
    }
    final isV1Img = _isImageClip(activeClip);
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage = isV1Img
          ? 'Animating V1 Image "${activeClip.name}" ($_kenBurnsMode • ${activeClip.durationSec.toStringAsFixed(1)}s)...'
          : 'Applying Ken Burns ($_kenBurnsMode • ${_kenBurnsAmount.round()}%)...';
    });
    _syncSpinner();
    try {
      final String out;
      if (isV1Img) {
        final canvas = FFmpegService.resolveTargetCanvas(
          1080,
          _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode,
        );
        out = await FFmpegService.applyKenBurnsToImage(
          activeClip.path,
          durationSec: activeClip.durationSec.clamp(1.0, 60.0).toDouble(),
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          width: canvas?.width ?? 1920,
          height: canvas?.height ?? 1080,
          fps: 30,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
      } else {
        out = await FFmpegService.applyKenBurnsZoom(
          activeClip.path,
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
      }
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage =
            'Ken Burns Zoom applied: ${p.basename(out)} (Original kept in Resources • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Ken Burns Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleInsertFreezeFrame() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    final atSec = (_currentSec - activeClip.startSec + activeClip.trimStartSec)
        .clamp(0.1, math.max<double>(0.2, activeClip.durationSec - 0.1))
        .toDouble();
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage =
          'Inserting ${_freezeHoldSec.toStringAsFixed(1)}s Freeze Frame at ${atSec.toStringAsFixed(1)}s...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.insertFreezeFrame(
        activeClip.path,
        atSec: atSec,
        holdDurationSec: _freezeHoldSec,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage =
            'Freeze Frame (${_freezeHoldSec.toStringAsFixed(1)}s) inserted at ${atSec.toStringAsFixed(1)}s: ${p.basename(out)} (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Freeze Frame Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleAutoRemoveSilence() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage = 'Detecting silent pauses in ${activeClip.name}...';
    });
    _syncSpinner();
    try {
      final res = await FFmpegService.removeSilenceJumpCut(
        activeClip.path,
        noiseDb: _silenceThresholdDb,
        minSilenceSec: _silenceMinDurSec,
        onProgress: (v) {
          if (mounted) {
            setState(() {
              _progress = v;
              _statusMessage = v < 0.28
                  ? 'Scanning audio for silence...'
                  : 'Jump-cutting silent pauses (${(v * 100).round()}%)...';
            });
          }
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(res.outputPath);
      setState(() {
        _lastOutputPath = res.outputPath;
        _statusMessage =
            'Jump-Cut Done! Removed ${res.cutsRemoved} pause(s) • Saved ${res.secondsSaved.toStringAsFixed(1)}s (${p.basename(res.outputPath)} • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, res.outputPath, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Auto Jump-Cut: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  void _handleCancelActiveAiTask() {
    AiToolsService.cancelActiveTask();
    HyperFramesService.cancelActiveTask();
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
      final deferEmojisAfterChunk = _autoEmojis && _maxWordsPerCaption > 0;
      final srtPath = await AiToolsService.generateAutoCaptions(
        activeVid,
        language: _whisperLang,
        modelSize: _whisperModel,
        burnIntoVideo: false,
        maxWordsPerCaption: 0,
        includeEmojis: _autoEmojis && !deferEmojisAfterChunk,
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

        List<CaptionItem> chunkedNew =
            _rechunkCaptionsList(validLoaded, _maxWordsPerCaption);

        // Apply Smart Context Emojis onto the FINAL split lines (1 emoji per line!)
        if (_autoEmojis && chunkedNew.isNotEmpty) {
          if (deferEmojisAfterChunk) {
            final emoRes = await AiToolsService.addSmartEmojisToExistingCaptions(
              chunkedNew,
              languageCode: _whisperLang,
              density: _autoEmojiDensity,
              onProgress: (msg, prog) {
                if (mounted) {
                  setState(() {
                    _statusMessage = msg;
                    _progress = (0.92 + prog * 0.07).clamp(0.92, 0.99);
                  });
                }
              },
            );
            if (!mounted) return;
            if (emoRes.success && emoRes.captions.isNotEmpty) {
              chunkedNew = emoRes.captions;
            } else {
              AiToolsService.applySmartEmojisToCaptions(
                chunkedNew,
                density: _autoEmojiDensity,
              );
            }
          } else if (_autoEmojiDensity == 'every') {
            AiToolsService.applySmartEmojisToCaptions(
              chunkedNew,
              density: _autoEmojiDensity,
            );
          }
        }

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
        includeEmojis: _autoEmojis,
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

  /// 1-Click Context Emojis (Kalakar.io style) on existing captions (C1/C2/C3) — Offline or Gemini AI!
  Future<void> _handleAddEmojisToActiveTrack() async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    final targetLang = extra?.languageCode ?? _whisperLang;
    if (targetCaps.isEmpty || _isAnyBusy) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    final willUseGemini =
        _geminiProofread && AiToolsService.geminiApiKey.trim().isNotEmpty;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.15;
      _statusMessage = willUseGemini
          ? 'Adding Gemini Smart Emojis to $tid (${targetCaps.length} lines)...'
          : 'Adding Smart Context Emojis to $tid (${targetCaps.length} lines)...';
    });
    _syncSpinner();

    try {
      final res = await AiToolsService.addSmartEmojisToExistingCaptions(
        targetCaps,
        languageCode: targetLang,
        density: _autoEmojiDensity,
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
          _statusMessage = '$tid: ${res.report} (Ctrl+Z Undo)';
          _showStatusCard = true;
        });
        final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
        if (saveSrt != null) {
          AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps)
              .catchError((_) {});
        }
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Auto Emoji Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click Cleanly Strips All Emojis from active caption track (Ctrl+Z Undo)
  void _handleStripEmojisFromActiveTrack() {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    if (targetCaps.isEmpty) return;

    int removedLines = 0;
    for (final c in targetCaps) {
      if (AiToolsService.hasAnyEmoji(c.text)) removedLines++;
    }
    if (removedLines == 0) {
      _setStatus('No emojis found on $tid track.');
      return;
    }

    _pushHistory();
    setState(() {
      for (final c in targetCaps) {
        c.text = AiToolsService.stripEmojisFromLine(c.text);
      }
      for (final rc in targetRaw) {
        rc.text = AiToolsService.stripEmojisFromLine(rc.text);
      }
      _captionListRev++;
      _statusMessage =
          'Removed emojis from $removedLines line(s) on $tid (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
    if (saveSrt != null) {
      AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps).catchError((_) {});
    }
  }

  String _captionExportBaseName(String trackId) {
    final vidPath = _activePreviewClip?.path;
    final base = (vidPath != null && vidPath.isNotEmpty)
        ? p.basenameWithoutExtension(vidPath)
        : 'captions';
    return '${base}_${trackId.toLowerCase()}';
  }

  String _formatSecToVttTime(double sec) {
    final safe = sec.clamp(0.0, 359999.0);
    final totalMs = (safe * 1000).round();
    final hours = totalMs ~/ 3600000;
    final mins = (totalMs % 3600000) ~/ 60000;
    final secs = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    return '${hours.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${ms.toString().padLeft(3, '0')}';
  }

  String _formatShortCaptionTime(double sec) {
    final totalSec = sec.clamp(0.0, 359999.0).floor();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  String _buildWebVttContent(List<CaptionItem> list) {
    final sorted = list.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final buf = StringBuffer('WEBVTT\n\n');
    int cueNum = 1;
    for (final cap in sorted) {
      final cleanText = cap.text.trim();
      if (cleanText.isEmpty) continue;
      final start = _formatSecToVttTime(cap.startSec);
      final end = _formatSecToVttTime(
        cap.endSec > cap.startSec + 0.02 ? cap.endSec : cap.startSec + 0.5,
      );
      buf.writeln('${cueNum++}');
      buf.writeln('$start --> $end');
      buf.writeln(cleanText);
      buf.writeln();
    }
    return buf.toString();
  }

  String _buildCleanTranscriptContent(
    List<CaptionItem> list, {
    bool includeTimestamps = false,
  }) {
    final sorted = list.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final nonEmpty = sorted.where((c) => c.text.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return '';

    if (includeTimestamps) {
      final buf = StringBuffer();
      for (final cap in nonEmpty) {
        final cleanLine = cap.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\n', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        buf.writeln('[${_formatShortCaptionTime(cap.startSec)}] $cleanLine');
      }
      return buf.toString().trimRight();
    }

    // Group continuous speech into natural paragraphs (new paragraph on pause > 1.8s)
    final paragraphs = <String>[];
    final curPara = StringBuffer();
    double? prevEnd;
    for (final cap in nonEmpty) {
      final chunk = cap.text
          .replaceAll('\r\n', '\n')
          .replaceAll('\n', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (chunk.isEmpty) continue;
      if (prevEnd != null &&
          (cap.startSec - prevEnd) > 1.8 &&
          curPara.isNotEmpty) {
        paragraphs.add(curPara.toString().trim());
        curPara.clear();
      }
      if (curPara.isNotEmpty) curPara.write(' ');
      curPara.write(chunk);
      prevEnd = cap.endSec;
    }
    if (curPara.isNotEmpty) {
      paragraphs.add(curPara.toString().trim());
    }
    return paragraphs.join('\n\n');
  }

  Future<void> _handleSaveC1ToSrt({bool forceSaveAs = false}) async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final list = extra?.captions ?? _captions;
    if (list.isEmpty) return;
    String? targetPath =
        forceSaveAs ? null : (extra != null ? extra.srtPath : _activeSrtPath);
    if (targetPath == null) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export $tid Captions as .SRT',
        fileName: '${_captionExportBaseName(tid)}.srt',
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

  Future<void> _handleSaveCaptionsToVtt() async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Export $tid Captions as WebVTT (.VTT)',
      fileName: '${_captionExportBaseName(tid)}.vtt',
      type: FileType.custom,
      allowedExtensions: ['vtt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.vtt') ? chosen : '$chosen.vtt';
    final vttText = _buildWebVttContent(list);
    await File(targetPath).writeAsString(vttText, encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage = 'Exported $tid WebVTT: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleSaveCaptionsToTxt({bool includeTimestamps = false}) async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;
    final suffix = includeTimestamps ? 'timestamped' : 'transcript';
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: includeTimestamps
          ? 'Export $tid Timestamped Transcript (.TXT)'
          : 'Export $tid Clean Transcript (.TXT)',
      fileName: '${_captionExportBaseName(tid)}_$suffix.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.txt') ? chosen : '$chosen.txt';
    final txt = _buildCleanTranscriptContent(
      list,
      includeTimestamps: includeTimestamps,
    );
    await File(targetPath).writeAsString(txt, encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage =
          'Exported $tid ${includeTimestamps ? "Timestamped " : ""}Transcript: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleCopyCaptionsTranscript({
    bool includeTimestamps = false,
    bool asWebVtt = false,
  }) async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;

    final String content;
    final String label;
    if (asWebVtt) {
      content = _buildWebVttContent(list);
      label = '$tid WebVTT (.vtt)';
    } else {
      content = _buildCleanTranscriptContent(
        list,
        includeTimestamps: includeTimestamps,
      );
      label = includeTimestamps
          ? '$tid timestamped transcript'
          : '$tid clean transcript';
    }
    if (content.trim().isEmpty) {
      _setStatus('No text available on $tid to copy.');
      return;
    }

    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    final words =
        content.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    setState(() {
      _copiedTranscriptJustNow = true;
      _statusMessage =
          'Copied $label to clipboard ($words words • ${content.length} chars)';
      _showStatusCard = true;
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _copiedTranscriptJustNow) {
        setState(() => _copiedTranscriptJustNow = false);
      }
    });
  }

  /// Exports ALL active caption tracks (C1/C2/C3) as .SRT + .VTT + .TXT into one folder in 1 click!
  Future<void> _handleExportAllCaptionTracksBundle() async {
    final allTracks = <({String id, List<CaptionItem> caps})>[
      if (_captions.isNotEmpty) (id: 'C1', caps: _captions),
      for (final t in _extraCaptionTracks)
        if (t.captions.isNotEmpty) (id: t.id, caps: t.captions),
    ];
    if (allTracks.isEmpty) return;

    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Folder to Export All Caption Files (.SRT + .VTT + .TXT)',
    );
    if (dir == null) return;

    int fileCount = 0;
    String? firstSaved;
    for (final tr in allTracks) {
      final base = _captionExportBaseName(tr.id);
      final srtPath = p.join(dir, '$base.srt');
      final vttPath = p.join(dir, '$base.vtt');
      final txtPath = p.join(dir, '${base}_transcript.txt');
      await AiToolsService.saveCaptionsToSrt(srtPath, tr.caps);
      await File(vttPath)
          .writeAsString(_buildWebVttContent(tr.caps), encoding: utf8);
      await File(txtPath).writeAsString(
          _buildCleanTranscriptContent(tr.caps), encoding: utf8);
      firstSaved ??= srtPath;
      fileCount += 3;
    }
    if (!mounted) return;
    setState(() {
      _lastOutputPath = firstSaved ?? dir;
      _statusMessage =
          'Exported $fileCount files (.SRT + .VTT + .TXT) for ${allTracks.map((t) => t.id).join("+")}!';
      _showStatusCard = true;
    });
  }


  String _formatYouTubeChapterTime(int totalSec, {required bool useHours}) {
    final safe = totalSec.clamp(0, 359999);
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return useHours ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// Builds YouTube-ready chapter entries & formatted text from Timeline Markers
  ({
    List<({int sec, String timeStr, String title, TimelineMarker? marker})>
        entries,
    String text,
    bool startsAtZero,
    bool hasMinThree,
    bool hasShortGap,
    bool isYoutubeReady,
  }) _buildYouTubeChaptersData({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) {
    final autoIntro = autoIntroOverride ?? _ytChaptersAutoIntro;
    final includeNotes = includeNotesOverride ?? _ytChaptersIncludeNotes;

    if (_markers.isEmpty) {
      return (
        entries: const [],
        text: '',
        startsAtZero: false,
        hasMinThree: false,
        hasShortGap: false,
        isYoutubeReady: false,
      );
    }

    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));

    final maxSec = math.max(
      sorted.last.timeSec.floor(),
      _totalDur.inSeconds,
    );
    final useHours = maxSec >= 3600;

    final entries =
        <({int sec, String timeStr, String title, TimelineMarker? marker})>[];

    final firstSec = sorted.first.timeSec.floor().clamp(0, 359999);
    if (autoIntro && firstSec > 0) {
      entries.add((
        sec: 0,
        timeStr: _formatYouTubeChapterTime(0, useHours: useHours),
        title: 'Intro',
        marker: null,
      ));
    }

    for (final mk in sorted) {
      final sec = mk.timeSec.floor().clamp(0, 359999);
      final cleanLabel =
          mk.label.trim().isEmpty ? 'Chapter' : mk.label.trim();
      final cleanNote = mk.note.trim().replaceAll(RegExp(r'\s+'), ' ');
      final fullTitle = (includeNotes && cleanNote.isNotEmpty)
          ? '$cleanLabel - $cleanNote'
          : cleanLabel;
      entries.add((
        sec: sec,
        timeStr: _formatYouTubeChapterTime(sec, useHours: useHours),
        title: fullTitle,
        marker: mk,
      ));
    }

    final startsAtZero = entries.isNotEmpty && entries.first.sec == 0;
    final hasMinThree = entries.length >= 3;
    bool hasShortGap = false;
    for (int i = 0; i + 1 < entries.length; i++) {
      if ((entries[i + 1].sec - entries[i].sec) < 10) {
        hasShortGap = true;
        break;
      }
    }

    final formatted =
        entries.map((e) => '${e.timeStr} ${e.title}').join('\n');

    return (
      entries: entries,
      text: formatted,
      startsAtZero: startsAtZero,
      hasMinThree: hasMinThree,
      hasShortGap: hasShortGap,
      isYoutubeReady: startsAtZero && hasMinThree && !hasShortGap,
    );
  }

  Future<void> _handleCopyYouTubeChapters({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) async {
    final data = _buildYouTubeChaptersData(
      autoIntroOverride: autoIntroOverride,
      includeNotesOverride: includeNotesOverride,
    );
    if (data.text.isEmpty) {
      _setStatus(
          'No Timeline Markers yet — press Shift+M or "+ Marker" to add chapter markers.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: data.text));
    if (!mounted) return;
    setState(() {
      _copiedChaptersJustNow = true;
      _statusMessage =
          'Copied ${data.entries.length} YouTube Chapters to clipboard (ready to paste in Description!)';
      _showStatusCard = true;
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _copiedChaptersJustNow) {
        setState(() => _copiedChaptersJustNow = false);
      }
    });
  }

  Future<void> _handleExportYouTubeChaptersTxt({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) async {
    final data = _buildYouTubeChaptersData(
      autoIntroOverride: autoIntroOverride,
      includeNotesOverride: includeNotesOverride,
    );
    if (data.text.isEmpty) {
      _setStatus(
          'No Timeline Markers yet — add markers before exporting YouTube Chapters.');
      return;
    }

    final vidPath = _activePreviewClip?.path;
    final baseName = (vidPath != null && vidPath.isNotEmpty)
        ? p.basenameWithoutExtension(vidPath)
        : _activeSequenceName.replaceAll(RegExp(r'[^\w\-]+'), '_');

    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Export YouTube Chapters (.TXT)',
      fileName: '${baseName}_youtube_chapters.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.txt') ? chosen : '$chosen.txt';
    await File(targetPath).writeAsString('${data.text}\n', encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage =
          'Exported ${data.entries.length} YouTube Chapters: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _showYouTubeChaptersDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final data = _buildYouTubeChaptersData();
          final statusCol = data.isYoutubeReady
              ? const Color(0xFF4ADE80)
              : const Color(0xFFFBBF24);
          final statusLabel = data.entries.isEmpty
              ? 'No Markers'
              : (data.isYoutubeReady
                  ? 'YouTube Ready ✓'
                  : (!data.startsAtZero
                      ? 'Enable Auto 00:00 Intro'
                      : (!data.hasMinThree
                          ? 'Need 3+ chapters for YT'
                          : 'Gap < 10s between chapters')));

          return AlertDialog(
            backgroundColor: const Color(0xFF151E32),
            title: Row(
              children: [
                const Icon(Icons.bookmarks_rounded,
                    size: 17, color: Color(0xFFEF4444)),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text('YouTube Chapters (Markers)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusCol.withAlpha(32),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: statusCol,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StudioCompactToggle(
                          label: 'Auto 00:00 Intro',
                          value: _ytChaptersAutoIntro,
                          activeColor: const Color(0xFF22C55E),
                          boxed: true,
                          onChanged: (v) {
                            setState(() => _ytChaptersAutoIntro = v);
                            setDialogState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: StudioCompactToggle(
                          label: 'Include Notes',
                          value: _ytChaptersIncludeNotes,
                          activeColor: const Color(0xFF06B6D4),
                          boxed: true,
                          onChanged: (v) {
                            setState(() => _ytChaptersIncludeNotes = v);
                            setDialogState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints:
                        const BoxConstraints(minHeight: 110, maxHeight: 240),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1120),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withAlpha(20)),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        data.text.isEmpty
                            ? 'Add Timeline Markers (Shift+M) to generate YouTube Chapters automatically.'
                            : data.text,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'Consolas',
                          height: 1.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              OutlinedButton.icon(
                onPressed: data.entries.isEmpty
                    ? null
                    : () async {
                        await _handleExportYouTubeChaptersTxt();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                icon: const Icon(Icons.description_rounded, size: 13.5),
                label: const Text('Export .TXT'),
              ),
              ElevatedButton.icon(
                onPressed: data.entries.isEmpty
                    ? null
                    : () async {
                        await _handleCopyYouTubeChapters();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.copy_rounded, size: 13.5),
                label: Text('Copy (${data.entries.length})'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Compact YouTube Chapters Generator Card inside the Text Tab
  Widget _buildYouTubeChaptersCard() {
    final data = _buildYouTubeChaptersData();
    final hasMarkers = _markers.isNotEmpty;
    final badgeCol = !hasMarkers
        ? Colors.white54
        : (data.isYoutubeReady
            ? const Color(0xFF4ADE80)
            : const Color(0xFFFBBF24));
    final badgeText = !hasMarkers
        ? '0 Markers'
        : (data.isYoutubeReady
            ? 'YT Ready ✓'
            : (!data.startsAtZero
                ? 'Need 00:00'
                : (!data.hasMinThree ? '${data.entries.length}/3 min' : '<10s gap')));

    Widget chipOpt({
      required String label,
      required bool active,
      required Color color,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: _isAnyBusy ? null : onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
          decoration: BoxDecoration(
            color: active ? color.withAlpha(32) : StudioTheme.current.bgInput,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? color : StudioTheme.current.border,
              width: active ? 1.1 : 0.85,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 8.8,
              fontWeight: active ? FontWeight.bold : FontWeight.w500,
              color: active ? Colors.white : Colors.white60,
            ),
          ),
        ),
      );
    }

    return _buildToolCard(
      'YouTube Chapters (Markers)',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeCol.withAlpha(30),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: badgeCol.withAlpha(110), width: 0.8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Consolas',
                    color: badgeCol,
                  ),
                ),
              ),
              const Spacer(),
              Tooltip(
                message: 'Add Timeline Marker at Playhead (Shift+M)',
                child: InkWell(
                  onTap: _isAnyBusy
                      ? null
                      : () => _showMarkerDialog(atSec: _currentSec),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E).withAlpha(28),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          color: const Color(0xFF22C55E).withAlpha(125)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_location_alt_rounded,
                            size: 11, color: Color(0xFF4ADE80)),
                        SizedBox(width: 3),
                        Text(
                          '+ Marker',
                          style: TextStyle(
                            fontSize: 8.8,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF86EFAC),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (!hasMarkers)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1120),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withAlpha(14)),
              ),
              child: const Text(
                'Add Timeline Markers (Shift+M or "+ Marker") to auto-generate YouTube Chapters (00:00 Intro, 01:20 Topic...) for 1-click Copy & .TXT Export.',
                style: TextStyle(
                  fontSize: 9.5,
                  color: Colors.white54,
                  height: 1.35,
                ),
              ),
            )
          else ...[
            // Options Row
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                chipOpt(
                  label: 'Auto 00:00 Intro',
                  active: _ytChaptersAutoIntro,
                  color: const Color(0xFF22C55E),
                  onTap: () => setState(
                      () => _ytChaptersAutoIntro = !_ytChaptersAutoIntro),
                ),
                chipOpt(
                  label: 'Include Notes',
                  active: _ytChaptersIncludeNotes,
                  color: const Color(0xFF06B6D4),
                  onTap: () => setState(
                      () => _ytChaptersIncludeNotes = !_ytChaptersIncludeNotes),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Live Chapter Preview List (Click any line to seek; edit icon to rename)
            Container(
              constraints: const BoxConstraints(maxHeight: 120),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1120),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withAlpha(18)),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: data.entries.length,
                itemBuilder: (ctx, i) {
                  final e = data.entries[i];
                  final mk = e.marker;
                  final dotCol = mk != null
                      ? ColorUtils.parseColor(mk.colorHex,
                          fallback: const Color(0xFF22C55E))
                      : Colors.white38;
                  return InkWell(
                    onTap: () => _seekToSeconds(mk?.timeSec ?? e.sec.toDouble()),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 3, vertical: 2.5),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotCol,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            e.timeStr,
                            style: const TextStyle(
                              fontSize: 9.8,
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontStyle: mk == null
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                color: mk == null
                                    ? Colors.white60
                                    : Colors.white,
                              ),
                            ),
                          ),
                          if (mk != null)
                            Tooltip(
                              message: 'Edit Marker "${mk.label}"',
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () => _showMarkerDialog(existing: mk),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(Icons.edit_rounded,
                                      size: 11, color: Colors.white38),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            // 1-Click Copy & Export .TXT Buttons
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    onPressed: _isAnyBusy
                        ? null
                        : () => _handleCopyYouTubeChapters(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _copiedChaptersJustNow
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFEF4444),
                      foregroundColor: _copiedChaptersJustNow
                          ? Colors.black
                          : Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    icon: Icon(
                      _copiedChaptersJustNow
                          ? Icons.check_rounded
                          : Icons.copy_rounded,
                      size: 12.5,
                    ),
                    label: Text(
                      _copiedChaptersJustNow
                          ? 'Copied ✓'
                          : 'Copy Chapters (${data.entries.length})',
                      style: const TextStyle(
                          fontSize: 9.8, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    onPressed: _isAnyBusy
                        ? null
                        : () => _handleExportYouTubeChaptersTxt(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFE9D5FF),
                      side: BorderSide(
                          color: const Color(0xFFA855F7).withAlpha(125)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    icon: const Icon(Icons.description_rounded,
                        size: 12, color: Color(0xFFD8B4FE)),
                    label: const Text(
                      'Export .TXT',
                      style:
                          TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      accent: const Color(0xFFEF4444),
    );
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
        if (shadows != null && shadows.isNotEmpty)
          Text(
            text,
            textAlign: textAlign,
            textDirection: textDirection,
            style: baseStyle.copyWith(
              color: hasFill ? fillColor : Colors.transparent,
              shadows: shadows,
            ),
          ),
        Text(
          text,
          textAlign: textAlign,
          textDirection: textDirection,
          style: baseStyle.copyWith(
            shadows: const [],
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
    double canvasW = 640.0,
    double canvasH = 360.0,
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
    final shadowScale = (canvasH / 540.0).clamp(0.35, 3.0);
    final List<Shadow> baseDropShadows = style.hasShadow
        ? [
            Shadow(
              color: ColorUtils.parseColor(style.shadowColorHex,
                      fallback: Colors.black)
                  .withOpacity(style.shadowOpacity.clamp(0.0, 1.0)),
              blurRadius: (style.shadowBlur * shadowScale).clamp(0.0, 36.0),
              offset: Offset(
                (style.shadowDistance * shadowScale).clamp(0.0, 24.0),
                (style.shadowDistance * shadowScale).clamp(0.0, 24.0),
              ),
            ),
          ]
        : const [];

    // Exact 2D pixel offset matching FFmpeg ASS \an5\pos(xPx,yPx) — supports edges & off-screen!
    final posDx = (style.xPosition - 0.5) * canvasW;
    final posDy = (style.yPosition - 0.5) * canvasH;
    // Proportional font size matching FFmpeg (assFontSize = fontSize * 2.4 on 1080p) with NO 48px cap!
    final previewFontSize =
        (style.fontSize * 2.15 * (canvasH / 1080.0)).clamp(8.0, 320.0);

    Widget wrapDraggablePosition(Widget inner) {
      return Center(
        child: Transform.translate(
          offset: Offset(posDx, posDy),
          child: MouseRegion(
            cursor: SystemMouseCursors.move,
            child: GestureDetector(
              onTap: () => _selectCaption(cap, trackId: trackId),
              onPanStart: (_) {
                setState(() {
                  _activeCaptionTrackId = trackId;
                  _selectedCaptionId = cap.id;
                });
              },
              onPanUpdate: (details) {
                setState(() {
                  style.xPosition =
                      (style.xPosition + details.delta.dx / canvasW)
                          .clamp(-2.0, 3.0);
                  style.yPosition =
                      (style.yPosition + details.delta.dy / canvasH)
                          .clamp(-2.0, 3.0);
                });
                _markHistoryDirty();
              },
              onPanEnd: (_) => _flushPendingHistory(),
              child: inner,
            ),
          ),
        ),
      );
    }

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
      final fSize = previewFontSize;
      final visibleWords = tpl == 'word_reveal'
          ? words.sublist(0, (activeIdx + 1).clamp(0, words.length))
          : words;

      return wrapDraggablePosition(
        Container(
            margin: const EdgeInsets.symmetric(horizontal: 18),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: (style.hasBackgroundBox && style.bgOpacity > 0.02)
                ? BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                    border: cap.id == _selectedCaptionId
                        ? Border.all(color: selBorderColor, width: 1.5)
                        : null,
                  )
                : (cap.id == _selectedCaptionId
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: selBorderColor.withAlpha(115), width: 1.1),
                      )
                    : null),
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

                    final combinedWordShadows = <Shadow>[
                      ...baseDropShadows,
                      if (shadows != null) ...shadows,
                    ];
                    Widget wordWidget = _buildStrokedText(
                      text: visibleWords[i],
                      textAlign: TextAlign.center,
                      textDirection:
                          style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                      fontSize: fSize,
                      fillColor: fillCol,
                      isBold: style.isBold,
                      isItalic: style.isItalic,
                      isUnderline: underline,
                      lineHeight: 1.25,
                      hasStroke: style.hasStroke,
                      strokeColor: strokeCol,
                      strokeWidth: style.strokeWidth,
                      shadows: combinedWordShadows.isEmpty
                          ? null
                          : combinedWordShadows,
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

    final showBox = style.hasBackgroundBox && style.bgOpacity > 0.02;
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
          : (cap.id == _selectedCaptionId
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(isPill ? 24 : 8),
                  border: Border.all(
                      color: selBorderColor.withAlpha(115), width: 1.1),
                )
              : null),
      child: _buildStrokedText(
        text: displayText,
        textAlign: TextAlign.center,
        textDirection: style.isRtl ? TextDirection.rtl : TextDirection.ltr,
        fontSize: previewFontSize,
        fillColor: baseCol,
        isBold: style.isBold,
        isItalic: style.isItalic,
        letterSpacing: letterSpacing,
        lineHeight: 1.35,
        hasStroke: style.hasStroke,
        strokeColor: strokeCol,
        strokeWidth: style.strokeWidth,
        shadows: (baseDropShadows.isEmpty &&
                (textShadows == null || textShadows.isEmpty))
            ? null
            : [
                ...baseDropShadows,
                if (textShadows != null) ...textShadows,
              ],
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

    return wrapDraggablePosition(
      Opacity(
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

    final selectedPoolItems = visibleItems
        .where((m) => _selectedResourceIds.contains(m.id))
        .toList();
    final selectedDraggablePaths = selectedPoolItems
        .where((m) => m.kind != 'sequence')
        .map((m) => m.path)
        .toList();

    final isFiltering = q.isNotEmpty || _resourceKindFilter != 'all';
    final countLabel = isFiltering
        ? '${visibleItems.length}/${_mediaPool.length}'
        : '${visibleItems.length} ${visibleItems.length == 1 ? "item" : "items"}';

    final listTableWidth = math.max(_resourcesPanelWidth - 10.0, 340.0);

    final th = StudioTheme.current;
    final kindLabels = const {
      'all': 'All Types',
      'video': 'Video',
      'audio': 'Audio',
      'image': 'Image',
      'srt': 'SRT',
      'sequence': 'Seq',
    };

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
          // 1. SLEEK UNIFIED HEADER (Title + Count + Compact Bin Dropdown + Import Menu)
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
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
                const Text(
                  'Resources',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: _selectedResourceIds.length > 1
                        ? const Color(0xFF06B6D4).withAlpha(35)
                        : Colors.white.withAlpha(10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _selectedResourceIds.length > 1
                        ? '${_selectedResourceIds.length}/$countLabel'
                        : countLabel,
                    style: TextStyle(
                      fontSize: 9,
                      fontFamily: 'Consolas',
                      fontWeight: FontWeight.w600,
                      color: _selectedResourceIds.length > 1
                          ? const Color(0xFF22D3EE)
                          : Colors.white60,
                    ),
                  ),
                ),
                const Spacer(),
                if (visibleItems.isNotEmpty)
                  Tooltip(
                    message: _selectedResourceIds.length == visibleItems.length
                        ? 'Clear Selection'
                        : 'Select All Visible (${visibleItems.length})',
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          if (_selectedResourceIds.length ==
                              visibleItems.length) {
                            _selectedResourceIds.clear();
                            _selectedResourceId = null;
                          } else {
                            _selectedResourceIds
                              ..clear()
                              ..addAll(visibleItems.map((m) => m.id));
                            _selectedResourceId = visibleItems.first.id;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          _selectedResourceIds.length == visibleItems.length
                              ? Icons.deselect_rounded
                              : Icons.select_all_rounded,
                          size: 13.5,
                          color: _selectedResourceIds.length > 1
                              ? const Color(0xFF22D3EE)
                              : Colors.white54,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                // Compact Bin Switcher + New/Sub/Delete Bin Menu (Saves a full 34px row!)
                PopupMenuButton<String>(
                  tooltip: 'Switch Bin or Create / Manage Bins',
                  color: th.bgPanel,
                  onSelected: (val) {
                    if (val == '__new_bin__') {
                      _showCreateBinDialog(defaultParent: '');
                    } else if (val == '__new_sub__') {
                      _showCreateBinDialog(defaultParent: _activeBinFilter);
                    } else if (val == '__del_bin__') {
                      _deleteBin(_activeBinFilter);
                    } else {
                      setState(() => _activeBinFilter = val);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'ALL',
                      child: Row(children: [
                        Icon(
                          Icons.folder_copy_rounded,
                          size: 14,
                          color: _activeBinFilter == 'ALL'
                              ? const Color(0xFF22D3EE)
                              : Colors.white60,
                        ),
                        const SizedBox(width: 8),
                        Text('All Bins (${_mediaPool.length})',
                            style: const TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    for (final b in _bins)
                      PopupMenuItem(
                        value: b,
                        child: Row(children: [
                          Icon(
                            Icons.folder_rounded,
                            size: 14,
                            color: _activeBinFilter == b
                                ? Colors.amberAccent
                                : Colors.white54,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${b.contains('/') ? '↳ ' : ''}${b.split('/').last} (${_mediaPool.where((m) => m.binName == b || m.binName.startsWith('$b/')).length})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ]),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: '__new_bin__',
                      child: Row(children: [
                        Icon(Icons.create_new_folder_rounded,
                            size: 14, color: Color(0xFF22D3EE)),
                        SizedBox(width: 8),
                        Text('+ New Bin', style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    if (_activeBinFilter != 'ALL')
                      PopupMenuItem(
                        value: '__new_sub__',
                        child: Row(children: [
                          const Icon(Icons.subdirectory_arrow_right_rounded,
                              size: 14, color: Color(0xFF22D3EE)),
                          const SizedBox(width: 8),
                          Text(
                            '+ Sub-Bin in "${_activeBinFilter.split('/').last}"',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ]),
                      ),
                    if (_activeBinFilter != 'ALL' &&
                        _activeBinFilter != 'Main Bin')
                      PopupMenuItem(
                        value: '__del_bin__',
                        child: Row(children: [
                          const Icon(Icons.delete_outline_rounded,
                              size: 14, color: Colors.redAccent),
                          const SizedBox(width: 8),
                          Text(
                            'Delete "${_activeBinFilter.split('/').last}"',
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.redAccent),
                          ),
                        ]),
                      ),
                  ],
                  child: Container(
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: _activeBinFilter != 'ALL'
                          ? Colors.amberAccent.withAlpha(24)
                          : th.bgSurface,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _activeBinFilter != 'ALL'
                            ? Colors.amberAccent.withAlpha(110)
                            : th.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_rounded,
                          size: 11,
                          color: _activeBinFilter != 'ALL'
                              ? Colors.amberAccent
                              : th.textMuted,
                        ),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 68),
                          child: Text(
                            _activeBinFilter == 'ALL'
                                ? 'All Bins'
                                : _activeBinFilter.split('/').last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w600,
                              color: _activeBinFilter != 'ALL'
                                  ? Colors.amberAccent
                                  : th.textPrimary,
                            ),
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded,
                            size: 13, color: Colors.white54),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Unified + Import Menu (Video / Audio / Image / SRT / Sequence / Black Video!)
                PopupMenuButton<String>(
                  enabled: !_isProcessing,
                  tooltip: 'Import Media, Video, Audio, Image, SRT or Create Sequence',
                  color: th.bgPanel,
                  onSelected: (val) {
                    switch (val) {
                      case 'any':
                        _importAnyResource();
                        break;
                      case 'video':
                      case 'audio':
                      case 'image':
                      case 'srt':
                        _importSpecificMedia(val);
                        break;
                      case 'seq':
                        _showNewSequenceDialog();
                        break;
                      case 'black':
                        _showCreateBlackVideoDialog();
                        break;
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'any',
                      child: Row(children: [
                        Icon(Icons.add_to_photos_rounded,
                            size: 15, color: Color(0xFF22D3EE)),
                        SizedBox(width: 8),
                        Text('Import Any Media (Multi-Select)',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ]),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'video',
                      child: Row(children: [
                        Icon(Icons.videocam_rounded,
                            size: 14, color: Color(0xFF06B6D4)),
                        SizedBox(width: 8),
                        Text('Import Video', style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'audio',
                      child: Row(children: [
                        Icon(Icons.audiotrack_rounded,
                            size: 14, color: Colors.greenAccent),
                        SizedBox(width: 8),
                        Text('Import Audio / Music',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'image',
                      child: Row(children: [
                        Icon(Icons.image_rounded,
                            size: 14, color: Color(0xFFA855F7)),
                        SizedBox(width: 8),
                        Text('Import Image / Logo',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'srt',
                      child: Row(children: [
                        Icon(Icons.closed_caption_rounded,
                            size: 14, color: Color(0xFFFACC15)),
                        SizedBox(width: 8),
                        Text('Import .SRT Subtitles',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'seq',
                      child: Row(children: [
                        Icon(Icons.video_settings_rounded,
                            size: 14, color: Color(0xFF38BDF8)),
                        SizedBox(width: 8),
                        Text('New Sequence...',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'black',
                      child: Row(children: [
                        Icon(Icons.crop_din_rounded,
                            size: 14, color: Colors.white70),
                        SizedBox(width: 8),
                        Text('New Black Video / Matte...',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                  ],
                  child: Container(
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(42),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          color: const Color(0xFF06B6D4).withAlpha(140)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded,
                            size: 13, color: Color(0xFF67E8F9)),
                        SizedBox(width: 2),
                        Text(
                          'Import',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. SINGLE SLIM SEARCH + TYPE FILTER BAR (Replaces 3 stacked filter/import rows!)
          Container(
            padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
            decoration: BoxDecoration(
              color: th.bgPanel,
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 25,
                    child: TextField(
                      controller: _resourceSearchController,
                      style:
                          const TextStyle(fontSize: 10.5, color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        hintText: 'Search media...',
                        hintStyle: const TextStyle(
                            fontSize: 10, color: Colors.white38),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 13.5, color: Colors.white54),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 24, minHeight: 24),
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
                            const BoxConstraints(minWidth: 22, minHeight: 24),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide:
                              BorderSide(color: Colors.white.withAlpha(20)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide:
                              BorderSide(color: Colors.white.withAlpha(20)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(
                              color: Color(0xFF06B6D4), width: 1.1),
                        ),
                      ),
                      onChanged: (v) =>
                          setState(() => _resourceSearchQuery = v),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                PopupMenuButton<String>(
                  tooltip: 'Filter Media by Type',
                  color: th.bgPanel,
                  onSelected: (v) => setState(() => _resourceKindFilter = v),
                  itemBuilder: (_) => [
                    for (final entry in kindLabels.entries)
                      PopupMenuItem(
                        value: entry.key,
                        child: Text(
                          '${entry.value}${_resourceKindFilter == entry.key ? " ✓" : ""}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                  child: Container(
                    height: 25,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      color: _resourceKindFilter != 'all'
                          ? const Color(0xFF06B6D4).withAlpha(32)
                          : th.bgInput,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _resourceKindFilter != 'all'
                            ? const Color(0xFF06B6D4)
                            : Colors.white.withAlpha(20),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.filter_list_rounded,
                          size: 12,
                          color: _resourceKindFilter != 'all'
                              ? const Color(0xFF22D3EE)
                              : Colors.white60,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          kindLabels[_resourceKindFilter] ?? 'All',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: _resourceKindFilter != 'all'
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_activeBinFilter != 'ALL')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: th.bgHeader,
                border: Border(bottom: BorderSide(color: th.border)),
              ),
              child: Row(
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

          // SELECTED CLIP(S) DETAILS / MULTI-SELECT ACTION STRIP
          if (selectedPoolItems.length > 1)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF06B6D4).withAlpha(24),
                border: Border(
                  top: BorderSide(color: const Color(0xFF06B6D4).withAlpha(110)),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.layers_rounded,
                      size: 12, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '${selectedPoolItems.length} selected (Drag any to Timeline)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                  ),
                  if (selectedDraggablePaths.isNotEmpty)
                    InkWell(
                      onTap: _isProcessing
                          ? null
                          : () => _addMultipleMediaToTimeline(
                              selectedDraggablePaths),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '+ Add ${selectedDraggablePaths.length}',
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => setState(() {
                      _selectedResourceIds.clear();
                      _selectedResourceId = null;
                    }),
                    child: const Icon(Icons.close_rounded,
                        size: 13, color: Colors.white60),
                  ),
                ],
              ),
            )
          else if (selectedResItem != null)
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

          // COMPACT SINGLE-ROW BOTTOM TOOLBAR (List/Grid + Zoom + Seq + Black Video + Delete)
          Container(
            height: 29,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: th.bgHeader,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(10)),
              border: Border(top: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                Tooltip(
                  message: 'List View (Details)',
                  child: InkWell(
                    onTap: () => setState(() => _resourceViewMode = 'list'),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.all(3),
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
                        size: 12.5,
                        color: _resourceViewMode == 'list'
                            ? const Color(0xFF06B6D4)
                            : Colors.white54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Grid / Thumbnail View',
                  child: InkWell(
                    onTap: () => setState(() => _resourceViewMode = 'grid'),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.all(3),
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
                        size: 12.5,
                        color: _resourceViewMode == 'grid'
                            ? const Color(0xFF06B6D4)
                            : Colors.white54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: SliderTheme(
                    data: const SliderThemeData(
                      trackHeight: 2.0,
                      thumbShape:
                          RoundSliderThumbShape(enabledThumbRadius: 4.0),
                      overlayShape:
                          RoundSliderOverlayShape(overlayRadius: 7),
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
                const SizedBox(width: 4),
                Tooltip(
                  message: 'New Sequence (Ratio, Resolution & FPS)',
                  child: InkWell(
                    onTap: _isProcessing ? null : _showNewSequenceDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 3),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: th.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.video_settings_rounded,
                              size: 11, color: th.accentSoft),
                          const SizedBox(width: 2.5),
                          Text('Seq',
                              style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.w600,
                                  color: th.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'New Stretchable Black Video / Matte',
                  child: InkWell(
                    onTap: _isProcessing ? null : _showCreateBlackVideoDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 3),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: th.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.crop_din_rounded,
                              size: 11, color: th.textMuted),
                          const SizedBox(width: 2.5),
                          Text('Black',
                              style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.w600,
                                  color: th.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: _selectedResourceIds.length > 1
                      ? 'Remove ${_selectedResourceIds.length} selected items from Resources'
                      : (selectedResItem != null
                          ? 'Remove "${selectedResItem.name}" from Resources'
                          : 'Select item(s) to remove'),
                  child: InkWell(
                    onTap: (_isProcessing ||
                            (selectedResItem == null &&
                                _selectedResourceIds.isEmpty))
                        ? null
                        : () {
                            final toRemove =
                                Set<String>.from(_selectedResourceIds);
                            if (selectedResItem != null) {
                              toRemove.add(selectedResItem.id);
                            }
                            setState(() {
                              _mediaPool.removeWhere(
                                  (m) => toRemove.contains(m.id));
                              _selectedResourceIds.clear();
                              _selectedResourceId = null;
                            });
                          },
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 13.5,
                        color: (selectedResItem != null ||
                                _selectedResourceIds.isNotEmpty)
                            ? Colors.redAccent
                            : Colors.white24,
                      ),
                    ),
                  ),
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
                    Expanded(
                      flex: 4,
                      child: _resourceSortHeaderCell('Name', 'name', width: 150),
                    ),
                    _resourceSortHeaderCell('Dur', 'duration', width: 48),
                    if (tableWidth >= 430)
                      _resourceSortHeaderCell('Info', 'kind', width: 96),
                    if (tableWidth >= 500)
                      _resourceSortHeaderCell('Size', 'size', width: 52),
                    const SizedBox(
                      width: 108,
                      child: Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                        _draggableMediaRow(
                          visibleItems[i],
                          i,
                          rowPadV,
                          visibleItems,
                          tableWidth: tableWidth,
                        ),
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
                (ctx, i) => _draggableMediaCard(visibleItems[i], visibleItems),
                childCount: visibleItems.length,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _handleResourceTap(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems,
  ) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    setState(() {
      if (isShift && _selectedResourceId != null) {
        final anchorIdx =
            visibleItems.indexWhere((m) => m.id == _selectedResourceId);
        final clickedIdx = visibleItems.indexWhere((m) => m.id == item.id);
        if (anchorIdx != -1 && clickedIdx != -1) {
          final start = math.min(anchorIdx, clickedIdx);
          final end = math.max(anchorIdx, clickedIdx);
          if (!isCtrl) _selectedResourceIds.clear();
          for (int i = start; i <= end; i++) {
            _selectedResourceIds.add(visibleItems[i].id);
          }
          return;
        }
      }
      if (isCtrl) {
        if (_selectedResourceIds.contains(item.id)) {
          _selectedResourceIds.remove(item.id);
          if (_selectedResourceId == item.id) {
            _selectedResourceId = _selectedResourceIds.isNotEmpty
                ? _selectedResourceIds.last
                : null;
          }
        } else {
          _selectedResourceIds.add(item.id);
          _selectedResourceId = item.id;
        }
        return;
      }
      _selectedResourceIds
        ..clear()
        ..add(item.id);
      _selectedResourceId = item.id;
    });
  }

  ({String payload, int count}) _buildResourceDragPayload(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems,
  ) {
    if (_selectedResourceIds.contains(item.id) &&
        _selectedResourceIds.length > 1) {
      final paths = visibleItems
          .where((m) =>
              _selectedResourceIds.contains(m.id) && m.kind != 'sequence')
          .map((m) => m.path)
          .toList();
      if (paths.length > 1) {
        return (payload: 'multi:${jsonEncode(paths)}', count: paths.length);
      }
    }
    return (payload: item.path, count: 1);
  }

  Widget _draggableMediaRow(
    _MediaPoolItem item,
    int rowIndex,
    double padV,
    List<_MediaPoolItem> visibleItems, {
    double tableWidth = 350.0,
  }) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected =
        _selectedResourceIds.contains(item.id) || _selectedResourceId == item.id;

    final rowContent = GestureDetector(
      onTap: () => _handleResourceTap(item, visibleItems),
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
            // 1. Color Label Box + Icon + Name (Expands cleanly!)
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Container(
                    width: 8.5,
                    height: 8.5,
                    decoration: BoxDecoration(
                      color: vis.labelBox.withAlpha(210),
                      borderRadius: BorderRadius.circular(2),
                      border: Border.all(color: Colors.white24, width: 0.7),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(vis.icon, size: 13.5, color: vis.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Tooltip(
                      message:
                          '${item.name}\n${item.formattedDuration} • ${item.specsSummary} • ${item.formattedSize}\nBin: ${item.binName}',
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.8,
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
            // 2. Duration (48px)
            SizedBox(
              width: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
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
            // 3. Info / Specs (Shown cleanly when panel >= 430px)
            if (tableWidth >= 430)
              SizedBox(
                width: 96,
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
            // 4. File Size (Shown cleanly when panel >= 500px)
            if (tableWidth >= 500)
              SizedBox(
                width: 52,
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
            // 5. Actions (Always visible without horizontal scrolling!)
            SizedBox(
              width: 108,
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
                              _selectedResourceIds.remove(item.id);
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

    final dragInfo = _buildResourceDragPayload(item, visibleItems);
    return Draggable<String>(
      data: dragInfo.payload,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent,
          multiCount: dragInfo.count),
      childWhenDragging: Opacity(opacity: 0.35, child: rowContent),
      child: rowContent,
    );
  }

  Widget _draggableMediaCard(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems,
  ) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected =
        _selectedResourceIds.contains(item.id) || _selectedResourceId == item.id;
    final canPreviewImage =
        item.kind == 'image' && File(item.path).existsSync();

    final cardContent = GestureDetector(
      onTap: () => _handleResourceTap(item, visibleItems),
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

    final dragInfo = _buildResourceDragPayload(item, visibleItems);
    return Draggable<String>(
      data: dragInfo.payload,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent,
          multiCount: dragInfo.count),
      childWhenDragging: Opacity(opacity: 0.35, child: cardContent),
      child: cardContent,
    );
  }

  Widget _dragFeedbackBadge(
    _MediaPoolItem item,
    IconData icon,
    Color accent, {
    int multiCount = 1,
  }) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 225,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withAlpha(245),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: multiCount > 1 ? const Color(0xFF06B6D4) : accent,
            width: 1.5,
          ),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
        ),
        child: Row(
          children: [
            Icon(
              multiCount > 1 ? Icons.filter_none_rounded : icon,
              size: 14,
              color: multiCount > 1 ? const Color(0xFF22D3EE) : accent,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                multiCount > 1
                    ? '$multiCount Selected Items → Timeline'
                    : '${item.name} (${item.formattedDuration})',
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
                                              .clamp(240.0, 640.0);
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
                                child: !hasVideos && _previewPath == null && !_hasTimelineContent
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
                                                                ? (_hasTimelineContent
                                                                    ? 'Canvas Preview (Layers)'
                                                                    : 'No Preview')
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
                                                          onTap: () {
                                                            if (_aspectRatioMode == opt.key) return;
                                                            _pushHistory();
                                                            setState(() => _aspectRatioMode = opt.key);
                                                          },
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
                                                                  offset: Offset(
                                                                    dx,
                                                                    dy +
                                                                        (_cinematicBarsEnabled
                                                                            ? canvasH *
                                                                                _cinematicBarsRatio.clamp(0.04, 0.22) *
                                                                                _cinematicBarsFocus.clamp(-1.0, 1.0)
                                                                            : 0.0),
                                                                  ),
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
                                                                        child: () {
                                                                          if (!_v1TrackVisible) {
                                                                            return const ColoredBox(color: Colors.black);
                                                                          }
                                                                          final fitMode = (_aspectRatioMode != 'auto' &&
                                                                                  _aspectFitMode == 'crop')
                                                                              ? BoxFit.cover
                                                                              : BoxFit.contain;
                                                                          final activeTrans = _activeTransitionAtTime(_currentSec);
                                                                          final Widget baseMedia;
                                                                          if (activeTrans != null) {
                                                                            baseMedia = _buildLiveTransitionPreview(
                                                                              clipA: activeTrans.clipA,
                                                                              clipB: activeTrans.clipB,
                                                                              trId: activeTrans.trId,
                                                                              progress: activeTrans.progress,
                                                                              fitMode: fitMode,
                                                                            );
                                                                          } else {
                                                                            final v1AtPlayhead = _clips.isNotEmpty
                                                                                ? _clipAtTime(_currentSec)
                                                                                : null;
                                                                            final v1MediaPath = _clips.isNotEmpty
                                                                                ? v1AtPlayhead?.path
                                                                                : _previewPath;
                                                                            if (v1MediaPath == null ||
                                                                                !File(v1MediaPath).existsSync()) {
                                                                              return const ColoredBox(color: Colors.black);
                                                                            }
                                                                            baseMedia = _isImagePath(v1MediaPath)
                                                                                ? Image.file(
                                                                                    File(v1MediaPath),
                                                                                    fit: fitMode,
                                                                                    gaplessPlayback: true,
                                                                                    filterQuality: FilterQuality.medium,
                                                                                  )
                                                                                : Video(
                                                                                    controller: _videoController,
                                                                                    fit: fitMode,
                                                                                    controls: (state) =>
                                                                                        const SizedBox.shrink(),
                                                                                  );
                                                                          }
                                                                          return _colorSplitScreen
                                                                              ? baseMedia
                                                                              : ColorFiltered(
                                                                                  colorFilter: ColorFilter.matrix(
                                                                                      _buildColorMatrix()),
                                                                                  child: baseMedia,
                                                                                );
                                                                        }(),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              if (_colorSplitScreen)
                                                                Positioned(
                                                                  left: canvasW * _colorSplitPos.clamp(0.05, 0.95),
                                                                  top: 0,
                                                                  right: 0,
                                                                  bottom: 0,
                                                                  child: IgnorePointer(
                                                                    child: ClipRect(
                                                                      child: BackdropFilter(
                                                                        filter: ColorFilter.matrix(_buildColorMatrix()),
                                                                        child: const SizedBox.expand(),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (!_colorBeforeAfter &&
                                                                  (_colorVignette > 0.01 ||
                                                                      _softGlow > 0.02 ||
                                                                      _rgbSplit > 0.02 ||
                                                                      _filmGrain > 0.02))
                                                                Positioned(
                                                                  left: _colorSplitScreen
                                                                      ? canvasW * _colorSplitPos.clamp(0.05, 0.95)
                                                                      : 0,
                                                                  top: 0,
                                                                  right: 0,
                                                                  bottom: 0,
                                                                  child: IgnorePointer(
                                                                    child: ClipRect(
                                                                      child: Stack(
                                                                        fit: StackFit.expand,
                                                                        children: [
                                                                          if (_softGlow > 0.02)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: RadialGradient(
                                                                                  radius: 0.95,
                                                                                  colors: [
                                                                                    Colors.white.withOpacity((_softGlow * 0.24).clamp(0.0, 0.28)),
                                                                                    const Color(0xFFFFF7ED).withOpacity((_softGlow * 0.10).clamp(0.0, 0.12)),
                                                                                    Colors.transparent,
                                                                                  ],
                                                                                  stops: const [0.0, 0.55, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          if (_rgbSplit > 0.02)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: LinearGradient(
                                                                                  colors: [
                                                                                    Colors.redAccent.withOpacity((_rgbSplit * 0.16).clamp(0.0, 0.20)),
                                                                                    Colors.transparent,
                                                                                    Colors.transparent,
                                                                                    const Color(0xFF06B6D4).withOpacity((_rgbSplit * 0.16).clamp(0.0, 0.20)),
                                                                                  ],
                                                                                  stops: const [0.0, 0.12, 0.88, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          if (_filmGrain > 0.02)
                                                                            CustomPaint(
                                                                              painter: _FilmGrainPainter(
                                                                                intensity: _filmGrain,
                                                                                seed: (_currentPos.inMilliseconds ~/ 60),
                                                                              ),
                                                                            ),
                                                                          if (_colorVignette > 0.01)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: RadialGradient(
                                                                                  radius: (1.05 - _colorVignette * 0.35).clamp(0.55, 1.05),
                                                                                  colors: [
                                                                                    Colors.transparent,
                                                                                    Colors.black.withOpacity((_colorVignette * 0.85).clamp(0.0, 0.90)),
                                                                                  ],
                                                                                  stops: const [0.48, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (_cinematicBarsEnabled &&
                                                                  _cinematicBarsRatio > 0.01) ...[
                                                                Positioned(
                                                                  top: -1,
                                                                  left: -1,
                                                                  right: -1,
                                                                  height: (canvasH * _cinematicBarsRatio.clamp(0.04, 0.22)).ceilToDouble() + 1.0,
                                                                  child: const IgnorePointer(
                                                                    child: ColoredBox(color: Colors.black),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  bottom: -1,
                                                                  left: -1,
                                                                  right: -1,
                                                                  height: (canvasH * _cinematicBarsRatio.clamp(0.04, 0.22)).ceilToDouble() + 1.0,
                                                                  child: const IgnorePointer(
                                                                    child: ColoredBox(color: Colors.black),
                                                                  ),
                                                                ),
                                                              ],
                                                              () {
                                                                final fadeOp = _computeLiveFadeOpacity();
                                                                if (fadeOp <= 0.01) return const SizedBox.shrink();
                                                                return Positioned.fill(
                                                                  child: IgnorePointer(
                                                                    child: Container(
                                                                      color: (_fadeColor == 'white'
                                                                              ? Colors.white
                                                                              : Colors.black)
                                                                          .withOpacity(fadeOp),
                                                                    ),
                                                                  ),
                                                                );
                                                              }(),
                                                              if (_colorSplitScreen) ...[
                                                                Positioned(
                                                                  top: 8,
                                                                  left: 8,
                                                                  child: IgnorePointer(
                                                                    child: Container(
                                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                                                      decoration: BoxDecoration(
                                                                        color: Colors.black.withAlpha(185),
                                                                        borderRadius: BorderRadius.circular(4),
                                                                        border: Border.all(color: Colors.white30),
                                                                      ),
                                                                      child: const Text(
                                                                        'BEFORE',
                                                                        style: TextStyle(
                                                                          fontSize: 8.5,
                                                                          fontWeight: FontWeight.bold,
                                                                          color: Colors.white70,
                                                                          letterSpacing: 0.6,
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  top: 8,
                                                                  right: 8,
                                                                  child: IgnorePointer(
                                                                    child: Container(
                                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                                                      decoration: BoxDecoration(
                                                                        color: const Color(0xFF06B6D4).withAlpha(210),
                                                                        borderRadius: BorderRadius.circular(4),
                                                                      ),
                                                                      child: const Text(
                                                                        'AFTER',
                                                                        style: TextStyle(
                                                                          fontSize: 8.5,
                                                                          fontWeight: FontWeight.bold,
                                                                          color: Colors.black,
                                                                          letterSpacing: 0.6,
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  left: (canvasW * _colorSplitPos.clamp(0.05, 0.95) - 14)
                                                                      .clamp(0.0, math.max<double>(0.0, canvasW - 28.0))
                                                                      .toDouble(),
                                                                  top: 0,
                                                                  bottom: 0,
                                                                  width: 28,
                                                                  child: MouseRegion(
                                                                    cursor: SystemMouseCursors.resizeLeftRight,
                                                                    child: GestureDetector(
                                                                      behavior: HitTestBehavior.opaque,
                                                                      onHorizontalDragUpdate: (d) {
                                                                        setState(() {
                                                                          _colorSplitPos =
                                                                              (_colorSplitPos + d.delta.dx / canvasW)
                                                                                  .clamp(0.05, 0.95);
                                                                        });
                                                                      },
                                                                      child: Stack(
                                                                        alignment: Alignment.center,
                                                                        children: [
                                                                          Container(
                                                                            width: 2.2,
                                                                            color: const Color(0xFF06B6D4),
                                                                          ),
                                                                          Container(
                                                                            width: 22,
                                                                            height: 22,
                                                                            decoration: BoxDecoration(
                                                                              color: const Color(0xFF06B6D4),
                                                                              shape: BoxShape.circle,
                                                                              border: Border.all(
                                                                                color: Colors.white,
                                                                                width: 1.5,
                                                                              ),
                                                                              boxShadow: const [
                                                                                BoxShadow(
                                                                                  color: Colors.black54,
                                                                                  blurRadius: 6,
                                                                                ),
                                                                              ],
                                                                            ),
                                                                            child: const Icon(
                                                                              Icons.code_rounded,
                                                                              size: 13,
                                                                              color: Colors.black,
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ],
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
                                                              ...(TimelineLayer.flattenVisible(_layers)
                                                                    .where((l) =>
                                                                        l.type !=
                                                                            'audio' &&
                                                                        l.type !=
                                                                            'video' &&
                                                                        _currentSec >=
                                                                            l.startSec &&
                                                                        _currentSec <=
                                                                            l.endSec)
                                                                    .toList()
                                                                  ..sort((a, b) => a.trackLane
                                                                      .compareTo(b.trackLane)))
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

                                                                final imgSizeFactor =
                                                                    (layer.size / 500.0)
                                                                        .clamp(0.05, 12.0)
                                                                        .toDouble();
                                                                final effectiveLayerScale =
                                                                    (layer.type == 'image' || layer.type == 'video')
                                                                        ? (imgSizeFactor * effScale)
                                                                        : effScale;
                                                                final safeBorderScale =
                                                                    effectiveLayerScale
                                                                        .clamp(0.25, 12.0)
                                                                        .toDouble();

                                                                return Center(
                                                                  child: OverflowBox(
                                                                    minWidth: 0,
                                                                    maxWidth: double.infinity,
                                                                    minHeight: 0,
                                                                    maxHeight: double.infinity,
                                                                    child: Transform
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
                                                                                effectiveLayerScale,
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
                                                                                      final panGain = effectiveLayerScale.clamp(0.05, 15.0).toDouble();
                                                                                      layer.xPos = (layer.xPos + (details.delta.dx * panGain) / canvasW).clamp(-2.5, 3.5).toDouble();
                                                                                      layer.yPos = (layer.yPos + (details.delta.dy * panGain) / canvasH).clamp(-2.5, 3.5).toDouble();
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
                                                                                    _markHistoryDirty();
                                                                                  },
                                                                                  onPanEnd: (_) => _flushPendingHistory(),
                                                                                  child: Container(
                                                                                    padding: (isSel && layer.type != 'shape' && layer.type != 'image') ? const EdgeInsets.all(2) : EdgeInsets.zero,
                                                                                    foregroundDecoration: isSel
                                                                                        ? BoxDecoration(
                                                                                            border: Border.all(
                                                                                              color: const Color(0xFF06B6D4),
                                                                                              width: (1.5 / safeBorderScale).clamp(0.25, 2.5).toDouble(),
                                                                                            ),
                                                                                            borderRadius: BorderRadius.circular((layer.type == 'shape' || layer.type == 'image') ? 2 : 6),
                                                                                          )
                                                                                        : null,
                                                                                    child: layer.type == 'image'
                                                                                        ? SizedBox(
                                                                                            width: canvasW,
                                                                                            height: canvasH,
                                                                                            child: Image.file(
                                                                                              File(layer.content),
                                                                                              fit: BoxFit.contain,
                                                                                              filterQuality: FilterQuality.medium,
                                                                                            ),
                                                                                          )
                                                                                        : layer.type == 'video'
                                                                                            ? Container(
                                                                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                                                                decoration: BoxDecoration(
                                                                                                  color: const Color(0xFF0F172A).withAlpha(205),
                                                                                                  borderRadius: BorderRadius.circular(8),
                                                                                                  border: Border.all(
                                                                                                    color: lFx.chromaKeyEnabled
                                                                                                        ? const Color(0xFF4ADE80)
                                                                                                        : const Color(0xFF22D3EE),
                                                                                                    width: 1.4,
                                                                                                  ),
                                                                                                ),
                                                                                                child: Row(
                                                                                                  mainAxisSize: MainAxisSize.min,
                                                                                                  children: [
                                                                                                    Icon(
                                                                                                      lFx.chromaKeyEnabled
                                                                                                          ? Icons.auto_awesome_motion_rounded
                                                                                                          : Icons.movie_rounded,
                                                                                                      size: 14,
                                                                                                      color: lFx.chromaKeyEnabled
                                                                                                          ? const Color(0xFF4ADE80)
                                                                                                          : const Color(0xFF22D3EE),
                                                                                                    ),
                                                                                                    const SizedBox(width: 6),
                                                                                                    Text(
                                                                                                      lFx.chromaKeyEnabled
                                                                                                          ? 'V2 Overlay: ${layer.name} (Chroma Key ON)'
                                                                                                          : 'V2 Video: ${layer.name}',
                                                                                                      style: const TextStyle(
                                                                                                        fontSize: 10.5,
                                                                                                        fontWeight: FontWeight.bold,
                                                                                                        color: Colors.white,
                                                                                                      ),
                                                                                                    ),
                                                                                                  ],
                                                                                                ),
                                                                                              )
                                                                                            : layer.type == 'shape'
                                                                                                ? _buildShapePreviewWidget(layer, lStyle, canvasW, canvasH)
                                                                                            : ConstrainedBox(
                                                                                                constraints: BoxConstraints(
                                                                                                  maxWidth: canvasW * 0.94,
                                                                                                ),
                                                                                                child: Container(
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
                                                                  canvasW:
                                                                      canvasW,
                                                                  canvasH:
                                                                      canvasH,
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
                                                                    canvasW:
                                                                        canvasW,
                                                                    canvasH:
                                                                        canvasH,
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
                            perCutTransitions: _perCutTransitions,
                            perCutDurations: _perCutDurations,
                            selectedCutIndex: _selectedCutIndex,
                            isDraggingTransition: _isDraggingTransition,
                            onDropCutTransition: (cutIdx, trId) {
                              setState(() {
                                _perCutTransitions[cutIdx] = trId;
                                _perCutDurations.putIfAbsent(
                                    cutIdx, () => _transitionDuration);
                                _selectedCutIndex = cutIdx;
                                _selectedTransition = trId;
                                _isDraggingTransition = false;
                                _statusMessage =
                                    'Dropped "$trId" onto Cut ${cutIdx + 1}↔${cutIdx + 2} (${(_perCutDurations[cutIdx] ?? _transitionDuration).toStringAsFixed(1)}s)';
                                _showStatusCard = true;
                              });
                            },
                            onSelectCutTransition: (cutIdx) {
                              setState(() {
                                _selectedCutIndex = cutIdx;
                                _selectedTab = 2; // Open Edit Tab right on Transitions!
                                final existing = _perCutTransitions[cutIdx];
                                if (existing != null && existing != 'none') {
                                  _selectedTransition = existing;
                                }
                                _statusMessage =
                                    'Editing Cut ${cutIdx + 1}↔${cutIdx + 2} transition';
                              });
                            },
                            onRemoveCutTransition: (cutIdx) {
                              setState(() {
                                _perCutTransitions.remove(cutIdx);
                                _perCutDurations.remove(cutIdx);
                                _statusMessage =
                                    'Removed transition from Cut ${cutIdx + 1}↔${cutIdx + 2}';
                                _showStatusCard = true;
                              });
                            },
                            canUndo: _undoStack.isNotEmpty || _hasPendingHistoryChange,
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
                            onToggleCaptionTrackVisibility: () {
                              _pushHistory();
                              setState(() {
                                _captionStyle.isVisible =
                                    !_captionStyle.isVisible;
                              });
                            },
                            onSelectCaptionTrack: (tid) => setState(() {
                              _activeCaptionTrackId = tid;
                              _selectedTab = 1;
                            }),
                            onSelectExtraCaption: (tid, cap) =>
                                _selectCaption(cap, trackId: tid),
                            onDeleteExtraCaption: (tid, cap) =>
                                _deleteCaption(cap, trackId: tid),
                            onToggleExtraCaptionTrackVisibility: (tid) {
                              _pushHistory();
                              setState(() {
                                final t = _findExtraCaptionTrack(tid);
                                if (t != null) {
                                  t.style.isVisible = !t.style.isVisible;
                                }
                              });
                            },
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
                            onLayerChanged: () {
                              setState(() {});
                              _markHistoryDirty();
                            },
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
                            onToggleAutoDucking: (v) {
                              _pushHistory();
                              setState(() {
                                _autoDucking = v;
                                _statusMessage =
                                    v ? 'Auto-Ducking ON' : 'Auto-Ducking OFF';
                              });
                            },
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
                            onCopySelected: _copySelected,
                            onPasteAtPlayhead: _pasteAtPlayhead,
                            onDuplicateSelected: _duplicateSelected,
                            onDuplicateLayer: _duplicateLayer,
                            onAltDuplicateClip: _altDuplicateClip,
                            onAltDuplicateLayer: _altDuplicateLayer,
                            onSynchronize: _handleTimelineSynchronize,
                            onRazorSplitAt: _handleRazorSplitAt,
                            onRippleDeleteClip: _rippleDeleteClip,
                            onRippleDeleteLayer: _rippleDeleteLayer,
                            onRippleDeleteGap: _rippleDeleteGap,
                            onRippleShift: _rippleShiftDownstream,
                            onAddTextAtTime: _addTextLayerAtTime,
                            v1TrackVisible: _v1TrackVisible,
                            onToggleV1Visibility: () {
                              setState(() => _v1TrackVisible = !_v1TrackVisible);
                            },
                            fps: _currentVideoFps,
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
            _markHistoryDirty();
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
                _pushHistory();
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HyperFramesCard(
              isProcessing: _isAnyBusy,
              projectAspectRatio: _aspectRatioMode,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onVideoReady: (path, isGreen) async =>
                  await _addHyperFramesGraphicToTimeline(
                    path,
                    isGreenScreen: isGreen,
                  ),
              onMultiVideosReady: (paths, autoTransitions) async =>
                  await _addHyperFramesCartoonScenesToTimeline(
                    paths,
                    autoTransitions: autoTransitions,
                  ),
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
            ),
            const SizedBox(height: 10),
            AiToolsTab(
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
            ),
          ],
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
                  label: 'With Emojis (Auto Context ✨)',
                  subtitle: 'Auto-add matching emojis (🌍 😂 🔥 ❤️) on captions',
                  value: _autoEmojis,
                  activeColor: const Color(0xFFFACC15),
                  enabled: !_isAnyBusy,
                  onChanged: (v) {
                    setState(() {
                      _autoEmojis = v;
                      AiToolsService.enableAutoEmojis = v;
                    });
                    AiToolsService.saveGeminiSettings();
                  },
                ),
                if (_autoEmojis || editCaps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1120),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(65),
                      ),
                    ),
                    child: Row(
                      children: [
                        for (final opt in const [
                          (
                            id: 'low',
                            label: 'Low',
                            hint: 'Sparse (~30% highlights only)'
                          ),
                          (
                            id: 'medium',
                            label: 'Medium',
                            hint: 'Balanced (~60% expressive lines)'
                          ),
                          (
                            id: 'every',
                            label: 'Every Line',
                            hint: 'Viral Kalakar style (~100% — 1 emoji/line)'
                          ),
                        ])
                          Expanded(
                            child: Tooltip(
                              message: opt.hint,
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () {
                                        setState(() {
                                          _autoEmojiDensity = opt.id;
                                          AiToolsService.autoEmojiDensity =
                                              opt.id;
                                          _statusMessage =
                                              'Emoji Density: ${opt.label} (${opt.hint})';
                                        });
                                        AiToolsService.saveGeminiSettings();
                                      },
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _autoEmojiDensity == opt.id
                                        ? const Color(0xFFFACC15).withAlpha(42)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: _autoEmojiDensity == opt.id
                                          ? const Color(0xFFFACC15)
                                          : Colors.transparent,
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Text(
                                    opt.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: _autoEmojiDensity == opt.id
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: _autoEmojiDensity == opt.id
                                          ? const Color(0xFFFDE047)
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
                if (editCaps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  () {
                    final hasTrackEmojis = editCaps
                        .any((c) => AiToolsService.hasAnyEmoji(c.text));
                    return Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message:
                                'Add context-matched emojis (🌍 😂 🔥 ❤️) to existing $activeTrackId captions without re-running Whisper (Ctrl+Z Undo)',
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFDE047),
                                side: BorderSide(
                                  color:
                                      const Color(0xFFFACC15).withAlpha(135),
                                ),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                minimumSize: const Size(0, 27),
                              ),
                              onPressed: _isAnyBusy
                                  ? null
                                  : _handleAddEmojisToActiveTrack,
                              icon: const Icon(
                                  Icons.emoji_emotions_rounded,
                                  size: 13),
                              label: Text(
                                hasTrackEmojis
                                    ? 'Refresh $activeTrackId (${AiToolsService.emojiDensityLabel(_autoEmojiDensity)}) ✨'
                                    : '+ Add Emojis (${AiToolsService.emojiDensityLabel(_autoEmojiDensity)}) ✨',
                                style: const TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                        if (hasTrackEmojis) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message:
                                'Remove all emojis cleanly from $activeTrackId (Ctrl+Z Undo)',
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white70,
                                side: BorderSide(
                                    color: Colors.white.withAlpha(45)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 5),
                                minimumSize: const Size(0, 27),
                              ),
                              onPressed: _isAnyBusy
                                  ? null
                                  : _handleStripEmojisFromActiveTrack,
                              icon: const Icon(Icons.cleaning_services_rounded,
                                  size: 12),
                              label: const Text('No Emoji',
                                  style: TextStyle(fontSize: 9.2)),
                            ),
                          ),
                        ],
                      ],
                    );
                  }(),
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
                const SizedBox(height: 6),
                _buildViralCaptionPresetsGrid(activeTrackId),
                const SizedBox(height: 7),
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
                      : (v) {
                          _pushHistory();
                          setState(() =>
                              editStyle.animationTemplate = v ?? 'karaoke');
                        },
                ),
                if (editStyle.usesHighlightColor) ...[
                  const SizedBox(height: 6),
                  StudioColorSwatchButton(
                    label: '$activeTrackId Highlight / Accent',
                    color: ColorUtils.parseColor(
                        editStyle.karaokeHighlightColorHex,
                        fallback: const Color(0xFF06B6D4)),
                    enabled: !_isAnyBusy,
                    onColorPicked: (c) {
                      _pushHistory();
                      setState(() {
                        final hex = ColorUtils.toHex(c);
                        if (isC1) _karaokeHighlightColor = hex;
                        editStyle.karaokeHighlightColorHex = hex;
                      });
                    },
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
                        onColorPicked: (c) {
                          _pushHistory();
                          setState(() =>
                              editStyle.textColorHex = ColorUtils.toHex(c));
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: editStyle.hasBackgroundBox
                            ? 'Box Color'
                            : 'Box (OFF)',
                        color: ColorUtils.parseColor(editStyle.bgColorHex,
                            fallback: Colors.black),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) {
                          _pushHistory();
                          setState(() {
                            editStyle.bgColorHex = ColorUtils.toHex(c);
                            editStyle.hasBackgroundBox = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Bold (B)',
                        value: editStyle.isBold,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isBold = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Italic (I)',
                        value: editStyle.isItalic,
                        activeColor: const Color(0xFFA855F7),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isItalic = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Shadow',
                        value: editStyle.hasShadow,
                        activeColor: const Color(0xFFFACC15),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.hasShadow = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Stroke',
                        value: editStyle.hasStroke,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.hasStroke = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'BG Box',
                        value: editStyle.hasBackgroundBox,
                        activeColor: const Color(0xFFA855F7),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() {
                            editStyle.hasBackgroundBox = v;
                            if (v && editStyle.bgOpacity < 0.08) {
                              editStyle.bgOpacity = 0.65;
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'RTL',
                        value: editStyle.isRtl,
                        activeColor: trackAccent,
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isRtl = v);
                        },
                      ),
                    ),
                  ],
                ),
                if (editStyle.hasShadow) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.fromLTRB(7, 5, 7, 2),
                    decoration: BoxDecoration(
                      color: StudioTheme.current.bgInput,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(65),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StudioColorSwatchButton(
                          label: 'Shadow Color',
                          color: ColorUtils.parseColor(
                              editStyle.shadowColorHex,
                              fallback: Colors.black),
                          enabled: !_isAnyBusy,
                          onColorPicked: (c) {
                            _pushHistory();
                            setState(() =>
                                editStyle.shadowColorHex = ColorUtils.toHex(c));
                          },
                        ),
                        Row(
                          children: [
                            SizedBox(
                              width: 72,
                              child: Text(
                                'Depth: ${editStyle.shadowDistance.toStringAsFixed(1)}',
                                style: const TextStyle(
                                    fontSize: 9, color: Colors.white70),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: editStyle.shadowDistance.clamp(0.0, 16.0),
                                min: 0.0,
                                max: 16.0,
                                divisions: 32,
                                activeColor: const Color(0xFFFACC15),
                                onChanged: _isAnyBusy
                                    ? null
                                    : (v) {
                                        setState(() =>
                                            editStyle.shadowDistance = v);
                                        _markHistoryDirty();
                                      },
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            SizedBox(
                              width: 72,
                              child: Text(
                                'Blur: ${editStyle.shadowBlur.toStringAsFixed(1)}px',
                                style: const TextStyle(
                                    fontSize: 9, color: Colors.white70),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: editStyle.shadowBlur.clamp(0.0, 20.0),
                                min: 0.0,
                                max: 20.0,
                                divisions: 40,
                                activeColor: const Color(0xFFFACC15),
                                onChanged: _isAnyBusy
                                    ? null
                                    : (v) {
                                        setState(
                                            () => editStyle.shadowBlur = v);
                                        _markHistoryDirty();
                                      },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (editStyle.hasBackgroundBox) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'Box Opacity: ${(editStyle.bgOpacity * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white70),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Slider(
                          value: editStyle.bgOpacity.clamp(0.0, 1.0),
                          min: 0.0,
                          max: 1.0,
                          divisions: 20,
                          activeColor: const Color(0xFFA855F7),
                          onChanged: _isAnyBusy
                              ? null
                              : (v) {
                                  setState(() {
                                    // Keep hasBackgroundBox true so bar stays visible at 0%
                                    editStyle.bgOpacity = v;
                                  });
                                  _markHistoryDirty();
                                },
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 5),
                // Unlimited Font Size (10..160px slider + quick size chips + custom up to 300px)
                Row(
                  children: [
                    Text(
                      '$activeTrackId Size: ${editStyle.fontSize.round()}px',
                      style: const TextStyle(
                          fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    for (final presetSz in const [28.0, 48.0, 80.0, 120.0])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () {
                                  _pushHistory();
                                  setState(
                                      () => editStyle.fontSize = presetSz);
                                },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: (editStyle.fontSize - presetSz).abs() < 1
                                  ? const Color(0xFF06B6D4).withAlpha(45)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: (editStyle.fontSize - presetSz).abs() < 1
                                    ? const Color(0xFF06B6D4)
                                    : StudioTheme.current.border,
                              ),
                            ),
                            child: Text(
                              '${presetSz.round()}',
                              style: const TextStyle(
                                fontSize: 8.5,
                                fontFamily: 'Consolas',
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Type exact Font Size (8 to 300 px)',
                      child: InkWell(
                        onTap: _isAnyBusy
                            ? null
                            : () async {
                                final ctrl = TextEditingController(
                                    text: '${editStyle.fontSize.round()}');
                                final res = await showDialog<double?>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor: const Color(0xFF151E32),
                                    title: Text('$activeTrackId Font Size (px)',
                                        style: const TextStyle(fontSize: 13)),
                                    content: TextField(
                                      controller: ctrl,
                                      autofocus: true,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Size (8 - 300 px)',
                                      ),
                                      onSubmitted: (v) => Navigator.pop(
                                          ctx, double.tryParse(v.trim())),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, null),
                                        child: const Text('Cancel'),
                                      ),
                                      ElevatedButton(
                                        onPressed: () => Navigator.pop(ctx,
                                            double.tryParse(ctrl.text.trim())),
                                        child: const Text('Apply'),
                                      ),
                                    ],
                                  ),
                                );
                                ctrl.dispose();
                                if (res != null && mounted) {
                                  _pushHistory();
                                  setState(() => editStyle.fontSize =
                                      res.clamp(8.0, 300.0).toDouble());
                                }
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: StudioTheme.current.accent.withAlpha(32),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Edit',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.bold,
                              color: StudioTheme.current.accentSoft,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: editStyle.fontSize.clamp(10.0, 160.0),
                  min: 10,
                  max: 160,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: _isAnyBusy
                      ? null
                      : (v) {
                          setState(() => editStyle.fontSize = v);
                          _markHistoryDirty();
                        },
                ),
                // Free 2D X-Pos & Y-Pos Sliders (-50% to +150% — Edges & Off-Screen + Drag on Preview!)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$activeTrackId X-Pos: ${(editStyle.xPosition * 100).round()}%',
                            style: const TextStyle(fontSize: 10),
                          ),
                          Slider(
                            value: editStyle.xPosition.clamp(-0.50, 1.50),
                            min: -0.50,
                            max: 1.50,
                            activeColor: const Color(0xFF06B6D4),
                            onChanged: _isAnyBusy
                                ? null
                                : (v) {
                                    setState(() => editStyle.xPosition = v);
                                    _markHistoryDirty();
                                  },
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
                            style: const TextStyle(fontSize: 10),
                          ),
                          Slider(
                            value: editStyle.yPosition.clamp(-0.50, 1.50),
                            min: -0.50,
                            max: 1.50,
                            activeColor: trackAccent,
                            onChanged: _isAnyBusy
                                ? null
                                : (v) {
                                    setState(() => editStyle.yPosition = v);
                                    _markHistoryDirty();
                                  },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Drag on preview or snap:',
                      style: TextStyle(fontSize: 9, color: Colors.white54),
                    ),
                    const Spacer(),
                    for (final snap in const [
                      (label: 'Left', x: 0.16, y: null),
                      (label: 'Center', x: 0.50, y: null),
                      (label: 'Right', x: 0.84, y: null),
                      (label: 'Top', x: null, y: 0.12),
                      (label: 'Mid', x: null, y: 0.50),
                      (label: 'Bot', x: null, y: 0.86),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () {
                                  _pushHistory();
                                  setState(() {
                                    if (snap.x != null) {
                                      editStyle.xPosition = snap.x!;
                                    }
                                    if (snap.y != null) {
                                      editStyle.yPosition = snap.y!;
                                    }
                                  });
                                },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: StudioTheme.current.border),
                            ),
                            child: Text(
                              snap.label,
                              style: const TextStyle(
                                  fontSize: 8.5, color: Colors.white70),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                if (editCaps.isNotEmpty) ...[
                  _buildCaptionFindReplacePanel(
                    activeTrackId: activeTrackId,
                    editStyle: editStyle,
                    trackAccent: trackAccent,
                    totalBlocks: editCaps.length,
                  ),
                  const SizedBox(height: 4),
                  // 1-Click Split @ Playhead & Merge Next Quick Action Strip
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message:
                              'Split caption at current Playhead (${_currentSec.toStringAsFixed(2)}s) — or at midpoint if Playhead is outside',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _splitCaptionAtPlayhead(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.content_cut_rounded,
                                      size: 11.5, color: Color(0xFFFBBF24)),
                                  SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Split @ Playhead',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.2,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFFDE68A),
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
                              'Merge selected (or active) caption block with the next caption block',
                          child: InkWell(
                            onTap: (_isAnyBusy || editCaps.length < 2)
                                ? null
                                : () => _mergeCaptionWithNext(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                              decoration: BoxDecoration(
                                color: editCaps.length >= 2
                                    ? const Color(0xFF10B981).withAlpha(24)
                                    : StudioTheme.current.bgInput,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: editCaps.length >= 2
                                      ? const Color(0xFF10B981).withAlpha(115)
                                      : StudioTheme.current.border,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.merge_type_rounded,
                                    size: 12.5,
                                    color: editCaps.length >= 2
                                        ? const Color(0xFF34D399)
                                        : Colors.white24,
                                  ),
                                  const SizedBox(width: 3.5),
                                  Flexible(
                                    child: Text(
                                      'Merge Next',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.2,
                                        fontWeight: FontWeight.bold,
                                        color: editCaps.length >= 2
                                            ? const Color(0xFFA7F3D0)
                                            : Colors.white24,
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
                  const SizedBox(height: 4),
                  // 1-Click Auto-Cleanup: Fix Overlaps & Tiny Gaps (Live Diagnostics Badge!)
                  () {
                    final diag = _analyzeActiveCleanupScope();
                    final hasIssues = diag.total > 0;
                    final hasOverlaps = diag.overlaps > 0;
                    final accentCol = hasOverlaps
                        ? const Color(0xFFF43F5E)
                        : (hasIssues
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFF22C55E));
                    final summaryParts = <String>[
                      if (diag.overlaps > 0) '${diag.overlaps} overlap',
                      if (diag.tinyGaps > 0) '${diag.tinyGaps} gap',
                      if (diag.badBlocks > 0) '${diag.badBlocks} fix',
                    ];
                    final badgeText = hasIssues
                        ? summaryParts.join(' • ')
                        : 'Clean ✓';
                    return Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message:
                                'Auto-fix colliding overlaps, close tiny flicker gaps (<=0.30s), sort out-of-order timestamps & remove empty blocks',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : _autoCleanupCaptionOverlapsAndGaps,
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: accentCol.withAlpha(hasIssues ? 28 : 16),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color:
                                        accentCol.withAlpha(hasIssues ? 135 : 80),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      hasIssues
                                          ? Icons.auto_fix_high_rounded
                                          : Icons.verified_rounded,
                                      size: 12,
                                      color: accentCol,
                                    ),
                                    const SizedBox(width: 4.5),
                                    Expanded(
                                      child: Text(
                                        'Fix Overlaps & Gaps',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 9.2,
                                          fontWeight: FontWeight.bold,
                                          color: hasIssues
                                              ? Colors.white
                                              : const Color(0xFF86EFAC),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: accentCol.withAlpha(42),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        badgeText,
                                        style: TextStyle(
                                          fontSize: 8.2,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: 'Consolas',
                                          color: hasOverlaps
                                              ? const Color(0xFFFDA4AF)
                                              : (hasIssues
                                                  ? const Color(0xFF67E8F9)
                                                  : const Color(0xFF4ADE80)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_extraCaptionTracks.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message:
                                'Clean all caption tracks (C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")}) together in 1 click',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => setState(() => _capCleanupAllTracks =
                                      !_capCleanupAllTracks),
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6.5, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _capCleanupAllTracks
                                      ? const Color(0xFF06B6D4).withAlpha(42)
                                      : StudioTheme.current.bgInput,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _capCleanupAllTracks
                                        ? const Color(0xFF06B6D4)
                                        : StudioTheme.current.border,
                                  ),
                                ),
                                child: Text(
                                  'All',
                                  style: TextStyle(
                                    fontSize: 8.8,
                                    fontWeight: _capCleanupAllTracks
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: _capCleanupAllTracks
                                        ? Colors.white
                                        : Colors.white60,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  }(),
                  const SizedBox(height: 5),
                  () {
                    final searchRx = _showCaptionFindReplace
                        ? _buildCaptionSearchRegex(_capFindController.text)
                        : null;
                    final indexedCaps = <({int num, CaptionItem cap, int hits})>[];
                    for (int i = 0; i < editCaps.length; i++) {
                      final c = editCaps[i];
                      final hits = searchRx != null
                          ? searchRx.allMatches(c.text).length
                          : 0;
                      if (_capFindFilterOnlyMatches &&
                          searchRx != null &&
                          hits == 0) {
                        continue;
                      }
                      indexedCaps.add((num: i + 1, cap: c, hits: hits));
                    }
                    return Container(
                      height: 155,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B1120),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: Colors.white.withAlpha(16)),
                      ),
                      child: indexedCaps.isEmpty
                          ? const Center(
                              child: Text(
                                'No matching caption blocks',
                                style: TextStyle(
                                    fontSize: 10.5, color: Colors.white38),
                              ),
                            )
                          : ListView.builder(
                              itemCount: indexedCaps.length,
                              itemBuilder: (ctx, idx) {
                                final entry = indexedCaps[idx];
                                final cap = entry.cap;
                                final isSel = cap.id == _selectedCaptionId;
                                final isMatch = entry.hits > 0;
                                final hasOverlapNext =
                                    entry.num < editCaps.length &&
                                        (editCaps[entry.num].startSec -
                                                cap.endSec) <
                                            -0.005;
                                return GestureDetector(
                                  onTap: () {
                                    _selectCaption(cap,
                                        trackId: activeTrackId);
                                    _seekToSeconds(cap.startSec + 0.05);
                                  },
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 5),
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: isSel
                                          ? trackAccent.withAlpha(24)
                                          : (isMatch
                                              ? const Color(0xFF22C55E)
                                                  .withAlpha(20)
                                              : const Color(0xFF151E32)),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: isSel
                                            ? trackAccent
                                            : (isMatch
                                                ? const Color(0xFF22C55E)
                                                    .withAlpha(135)
                                                : Colors.white.withAlpha(12)),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '$activeTrackId #${entry.num}  ${cap.timecode}',
                                                style: const TextStyle(
                                                    fontSize: 9,
                                                    fontFamily: 'Consolas',
                                                    color: Colors.white54),
                                              ),
                                            ),
                                            if (hasOverlapNext)
                                              Tooltip(
                                                message:
                                                    'Overlaps with #${entry.num + 1} — click "Fix Overlaps & Gaps" above',
                                                child: Container(
                                                  margin: const EdgeInsets.only(
                                                      right: 4),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 4,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF43F5E)
                                                        .withAlpha(46),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                    border: Border.all(
                                                      color: const Color(
                                                              0xFFF43F5E)
                                                          .withAlpha(150),
                                                      width: 0.7,
                                                    ),
                                                  ),
                                                  child: const Text(
                                                    'OVERLAP',
                                                    style: TextStyle(
                                                      fontSize: 7.2,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFFFDA4AF),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            if (isMatch)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    right: 4),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 4.5,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF22C55E)
                                                      .withAlpha(42),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${entry.hits}x',
                                                  style: const TextStyle(
                                                    fontSize: 8,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4ADE80),
                                                  ),
                                                ),
                                              ),
                                            Tooltip(
                                              message:
                                                  'Split #${entry.num} (at Playhead if inside, else Midpoint)',
                                              child: InkWell(
                                                onTap: _isAnyBusy
                                                    ? null
                                                    : () =>
                                                        _splitCaptionAtPlayhead(
                                                            targetCap: cap),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 4,
                                                      vertical: 1.5),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF59E0B)
                                                        .withAlpha(24),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                  ),
                                                  child: const Icon(
                                                    Icons.content_cut_rounded,
                                                    size: 11,
                                                    color: Color(0xFFFBBF24),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (entry.num < editCaps.length) ...[
                                              const SizedBox(width: 3),
                                              Tooltip(
                                                message:
                                                    'Merge #${entry.num} with #${entry.num + 1}',
                                                child: InkWell(
                                                  onTap: _isAnyBusy
                                                      ? null
                                                      : () =>
                                                          _mergeCaptionWithNext(
                                                              targetCap: cap),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 4,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFF10B981)
                                                          .withAlpha(24),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: const Icon(
                                                      Icons.merge_type_rounded,
                                                      size: 11.5,
                                                      color: Color(0xFF34D399),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(width: 3),
                                            Tooltip(
                                              message: 'Delete #${entry.num}',
                                              child: InkWell(
                                                onTap: _isAnyBusy
                                                    ? null
                                                    : () => _deleteCaption(cap,
                                                        trackId: activeTrackId),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(1.5),
                                                  child: Icon(
                                                    Icons.close_rounded,
                                                    size: 11.5,
                                                    color: Colors.white38,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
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
                                          style:
                                              const TextStyle(fontSize: 11.5),
                                          onChanged: (val) {
                                            setState(() => cap.text = val);
                                            _markHistoryDirty();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    );
                  }(),
                  const SizedBox(height: 6),
                  // 1-Click Export (.SRT / .VTT / .TXT) & Copy Transcript Bar
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: 'Save $activeTrackId Subtitles as .SRT',
                          child: InkWell(
                            onTap: _isAnyBusy ? null : _handleSaveC1ToSrt,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: StudioTheme.current.bgInput,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: StudioTheme.current.border),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.save_rounded,
                                      size: 11.5, color: Color(0xFFFACC15)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.SRT',
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              'Export $activeTrackId Subtitles as WebVTT (.VTT) for YouTube / Web',
                          child: InkWell(
                            onTap: _isAnyBusy ? null : _handleSaveCaptionsToVtt,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF06B6D4).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFF06B6D4).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.subtitles_rounded,
                                      size: 11.5, color: Color(0xFF22D3EE)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.VTT',
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF67E8F9),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              'Export $activeTrackId Clean Transcript as .TXT (no timestamps)',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _handleSaveCaptionsToTxt(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFA855F7).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFA855F7).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.description_rounded,
                                      size: 11.5, color: Color(0xFFD8B4FE)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.TXT',
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFE9D5FF),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              '1-Click Copy $activeTrackId Clean Transcript to Clipboard',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _handleCopyCaptionsTranscript(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _copiedTranscriptJustNow
                                    ? const Color(0xFF22C55E).withAlpha(42)
                                    : const Color(0xFF10B981).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: _copiedTranscriptJustNow
                                      ? const Color(0xFF22C55E)
                                      : const Color(0xFF10B981).withAlpha(115),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _copiedTranscriptJustNow
                                        ? Icons.check_rounded
                                        : Icons.copy_rounded,
                                    size: 11.5,
                                    color: _copiedTranscriptJustNow
                                        ? const Color(0xFF4ADE80)
                                        : const Color(0xFF34D399),
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      _copiedTranscriptJustNow
                                          ? 'Copied'
                                          : 'Copy',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.2,
                                        fontWeight: FontWeight.bold,
                                        color: _copiedTranscriptJustNow
                                            ? const Color(0xFF86EFAC)
                                            : const Color(0xFFA7F3D0),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        enabled: !_isAnyBusy,
                        tooltip:
                            'More Export & Copy Options (Timestamped TXT, Save As SRT, Export All Tracks)',
                        color: const Color(0xFF151E32),
                        padding: EdgeInsets.zero,
                        onSelected: (action) {
                          switch (action) {
                            case 'srt_as':
                              _handleSaveC1ToSrt(forceSaveAs: true);
                              break;
                            case 'txt_ts':
                              _handleSaveCaptionsToTxt(includeTimestamps: true);
                              break;
                            case 'copy_ts':
                              _handleCopyCaptionsTranscript(
                                  includeTimestamps: true);
                              break;
                            case 'copy_vtt':
                              _handleCopyCaptionsTranscript(asWebVtt: true);
                              break;
                            case 'bundle_all':
                              _handleExportAllCaptionTracksBundle();
                              break;
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'txt_ts',
                            child: Row(children: [
                              const Icon(Icons.schedule_rounded,
                                  size: 14, color: Color(0xFFD8B4FE)),
                              const SizedBox(width: 7),
                              Text('Save $activeTrackId Timestamped .TXT',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'copy_ts',
                            child: Row(children: [
                              const Icon(Icons.content_copy_rounded,
                                  size: 14, color: Color(0xFF34D399)),
                              const SizedBox(width: 7),
                              Text('Copy $activeTrackId with Timestamps',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'copy_vtt',
                            child: Row(children: [
                              const Icon(Icons.subtitles_rounded,
                                  size: 14, color: Color(0xFF22D3EE)),
                              const SizedBox(width: 7),
                              Text('Copy $activeTrackId WebVTT Text',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'srt_as',
                            child: Row(children: [
                              const Icon(Icons.save_as_rounded,
                                  size: 14, color: Color(0xFFFACC15)),
                              const SizedBox(width: 7),
                              Text('Save $activeTrackId .SRT As...',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'bundle_all',
                            child: Row(children: [
                              const Icon(Icons.folder_zip_rounded,
                                  size: 14, color: Colors.amberAccent),
                              const SizedBox(width: 7),
                              Text(
                                _extraCaptionTracks.isEmpty
                                    ? 'Export Bundle (.SRT + .VTT + .TXT)'
                                    : 'Export All Tracks (.SRT + .VTT + .TXT)',
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ]),
                          ),
                        ],
                        child: Container(
                          width: 26,
                          height: 25,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: const Icon(Icons.more_vert_rounded,
                              size: 13.5, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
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
                        ? 'Burn C1 Captions Into Video'
                        : 'Burn All Captions Into Video'),
                  ),
                ],
              ],
            ),
            accent: trackAccent,
          );
        }(),
        _buildYouTubeChaptersCard(),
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
                  if (isEditingTextLayer) _markHistoryDirty();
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
                      onColorPicked: (c) {
                        if (isEditingTextLayer) _pushHistory();
                        setState(() {
                          _textColor = ColorUtils.toHex(c);
                          if (isEditingTextLayer) selLayer.color = _textColor;
                        });
                      },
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
                              : (v) {
                                  setState(() {
                                    _textSize = v;
                                    if (isEditingTextLayer) {
                                      selLayer.size = v.round();
                                    }
                                  });
                                  if (isEditingTextLayer) _markHistoryDirty();
                                },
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
    final cutCount = math.max(0, _clips.length - 1);
    final activeCutIdx =
        cutCount > 0 ? _selectedCutIndex.clamp(0, cutCount - 1) : 0;
    final activeCutTrans = cutCount > 0
        ? (_perCutTransitions[activeCutIdx] ?? _selectedTransition)
        : _selectedTransition;
    final activeCutDur = cutCount > 0
        ? (_perCutDurations[activeCutIdx] ?? _transitionDuration)
        : _transitionDuration;

    const transitionCards = <({
      String id,
      String label,
      String cat,
      IconData icon,
    })>[
      // Fades (5)
      (id: 'dissolve', label: 'Dissolve', cat: 'fades', icon: Icons.blur_on_rounded),
      (id: 'fade', label: 'Crossfade', cat: 'fades', icon: Icons.gradient_rounded),
      (id: 'fadeblack', label: 'Fade Black', cat: 'fades', icon: Icons.brightness_2_rounded),
      (id: 'fadewhite', label: 'Flash White', cat: 'fades', icon: Icons.wb_sunny_rounded),
      (id: 'fadegrays', label: 'Fade Grays', cat: 'fades', icon: Icons.contrast_rounded),
      // Slides & Smooth Pan (8)
      (id: 'slideleft', label: 'Slide Left', cat: 'slides', icon: Icons.west_rounded),
      (id: 'slideright', label: 'Slide Right', cat: 'slides', icon: Icons.east_rounded),
      (id: 'slideup', label: 'Slide Up', cat: 'slides', icon: Icons.north_rounded),
      (id: 'slidedown', label: 'Slide Down', cat: 'slides', icon: Icons.south_rounded),
      (id: 'smoothleft', label: 'Smooth Left', cat: 'slides', icon: Icons.waves_rounded),
      (id: 'smoothright', label: 'Smooth Right', cat: 'slides', icon: Icons.waves_rounded),
      (id: 'smoothup', label: 'Smooth Up', cat: 'slides', icon: Icons.arrow_upward_rounded),
      (id: 'smoothdown', label: 'Smooth Down', cat: 'slides', icon: Icons.arrow_downward_rounded),
      // Wipes & Diagonals (12)
      (id: 'wipeleft', label: 'Wipe Left', cat: 'wipes', icon: Icons.swipe_left_rounded),
      (id: 'wiperight', label: 'Wipe Right', cat: 'wipes', icon: Icons.swipe_right_rounded),
      (id: 'wipeup', label: 'Wipe Up', cat: 'wipes', icon: Icons.swipe_up_rounded),
      (id: 'wipedown', label: 'Wipe Down', cat: 'wipes', icon: Icons.swipe_down_rounded),
      (id: 'wipetl', label: 'Wipe Top-L', cat: 'wipes', icon: Icons.north_west_rounded),
      (id: 'wipetr', label: 'Wipe Top-R', cat: 'wipes', icon: Icons.north_east_rounded),
      (id: 'wipebl', label: 'Wipe Bot-L', cat: 'wipes', icon: Icons.south_west_rounded),
      (id: 'wipebr', label: 'Wipe Bot-R', cat: 'wipes', icon: Icons.south_east_rounded),
      (id: 'diagtl', label: 'Diagonal TL', cat: 'wipes', icon: Icons.call_made_rounded),
      (id: 'diagtr', label: 'Diagonal TR', cat: 'wipes', icon: Icons.call_received_rounded),
      (id: 'diagbl', label: 'Diagonal BL', cat: 'wipes', icon: Icons.south_west_rounded),
      (id: 'diagbr', label: 'Diagonal BR', cat: 'wipes', icon: Icons.south_east_rounded),
      // Zoom & Geometric Shapes (10)
      (id: 'zoomin', label: 'Zoom In', cat: 'zoom', icon: Icons.zoom_in_rounded),
      (id: 'circleopen', label: 'Circle Open', cat: 'zoom', icon: Icons.adjust_rounded),
      (id: 'circleclose', label: 'Circle Close', cat: 'zoom', icon: Icons.circle_outlined),
      (id: 'circlecrop', label: 'Circle Crop', cat: 'zoom', icon: Icons.vignette_rounded),
      (id: 'rectcrop', label: 'Rect Crop', cat: 'zoom', icon: Icons.crop_square_rounded),
      (id: 'radial', label: 'Radial Sweep', cat: 'zoom', icon: Icons.radar_rounded),
      (id: 'horzopen', label: 'Horz Open', cat: 'zoom', icon: Icons.unfold_more_rounded),
      (id: 'horzclose', label: 'Horz Close', cat: 'zoom', icon: Icons.unfold_less_rounded),
      (id: 'vertopen', label: 'Vert Open', cat: 'zoom', icon: Icons.swap_horiz_rounded),
      (id: 'vertclose', label: 'Vert Close', cat: 'zoom', icon: Icons.compress_rounded),
      // Creative & Cinema Motion (9)
      (id: 'pixelize', label: 'Pixelize', cat: 'creative', icon: Icons.grid_on_rounded),
      (id: 'hblur', label: 'Blur Morph', cat: 'creative', icon: Icons.blur_linear_rounded),
      (id: 'distance', label: 'Color Morph', cat: 'creative', icon: Icons.auto_fix_high_rounded),
      (id: 'squeezeh', label: 'Squeeze H', cat: 'creative', icon: Icons.fit_screen_rounded),
      (id: 'squeezev', label: 'Squeeze V', cat: 'creative', icon: Icons.height_rounded),
      (id: 'hlslice', label: 'Slice Left', cat: 'creative', icon: Icons.view_week_rounded),
      (id: 'hrslice', label: 'Slice Right', cat: 'creative', icon: Icons.view_column_rounded),
      (id: 'hlwind', label: 'Wind Left', cat: 'creative', icon: Icons.air_rounded),
      (id: 'hrwind', label: 'Wind Right', cat: 'creative', icon: Icons.air_rounded),
    ];

    final filteredTransitions = _transitionCategory == 'all'
        ? transitionCards
        : transitionCards.where((t) => t.cat == _transitionCategory).toList();

    const visualColorPresets = <({
      String key,
      String label,
      List<Color> swatch,
      double b,
      double c,
      double s,
      double w,
      double v,
      double sh,
    })>[
      (
        key: 'Default (Reset)',
        label: 'Original',
        swatch: [Color(0xFF475569), Color(0xFF94A3B8)],
        b: 0.0,
        c: 1.0,
        s: 1.0,
        w: 0.0,
        v: 0.0,
        sh: 0.0,
      ),
      (
        key: 'Cinematic Warm',
        label: 'Teal & Warm',
        swatch: [Color(0xFF0E7490), Color(0xFFF59E0B)],
        b: 0.02,
        c: 1.15,
        s: 1.22,
        w: 0.35,
        v: 0.25,
        sh: 0.40,
      ),
      (
        key: 'Dark Moody',
        label: 'Dark Moody',
        swatch: [Color(0xFF0F172A), Color(0xFF334155)],
        b: -0.06,
        c: 1.28,
        s: 0.82,
        w: -0.22,
        v: 0.45,
        sh: 0.35,
      ),
      (
        key: 'Vibrant Pop',
        label: 'Vibrant Pop',
        swatch: [Color(0xFF06B6D4), Color(0xFFEC4899)],
        b: 0.04,
        c: 1.18,
        s: 1.42,
        w: 0.12,
        v: 0.10,
        sh: 0.55,
      ),
      (
        key: 'Vintage Film',
        label: 'Vintage Film',
        swatch: [Color(0xFF78350F), Color(0xFFD97706)],
        b: 0.02,
        c: 0.94,
        s: 0.78,
        w: 0.45,
        v: 0.35,
        sh: 0.0,
      ),
      (
        key: 'Black & White',
        label: 'B&W Noir',
        swatch: [Color(0xFF111827), Color(0xFFE5E7EB)],
        b: 0.01,
        c: 1.30,
        s: 0.0,
        w: 0.0,
        v: 0.40,
        sh: 0.45,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. PER-CUT SMART TRANSITIONS
        _buildToolCard(
          'Transitions (44 Pro • Drag & Drop)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withAlpha(20),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(90)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.drag_indicator_rounded,
                        size: 13, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        cutCount > 0
                            ? 'Drag any transition & drop between clips on V1 (or click a cut below).'
                            : 'Add or Split 2+ clips on V1, then Drag & Drop transitions between cuts!',
                        style: const TextStyle(
                          fontSize: 9.0,
                          color: Color(0xFFA5F3FC),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (cutCount > 0) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < cutCount; i++)
                        () {
                          final assigned = _perCutTransitions[i];
                          final hasTr = assigned != null &&
                              assigned.isNotEmpty &&
                              assigned != 'none';
                          final isCur = activeCutIdx == i;
                          return Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: InkWell(
                              onTap: _isProcessing
                                  ? null
                                  : () => setState(() => _selectedCutIndex = i),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(7, 3.5, 5, 3.5),
                                decoration: BoxDecoration(
                                  color: isCur
                                      ? const Color(0xFF06B6D4).withAlpha(42)
                                      : (hasTr
                                          ? const Color(0xFF7C3AED).withAlpha(32)
                                          : const Color(0xFF0B1120)),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isCur
                                        ? const Color(0xFF06B6D4)
                                        : (hasTr
                                            ? const Color(0xFFA855F7)
                                            : Colors.white24),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Cut ${i + 1}↔${i + 2}: ${hasTr ? assigned : "None"}',
                                      style: TextStyle(
                                        fontSize: 9.0,
                                        fontWeight: isCur || hasTr
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        color: isCur
                                            ? const Color(0xFF22D3EE)
                                            : (hasTr
                                                ? const Color(0xFFE9D5FF)
                                                : Colors.white54),
                                      ),
                                    ),
                                    if (hasTr) ...[
                                      const SizedBox(width: 4),
                                      InkWell(
                                        onTap: _isProcessing
                                            ? null
                                            : () => setState(() {
                                                  _perCutTransitions.remove(i);
                                                  _perCutDurations.remove(i);
                                                }),
                                        child: const Icon(Icons.close_rounded,
                                            size: 11, color: Colors.white60),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        }(),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              // Category Tabs: All (44) | Fades | Slides | Wipes | Zoom | Creative
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final cat in const [
                      (id: 'all', label: 'All (44)'),
                      (id: 'fades', label: 'Fades'),
                      (id: 'slides', label: 'Slides'),
                      (id: 'wipes', label: 'Wipes'),
                      (id: 'zoom', label: 'Zoom & Shapes'),
                      (id: 'creative', label: 'Creative'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _transitionCategory = cat.id),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: _transitionCategory == cat.id
                                  ? const Color(0xFF06B6D4).withAlpha(42)
                                  : const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _transitionCategory == cat.id
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              cat.label,
                              style: TextStyle(
                                fontSize: 8.8,
                                fontWeight: _transitionCategory == cat.id
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _transitionCategory == cat.id
                                    ? const Color(0xFF67E8F9)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // Scrollable Grid of 44 Draggable Transitions!
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 225),
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: filteredTransitions.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 5,
                    crossAxisSpacing: 5,
                    childAspectRatio: 3.05,
                  ),
                  itemBuilder: (ctx, idx) {
                    final tr = filteredTransitions[idx];
                    final isSel = activeCutTrans == tr.id;
                    final cardChild = Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6.5),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFF06B6D4).withAlpha(38)
                            : const Color(0xFF0B1120),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFF06B6D4)
                              : Colors.white.withAlpha(24),
                          width: isSel ? 1.2 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            tr.icon,
                            size: 12.5,
                            color: isSel
                                ? const Color(0xFF22D3EE)
                                : Colors.white60,
                          ),
                          const SizedBox(width: 4.5),
                          Expanded(
                            child: Text(
                              tr.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.4,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : Colors.white70,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.drag_indicator_rounded,
                            size: 11,
                            color: Colors.white24,
                          ),
                        ],
                      ),
                    );

                    return Draggable<String>(
                      data: 'transition:${tr.id}',
                      onDragStarted: () =>
                          setState(() => _isDraggingTransition = true),
                      onDragEnd: (_) =>
                          setState(() => _isDraggingTransition = false),
                      onDraggableCanceled: (_, __) =>
                          setState(() => _isDraggingTransition = false),
                      feedback: Material(
                        color: Colors.transparent,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white, width: 1.4),
                            boxShadow: const [
                              BoxShadow(color: Colors.black54, blurRadius: 10),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(tr.icon, size: 14, color: Colors.white),
                              const SizedBox(width: 5),
                              Text(
                                '${tr.label} — Drop between clips on V1',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(opacity: 0.35, child: cardChild),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () {
                                  setState(() {
                                    _selectedTransition = tr.id;
                                    if (cutCount > 0) {
                                      _perCutTransitions[activeCutIdx] = tr.id;
                                      _perCutDurations.putIfAbsent(
                                          activeCutIdx, () => _transitionDuration);
                                      _statusMessage =
                                          'Applied "${tr.label}" to Cut ${activeCutIdx + 1}↔${activeCutIdx + 2}';
                                    }
                                  });
                                },
                          borderRadius: BorderRadius.circular(6),
                          child: cardChild,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    cutCount > 0
                        ? 'Cut ${activeCutIdx + 1}↔${activeCutIdx + 2} Duration:'
                        : 'Duration:',
                    style: const TextStyle(fontSize: 10, color: Colors.white70),
                  ),
                  Text(
                    '${activeCutDur.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF22D3EE),
                    ),
                  ),
                ],
              ),
              Slider(
                value: activeCutDur.clamp(0.3, 3.0),
                min: 0.3,
                max: 3.0,
                divisions: 27,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() {
                          _transitionDuration = v;
                          if (cutCount > 0) {
                            _perCutDurations[activeCutIdx] = v;
                          }
                        });
                      },
              ),
              if (cutCount > 0) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () {
                                final rng = math.Random();
                                setState(() {
                                  for (int i = 0; i < cutCount; i++) {
                                    _perCutTransitions[i] = transitionCards[
                                            rng.nextInt(transitionCards.length)]
                                        .id;
                                    _perCutDurations[i] = _transitionDuration;
                                  }
                                  _statusMessage =
                                      'Randomized $cutCount cut transitions!';
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.shuffle_rounded, size: 12),
                        label: const Text('Random',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () {
                                setState(() {
                                  for (int i = 0; i < cutCount; i++) {
                                    _perCutTransitions[i] = activeCutTrans;
                                    _perCutDurations[i] = activeCutDur;
                                  }
                                  _statusMessage =
                                      'Applied "$activeCutTrans" to all $cutCount cuts.';
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.done_all_rounded, size: 12),
                        label: const Text('Apply All',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ),
                    if (_perCutTransitions.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'Clear All Cut Transitions',
                        child: OutlinedButton(
                          onPressed: _isProcessing
                              ? null
                              : () {
                                  setState(() {
                                    _perCutTransitions.clear();
                                    _perCutDurations.clear();
                                    _statusMessage =
                                        'Cleared all cut transitions.';
                                  });
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            minimumSize: const Size(0, 26),
                          ),
                          child: const Icon(Icons.clear_all_rounded, size: 13),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withAlpha(20),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: const Color(0xFF10B981).withAlpha(90)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.play_circle_filled_rounded,
                        size: 13, color: Color(0xFF34D399)),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Live Preview Active! Hit Play to watch transitions live — they render automatically on Export.',
                        style: TextStyle(
                          fontSize: 9.2,
                          color: Color(0xFFA7F3D0),
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_isProcessing || _clips.length < 2)
                          ? null
                          : () async {
                              final sorted = List<VideoClipItem>.from(_clips)
                                ..sort((a, b) => a.startSec.compareTo(b.startSec));
                              final cIdx = _selectedCutIndex
                                  .clamp(0, math.max(0, sorted.length - 2))
                                  .toInt();
                              final seam = sorted[cIdx].endSec;
                              final jumpSec = (seam - 1.2)
                                  .clamp(0.0, _playableTimelineEndSec)
                                  .toDouble();
                              await _seekToSeconds(jumpSec);
                              if (!_isPlaying) {
                                await _togglePlayPause();
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF22D3EE),
                        side: BorderSide(
                            color: const Color(0xFF06B6D4).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                        minimumSize: const Size(0, 30),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 15),
                      label: const Text(
                        'Preview Cut',
                        style: TextStyle(
                            fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_isProcessing || _clips.length < 2)
                          ? null
                          : _exportTimeline,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                        minimumSize: const Size(0, 30),
                      ),
                      icon: const Icon(Icons.movie_creation_rounded, size: 14),
                      label: const Text(
                        'Export Video',
                        style: TextStyle(
                            fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 2. PRO COLOR GRADING (Visual Presets + Warmth + Vignette + Sharpen + Before/After)
        _buildToolCard(
          'Pro Color Grading',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || _isAutoAnalyzingColor || !hasVideos)
                    ? null
                    : _handleAutoColorEnhance,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  minimumSize: const Size(0, 32),
                ),
                icon: _isAutoAnalyzingColor
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  _isAutoAnalyzingColor
                      ? 'Analyzing Video Colors...'
                      : 'AI Auto Color Enhance (1-Click)',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (_autoColorDiagnosis != null) ...[
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(24),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(110),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.analytics_rounded,
                          size: 12.5, color: Color(0xFF22D3EE)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          _autoColorDiagnosis!,
                          style: const TextStyle(
                            fontSize: 9.2,
                            color: Color(0xFFA5F3FC),
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: 'Draggable Split-Screen Curtain (Left: Original | Right: Graded)',
                      child: InkWell(
                        onTap: () => setState(() {
                          _colorSplitScreen = !_colorSplitScreen;
                          if (_colorSplitScreen) _colorBeforeAfter = false;
                        }),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 4.5),
                          decoration: BoxDecoration(
                            color: _colorSplitScreen
                                ? const Color(0xFF06B6D4).withAlpha(42)
                                : const Color(0xFF0B1120),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _colorSplitScreen
                                  ? const Color(0xFF06B6D4)
                                  : Colors.white24,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.vertical_split_rounded,
                                size: 12.5,
                                color: _colorSplitScreen
                                    ? const Color(0xFF22D3EE)
                                    : Colors.white70,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _colorSplitScreen ? 'Split ON' : 'Split View',
                                style: TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.bold,
                                  color: _colorSplitScreen
                                      ? const Color(0xFF67E8F9)
                                      : Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() {
                        _colorBeforeAfter = !_colorBeforeAfter;
                        if (_colorBeforeAfter) _colorSplitScreen = false;
                      }),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4.5),
                        decoration: BoxDecoration(
                          color: _colorBeforeAfter
                              ? const Color(0xFFFACC15).withAlpha(38)
                              : const Color(0xFF0B1120),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _colorBeforeAfter
                                ? const Color(0xFFFACC15)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _colorBeforeAfter
                                  ? Icons.visibility_off_rounded
                                  : Icons.compare_rounded,
                              size: 12.5,
                              color: _colorBeforeAfter
                                  ? const Color(0xFFFDE047)
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              _colorBeforeAfter ? 'Original' : 'Before/After',
                              style: TextStyle(
                                fontSize: 9.2,
                                fontWeight: FontWeight.bold,
                                color: _colorBeforeAfter
                                    ? const Color(0xFFFDE047)
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Reset all Color Grading, LUT & Film FX',
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () {
                              _pushHistory();
                              setState(() {
                                _selectedColorPreset = 'Default (Reset)';
                                _activeCustomColorPresetId = null;
                                _brightness = 0.0;
                                _contrast = 1.0;
                                _saturation = 1.0;
                                _colorWarmth = 0.0;
                                _colorVignette = 0.0;
                                _colorSharpen = 0.0;
                                _filmGrain = 0.0;
                                _softGlow = 0.0;
                                _rgbSplit = 0.0;
                                _colorBeforeAfter = false;
                                _colorSplitScreen = false;
                                _customLutPath = null;
                                _selectedBuiltInLutId = null;
                                _activeLutPreviewMatrix = null;
                                _lutIntensity = 1.0;
                                _autoColorDiagnosis = null;
                              });
                            },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4.5),
                        minimumSize: const Size(0, 26),
                      ),
                      child: const Icon(Icons.refresh_rounded, size: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.bookmarks_rounded,
                      size: 11.5, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _customColorPresets.isEmpty
                          ? 'My Saved Grades'
                          : 'My Saved Grades (${_customColorPresets.length})',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _isAnyBusy ? null : _showSaveCustomColorPresetDialog,
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(34),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(140)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bookmark_add_rounded,
                              size: 10.5, color: Color(0xFF22D3EE)),
                          SizedBox(width: 3),
                          Text(
                            '+ Save Grade',
                            style: TextStyle(
                              fontSize: 8.8,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF67E8F9),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_customColorPresets.isNotEmpty) ...[
                const SizedBox(height: 5),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final cp in _customColorPresets)
                      () {
                        final isSel = _activeCustomColorPresetId == cp.id;
                        return InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => _applyCustomColorPreset(cp),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(6, 3.5, 4, 3.5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF06B6D4).withAlpha(42)
                                  : const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white24,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.palette_rounded,
                                  size: 10.5,
                                  color: isSel
                                      ? const Color(0xFF22D3EE)
                                      : Colors.white54,
                                ),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 105),
                                  child: Text(
                                    cp.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: isSel
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                InkWell(
                                  onTap: _isProcessing
                                      ? null
                                      : () => _deleteCustomColorPreset(cp),
                                  child: const Icon(Icons.close_rounded,
                                      size: 10.5, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ],
              const SizedBox(height: 7),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visualColorPresets.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                  childAspectRatio: 2.9,
                ),
                itemBuilder: (ctx, i) {
                  final pItem = visualColorPresets[i];
                  final isSel = _selectedColorPreset == pItem.key;
                  return InkWell(
                    onTap: _isProcessing
                        ? null
                        : () {
                            _pushHistory();
                            setState(() {
                              _selectedColorPreset = pItem.key;
                              _brightness = pItem.b;
                              _contrast = pItem.c;
                              _saturation = pItem.s;
                              _colorWarmth = pItem.w;
                              _colorVignette = pItem.v;
                              _colorSharpen = pItem.sh;
                              _colorBeforeAfter = false;
                            });
                          },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFF06B6D4).withAlpha(32)
                            : const Color(0xFF0B1120),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFF06B6D4)
                              : Colors.white.withAlpha(24),
                          width: isSel ? 1.3 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: LinearGradient(
                                colors: pItem.swatch,
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(color: Colors.white24),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              pItem.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.6,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Text('Brightness: ${_brightness.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 10)),
              Slider(
                value: _brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _brightness = v);
                        _markHistoryDirty();
                      },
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
                    : (v) {
                        setState(() => _contrast = v);
                        _markHistoryDirty();
                      },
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
                    : (v) {
                        setState(() => _saturation = v);
                        _markHistoryDirty();
                      },
              ),
              Text(
                'Warmth / Temp: ${_colorWarmth >= 0 ? "+" : ""}${(_colorWarmth * 100).round()}%',
                style: const TextStyle(fontSize: 10),
              ),
              Slider(
                value: _colorWarmth,
                min: -1.0,
                max: 1.0,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _colorWarmth = v),
              ),
              Text(
                'Vignette (Cinematic Edges): ${(_colorVignette * 100).round()}%',
                style: const TextStyle(fontSize: 10),
              ),
              Slider(
                value: _colorVignette,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFA855F7),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _colorVignette = v),
              ),
              Text(
                'Sharpen / Clarity: ${_colorSharpen.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 10),
              ),
              Slider(
                value: _colorSharpen,
                min: 0.0,
                max: 2.0,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _colorSharpen = v),
              ),
              Container(
                padding: const EdgeInsets.all(7),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: _customLutPath != null
                        ? const Color(0xFF06B6D4).withAlpha(140)
                        : Colors.white.withAlpha(24),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_awesome_rounded,
                            size: 11.5, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 4),
                        const Text(
                          'Built-In Cinematic .CUBE LUTs (10)',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF67E8F9),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: FFmpegService.builtInLutPack.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        childAspectRatio: 3.1,
                      ),
                      itemBuilder: (ctx, i) {
                        final lut = FFmpegService.builtInLutPack[i];
                        final isSel = _selectedBuiltInLutId == lut.id;
                        return InkWell(
                          onTap: _isProcessing
                              ? null
                              : () =>
                                  _handleSelectBuiltInLut(lut.id, lut.name),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF06B6D4).withAlpha(40)
                                  : const Color(0xFF151E32),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white.withAlpha(20),
                                width: isSel ? 1.2 : 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    gradient: LinearGradient(
                                      colors: [Color(lut.c1), Color(lut.c2)],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    lut.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: isSel
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: isSel
                                          ? Colors.white
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                _isProcessing ? null : _handlePickCustomLut,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              minimumSize: const Size(0, 27),
                            ),
                            icon: const Icon(Icons.color_lens_rounded,
                                size: 13),
                            label: Text(
                              _customLutPath != null
                                  ? 'LUT: ${p.basename(_customLutPath!)}'
                                  : 'Import Custom .CUBE LUT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 9.8),
                            ),
                          ),
                        ),
                        if (_customLutPath != null) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Remove Custom LUT',
                            child: InkWell(
                              onTap: _isProcessing
                                  ? null
                                  : () => setState(() {
                                        _customLutPath = null;
                                        _selectedBuiltInLutId = null;
                                        _activeLutPreviewMatrix = null;
                                        _lutIntensity = 1.0;
                                      }),
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent.withAlpha(32),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Icon(Icons.close_rounded,
                                    size: 13, color: Colors.redAccent),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (_customLutPath != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('LUT Strength:',
                              style: TextStyle(
                                  fontSize: 9.8, color: Colors.white70)),
                          Text(
                            '${(_lutIntensity * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 9.8,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _lutIntensity,
                        min: 0.1,
                        max: 1.0,
                        divisions: 18,
                        activeColor: const Color(0xFF06B6D4),
                        onChanged: _isProcessing
                            ? null
                            : (v) => setState(() => _lutIntensity = v),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        size: 11.5, color: Color(0xFF4ADE80)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _customLutPath != null
                            ? 'Live LUT + Grading auto-included when you click Export!'
                            : 'Live Grading auto-included when you click Export!',
                        style: const TextStyle(
                          fontSize: 9.0,
                          color: Color(0xFF86EFAC),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.adjustColors(
                            path,
                            brightness: _brightness,
                            contrast: _contrast,
                            saturation: _saturation,
                            warmth: _colorWarmth,
                            vignette: _colorVignette,
                            sharpen: _colorSharpen,
                            cinematicBars: _cinematicBarsEnabled,
                            cinematicBarHeight: _cinematicBarsRatio,
                            cinematicBarFocus: _cinematicBarsFocus,
                            lutPath: _customLutPath,
                            lutIntensity: _lutIntensity,
                            filmGrain: _filmGrain,
                            softGlow: _softGlow,
                            rgbSplit: _rgbSplit,
                            onProgress: onProg,
                          ),
                          _customLutPath != null
                              ? 'Bake LUT + Color Grading'
                              : 'Bake Color Grading',
                        ),
                icon: const Icon(Icons.tune_rounded, size: 14),
                label: Text(_customLutPath != null
                    ? 'Bake LUT + Grading to Clip (Optional)'
                    : 'Bake Grading to Clip (Optional)'),
              ),
            ],
          ),
        ),

        // 2B. CINEMATIC FILM FX (Film Grain + Dreamy Soft Glow + RGB Chromatic Split)
        _buildToolCard(
          'Cinematic Film FX',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Film Grain (35mm Texture):',
                      style: TextStyle(fontSize: 10, color: Colors.white70)),
                  Text(
                    '${(_filmGrain * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _filmGrain,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _filmGrain = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Soft Glow / Dreamy Bloom:',
                      style: TextStyle(fontSize: 10, color: Colors.white70)),
                  Text(
                    '${(_softGlow * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFDE047),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _softGlow,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFFACC15),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _softGlow = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('RGB Split (Chromatic Fringe):',
                      style: TextStyle(fontSize: 10, color: Colors.white70)),
                  Text(
                    '${(_rgbSplit * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFF472B6),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _rgbSplit,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFEC4899),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _rgbSplit = v),
              ),
              Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded,
                      size: 11.5, color: Color(0xFF4ADE80)),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'Live Preview + Auto-Included in Main Export',
                      style: TextStyle(fontSize: 9.0, color: Color(0xFF86EFAC)),
                    ),
                  ),
                  if (_filmGrain > 0.01 || _softGlow > 0.01 || _rgbSplit > 0.01)
                    InkWell(
                      onTap: _isProcessing
                          ? null
                          : () => setState(() {
                                _filmGrain = 0.0;
                                _softGlow = 0.0;
                                _rgbSplit = 0.0;
                              }),
                      child: const Text(
                        'Reset FX',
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
          ),
          accent: const Color(0xFFEC4899),
        ),

        // 3. SUBJECT-SAFE CINEMATIC BLACK BARS (TOP & BOTTOM ONLY)
        _buildToolCard(
          'Cinematic Bars (Top & Bottom)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioCompactToggle(
                label: 'Live Cinematic Black Bars',
                subtitle: 'Top & Bottom only • Auto-included in Main Export',
                value: _cinematicBarsEnabled,
                activeColor: const Color(0xFFA855F7),
                enabled: !_isProcessing,
                onChanged: (v) => setState(() => _cinematicBarsEnabled = v),
              ),
              if (_cinematicBarsEnabled) ...[
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Bar Thickness:',
                        style: TextStyle(fontSize: 10, color: Colors.white70)),
                    Text(
                      '${(_cinematicBarsRatio * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFFD8B4FE),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _cinematicBarsRatio,
                  min: 0.05,
                  max: 0.22,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _cinematicBarsRatio = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Subject Framing (No Head Cut):',
                        style: TextStyle(fontSize: 10, color: Colors.white70)),
                    Text(
                      _cinematicBarsFocus >= 0.45
                          ? 'Head Safe'
                          : (_cinematicBarsFocus <= -0.45
                              ? 'Bottom'
                              : 'Center'),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF4ADE80),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final opt in const [
                      (label: 'Head Safe', val: 1.0),
                      (label: 'Balanced', val: 0.65),
                      (label: 'Center', val: 0.0),
                      (label: 'Bottom', val: -1.0),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: InkWell(
                            onTap: _isProcessing
                                ? null
                                : () => setState(
                                    () => _cinematicBarsFocus = opt.val),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                    ? const Color(0xFFA855F7).withAlpha(42)
                                    : const Color(0xFF0B1120),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                      ? const Color(0xFFA855F7)
                                      : Colors.white24,
                                ),
                              ),
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight:
                                      (_cinematicBarsFocus - opt.val).abs() < 0.12
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                  color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                      ? Colors.white
                                      : Colors.white70,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Slider(
                  value: _cinematicBarsFocus,
                  min: -1.0,
                  max: 1.0,
                  divisions: 20,
                  activeColor: const Color(0xFF22C55E),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _cinematicBarsFocus = v),
                ),
              ],
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.applyCinematicBars(
                            path,
                            barRatio: _cinematicBarsRatio,
                            subjectFocus: _cinematicBarsFocus,
                            onProgress: onProg,
                          ),
                          'Cinematic Bars',
                        ),
                icon: const Icon(Icons.theaters_rounded, size: 14),
                label: const Text('Bake Bars to Clip (Optional)'),
              ),
            ],
          ),
          accent: const Color(0xFFA855F7),
        ),

        // 4. AUTO REMOVE SILENCE (JUMP-CUT)
        _buildToolCard(
          'Auto Remove Silence (Jump-Cut)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Automatically detects and cuts out dead silent pauses from talking-head or voiceover videos.',
                style: TextStyle(fontSize: 9.5, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Silence Threshold:',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${_silenceThresholdDb.round()} dB',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _silenceThresholdDb,
                min: -45.0,
                max: -20.0,
                divisions: 25,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _silenceThresholdDb = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Min Pause Length:',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${_silenceMinDurSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _silenceMinDurSec,
                min: 0.3,
                max: 2.0,
                divisions: 17,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _silenceMinDurSec = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleAutoRemoveSilence,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.content_cut_rounded, size: 14),
                label: const Text(
                  'Auto Jump-Cut (Remove Silence)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF22C55E),
        ),

        // 5. KEN BURNS / SMOOTH SLOW ZOOM
        _buildToolCard(
          'Ken Burns / Slow Zoom (Image & Video)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              () {
                final kbImg = _activeKenBurnsImageLayer;
                final kbVid = kbImg == null ? _activePreviewClip : null;
                final isImg = kbImg != null;
                final targetLabel = isImg
                    ? 'Image: ${kbImg.name} (${(kbImg.endSec - kbImg.startSec).toStringAsFixed(1)}s)'
                    : (kbVid != null
                        ? (_isBlackVideoClip(kbVid)
                            ? 'Add an Image or Video to animate'
                            : 'Video: ${kbVid.name}')
                        : 'Select an Image or Video clip');
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: (isImg
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFFF59E0B))
                        .withAlpha(24),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: (isImg
                              ? const Color(0xFF06B6D4)
                              : const Color(0xFFF59E0B))
                          .withAlpha(110),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isImg ? Icons.image_rounded : Icons.videocam_rounded,
                        size: 12.5,
                        color: isImg
                            ? const Color(0xFF22D3EE)
                            : const Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          targetLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.2,
                            fontWeight: FontWeight.bold,
                            color: isImg
                                ? const Color(0xFFA5F3FC)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }(),
              const Text(
                'Works on BOTH Photos/Images (converts to smooth 30fps video) AND Videos (documentary zoom/pan).',
                style: TextStyle(fontSize: 9.2, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 4,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                  childAspectRatio: 3.1,
                ),
                itemBuilder: (ctx, i) {
                  const kbModes = [
                    (id: 'zoom_in', label: 'Zoom In', icon: Icons.zoom_in_rounded),
                    (id: 'zoom_out', label: 'Zoom Out', icon: Icons.zoom_out_rounded),
                    (id: 'pan_right', label: 'Pan Right', icon: Icons.east_rounded),
                    (id: 'pan_left', label: 'Pan Left', icon: Icons.west_rounded),
                  ];
                  final m = kbModes[i];
                  final isSel = _kenBurnsMode == m.id;
                  return InkWell(
                    onTap: _isProcessing
                        ? null
                        : () => setState(() => _kenBurnsMode = m.id),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFFF59E0B).withAlpha(36)
                            : const Color(0xFF0B1120),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(24),
                          width: isSel ? 1.2 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            m.icon,
                            size: 13,
                            color: isSel
                                ? const Color(0xFFFBBF24)
                                : Colors.white54,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              m.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.8,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Zoom Strength:',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '+${_kenBurnsAmount.round()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _kenBurnsAmount,
                min: 5.0,
                max: 35.0,
                divisions: 15,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _kenBurnsAmount = v),
              ),
              () {
                final kbImg = _activeKenBurnsImageLayer;
                final canRunKb = kbImg != null ||
                    (_activePreviewClip != null &&
                        !_isBlackVideoClip(_activePreviewClip!));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kbImg != null) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Image Motion Duration:',
                              style: TextStyle(fontSize: 10)),
                          Text(
                            '${(kbImg.endSec - kbImg.startSec).clamp(1.0, 60.0).toStringAsFixed(1)}s',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: (kbImg.endSec - kbImg.startSec).clamp(2.0, 30.0),
                        min: 2.0,
                        max: 30.0,
                        divisions: 28,
                        activeColor: const Color(0xFF06B6D4),
                        onChanged: _isProcessing
                            ? null
                            : (v) {
                                setState(() {
                                  kbImg.endSec = kbImg.startSec + v;
                                  _kenBurnsImageDurSec = v;
                                });
                              },
                      ),
                    ],
                    ElevatedButton.icon(
                      onPressed: (_isAnyBusy || !canRunKb)
                          ? null
                          : _handleApplyKenBurnsZoom,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kbImg != null
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
                      ),
                      icon: Icon(
                        kbImg != null
                            ? Icons.auto_awesome_motion_rounded
                            : Icons.motion_photos_on_rounded,
                        size: 14,
                      ),
                      label: Text(
                        kbImg != null
                            ? 'Animate Image (${(kbImg.endSec - kbImg.startSec).clamp(1.0, 60.0).toStringAsFixed(1)}s Ken Burns)'
                            : 'Apply Ken Burns to Video',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                );
              }(),
            ],
          ),
          accent: const Color(0xFFF59E0B),
        ),

        // 6. 1-CLICK FREEZE FRAME (AT PLAYHEAD)
        _buildToolCard(
          'Freeze Frame (At Playhead)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.pause_circle_outline_rounded,
                      size: 13, color: Color(0xFF38BDF8)),
                  const SizedBox(width: 5),
                  Text(
                    'Playhead Position: ${_formatDuration(_currentPos)}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final sec in const [1.0, 2.0, 3.0, 5.0])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _freezeHoldSec = sec),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_freezeHoldSec - sec).abs() < 0.05
                                  ? const Color(0xFF38BDF8).withAlpha(38)
                                  : const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: (_freezeHoldSec - sec).abs() < 0.05
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              '${sec.round()}s',
                              style: TextStyle(
                                fontSize: 9.8,
                                fontWeight: (_freezeHoldSec - sec).abs() < 0.05
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: (_freezeHoldSec - sec).abs() < 0.05
                                    ? const Color(0xFF7DD3FC)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Hold Duration:',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${_freezeHoldSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF7DD3FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _freezeHoldSec,
                min: 0.5,
                max: 6.0,
                divisions: 11,
                activeColor: const Color(0xFF38BDF8),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _freezeHoldSec = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleInsertFreezeFrame,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF38BDF8),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.ac_unit_rounded, size: 14),
                label: Text(
                  'Insert ${_freezeHoldSec.toStringAsFixed(1)}s Freeze Frame',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF38BDF8),
        ),

        // 7. 1-CLICK FADE IN / FADE OUT (VIDEO + AUDIO SYNC)
        _buildToolCard(
          'Fade In / Fade Out (Video + Audio)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final colOpt in const [
                    (id: 'black', label: 'Fade Black'),
                    (id: 'white', label: 'Flash White'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _fadeColor = colOpt.id),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 4.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _fadeColor == colOpt.id
                                  ? const Color(0xFF818CF8).withAlpha(42)
                                  : const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _fadeColor == colOpt.id
                                    ? const Color(0xFF818CF8)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              colOpt.label,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: _fadeColor == colOpt.id
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _fadeColor == colOpt.id
                                    ? Colors.white
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Fade In (Start):',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${_fadeInSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFA5B4FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _fadeInSec,
                min: 0.0,
                max: 4.0,
                divisions: 16,
                activeColor: const Color(0xFF818CF8),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _fadeInSec = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Fade Out (End):',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${_fadeOutSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFA5B4FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _fadeOutSec,
                min: 0.0,
                max: 4.0,
                divisions: 16,
                activeColor: const Color(0xFF818CF8),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _fadeOutSec = v),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        size: 11.5, color: Color(0xFF4ADE80)),
                    const SizedBox(width: 4),
                    const Expanded(
                      child: Text(
                        'Live Preview + Auto-Included in Main Export',
                        style: TextStyle(fontSize: 9.0, color: Color(0xFF86EFAC)),
                      ),
                    ),
                    if (_fadeInSec > 0.01 || _fadeOutSec > 0.01)
                      InkWell(
                        onTap: _isProcessing
                            ? null
                            : () => setState(() {
                                  _fadeInSec = 0.0;
                                  _fadeOutSec = 0.0;
                                }),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 9.2,
                            fontWeight: FontWeight.bold,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: (_isProcessing ||
                        !hasVideos ||
                        (_fadeInSec <= 0.05 && _fadeOutSec <= 0.05))
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.applyFadeInOut(
                            path,
                            fadeInSec: _fadeInSec,
                            fadeOutSec: _fadeOutSec,
                            fadeColor: _fadeColor,
                            onProgress: onProg,
                          ),
                          'Fade In/Out',
                        ),
                icon: const Icon(Icons.gradient_rounded, size: 14),
                label: const Text('Bake Fade to Clip (Optional)'),
              ),
            ],
          ),
          accent: const Color(0xFF818CF8),
        ),

        // 8. AUTO RETENTION PUNCH-IN ZOOM (YOUTUBE RETENTION BOOST)
        _buildToolCard(
          'Auto Retention Punch-In Zoom',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Automatically alternates 100% <-> Zoomed shots every few seconds (Head-Safe) to keep YouTube & Reels viewers hooked.',
                style: TextStyle(fontSize: 9.5, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final sec in const [5.0, 8.0, 12.0, 15.0])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _punchZoomIntervalSec = sec),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 4.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                  ? const Color(0xFFFB7185).withAlpha(40)
                                  : const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                    ? const Color(0xFFFB7185)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              'Every ${sec.round()}s',
                              style: TextStyle(
                                fontSize: 8.8,
                                fontWeight:
                                    (_punchZoomIntervalSec - sec).abs() < 0.1
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                    ? const Color(0xFFFDA4AF)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Punch Zoom Depth:',
                      style: TextStyle(fontSize: 10)),
                  Text(
                    '${(100 + _punchZoomPercent).round()}%',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFDA4AF),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _punchZoomPercent,
                min: 6.0,
                max: 24.0,
                divisions: 9,
                activeColor: const Color(0xFFFB7185),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _punchZoomPercent = v),
              ),
              StudioCompactToggle(
                label: 'Smooth Breathing Zoom (instead of Cut)',
                subtitle: 'OFF = Fast YouTube Punch-Cut • ON = Smooth Wave',
                value: _punchZoomSmooth,
                activeColor: const Color(0xFFFB7185),
                enabled: !_isProcessing,
                onChanged: (v) => setState(() => _punchZoomSmooth = v),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleApplyRetentionPunchZoom,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFB7185),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.center_focus_strong_rounded, size: 14),
                label: Text(
                  'Apply Retention Punch-In (${_punchZoomIntervalSec.round()}s)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFFFB7185),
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

class _FilmGrainPainter extends CustomPainter {
  final double intensity;
  final int seed;

  const _FilmGrainPainter({
    required this.intensity,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (intensity <= 0.02 || size.width <= 1 || size.height <= 1) return;
    final rng = math.Random(seed * 7919 + 13);
    final count = (intensity.clamp(0.0, 1.0) * 900).round().clamp(40, 900);
    final lightPts = <Offset>[];
    final darkPts = <Offset>[];
    for (int i = 0; i < count; i++) {
      final pt = Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height);
      if (i.isEven) {
        lightPts.add(pt);
      } else {
        darkPts.add(pt);
      }
    }
    final alpha = (intensity.clamp(0.0, 1.0) * 95).round().clamp(12, 110);
    canvas.drawPoints(
      ui.PointMode.points,
      lightPts,
      Paint()
        ..color = Colors.white.withAlpha(alpha)
        ..strokeWidth = 1.3,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      darkPts,
      Paint()
        ..color = Colors.black.withAlpha(alpha)
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _FilmGrainPainter oldDelegate) {
    return oldDelegate.intensity != intensity || oldDelegate.seed != seed;
  }
}


/// Real-Time Live Transition Geometric Path Clipper (Wipes, Diagonals, Circles, Barn Doors, Slices & Radial)
class _TransitionClipper extends CustomClipper<Path> {
  final String trId;
  final double progress;

  _TransitionClipper({required this.trId, required this.progress});

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final p = progress.clamp(0.0, 1.0);
    final path = Path();

    switch (trId) {
      case 'wipeleft':
      case 'hlslice':
      case 'hlwind':
        path.addRect(Rect.fromLTWH(w * (1.0 - p), 0, w * p, h));
        break;
      case 'wiperight':
      case 'hrslice':
      case 'hrwind':
        path.addRect(Rect.fromLTWH(0, 0, w * p, h));
        break;
      case 'wipeup':
        path.addRect(Rect.fromLTWH(0, h * (1.0 - p), w, h * p));
        break;
      case 'wipedown':
        path.addRect(Rect.fromLTWH(0, 0, w, h * p));
        break;
      case 'wipetl':
      case 'diagtl':
        path.moveTo(0, 0);
        path.lineTo(w * 2.0 * p, 0);
        path.lineTo(0, h * 2.0 * p);
        path.close();
        break;
      case 'wipetr':
      case 'diagtr':
        path.moveTo(w, 0);
        path.lineTo(w - (w * 2.0 * p), 0);
        path.lineTo(w, h * 2.0 * p);
        path.close();
        break;
      case 'wipebl':
      case 'diagbl':
        path.moveTo(0, h);
        path.lineTo(w * 2.0 * p, h);
        path.lineTo(0, h - (h * 2.0 * p));
        path.close();
        break;
      case 'wipebr':
      case 'diagbr':
        path.moveTo(w, h);
        path.lineTo(w - (w * 2.0 * p), h);
        path.lineTo(w, h - (h * 2.0 * p));
        path.close();
        break;
      case 'horzopen':
        final halfH = (h * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, (h / 2.0) - halfH, w, halfH * 2.0));
        break;
      case 'horzclose':
        final stripH = (h * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, 0, w, stripH));
        path.addRect(Rect.fromLTWH(0, h - stripH, w, stripH));
        break;
      case 'vertopen':
        final halfW = (w * p) / 2.0;
        path.addRect(Rect.fromLTWH((w / 2.0) - halfW, 0, halfW * 2.0, h));
        break;
      case 'vertclose':
        final stripW = (w * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, 0, stripW, h));
        path.addRect(Rect.fromLTWH(w - stripW, 0, stripW, h));
        break;
      case 'rectcrop':
        final rw = w * p;
        final rh = h * p;
        path.addRect(
          Rect.fromCenter(center: Offset(w / 2.0, h / 2.0), width: rw, height: rh),
        );
        break;
      case 'circleopen':
      case 'circlecrop':
        final maxR = math.sqrt((w * w) + (h * h)) * 0.55;
        path.addOval(
          Rect.fromCircle(center: Offset(w / 2.0, h / 2.0), radius: maxR * p),
        );
        break;
      case 'circleclose':
        final maxR = math.sqrt((w * w) + (h * h)) * 0.55;
        final outer = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
        final inner = Path()
          ..addOval(
            Rect.fromCircle(
              center: Offset(w / 2.0, h / 2.0),
              radius: (maxR * (1.0 - p)).clamp(0.0, maxR),
            ),
          );
        return Path.combine(PathOperation.difference, outer, inner);
      case 'radial':
        final maxR = math.sqrt((w * w) + (h * h));
        final sweep = (p * math.pi * 2.0).clamp(0.001, math.pi * 2.0 - 0.001);
        if (p >= 0.995) {
          path.addRect(Rect.fromLTWH(0, 0, w, h));
        } else {
          path.moveTo(w / 2.0, h / 2.0);
          path.arcTo(
            Rect.fromCircle(center: Offset(w / 2.0, h / 2.0), radius: maxR),
            -math.pi / 2.0,
            sweep,
            false,
          );
          path.close();
        }
        break;
      default:
        path.addRect(Rect.fromLTWH(0, 0, w * p, h));
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _TransitionClipper oldDelegate) =>
      oldDelegate.trId != trId || oldDelegate.progress != progress;
}
