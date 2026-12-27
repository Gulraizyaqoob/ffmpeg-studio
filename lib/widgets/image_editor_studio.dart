// Image Studio Pro — lib/widgets/image_editor_studio.dart (Verified Clean Build)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../models/text_style_presets.dart';
import '../services/ai_image_service.dart';
import '../services/ai_tools_service.dart';
import '../services/ffmpeg_service.dart';
import '../services/project_recovery_service.dart';
import '../services/psd_parser_service.dart';
import '../services/windows_pdf_service.dart';
import 'color_picker_dialog.dart';
import 'image_studio_pro_tools.dart';
import 'image_studio_stock_panel.dart';
import 'image_studio_extra_tools.dart';
import 'pdf_import_dialog.dart';

/// Active Photoshop-style tool inside ImageEditorStudio

// Modular Studio Parts (All placed in lib/widgets/)
part 'image_studio_models.dart';
part 'image_studio_top_bars.dart';
part 'image_studio_layers_panel.dart';
part 'image_studio_properties_panel.dart';
part 'image_studio_canvas_painter.dart';
part 'image_studio_engines.dart';

/// Full-Window Photoshop-Style Image Editor Studio built directly inside the Video Editor!
class ImageEditorStudio extends StatefulWidget {
  final String? initialImagePath;
  final String? linkedTimelineProjectPath;
  final List<String> projectImagePaths;
  final VoidCallback onClose;
  final Future<void> Function(String imagePath, {bool addAsOverlay})
      onSendToTimeline;
  final Future<void> Function(String pngPath, String fspimgPath)?
      onSendLiveProjectToTimeline;
  final void Function(String savedPath) onImageExported;
  final void Function(String message)? onStatusMessage;

  const ImageEditorStudio({
    super.key,
    this.initialImagePath,
    this.linkedTimelineProjectPath,
    this.projectImagePaths = const [],
    required this.onClose,
    required this.onSendToTimeline,
    this.onSendLiveProjectToTimeline,
    required this.onImageExported,
    this.onStatusMessage,
  });

  @override
  State<ImageEditorStudio> createState() => _ImageEditorStudioState();
}

class _ImageEditorStudioState extends State<ImageEditorStudio> {
  // Document Canvas Dimensions & Background
  int _docWidth = 1920;
  int _docHeight = 1080;
  int _origDocWidth = 1920;
  int _origDocHeight = 1080;
  int _prevDocWidth = 1920;
  int _prevDocHeight = 1080;
  String _docPresetId = 'yt_thumb';
  String _canvasBgMode = 'transparent'; // 'transparent', 'solid', 'gradient', 'blur'
  Color _canvasBgColor1 = const Color(0xFF0F172A);
  Color _canvasBgColor2 = const Color(0xFF1E1B4B);
  List<Color> _canvasBgGradColors = [
    const Color(0xFF0F172A),
    const Color(0xFF1E1B4B),
  ];
  List<double> _canvasBgGradStops = [0.0, 1.0];
  String _canvasBgGradStyle = 'linear';
  double _canvasBgGradAngleDeg = 135.0;
  bool _canvasBgGradReverse = false;
  int _selectedCanvasBgGradStopIdx = 0;
  int _selectedTextGradStopIdx = 0;
  int _selectedFxGradStopIdx = 0;
  double _canvasBgBlur = 24.0;
  bool _showCheckerboard = true;
  bool _showBeforeOriginal = false;

  // Viewport Zoom & Pan
  double _zoom = 0.55;
  Offset _panOffset = Offset.zero;
  Size _viewportSize = const Size(900, 600);
  bool _autoFitPending = true;

  // Layer Stack (index 0 = bottom, last = top — rendered bottom-to-top, displayed top-to-bottom like Photoshop!)
  final List<PsLayer> _layers = [];

  // Multi-Page PDF Document State (non-empty only while editing an imported multi-page PDF)
  String? _activePdfSourcePath;
  int _activePdfDpi = 200;
  final List<_PsPdfPageDoc> _pdfPages = [];
  int _activePdfPageIndex = 0;
  String? _pdfTempRenderDir;
  String? _selectedLayerId;
  final Set<String> _selectedLayerIds = <String>{};
  String? _layerSelectionAnchorId;
  String? _draggingLayerId;
  String? _dragHoverLayerId;
  /// 'above' | 'below' | 'into'
  String? _dragHoverPlacement;
  bool _editingMask = false; // TRUE = Brush/Eraser paints the Layer Mask (Black=Hide, White=Reveal)!

  // Palette constants live at top-level in image_studio_models.dart

  // Active Photoshop Tool & Tool Settings
  PsTool _activeTool = PsTool.move;
  double _brushSize = 60.0;
  double _brushHardness = 0.85; // 0.0 = Very Soft (gradual rub), 1.0 = Hard (1-swipe full remove)
  double _brushFlow = 1.0;      // 0.10 .. 1.0 buildup flow
  double _brushFeather = 6.0;   // Selection/Pen mask feather
  double _brushOpacity = 1.0;
  bool _showMaskOverlay = false; // Photoshop Rubylith red mask view (\)
  Color _activeColor = const Color(0xFF000000);    // Photoshop Default Foreground = Black
  Color _secondaryColor = const Color(0xFFFFFFFF); // Photoshop Default Background = White
  bool _maskBrushReveal = false; // false = Black (Hide), true = White (Reveal)
  Offset? _hoverCanvasPos;
  bool _isHandDragging = false;
  bool _shiftHeld = false;
  bool _altHeld = false;
  bool _spaceHeld = false;
  String? _altHoverClipLayerId;
  bool _isDirectBrushing = false;
  bool _activeStrokeTargetsMask = false;
  String? _activeStrokeTargetLayerId;

  // High-FPS Repaint Notifiers (Zero full-tree rebuilds while moving mouse, hovering handles, or dragging layers!)
  final ValueNotifier<Offset?> _cursorPosNotifier = ValueNotifier<Offset?>(null);
  final ValueNotifier<int> _artworkTickNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> _canvasTickNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String?> _hoverHandleNotifier = ValueNotifier<String?>(null);
  bool _canvasTickScheduled = false;
  bool _pendingArtworkTick = false;
  bool _isBakingMask = false;
  bool _isBakingPaint = false;

  // Photoshop-Grade Idle GPU Artwork Backing Texture Cache (0.15ms canvas hover even with 50 layers + 52 patterns + fx!)
  ui.Image? _bakedArtworkImage;
  int _artworkEpoch = 0;
  int _lastSeenArtworkHash = 0;
  bool _isBakingArtwork = false;
  Timer? _idleArtworkBakeTimer;

  // Animated Marching Ants (0% CPU when no selection active!) + Navigator Mini-Map + Layers Search/Filter
  double _marchingAntsPhase = 0.0;
  Timer? _marchingAntsTimer;
  bool _showNavigatorMiniMap = true;
  String _layerSearchQuery = '';
  /// 'all' | 'image' | 'text' | 'shape' | 'fx'
  String _layerTypeFilter = 'all';
  final TextEditingController _layerSearchCtrl = TextEditingController();
  final FocusNode _layerSearchFocusNode = FocusNode(debugLabel: 'LayerSearchInput');

  /// Safe setState wrapper usable cleanly across modular part-file extensions with zero warnings!
  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }
  final TextEditingController _brushSizeCtrl = TextEditingController(text: '60');
  final FocusNode _brushSizeFocusNode = FocusNode(debugLabel: 'BrushSizeInput');

  // AI Image Studio, Contextual Bar (with Embedded AI Generate/Edit Prompt) & Split Compare State
  bool _showContextualBar = true;
  bool _ctxAiPromptOpen = false;
  /// 'edit' (Gemini Edit Canvas/Selection) | 'generate' (Gemini New Image Layer) | 'fx' (Instant Offline Sliders/FX)
  String _ctxAiMode = 'edit';
  bool _splitCompareActive = false;
  final ValueNotifier<double> _splitCompareFracNotifier = ValueNotifier<double>(0.50);
  bool _isDraggingSplitDivider = false;
  ui.Image? _beforeCompareImage;
  bool _toolbarTwoColumns = true;
  double _dragLastDocX = 0.0;
  double _dragLastDocY = 0.0;
  bool _draggingMaskOnly = false;
  Offset? _moveRubberBandStartScreen;
  Offset? _moveRubberBandEndScreen;
  final Map<String, Offset> _multiDragOrigPositions = {};
  int _lastArrowUndoMs = 0;
  double _depthBokehSigma = 18.0;
  AiThumbnailSuggestion? _lastThumbSuggestion;
  String? _downloadingModelId;
  double _modelDownloadProgress = 0.0;
  final TextEditingController _aiCmdCtrl = TextEditingController();
  final FocusNode _aiCmdFocusNode = FocusNode(debugLabel: 'AiCommandInput');
  final TextEditingController _genFillPromptCtrl = TextEditingController();
  final FocusNode _genFillFocusNode = FocusNode(debugLabel: 'GenFillInput');
  final TextEditingController _studioBgPromptCtrl = TextEditingController(
      text: 'moody dark luxury studio spotlight with soft cyan rim light');
  final FocusNode _studioBgFocusNode = FocusNode(debugLabel: 'StudioBgInput');

  // Customizable Keyboard Shortcuts Map (Persistent across restarts!)
  Map<String, PsShortcutBinding> _shortcuts = _PsShortcutStore.defaultsMap();

  // Photoshop-Style Action Recorder & F1..F12 Hotkeys State
  List<PsRecordedAction> _recordedActions = [];
  bool _isRecordingAction = false;
  String _recordingActionName = '';
  String? _recordingActionHotkey;
  final List<PsActionStep> _recordingSteps = [];
  bool _isPlayingAction = false;

  // Shape Tool Defaults
  String _newShapeKind = 'rounded';
  bool _newShapeHasFill = true;
  double _newShapeStrokeWidth = 5.0;
  double _newShapeCornerRadius = 24.0;

  // Text Tool Defaults (used immediately when Text Tool is selected or new Text Layer added!)
  String _defaultFontFamily = 'Segoe UI';
  String _defaultFontDisplayName = 'Segoe UI';
  String? _defaultFontPath;
  double _defaultFontSize = 86.0;
  int _defaultFontWeightVal = 700;
  bool _defaultTextItalic = false;
  bool _defaultTextUnderline = false;
  bool _defaultTextStrikethrough = false;
  bool _defaultTextOverline = false;
  String _defaultTextCase = 'normal';
  double _defaultLineHeight = 1.20;
  double _defaultLetterSpacing = 0.0;
  double _defaultWordSpacing = 0.0;
  TextAlign _defaultTextAlign = TextAlign.center;
  bool _defaultTextRtl = false;

  // Dynamic FontLoader cache (path -> Flutter fontFamily) & Scanned Windows System Fonts
  // _fontPathFamilyCache lives at top-level in image_studio_models.dart
  List<({String name, String path, bool isUrdu})>? _scannedSystemFonts;
  final ScrollController _rightPropsScrollCtrl = ScrollController();
  final ScrollController _layersScrollCtrl = ScrollController();
  bool _layersPanelFocused = false;
  final GlobalKey _layersListKey = GlobalKey();
  final Map<String, GlobalKey> _layerRowKeys = <String, GlobalKey>{};
  Offset? _layersRubberBandStart;
  Offset? _layersRubberBandEnd;
  double? _layersRubberBandStartGlobalY;
  bool? _eyeSwipeTargetVisible;
  final Set<String> _eyeSwipedLayerIds = <String>{};
  int? _eyeSwipeLastRowIdx;

  // Text Styles Tab (160+ Presets) Filter, Search & Live Editable Style Properties
  String _styleCategoryFilter = 'all';
  String _styleSearchQuery = '';
  bool _showStyleLiveEditor = true;
  final TextEditingController _styleSearchCtrl = TextEditingController();
  final FocusNode _styleSearchFocusNode =
      FocusNode(debugLabel: 'TextStyleSearchInput');

  // Marquee Selection State (in Document Coordinates)
  bool _marqueeIsEllipse = false;
  bool _showMarqueeFlyout = false;
  /// 'new' | 'add' | 'subtract' | 'intersect'
  String _selectionBoolMode = 'new';
  bool _selectionInverted = false;
  Path? _selectionPath;
  Rect? _selectionRect;
  Offset? _marqueeAnchor;
  Offset? _marqueeLastDocPt;
  bool _draggingExistingSelection = false;
  Offset? _selDragLastDocPt;
  bool _trashHoverActive = false;
  // User-Customizable Left Toolbar Order (Drag & Drop any tool, persisted across restarts!)
  List<PsTool> _toolbarOrder = [];
  PsTool? _draggingToolbarTool;
  PsTool? _hoverToolbarDropTool;

  // Pen & Curvature Tool Path State (in Document Coordinates)
  final List<PsPenNode> _penNodes = [];
  bool _penPathClosed = false;
  String? _penEditingShapeLayerId;
  int? _penSelectedNodeIdx;
  int? _penDraggingNodeIdx;
  bool _penDraggingNewHandle = false;
  bool _penHoverClosesPath = false;
  Offset? _penHoverDocPt;
  PsTool _lastPenSubTool = PsTool.pen;
  bool _showPenFlyout = false;
  PsTool _lastPathSelSubTool = PsTool.pathSelect;
  bool _showPathSelFlyout = false;
  Offset? _pathMoveLastDocPt;
  final Set<int> _penSelectedNodeIndices = <int>{};
  Offset? _directSelMarqueeStart;
  Offset? _directSelMarqueeEnd;
  Offset? _directDragLastDocPt;
  final GlobalKey _workspaceStackKey = GlobalKey();
  double _flyoutTopY = 28.0;
  PsTool _lastTextSubTool = PsTool.text;
  bool _showTextFlyout = false;
  bool _showShapeFlyout = false;
  String _shapeCategoryFilter = 'All';

  // New 9 Photoshop Tools State
  final List<Offset> _lassoPoints = [];
  bool _lassoClosed = false;
  /// 'freehand' | 'polygonal' | 'brush'
  String _lassoMode = 'freehand';
  /// Brush Symmetry Mode: 'off' | 'vertical' | 'horizontal' | 'quad'
  String _brushSymmetryMode = 'off';
  int _bucketTolerance = 34;
  bool _bucketContiguous = true;
  bool _blurBrushIsSharpen = false;
  double _pixelBrushStrength = 0.55;
  String _dodgeBurnRange = 'midtones'; // 'shadows' | 'midtones' | 'highlights'
  bool _spongeSaturate = true; // true = Color Pop, false = Desaturate B&W
  String _frameShapeKind = 'circle';
  Offset? _measureStartDoc;
  Offset? _measureEndDoc;
  int _lastTextUndoMs = 0;

  // Direct On-Canvas Inline Text Editor State (Photoshop WYSIWYG typing & mouse drag-select!)
  String? _inlineEditingTextLayerId;
  final FocusNode _inlineCanvasTextFocusNode =
      FocusNode(debugLabel: 'InlineCanvasTextInput');

  // Rulers & Guides State (Photoshop Style: Ctrl+R, Ctrl+;, Drag from Rulers, Snap!)
  bool _showRulers = true;
  bool _showGuides = true;
  bool _lockGuides = false;
  bool _snapToGuides = true;
  final List<double> _hGuides = [];
  final List<double> _vGuides = [];
  ({bool isHorizontal, int index})? _draggingGuide;
  // _rulerThickness lives at top-level in image_studio_models.dart

  // Interactive Gradient Drag State & Photoshop Unlimited Multi-Stop Defaults
  Offset? _gradDragStart;
  Offset? _gradDragEnd;
  String _newGradStyle = 'linear'; // 'linear' | 'radial' | 'angle' | 'reflected' | 'diamond'
  bool _newGradReverse = false;
  bool _newGradHasMid = false;
  Color _newGradMidColor = const Color(0xFF3B82F6);
  List<Color> _newGradColors = [const Color(0xFF06B6D4), const Color(0xFFA855F7)];
  List<double> _newGradStops = [0.0, 1.0];
  int _selectedGradStopIdx = 0;
  double _newGradAngleDeg = 135.0;

  // Interactive 4-Side Crop State (0..1 fractions)
  double _cropTop = 0.0;
  double _cropBottom = 0.0;
  double _cropLeft = 0.0;
  double _cropRight = 0.0;
  String _cropAspectLock = 'free'; // 'free', '1:1', '4:5', '9:16', '16:9'

  // Liquify Tool Mode ('push' | 'pinch' | 'bloat' | 'twirl')
  String _liquifyMode = 'push';

  // Photoshop Interactive RGB + Master Curves State (5 control points: 0%, 25%, 50%, 75%, 100%)
  String _curveChannel = 'rgb'; // 'rgb' | 'r' | 'g' | 'b'
  String _selectedCurvePresetId = 'default';
  List<double> _curveMaster = [0.0, 0.25, 0.50, 0.75, 1.0];
  List<double> _curveR = [0.0, 0.25, 0.50, 0.75, 1.0];
  List<double> _curveG = [0.0, 0.25, 0.50, 0.75, 1.0];
  List<double> _curveB = [0.0, 0.25, 0.50, 0.75, 1.0];

  // Saved Brand Kit (Persistent JSON)
  _PsBrandKitData _brandKit = _PsBrandKitStore.load();

  // Camera RAW Style Controls (Dehaze, Noise Reduction, Film Grain, Bloom, Halation)
  double _dehaze = 0.0;
  double _noiseReduction = 0.0;
  double _filmGrain = 0.0;
  double _bloomStrength = 0.0;
  double _halationStrength = 0.0;

  // Interactive Studio Relight State (Photoshop 2026 Relight!)
  bool _relightEnabled = false;
  double _relightX = 0.50;
  double _relightY = 0.30;
  Color _relightColor = const Color(0xFFFFD166);
  double _relightIntensity = 0.45;
  double _relightSpread = 0.55;

  // Live RGB Histogram & Extracted 5-Color Palette
  List<double> _histR = List<double>.filled(24, 0.0);
  List<double> _histG = List<double>.filled(24, 0.0);
  List<double> _histB = List<double>.filled(24, 0.0);
  List<Color> _extractedPalette = const [];

  // Print Bleed & Video Safe-Zone Margins Overlay State
  bool _showPrintBleed = false;
  /// 'off' | 'youtube' | 'reels_shorts' | 'broadcast'
  String _safeZoneOverlayMode = 'off';
  /// Active Video Timeline PNG path linked to an editable `.fspimg` sidecar project!
  String? _linkedTimelinePngPath;
  /// On-Canvas Gradient Pin / Handle Interaction State ('start' | 'end' | 'stop' | null)
  String? _gradCanvasDragKind;
  bool _gradCanvasStopDeleteHover = false;

  // History Snapshots (Save named milestones & restore anytime!)
  final List<_PsHistorySnapshot> _savedSnapshots = [];

  // Live Color Grading & LUT State
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _warmth = 0.0;
  double _highlights = 0.0;
  double _shadows = 0.0;
  double _vignette = 0.0;
  double _sharpen = 0.0;
  String? _selectedLutId;
  String? _customLutPath;
  List<double>? _activeLutMatrix;
  double _lutIntensity = 1.0;

  // Export Settings
  String _exportFormat = 'png'; // 'png', 'jpg', 'webp'
  int _exportQuality = 92;

  // Photoshop-Style Independent Right Panels (Properties Side-by-Side + Standalone Layers Panel!)
  int _rightPanelTab = 0;
  bool _showPropsPanel = true;
  bool _showLayersPanel = true;
  double _propsPanelWidth = 326.0;
  double _layersPanelWidth = 268.0;
  /// Layer Row Size: 0 = Small (Ultra Compact), 1 = Medium (Compact), 2 = Large
  int _layerRowSizeMode = 0;

  /// Photoshop Align Target: 'selection' (Between Selected Layers) | 'canvas' (Relative to Full Canvas)
  String _alignTargetMode = 'selection';
  /// Photoshop "Show Transform Controls" toggle (Show / Hide 8 resize + rotate handles!)
  bool _showTransformControls = true;
  /// Photoshop "Show Reference / Anchor Point (⊕)" toggle
  bool _showAnchorPoint = true;
  /// Clipboard for Photoshop Copy Layer Style / Paste Layer Style!
  PsLayer? _copiedLayerStyle;
  /// Remembered position & size for the Movable/Resizable Layer Style (fx) window
  Offset? _fxDialogPos;
  Size? _fxDialogSize;

  /// Inline Layer Rename State (Double-click name, Right-click → Rename, or Pencil icon)
  String? _renamingLayerId;
  final TextEditingController _layerRenameCtrl = TextEditingController();
  final FocusNode _layerRenameFocusNode = FocusNode(debugLabel: 'LayerRenameInput');
  /// Click-Editable Layer Opacity Input State (Click `100%` in Layers Panel -> type 0..100 + Enter!)
  bool _editingLayerOpacity = false;
  final TextEditingController _layerOpacityCtrl = TextEditingController(text: '100');
  final FocusNode _layerOpacityFocusNode = FocusNode(debugLabel: 'LayerOpacityInput');
  final TextEditingController _fontSizeCtrl = TextEditingController(text: '86');
  final FocusNode _fontSizeFocusNode = FocusNode(debugLabel: 'FontSizeInput');

  // Magic Wand (W), Clone Stamp (S), Spot Healing (J), Smart Magenta Snap & Perspective State
  int _wandTolerance = 32;
  bool _wandContiguous = true;
  PsMagicWandResult? _wandResult;
  Offset? _cloneSourceDocPt;
  Offset? _cloneStrokeStartDocPt;
  final List<Offset> _retouchLivePoints = [];
  double _panZoomLastScale = 1.0;
  PsTool _lastHealingSubTool = PsTool.spotHealing;
  bool _showHealingFlyout = false;
  final List<Offset> _patchPolyPoints = [];
  bool _patchPolyClosed = false;
  Offset? _patchDragStartDoc;
  Offset _patchDragOffsetDoc = Offset.zero;
  bool _isDraggingPatch = false;
  // Authentic Photoshop Remove Tool State (Pink Overlay, Multi-Stroke, Auto-Loop Fill, AI/Offline Engine!)
  final List<({List<Offset> points, double radiusDoc, bool isClosedLoop, bool isSubtract})>
      _removeToolStrokes = [];
  bool _removeAfterEachStroke = true;
  bool _removeAutoCloseLoop = true;
  /// Shared Photoshop Sample Mode across Remove, Spot Healing, Healing Brush, Clone Stamp, Patch, Content-Aware Move & Content-Aware Fill!
  /// 'current' (Current Layer) | 'current_below' (Current & Below) | 'all' (All Layers)
  String _retouchSampleMode = 'current_below';
  /// Optional non-destructive toggle: always output retouch result onto a brand-new transparent layer above active layer
  bool _retouchOutputNewLayer = false;
  /// 'auto' (Gemini AI if key set, else Crisp Offline) | 'offline' | 'ai'
  String _removeEngineMode = 'auto';
  bool _removeStrokeIsSubtract = false;
  bool _perspectiveEditMode = false;
  final List<double> _smartSnapX = [];
  final List<double> _smartSnapY = [];

  // Interactive Free-Transform Bounding Box Handle State (Corners, Edges & Rotate!)
  /// null | 'tl' | 'tr' | 'bl' | 'br' | 'mt' | 'mb' | 'ml' | 'mr' | 'rot' | 'p0'..'p3'
  String? _activeTransformHandle;
  String? _hoverTransformHandle;
  double _tfOrigX = 0;
  double _tfOrigY = 0;
  double _tfOrigW = 0;
  double _tfOrigH = 0;
  double _tfOrigLayerW = 0;
  double _tfOrigLayerH = 0;
  double _tfOrigScale = 1.0;
  double _tfOrigFontSize = 86.0;
  double _tfOrigRotDeg = 0.0;
  double _tfStartAngleRad = 0.0;
  Offset _tfAnchorDoc = Offset.zero;
  double _tfStartDist = 1.0;

  // Photoshop-Style Active Transform Commit Session (Done / Enter • Cancel / Esc)
  bool _transformSessionActive = false;
  String? _transformSessionLayerId;
  PsLayer? _transformSessionBackup;
  _PsHistorySnapshot? _transformSessionUndoSnap;
  bool _transformSessionIsPlace = false;
  /// Set to true after pressing Enter / Done so handles hide cleanly while layer stays selected!
  bool _transformHandlesDismissed = false;

  // Native Windows OS Drag-and-Drop + Sequential Photoshop "Place Embedded" Queue (1 to 100+ Images!)
  bool _isOsFileDragging = false;
  bool _isOsDragOverLayers = false;
  final GlobalKey _dropRootKey = GlobalKey();
  final GlobalKey _layersPanelDropKey = GlobalKey();
  final List<String> _pendingPlaceQueue = [];
  int _pendingPlaceTotal = 0;
  int _pendingPlaceCurrent = 0;
  bool _pendingPlaceInsertAtSelection = false;

  // Batch Enhancer State
  final List<String> _batchImagePaths = [];
  String _batchResizePreset = 'keep'; // 'keep', '1920x1080', '1080x1080', '1080x1920', '1080x1350'
  bool _batchApplyRemoveBg = false;
  bool _batchApplyColorGrade = true;
  bool _batchApplyWatermark = false;
  String _batchWatermarkText = '© Studio';
  String? _batchWatermarkLogoPath;

  // Active Drag / Drawing Transient State
  PsStroke? _activeStroke;
  Offset? _dragStartDoc;
  double _dragLayerOrigX = 0;
  double _dragLayerOrigY = 0;
  Offset? _handDragStartScreen;
  Offset _handPanStart = Offset.zero;
  bool _isDraggingShapeCreate = false;
  PsLayer? _creatingShapeLayer;
  Offset? _shapeDragOrigin;

  // Undo / Redo Stack
  final List<_PsHistorySnapshot> _undoStack = [];
  final List<_PsHistorySnapshot> _redoStack = [];

  // 60-Second Auto-Save, Crash Recovery & Unsaved-Changes Close Guard (Linked with ProjectRecoveryService!)
  late final AppLifecycleListener _lifecycleListener;
  Timer? _autosaveTimer;
  bool _hasUnsavedChanges = false;
  bool _isAutosaving = false;
  bool _isClosePromptOpen = false;
  String? _currentProjectPath;
  DateTime? _lastAutosaveAt;
  bool _hasImageAutosaveRecovery = false;
  DateTime? _imageAutosaveTime;

  bool get _hasEditableCanvasContent =>
      _layers.isNotEmpty || _canvasBgMode != 'transparent';

  // Processing / Busy Indicator
  bool _isBusy = false;
  double _busyProgress = 0.0;
  String _statusText = 'Ready — Import an image or pick a tool on the left.';

  // Text Layer Inspector Controllers & Dedicated FocusNodes (100% isolated from tool shortcuts!)
  final TextEditingController _textEditCtrl = TextEditingController();
  final TextEditingController _customWCtrl = TextEditingController(text: '1920');
  final TextEditingController _customHCtrl = TextEditingController(text: '1080');
  final TextEditingController _wmStampCtrl = TextEditingController(text: '© My Brand');
  final FocusNode _studioFocusNode = FocusNode(debugLabel: 'ImageStudioCanvas');
  final FocusNode _textEditFocusNode = FocusNode(debugLabel: 'LayerTextInput');
  final FocusNode _customWFocusNode = FocusNode(debugLabel: 'CanvasWInput');
  final FocusNode _customHFocusNode = FocusNode(debugLabel: 'CanvasHInput');
  final FocusNode _wmStampFocusNode = FocusNode(debugLabel: 'WmStampInput');
  final FocusNode _batchWmFocusNode = FocusNode(debugLabel: 'BatchWmInput');

  String? _lastAutoLoadedInitialPath;

  // _docPresets lives at top-level in image_studio_models.dart

  PsLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  bool _onGlobalHardwareKey(KeyEvent event) {
    final nowAlt = HardwareKeyboard.instance.isAltPressed;
    final nowShift = HardwareKeyboard.instance.isShiftPressed;
    final nowSpace = HardwareKeyboard.instance.logicalKeysPressed
        .contains(LogicalKeyboardKey.space);
    if (nowSpace != _spaceHeld) {
      _spaceHeld = nowSpace;
    }
    if (mounted && (nowAlt != _altHeld || nowShift != _shiftHeld)) {
      setState(() {
        _altHeld = nowAlt;
        _shiftHeld = nowShift;
        if (!nowAlt) _altHoverClipLayerId = null;
      });
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onGlobalHardwareKey);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleWindowCloseRequest,
    );
    _shortcuts = _PsShortcutStore.load();
    _toolbarOrder = _PsToolbarOrderStore.load();
    _recordedActions = PsActionStorage.loadActions();
    // Preload persistent Custom Patterns library asynchronously for instant fx & Pattern Fill rendering!
    _PsCustomPatternStore.ensureLoaded().then((_) {
      if (mounted) _scheduleCanvasTick();
    });
    // Prewarm brush sprite tip for instant first-frame GPU/Skia drawAtlas!
    _PsBrushSpriteCache.prewarm(_brushHardness);
    // Prune stale >24h temporary files asynchronously to prevent disk bloat
    Future.microtask(_pruneStaleTempFiles);

    // Check for unsaved crash / power-cut auto-save recovery snapshot!
    _hasImageAutosaveRecovery = ProjectRecoveryService.hasImageAutosave();
    _imageAutosaveTime = ProjectRecoveryService.imageAutosaveLastModified();

    // Automatic 60-Second Background Auto-Save (Non-blocking, Atomic Write + 5 Rolling Backups)
    _autosaveTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _runBackgroundImageAutosave();
    });

    // Smooth Photoshop Animated Marching Ants (0% CPU when no selection is active!)
    _marchingAntsTimer = Timer.periodic(const Duration(milliseconds: 140), (_) {
      if (!mounted) return;
      if (_hasActiveSelection || _wandResult != null) {
        _marchingAntsPhase = (_marchingAntsPhase + 2.5) % 22.0;
        _scheduleCanvasTick(invalidateArtwork: false);
      }
    });

    if (widget.initialImagePath != null &&
        File(widget.initialImagePath!).existsSync()) {
      _lastAutoLoadedInitialPath = widget.initialImagePath;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openInitialPathWithSidecarCheck(widget.initialImagePath!);
        }
      });
    } else if (widget.linkedTimelineProjectPath != null &&
        File(widget.linkedTimelineProjectPath!).existsSync()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadEditableProjectFromPath(
            widget.linkedTimelineProjectPath!,
            isRecovery: false,
          );
        }
      });
    } else if (_hasImageAutosaveRecovery) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hasImageAutosaveRecovery && _layers.isEmpty) {
          _promptRecoverUnsavedImageSession();
        }
      });
    }
  }

  String? _resolveSidecarProjectForImage(String imgPath) {
    if (widget.linkedTimelineProjectPath != null &&
        File(widget.linkedTimelineProjectPath!).existsSync()) {
      return widget.linkedTimelineProjectPath;
    }
    if (imgPath.toLowerCase().endsWith('.fspimg') && File(imgPath).existsSync()) {
      return imgPath;
    }
    final sibling = '${p.withoutExtension(imgPath)}.fspimg';
    if (File(sibling).existsSync()) return sibling;
    final suffixed = '$imgPath.fspimg';
    if (File(suffixed).existsSync()) return suffixed;
    return null;
  }

  Future<void> _openInitialPathWithSidecarCheck(String path) async {
    final sidecar = _resolveSidecarProjectForImage(path);
    if (sidecar != null) {
      final isPngLink = !path.toLowerCase().endsWith('.fspimg');
      if (isPngLink) {
        _linkedTimelinePngPath = path;
      }
      await _loadEditableProjectFromPath(sidecar, isRecovery: false);
      if (mounted && isPngLink) {
        setState(() {
          _linkedTimelinePngPath = path;
          _statusText =
              'Live Timeline Link Active: Opened editable layers from "${p.basename(sidecar)}" (Save updates Timeline automatically!)';
        });
      }
      return;
    }
    await _importImageFileAsLayer(path, matchCanvasIfEmpty: true);
  }

  @override
  void didUpdateWidget(covariant ImageEditorStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialImagePath != null &&
        widget.initialImagePath != _lastAutoLoadedInitialPath &&
        _layers.isEmpty &&
        File(widget.initialImagePath!).existsSync()) {
      _lastAutoLoadedInitialPath = widget.initialImagePath;
      _openInitialPathWithSidecarCheck(widget.initialImagePath!);
    }
  }

  Set<String> _collectProtectedReferencedPaths() {
    final protected = <String>{};
    void addPath(String? raw) {
      if (raw != null && raw.isNotEmpty) {
        protected.add(p.normalize(raw).toLowerCase());
      }
    }

    addPath(widget.initialImagePath);
    addPath(widget.linkedTimelineProjectPath);
    addPath(_linkedTimelinePngPath);
    addPath(_currentProjectPath);
    addPath(_customLutPath);

    void scanLayers(Iterable<PsLayer> list) {
      for (final l in list) {
        addPath(l.imagePath);
        addPath(l.originalImagePath);
        addPath(l.baseMaskPath);
        addPath(l.fontPath);
        if (l.smartChildren.isNotEmpty) scanLayers(l.smartChildren);
      }
    }

    scanLayers(_layers);
    for (final s in _undoStack) {
      scanLayers(s.layers);
    }
    for (final s in _redoStack) {
      scanLayers(s.layers);
    }
    for (final s in _savedSnapshots) {
      scanLayers(s.layers);
    }
    return protected;
  }

  Future<void> _pruneStaleTempFiles() async {
    try {
      final protected = _collectProtectedReferencedPaths();
      final cutoff = DateTime.now().subtract(const Duration(hours: 12));
      final sysTmp = Directory.systemTemp;
      for (final ent in sysTmp.listSync(followLinks: false)) {
        if (ent is File) {
          final norm = p.normalize(ent.path).toLowerCase();
          if (protected.contains(norm)) continue;
          final name = p.basename(ent.path);
          if (name.startsWith('ps_') && ent.lastModifiedSync().isBefore(cutoff)) {
            try {
              ent.deleteSync();
            } catch (_) {}
          }
        }
      }
      for (final sub in const [
        'studio_stock_downloads',
        'studio_ai_img',
        'studio_psd_imports',
        'studio_parallax_tmp',
      ]) {
        final d = Directory(p.join(sysTmp.path, sub));
        if (!d.existsSync()) continue;
        for (final ent in d.listSync(recursive: true, followLinks: false)) {
          if (ent is File) {
            final norm = p.normalize(ent.path).toLowerCase();
            if (protected.contains(norm)) continue;
            if (ent.lastModifiedSync().isBefore(cutoff)) {
              try {
                ent.deleteSync();
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}
  }

  void _disposeWandResult() {
    final w = _wandResult;
    if (w != null) {
      try { w.maskImage.dispose(); } catch (_) {}
      try { w.overlayImage.dispose(); } catch (_) {}
      _wandResult = null;
    }
  }

  void _clearAllSelectionStates() {
    _selectionPath = null;
    _selectionRect = null;
    _marqueeAnchor = null;
    _selectionInverted = false;
    _lassoPoints.clear();
    _lassoClosed = false;
    _patchPolyPoints.clear();
    _patchPolyClosed = false;
    _patchDragStartDoc = null;
    _patchDragOffsetDoc = Offset.zero;
    _isDraggingPatch = false;
    _removeToolStrokes.clear();
    _penNodes.clear();
    _penPathClosed = false;
    _penEditingShapeLayerId = null;
    _penSelectedNodeIdx = null;
    _penSelectedNodeIndices.clear();
    _penDraggingNodeIdx = null;
    _penHoverClosesPath = false;
    _disposeWandResult();
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _marchingAntsTimer?.cancel();
    _idleArtworkBakeTimer?.cancel();
    try { _bakedArtworkImage?.dispose(); } catch (_) {}
    _bakedArtworkImage = null;
    _disposeWandResult();
    try { _beforeCompareImage?.dispose(); } catch (_) {}
    _beforeCompareImage = null;
    for (final l in _layers) {
      l.invalidateMaskCache();
      l.invalidatePaintCache();
    }
    for (final pg in _pdfPages) {
      for (final l in pg.layers) {
        l.invalidateMaskCache();
        l.invalidatePaintCache();
      }
    }
    _pdfPages.clear();
    if (_pdfTempRenderDir != null) {
      try {
        final d = Directory(_pdfTempRenderDir!);
        if (d.existsSync()) d.deleteSync(recursive: true);
      } catch (_) {}
      _pdfTempRenderDir = null;
    }
    _undoStack.clear();
    _redoStack.clear();
    _savedSnapshots.clear();
    _lifecycleListener.dispose();
    HardwareKeyboard.instance.removeHandler(_onGlobalHardwareKey);
    _textEditCtrl.dispose();
    _customWCtrl.dispose();
    _customHCtrl.dispose();
    _wmStampCtrl.dispose();
    _studioFocusNode.dispose();
    _textEditFocusNode.dispose();
    _inlineCanvasTextFocusNode.dispose();
    _layerRenameCtrl.dispose();
    _layerRenameFocusNode.dispose();
    _layerOpacityCtrl.dispose();
    _layerOpacityFocusNode.dispose();
    _fontSizeCtrl.dispose();
    _fontSizeFocusNode.dispose();
    _customWFocusNode.dispose();
    _customHFocusNode.dispose();
    _wmStampFocusNode.dispose();
    _batchWmFocusNode.dispose();
    _brushSizeCtrl.dispose();
    _brushSizeFocusNode.dispose();
    _aiCmdCtrl.dispose();
    _aiCmdFocusNode.dispose();
    _genFillPromptCtrl.dispose();
    _genFillFocusNode.dispose();
    _studioBgPromptCtrl.dispose();
    _studioBgFocusNode.dispose();
    _styleSearchCtrl.dispose();
    _styleSearchFocusNode.dispose();
    _layerSearchCtrl.dispose();
    _layerSearchFocusNode.dispose();
    _cursorPosNotifier.dispose();
    _artworkTickNotifier.dispose();
    _canvasTickNotifier.dispose();
    _hoverHandleNotifier.dispose();
    _splitCompareFracNotifier.dispose();
    _rightPropsScrollCtrl.dispose();
    _layersScrollCtrl.dispose();
    super.dispose();
  }

  // ===========================================================================
  // 100-STEP VISUAL HISTORY (UNDO / REDO / JUMP TO ANY STEP)
  // ===========================================================================
  // _maxHistorySteps lives at top-level in image_studio_models.dart

  _PsHistorySnapshot _captureHistory({String label = 'Edit'}) =>
      _PsHistorySnapshot(
        label: label,
        timestamp: DateTime.now(),
        docWidth: _docWidth,
        docHeight: _docHeight,
        // Copy-on-Write (CoW) snapshot: unchanged layers share 1 immutable clone (~80-90% RAM reduction!)
        layers: _layers.map((l) => l.cowSnapshot()).toList(),
        selectedLayerId: _selectedLayerId,
        selectedLayerIds: Set<String>.from(_selectedLayerIds),
        editingMask: _editingMask,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgGradColors: List<Color>.from(_canvasBgGradColors),
        canvasBgGradStops: List<double>.from(_canvasBgGradStops),
        canvasBgGradStyle: _canvasBgGradStyle,
        canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
        canvasBgGradReverse: _canvasBgGradReverse,
        canvasBgBlur: _canvasBgBlur,
        brightness: _brightness,
        contrast: _contrast,
        saturation: _saturation,
        warmth: _warmth,
        highlights: _highlights,
        shadows: _shadows,
        vignette: _vignette,
        sharpen: _sharpen,
        dehaze: _dehaze,
        noiseReduction: _noiseReduction,
        filmGrain: _filmGrain,
        bloomStrength: _bloomStrength,
        halationStrength: _halationStrength,
        relightEnabled: _relightEnabled,
        relightX: _relightX,
        relightY: _relightY,
        relightColor: _relightColor,
        relightIntensity: _relightIntensity,
        relightSpread: _relightSpread,
        curveMaster: List<double>.from(_curveMaster),
        curveR: List<double>.from(_curveR),
        curveG: List<double>.from(_curveG),
        curveB: List<double>.from(_curveB),
        selectedLutId: _selectedLutId,
        customLutPath: _customLutPath,
        activeLutMatrix: _activeLutMatrix == null
            ? null
            : List<double>.from(_activeLutMatrix!),
        lutIntensity: _lutIntensity,
        hGuides: List<double>.from(_hGuides),
        vGuides: List<double>.from(_vGuides),
        cropTop: _cropTop,
        cropBottom: _cropBottom,
        cropLeft: _cropLeft,
        cropRight: _cropRight,
        cropAspectLock: _cropAspectLock,
      );

  void _pushUndo([String label = 'Edit']) {
    _hasUnsavedChanges = true;
    _undoStack.add(_captureHistory(label: label));
    if (_undoStack.length > _maxHistorySteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  /// Debounced micro-undo for live text typing (saves 1 snapshot at start of each typing burst)
  void _pushDebouncedTextUndo([String label = 'Edit Text']) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTextUndoMs > 900) {
      _pushUndo(label);
    }
    _lastTextUndoMs = now;
  }

  void _applyHistoryFieldsSilent(_PsHistorySnapshot snap) {
    _hasUnsavedChanges = true;
    _docWidth = snap.docWidth;
    _docHeight = snap.docHeight;
    for (final oldL in _layers) {
      oldL.invalidateMaskCache();
      oldL.invalidatePaintCache();
    }
    _layers
      ..clear()
      ..addAll(snap.layers.map((l) => l.copy()));
    _selectedLayerId = snap.selectedLayerId;
    _selectedLayerIds
      ..clear()
      ..addAll(snap.selectedLayerIds.isNotEmpty
          ? snap.selectedLayerIds
          : (snap.selectedLayerId != null ? [snap.selectedLayerId!] : const []));
    _layerSelectionAnchorId = snap.selectedLayerId;
    _editingMask = snap.editingMask;
    _canvasBgMode = snap.canvasBgMode;
    _canvasBgColor1 = snap.canvasBgColor1;
    _canvasBgColor2 = snap.canvasBgColor2;
    _canvasBgGradColors = List<Color>.from(snap.canvasBgGradColors);
    _canvasBgGradStops = List<double>.from(snap.canvasBgGradStops);
    _canvasBgGradStyle = snap.canvasBgGradStyle;
    _canvasBgGradAngleDeg = snap.canvasBgGradAngleDeg;
    _canvasBgGradReverse = snap.canvasBgGradReverse;
    _canvasBgBlur = snap.canvasBgBlur;
    _brightness = snap.brightness;
    _contrast = snap.contrast;
    _saturation = snap.saturation;
    _warmth = snap.warmth;
    _highlights = snap.highlights;
    _shadows = snap.shadows;
    _vignette = snap.vignette;
    _sharpen = snap.sharpen;
    _dehaze = snap.dehaze;
    _noiseReduction = snap.noiseReduction;
    _filmGrain = snap.filmGrain;
    _bloomStrength = snap.bloomStrength;
    _halationStrength = snap.halationStrength;
    _relightEnabled = snap.relightEnabled;
    _relightX = snap.relightX;
    _relightY = snap.relightY;
    _relightColor = snap.relightColor;
    _relightIntensity = snap.relightIntensity;
    _relightSpread = snap.relightSpread;
    _curveMaster = List<double>.from(snap.curveMaster);
    _curveR = List<double>.from(snap.curveR);
    _curveG = List<double>.from(snap.curveG);
    _curveB = List<double>.from(snap.curveB);
    _selectedLutId = snap.selectedLutId;
    _customLutPath = snap.customLutPath;
    _activeLutMatrix = snap.activeLutMatrix == null
        ? null
        : List<double>.from(snap.activeLutMatrix!);
    _lutIntensity = snap.lutIntensity;
    _hGuides
      ..clear()
      ..addAll(snap.hGuides);
    _vGuides
      ..clear()
      ..addAll(snap.vGuides);
    _cropTop = snap.cropTop;
    _cropBottom = snap.cropBottom;
    _cropLeft = snap.cropLeft;
    _cropRight = snap.cropRight;
    _cropAspectLock = snap.cropAspectLock;
  }

  void _restoreHistory(_PsHistorySnapshot snap) {
    setState(() {
      _applyHistoryFieldsSilent(snap);
      _customWCtrl.text = '$_docWidth';
      _customHCtrl.text = '$_docHeight';
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'text') {
        _textEditCtrl.text = sel.text;
      }
    });
    _invalidateArtworkCache(scheduleBake: true);
    _artworkTickNotifier.value++;
    _canvasTickNotifier.value++;
    final sel = _selectedLayer;
    if (sel != null && sel.hasMask) {
      _bakeLayerMaskCache(sel);
    }
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    _redoStack.add(_captureHistory(label: prev.label));
    if (_redoStack.length > _maxHistorySteps) {
      _redoStack.removeAt(0);
    }
    _restoreHistory(prev);
    _setStatus('Undo "${prev.label}" (${_undoStack.length}/$_maxHistorySteps)');
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_captureHistory(label: next.label));
    if (_undoStack.length > _maxHistorySteps) {
      _undoStack.removeAt(0);
    }
    _restoreHistory(next);
    _setStatus('Redo "${next.label}" (${_undoStack.length}/$_maxHistorySteps)');
  }

  /// Jumps directly to ANY state in the History Panel (backward or forward!) without state corruption
  void _jumpToHistoryIndex(int targetIndex) {
    final curIdx = _undoStack.length;
    if (targetIndex == curIdx) return;
    if (targetIndex < curIdx) {
      final stepsBack = curIdx - targetIndex;
      for (int i = 0; i < stepsBack && _undoStack.isNotEmpty; i++) {
        final prev = _undoStack.removeLast();
        _redoStack.add(_captureHistory(label: prev.label));
        if (i == stepsBack - 1) {
          _restoreHistory(prev);
        } else {
          _applyHistoryFieldsSilent(prev);
        }
      }
      _setStatus('Jumped back to History Step #$targetIndex');
    } else {
      final stepsFwd = targetIndex - curIdx;
      for (int i = 0; i < stepsFwd && _redoStack.isNotEmpty; i++) {
        final next = _redoStack.removeLast();
        _undoStack.add(_captureHistory(label: next.label));
        if (i == stepsFwd - 1) {
          _restoreHistory(next);
        } else {
          _applyHistoryFieldsSilent(next);
        }
      }
      _setStatus('Jumped forward to History Step #$targetIndex');
    }
  }

  int _computeArtworkHash() {
    int h = Object.hashAll([
      _docWidth,
      _docHeight,
      _canvasBgMode,
      _canvasBgColor1.value,
      _canvasBgColor2.value,
      Object.hashAll(_canvasBgGradColors.map((c) => c.value)),
      Object.hashAll(_canvasBgGradStops.map((v) => (v * 1000).round())),
      _canvasBgGradStyle,
      _canvasBgGradAngleDeg.round(),
      _canvasBgGradReverse,
      _canvasBgBlur.round(),
      _showCheckerboard,
      _showBeforeOriginal,
      _showMaskOverlay,
      _inlineEditingTextLayerId,
      _brightness.toStringAsFixed(3),
      _contrast.toStringAsFixed(3),
      _saturation.toStringAsFixed(3),
      _warmth.toStringAsFixed(3),
      _highlights.toStringAsFixed(3),
      _shadows.toStringAsFixed(3),
      _vignette.toStringAsFixed(3),
      _dehaze.toStringAsFixed(3),
      _filmGrain.toStringAsFixed(3),
      _bloomStrength.toStringAsFixed(3),
      _halationStrength.toStringAsFixed(3),
      _relightEnabled,
      _relightX.toStringAsFixed(3),
      _relightY.toStringAsFixed(3),
      _relightColor.value,
      _relightIntensity.toStringAsFixed(3),
      _relightSpread.toStringAsFixed(3),
      _selectedLutId,
      _lutIntensity.toStringAsFixed(3),
      Object.hashAll(_curveMaster),
      Object.hashAll(_curveR),
      Object.hashAll(_curveG),
      Object.hashAll(_curveB),
      _layers.length,
    ]);
    for (final l in _layers) {
      final int lh = Object.hashAll([
        l.id,
        l.type,
        l.visible,
        (l.opacity * 1000).round(),
        l.blendModeId,
        l.clippedToBelow,
        l.groupId,
        l.x.toStringAsFixed(1),
        l.y.toStringAsFixed(1),
        l.width.toStringAsFixed(1),
        l.height.toStringAsFixed(1),
        l.scale.toStringAsFixed(3),
        l.rotationDeg.toStringAsFixed(1),
        l.flipH,
        l.flipV,
        identityHashCode(l.decodedImage),
        l.paintStrokes.length,
        l.hasMask,
        l.maskDisabled,
        l.maskInverted,
        l.maskStrokes.length,
        identityHashCode(l.cachedMaskImage),
        l.baseMaskOffsetX.round(),
        l.baseMaskOffsetY.round(),
        l.shapeKind,
        l.fillColor.value,
        l.hasFill,
        l.strokeColor.value,
        l.strokeWidth.toStringAsFixed(1),
        l.cornerRadius.round(),
        l.customPolygonPts.length,
        l.text,
        l.fontSize.toStringAsFixed(1),
        l.fontFamily,
        l.fontWeightVal,
        l.isBold,
        l.isItalic,
        l.textCase,
        l.textColor.value,
        l.textAlign.index,
        l.lineHeight.toStringAsFixed(2),
        l.letterSpacing.toStringAsFixed(1),
        l.wordSpacing.toStringAsFixed(1),
        l.isRtl,
        l.isVertical,
        l.textCurveBend.toStringAsFixed(1),
        l.isUnderline,
        l.isStrikethrough,
        l.isOverline,
        l.textHasGradient,
        l.textGradColor1.value,
        l.textGradColor2.value,
        Object.hashAll(l.textGradColors.map((c) => c.value)),
        Object.hashAll(l.textGradStops.map((v) => (v * 1000).round())),
        l.textGradStyle,
        l.textGradReverse,
        l.textGradAngleDeg.round(),
        l.textGlowEnabled,
        l.textGlowColor.value,
        l.textGlowBlur.round(),
        l.textGlowOpacity.toStringAsFixed(2),
        l.textHasBg,
        l.textBgColor.value,
        l.textBgOpacity.toStringAsFixed(2),
        l.textBgSkew.toStringAsFixed(2),
        l.textBgPadX.round(),
        l.textBgPadY.round(),
        l.textOuterStrokeEnabled,
        l.textOuterStrokeColor.value,
        l.textOuterStrokeWidth.toStringAsFixed(1),
        identityHashCode(l.cachedPaintImage),
        l.cachedPaintStrokeCount,
        l.gradColor1.value,
        l.gradColor2.value,
        l.gradStyle,
        l.gradReverse,
        l.gradStartFrac,
        l.gradEndFrac,
        l.dropShadowEnabled,
        l.dropShadowColor.value,
        l.dropShadowBlur.round(),
        l.dropShadowOffsetX.round(),
        l.dropShadowOffsetY.round(),
        l.dropShadowOpacity.toStringAsFixed(2),
        l.contactShadowEnabled,
        l.fxStrokeEnabled,
        l.fxStrokeColor.value,
        l.fxStrokeWidth.toStringAsFixed(1),
        l.fxStrokePosition,
        l.fxStrokeOpacity.toStringAsFixed(2),
        l.fxColorOverlayEnabled,
        l.fxColorOverlayColor.value,
        l.fxColorOverlayOpacity.toStringAsFixed(2),
        l.fxColorOverlayBlendMode,
        l.fxGradOverlayEnabled,
        l.fxGradOverlayColor1.value,
        l.fxGradOverlayColor2.value,
        Object.hashAll(l.fxGradOverlayColors.map((c) => c.value)),
        Object.hashAll(l.fxGradOverlayStops.map((v) => (v * 1000).round())),
        l.fxGradOverlayStyle,
        l.fxGradOverlayAngleDeg.round(),
        l.fxGradOverlayOpacity.toStringAsFixed(2),
        l.fxGradOverlayIsRadial,
        l.fxGradOverlayReverse,
        l.fxPatternOverlayEnabled,
        l.fxPatternKind,
        l.fxPatternColor.value,
        l.fxPatternScale.round(),
        l.fxPatternOverlayOpacity.toStringAsFixed(2),
        l.fxInnerShadowEnabled,
        l.fxInnerShadowOpacity.toStringAsFixed(2),
        l.fxInnerGlowEnabled,
        l.fxInnerGlowOpacity.toStringAsFixed(2),
        l.fxSatinEnabled,
        l.fxOuterGlowEnabled,
        l.fxOuterGlowColor.value,
        l.fxOuterGlowBlur.round(),
        l.fxOuterGlowOpacity.toStringAsFixed(2),
        l.fxOuterGlowPasses,
        l.fxBevelEnabled,
        l.fxBevelStyle,
        l.fxBevelDepth.round(),
        l.fxBevelAngleDeg.round(),
        l.fxBevelHighlightColor.value,
        l.fxBevelShadowColor.value,
        l.fxBevelOpacity.toStringAsFixed(2),
        l.fxBevelShadowOpacity.toStringAsFixed(2),
        l.fxInnerShadowColor.value,
        l.fxInnerShadowBlur.round(),
        l.fxInnerShadowOffsetX.round(),
        l.fxInnerShadowOffsetY.round(),
        l.fxInnerGlowColor.value,
        l.fxInnerGlowBlur.round(),
        l.fxSatinColor.value,
        l.fxSatinBlur.round(),
        l.fxSatinDistance.round(),
        l.fxSatinOpacity.toStringAsFixed(2),
        l.fxSatinInvert,
        l.contactShadowOpacity.toStringAsFixed(2),
        l.contactShadowSpread.toStringAsFixed(2),
        l.contactShadowOffsetY.round(),
        identityHashCode(l.baseMaskImage),
        l.maskFeather.round(),
        l.edgeSmooth.toStringAsFixed(2),
        l.spillClean.toStringAsFixed(2),
        l.textGlowPasses,
        l.textBgRadius.round(),
        l.gradHasMidColor,
        l.gradMidColor.value,
        l.gradIsRadial,
        l.gradColors.length,
        l.gradStops.length,
        l.adjKind,
        l.adjBrightness.toStringAsFixed(2),
        l.adjContrast.toStringAsFixed(2),
        l.adjHue.toStringAsFixed(1),
        l.adjSaturation.toStringAsFixed(2),
        l.adjLightness.toStringAsFixed(2),
        l.adjRed.toStringAsFixed(2),
        l.adjGreen.toStringAsFixed(2),
        l.adjBlue.toStringAsFixed(2),
        l.adjBlack.toStringAsFixed(2),
        l.adjWhite.toStringAsFixed(2),
        l.adjGamma.toStringAsFixed(2),
        l.adjColor.value,
        l.smartBlurEnabled,
        l.smartBlurSigma.toStringAsFixed(1),
        l.smartMotionBlurEnabled,
        l.smartMotionBlurRadius.toStringAsFixed(1),
        l.smartMotionBlurAngleDeg.round(),
        l.smartSharpenEnabled,
        l.smartSharpenAmount.toStringAsFixed(2),
        l.perspectiveCorners == null ? 0 : Object.hashAll(l.perspectiveCorners!),
      ]);
      h = Object.hash(h, lh);
    }
    return h;
  }

  void _invalidateArtworkCache({bool scheduleBake = true}) {
    _artworkEpoch++;
    if (_bakedArtworkImage != null) {
      try {
        _bakedArtworkImage?.dispose();
      } catch (_) {}
      _bakedArtworkImage = null;
    }
    _idleArtworkBakeTimer?.cancel();
    if (scheduleBake && mounted && _layers.isNotEmpty) {
      _idleArtworkBakeTimer = Timer(const Duration(milliseconds: 110), () {
        if (mounted) _bakeIdleArtworkCache();
      });
    }
  }

  Future<void> _bakeIdleArtworkCache() async {
    if (!mounted ||
        _isBakingArtwork ||
        _isDirectBrushing ||
        _dragStartDoc != null ||
        _activeTransformHandle != null ||
        _activeStroke != null ||
        _inlineEditingTextLayerId != null ||
        _layers.isEmpty) {
      return;
    }
    final epochAtStart = _artworkEpoch;
    _isBakingArtwork = true;
    try {
      final double maxBakeDim = 1920.0;
      final double scale = math.min(
        1.0,
        maxBakeDim / math.max(1, math.max(_docWidth, _docHeight)),
      );
      final int bw = (_docWidth * scale).round().clamp(64, 1920);
      final int bh = (_docHeight * scale).round().clamp(64, 1920);
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble()));
      if (bw != _docWidth || bh != _docHeight) {
        c.scale(bw / _docWidth, bh / _docHeight);
      }
      final painter = _PsDocumentPainter(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers,
        getActiveStroke: () => null,
        getActiveStrokeLayerId: () => null,
        getActiveStrokeOnMask: () => false,
        showMaskOverlay: _showMaskOverlay,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgGradColors: _canvasBgGradColors,
        canvasBgGradStops: _canvasBgGradStops,
        canvasBgGradStyle: _canvasBgGradStyle,
        canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
        canvasBgGradReverse: _canvasBgGradReverse,
        canvasBgBlur: _canvasBgBlur,
        showCheckerboard: _showCheckerboard,
        colorMatrix: _buildGlobalColorMatrix(),
        curveMaster: _showBeforeOriginal ? null : _curveMaster,
        curveR: _showBeforeOriginal ? null : _curveR,
        curveG: _showBeforeOriginal ? null : _curveG,
        curveB: _showBeforeOriginal ? null : _curveB,
        vignette: _showBeforeOriginal ? 0.0 : _vignette,
        showBeforeOriginal: _showBeforeOriginal,
        selectedLayerId: _selectedLayerId,
        selectedLayerIds: _selectedLayerIds,
        inlineEditingTextLayerId: _inlineEditingTextLayerId,
        selectionRect: null,
        marqueeIsEllipse: false,
        penNodes: const [],
        penPathClosed: false,
        penSelectedNodeIdx: null,
        getPenHoverPt: () => null,
        penHoverClosesPath: false,
        showGuides: false,
        filmGrain: _showBeforeOriginal ? 0.0 : _filmGrain,
        bloomStrength: _showBeforeOriginal ? 0.0 : _bloomStrength,
        halationStrength: _showBeforeOriginal ? 0.0 : _halationStrength,
        relightEnabled: !_showBeforeOriginal && _relightEnabled,
        relightPosFrac: Offset(_relightX, _relightY),
        relightColor: _relightColor,
        relightIntensity: _relightIntensity,
        relightSpread: _relightSpread,
        hGuides: const [],
        vGuides: const [],
        showCropOverlay: false,
        cropTop: 0,
        cropBottom: 0,
        cropLeft: 0,
        cropRight: 0,
        gradPreviewStart: null,
        gradPreviewEnd: null,
        gradPreviewC1: _activeColor,
        gradPreviewC2: _secondaryColor,
        artworkOnlyMode: true,
      );
      painter.paint(c, Size(_docWidth.toDouble(), _docHeight.toDouble()));
      final pic = rec.endRecording();
      final baked = await pic.toImage(bw, bh);
      pic.dispose();
      if (!mounted) {
        baked.dispose();
        return;
      }
      if (_artworkEpoch == epochAtStart &&
          !_isDirectBrushing &&
          _dragStartDoc == null &&
          _activeTransformHandle == null &&
          _activeStroke == null) {
        try {
          _bakedArtworkImage?.dispose();
        } catch (_) {}
        _bakedArtworkImage = baked;
        _artworkTickNotifier.value++;
        _canvasTickNotifier.value++;
      } else {
        baked.dispose();
      }
    } catch (_) {
    } finally {
      _isBakingArtwork = false;
    }
  }

  /// VSync Frame-Coalesced Repaint Scheduler (silky 120-240Hz dual RepaintBoundary split!)
  void _scheduleCanvasTick({bool invalidateArtwork = true}) {
    if (invalidateArtwork) {
      _pendingArtworkTick = true;
      _invalidateArtworkCache(scheduleBake: true);
    }
    if (_canvasTickScheduled) return;
    _canvasTickScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _canvasTickScheduled = false;
      if (!mounted) return;
      if (_pendingArtworkTick) {
        _pendingArtworkTick = false;
        _artworkTickNotifier.value++;
      }
      _canvasTickNotifier.value++;
    });
  }

  /// Asynchronously bakes ALL completed mask strokes of [layer] into ONE single GPU ui.Image
  /// so painting new mask strokes is ALWAYS O(1) constant-time — zero lag even after 200 strokes!
  Future<void> _bakeLayerMaskCache(PsLayer layer) async {
    if (!layer.hasMask || _isBakingMask) return;
    final strokeCount = layer.maskStrokes.length;
    final inverted = layer.maskInverted;
    final w = _docWidth.clamp(64, 4096);
    final h = _docHeight.clamp(64, 4096);
    if (layer.cachedMaskImage != null &&
        layer.cachedMaskStrokeCount == strokeCount &&
        layer.cachedMaskInverted == inverted &&
        layer.cachedMaskW == w &&
        layer.cachedMaskH == h) {
      return;
    }

    _isBakingMask = true;
    try {
      final rec = ui.PictureRecorder();
      final docRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, docRect);
      _PsDocumentPainter.drawBaseMaskLayerStatic(c, layer, docRect);
      final snapshotStrokes = List<PsStroke>.from(layer.maskStrokes);
      for (final st in snapshotStrokes) {
        _PsDocumentPainter.drawStrokeStatic(c, st, isMaskMode: true);
      }
      final pic = rec.endRecording();
      final baked = await pic.toImage(w, h);
      pic.dispose();
      if (!mounted) {
        baked.dispose();
        return;
      }
      if (layer.maskStrokes.length == strokeCount &&
          layer.maskInverted == inverted) {
        try {
          layer.cachedMaskImage?.dispose();
        } catch (_) {}
        layer.cachedMaskImage = baked;
        layer.cachedMaskStrokeCount = strokeCount;
        layer.cachedMaskInverted = inverted;
        layer.cachedMaskW = w;
        layer.cachedMaskH = h;
        _scheduleCanvasTick();
      } else {
        baked.dispose();
      }
    } catch (_) {
    } finally {
      _isBakingMask = false;
    }
  }

  /// Checkpointed Paint Layer Rasterizer: bakes committed brush strokes in chunks into ONE GPU `ui.Image`
  /// so painting 200+ strokes on a Paint layer stays O(1) fast without replaying old strokes every frame!
  Future<void> _bakeLayerPaintCheckpoint(PsLayer layer) async {
    if (layer.type != 'paint' || _isBakingPaint) return;
    final total = layer.paintStrokes.length;
    if (total < 20 || (total - layer.cachedPaintStrokeCount) < 12) return;

    final w = _docWidth.clamp(64, 4096);
    final h = _docHeight.clamp(64, 4096);
    final snapshotStrokes = List<PsStroke>.from(layer.paintStrokes);
    final targetCount = snapshotStrokes.length;

    _isBakingPaint = true;
    try {
      final rec = ui.PictureRecorder();
      final docRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, docRect);
      for (int i = 0; i < targetCount; i++) {
        _PsDocumentPainter.drawStrokeStatic(c, snapshotStrokes[i], isMaskMode: false);
      }
      final pic = rec.endRecording();
      final baked = await pic.toImage(w, h);
      pic.dispose();
      if (!mounted) {
        baked.dispose();
        return;
      }
      if (_layers.contains(layer) &&
          layer.paintStrokes.length >= targetCount &&
          _docWidth == w &&
          _docHeight == h) {
        try {
          layer.cachedPaintImage?.dispose();
        } catch (_) {}
        layer.cachedPaintImage = baked;
        layer.cachedPaintStrokeCount = targetCount;
        layer.cachedPaintW = w;
        layer.cachedPaintH = h;
        _scheduleCanvasTick();
      } else {
        baked.dispose();
      }
    } catch (_) {
    } finally {
      _isBakingPaint = false;
    }
  }

  // ===========================================================================
  // PHOTOSHOP-STYLE ACTION RECORDER & HOTKEY AUTOMATION (F1..F12)
  // ===========================================================================
  void _recordActionStep(
    String type,
    String label, [
    Map<String, dynamic> params = const {},
  ]) {
    if (!_isRecordingAction || _isPlayingAction) return;
    setState(() {
      _recordingSteps.add(PsActionStep(type: type, label: label, params: params));
      _statusText = '● REC "${_recordingActionName}" (${_recordingSteps.length} steps): $label';
    });
  }

  void _startRecordingNewAction(String name, String? hotkey) {
    setState(() {
      _isRecordingAction = true;
      _recordingActionName = name.trim().isEmpty
          ? 'Action ${_recordedActions.length + 1}'
          : name.trim();
      _recordingActionHotkey = hotkey;
      _recordingSteps.clear();
      _statusText =
          '● RECORDING "$_recordingActionName"${hotkey != null ? " [$hotkey]" : ""} — Perform your edits now, then click Stop!';
    });
  }

  void _stopAndSaveRecordedAction() {
    if (!_isRecordingAction) return;
    if (_recordingSteps.isEmpty) {
      setState(() {
        _isRecordingAction = false;
        _statusText = 'Recording stopped (0 steps recorded).';
      });
      return;
    }
    final hk = _recordingActionHotkey;
    setState(() {
      // Unbind same hotkey from any previous action so F1..F12 stays unique
      if (hk != null) {
        for (final a in _recordedActions) {
          if (a.hotkey == hk) a.hotkey = null;
        }
      }
      final act = PsRecordedAction(
        id: 'act_${DateTime.now().microsecondsSinceEpoch}',
        name: _recordingActionName,
        hotkey: hk,
        steps: List<PsActionStep>.from(_recordingSteps),
      );
      _recordedActions.insert(0, act);
      PsActionStorage.saveActions(_recordedActions);
      _isRecordingAction = false;
      _recordingSteps.clear();
      _statusText =
          'Saved Action "${act.name}" (${act.steps.length} steps)${hk != null ? " — Press $hk anytime to run!" : ""}';
    });
  }

  Future<void> _playRecordedAction(PsRecordedAction action) async {
    if (_isBusy || _isPlayingAction) return;
    if (action.steps.isEmpty) {
      _setStatus('Action "${action.name}" has no steps.');
      return;
    }
    _isPlayingAction = true;
    _pushUndo('Action: ${action.name}');
    _setStatus('▶ Running Action "${action.name}" (${action.steps.length} steps)...');
    try {
      for (int i = 0; i < action.steps.length; i++) {
        if (!mounted) break;
        final st = action.steps[i];
        _setStatus('▶ [${i + 1}/${action.steps.length}] ${action.name}: ${st.label}...');
        final pm = st.params;
        switch (st.type) {
          case 'select_image':
            final imgL = _targetImageLayer;
            if (imgL != null) setState(() => _selectedLayerId = imgL.id);
            break;
          case 'remove_bg':
            await _handleRemoveBackgroundOnSelected();
            break;
          case 'add_mask':
            _addOrToggleLayerMask(inverted: pm['inverted'] == true);
            break;
          case 'invert_mask':
            final sel = _selectedLayer ?? _targetImageLayer;
            if (sel != null && sel.hasMask) {
              setState(() {
                sel.maskInverted = !sel.maskInverted;
                sel.invalidateMaskCache();
              });
            }
            break;
          case 'auto_enhance':
            await _handleOneTapAutoEnhance();
            break;
          case 'ai_relight':
            await _handleAiLowLightRelight();
            break;
          case 'ai_upscale':
            final sc = (pm['scale'] is num) ? (pm['scale'] as num).toInt() : 2;
            await _handleAiUpscale(sc);
            break;
          case 'ai_smart_select':
            await _handleAiSmartSelect();
            break;
          case 'ai_depth_bokeh':
            await _handleAiTextBehindSubject();
            break;
          case 'ai_studio_bg':
            await _handleAiStudioBackground(
                customPrompt: pm['prompt']?.toString());
            break;
          case 'ai_gen_expand':
            final ew = (pm['w'] is num) ? (pm['w'] as num).toInt() : 1920;
            final eh = (pm['h'] is num) ? (pm['h'] as num).toInt() : 1080;
            await _handleAiGenerativeExpand(ew, eh,
                customPrompt: pm['prompt']?.toString() ?? '');
            break;
          case 'apply_lut':
            final lid = pm['lutId']?.toString();
            final lname = pm['lutName']?.toString() ?? 'LUT';
            if (lid != null) await _selectBuiltInLut(lid, lname);
            break;
          case 'canvas_resize':
            final rw = (pm['w'] is num) ? (pm['w'] as num).toInt() : _docWidth;
            final rh = (pm['h'] is num) ? (pm['h'] as num).toInt() : _docHeight;
            _applyCanvasSize(rw, rh);
            break;
          case 'canvas_bg_mode':
            final m = pm['mode']?.toString();
            if (m != null) setState(() => _canvasBgMode = m);
            break;
          case 'layer_fit_fill':
            _fitOrFillSelectedLayer(fill: pm['fill'] == true);
            break;
          case 'layer_flip':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() {
                if (pm['horizontal'] == true) {
                  sel.flipH = !sel.flipH;
                } else {
                  sel.flipV = !sel.flipV;
                }
              });
            }
            break;
          case 'layer_rotate90':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() => sel.rotationDeg = (sel.rotationDeg + 90) % 360);
            }
            break;
          case 'layer_shadow':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() {
                if (pm.containsKey('drop')) sel.dropShadowEnabled = pm['drop'] == true;
                if (pm.containsKey('contact')) {
                  sel.contactShadowEnabled = pm['contact'] == true;
                }
              });
            }
            break;
          case 'apply_text_style':
            final sid = pm['styleId']?.toString();
            if (sid != null) {
              final hit = PsTextStyleLibrary.allStyles
                  .where((e) => e.id == sid)
                  .firstOrNull;
              if (hit != null) await _applyTextStylePreset(hit);
            }
            break;
          case 'add_watermark':
            _addWatermarkStampLayer(isLogo: pm['isLogo'] == true);
            break;
          case 'export_image':
            final prevFmt = _exportFormat;
            final reqFmt = pm['format']?.toString();
            if (reqFmt != null && reqFmt.isNotEmpty) _exportFormat = reqFmt;
            final toTl = pm['sendToTimeline'] == true;
            await _exportDocument(sendToTimeline: toTl, saveAsDialog: false);
            _exportFormat = prevFmt;
            break;
        }
      }
      _setStatus('✓ Completed Action "${action.name}" (${action.steps.length} steps)!');
    } catch (e) {
      _setStatus('Action "${action.name}" Error: $e');
    } finally {
      _isPlayingAction = false;
    }
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() => _statusText = msg);
    widget.onStatusMessage?.call(msg);
  }

  // ===========================================================================
  // IMAGE DECODING & LAYER CREATION
  // ===========================================================================
  Future<ui.Image?> _decodeFileToUiImage(String path, {int maxDimension = 4096}) async {
    try {
      final safeMax = math.max(64, maxDimension);
      final bytes = await File(path).readAsBytes();
      final probeCodec = await ui.instantiateImageCodec(bytes);
      final probeFrame = await probeCodec.getNextFrame();
      probeCodec.dispose();
      final img = probeFrame.image;
      if (img.width <= safeMax && img.height <= safeMax) {
        return img;
      }
      // Memory Guard: Downscale ultra-large 20MP-50MP images safely to <= 4096px to prevent OOM crashes!
      final scale = safeMax / math.max(img.width, img.height);
      final tw = (img.width * scale).round().clamp(64, safeMax);
      final th = (img.height * scale).round().clamp(64, safeMax);
      img.dispose();
      final safeCodec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: tw,
        targetHeight: th,
      );
      final safeFrame = await safeCodec.getNextFrame();
      safeCodec.dispose();
      return safeFrame.image;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickAndImportImage() async {
    if (_isBusy) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Image Layer (PNG, JPG, WEBP)',
      type: FileType.image,
      allowMultiple: true,
    );
    if (res == null) return;
    for (final pth in res.paths.whereType<String>()) {
      final ext = p.extension(pth).toLowerCase();
      if (ext == '.psd' || ext == '.psb') {
        await _openPsdFileFromPath(pth);
      } else {
        await _importImageFileAsLayer(pth, matchCanvasIfEmpty: _layers.isEmpty);
      }
    }
  }

  Future<void> _importImageFileAsLayer(
    String path, {
    bool matchCanvasIfEmpty = false,
  }) async {
    if (!File(path).existsSync()) return;
    final img = await _decodeFileToUiImage(path);
    if (!mounted) {
      img?.dispose();
      return;
    }
    if (img == null) {
      _setStatus('Could not decode image: ${p.basename(path)}');
      return;
    }
    _pushUndo();
    setState(() {
      if (matchCanvasIfEmpty && _layers.isEmpty) {
        final iw = img.width.clamp(128, 4096);
        final ih = img.height.clamp(128, 4096);
        _docWidth = iw;
        _docHeight = ih;
        _origDocWidth = iw;
        _origDocHeight = ih;
        _prevDocWidth = iw;
        _prevDocHeight = ih;
        _docPresetId = 'custom';
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _autoFitPending = true;
      }
      final fitScale = math.min(
        _docWidth / math.max(1, img.width),
        _docHeight / math.max(1, img.height),
      );
      final minW = math.min(64.0, _docWidth.toDouble());
      final minH = math.min(64.0, _docHeight.toDouble());
      final w = (img.width * fitScale).clamp(minW, _docWidth.toDouble());
      final h = (img.height * fitScale).clamp(minH, _docHeight.toDouble());
      final layer = PsLayer(
        id: 'img_${DateTime.now().microsecondsSinceEpoch}',
        name: p.basenameWithoutExtension(path),
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: w,
        height: h,
        imagePath: path,
        originalImagePath: path,
        decodedImage: img,
      );
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Image Layer: ${p.basename(path)} (${img.width}×${img.height})';
    });
    _recordActionStep('select_image', 'Select Image Layer');
  }

  bool _isLayerSelected(String id) =>
      _selectedLayerIds.contains(id) || _selectedLayerId == id;

  // _supportedDroppedImageExts lives at top-level in image_studio_models.dart

  bool _isLocalDropOverLayersPanel(Offset localPosInDropRoot) {
    final rootCtx = _dropRootKey.currentContext;
    final lpCtx = _layersPanelDropKey.currentContext;
    if (rootCtx == null || lpCtx == null) return false;
    final rootRb = rootCtx.findRenderObject();
    final lpRb = lpCtx.findRenderObject();
    if (rootRb is! RenderBox || !rootRb.hasSize) return false;
    if (lpRb is! RenderBox || !lpRb.hasSize) return false;
    final globalPos = rootRb.localToGlobal(localPosInDropRoot);
    final lpTopLeft = lpRb.localToGlobal(Offset.zero);
    return (lpTopLeft & lpRb.size).contains(globalPos);
  }

  List<String> _expandDroppedPaths(Iterable<String> rawPaths) {
    final out = <String>[];
    final seen = <String>{};
    void addFile(String fPath) {
      final key = fPath.toLowerCase();
      if (seen.add(key)) out.add(fPath);
    }

    for (final raw in rawPaths) {
      if (raw.isEmpty) continue;
      try {
        if (FileSystemEntity.isDirectorySync(raw)) {
          final entries = Directory(raw)
              .listSync(recursive: false, followLinks: false)
              .whereType<File>()
              .toList()
            ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
          for (final ent in entries) {
            final ext = p.extension(ent.path).toLowerCase();
            if (_supportedDroppedImageExts.contains(ext)) {
              addFile(ent.path);
            }
          }
        } else if (File(raw).existsSync()) {
          addFile(raw);
        }
      } catch (_) {}
    }
    return out;
  }

  /// Handles native Windows OS Drag-and-Drop onto Canvas OR Layers Panel (1, 5, 10, or 100+ Images!)
  Future<void> _handleOsFilesDropped(
    List<String> rawPaths, {
    required bool droppedOnLayers,
  }) async {
    if (!mounted || rawPaths.isEmpty) return;
    final expanded = _expandDroppedPaths(rawPaths);
    if (expanded.isEmpty) {
      _setStatus('No supported image, PSD, or project files found in drop.');
      return;
    }

    final imagePaths = <String>[];
    String? projectPath;
    String? psdPath;
    String? pdfPath;

    for (final pth in expanded) {
      final ext = p.extension(pth).toLowerCase();
      if (_supportedDroppedImageExts.contains(ext)) {
        imagePaths.add(pth);
      } else if (ext == '.fspimg') {
        projectPath ??= pth;
      } else if (ext == '.psd' || ext == '.psb') {
        psdPath ??= pth;
      } else if (ext == '.pdf') {
        pdfPath ??= pth;
      }
    }

    if (imagePaths.isEmpty) {
      if (projectPath != null) {
        await _loadEditableProjectFromPath(projectPath, isRecovery: false);
        return;
      }
      if (psdPath != null) {
        await _openPsdFileFromPath(psdPath);
        return;
      }
      if (pdfPath != null) {
        await _importPdfFromPath(pdfPath);
        return;
      }
      _setStatus(
          'Unsupported file type dropped — drop PNG, JPG, WEBP, GIF, BMP, PDF, PSD, or .fspimg.');
      return;
    }

    // If a non-place transform is currently active, commit it cleanly before placing!
    final bool wasQueueEmpty = _pendingPlaceQueue.isEmpty && !_transformSessionIsPlace;
    if (_transformSessionActive && !_transformSessionIsPlace) {
      _commitTransformSession(
        hideHandles: false,
        updateStatus: false,
        advancePlaceQueue: false,
      );
    }

    _pendingPlaceInsertAtSelection = droppedOnLayers;
    if (wasQueueEmpty) {
      _pendingPlaceQueue
        ..clear()
        ..addAll(imagePaths);
      _pendingPlaceTotal = imagePaths.length;
      _pendingPlaceCurrent = 0;
      await _placeNextQueuedImage();
    } else {
      setState(() {
        _pendingPlaceQueue.addAll(imagePaths);
        _pendingPlaceTotal += imagePaths.length;
        _statusText =
            'Added ${imagePaths.length} more image(s) to Place Queue (${_pendingPlaceQueue.length} waiting — press Enter after each or click Place All)!';
      });
    }
  }

  /// Places the next dropped image with Active Transform Handles & Done (Enter) / Cancel (Esc) just like Photoshop!
  Future<void> _placeNextQueuedImage() async {
    while (_pendingPlaceQueue.isNotEmpty) {
      final nextPath = _pendingPlaceQueue.removeAt(0);
      _pendingPlaceCurrent++;
      if (!File(nextPath).existsSync()) continue;

      final img = await _decodeFileToUiImage(nextPath);
      if (!mounted) {
        img?.dispose();
        return;
      }
      if (img == null) {
        _setStatus('Skipped unreadable image: ${p.basename(nextPath)}');
        continue;
      }

      final prePlaceSnap = _captureHistory(
        label: 'Place "${p.basenameWithoutExtension(nextPath)}"',
      );
      final fitScale = math.min(
        _docWidth / math.max(1, img.width),
        _docHeight / math.max(1, img.height),
      );
      // Comfortable fit margin so all 8 Transform Handles + Rotate handle are immediately visible & easy to grab!
      final comfortScale = _layers.isEmpty ? (fitScale * 0.94) : (fitScale * 0.86);
      final w = (img.width * comfortScale).clamp(48.0, _docWidth.toDouble());
      final h = (img.height * comfortScale).clamp(48.0, _docHeight.toDouble());

      final layer = PsLayer(
        id: 'img_${DateTime.now().microsecondsSinceEpoch}',
        name: p.basenameWithoutExtension(nextPath),
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: w,
        height: h,
        imagePath: nextPath,
        originalImagePath: nextPath,
        decodedImage: img,
      );

      setState(() {
        if (_pendingPlaceInsertAtSelection && _selectedLayer != null) {
          final selIdx = _layers.indexOf(_selectedLayer!);
          if (selIdx != -1) {
            _layers.insert((selIdx + 1).clamp(0, _layers.length), layer);
          } else {
            _layers.add(layer);
          }
        } else {
          _layers.add(layer);
        }
        _sanitizeClippingMasks();
        _setSingleLayerSelection(layer.id);
        _activeTool = PsTool.move;
        _editingMask = false;
        _showTransformControls = true;
        _transformHandlesDismissed = false;
        _beginTransformSessionIfNeeded(
          layer,
          isPlace: true,
          undoSnapOverride: prePlaceSnap,
        );
        final rem = _pendingPlaceQueue.length;
        _statusText = _pendingPlaceTotal > 1
            ? 'Placing $_pendingPlaceCurrent/$_pendingPlaceTotal "${layer.name}" — Resize/Move & press Enter (${rem > 0 ? "$rem left in queue" : "last image"})'
            : 'Placed "${layer.name}" — Resize/Move with handles & press Enter (or click ✓ Done) to commit!';
      });
      _scheduleCanvasTick();
      _studioFocusNode.requestFocus();
      return;
    }

    // Queue exhausted cleanly!
    if (mounted) {
      setState(() {
        _pendingPlaceTotal = 0;
        _pendingPlaceCurrent = 0;
        _transformHandlesDismissed = true;
      });
      _scheduleCanvasTick();
    }
  }

  /// 1-Click Batch Place for large drops (e.g. 10 or 100 images!): commits current image & places ALL remaining automatically!
  Future<void> _placeAllRemainingQueuedImages() async {
    if (_isBusy) return;
    if (_transformSessionActive) {
      _commitTransformSession(
        hideHandles: true,
        updateStatus: false,
        advancePlaceQueue: false,
      );
    }
    if (_pendingPlaceQueue.isEmpty) return;

    final batch = List<String>.from(_pendingPlaceQueue);
    _pendingPlaceQueue.clear();
    _pendingPlaceTotal = 0;
    _pendingPlaceCurrent = 0;

    _pushUndo('Place ${batch.length} Dropped Images');
    setState(() {
      _isBusy = true;
      _busyProgress = 0.04;
      _statusText = 'Placing ${batch.length} remaining image(s) as layers...';
    });

    int addedCount = 0;
    PsLayer? lastAdded;
    try {
      for (int i = 0; i < batch.length; i++) {
        if (!mounted) break;
        final pth = batch[i];
        if (!File(pth).existsSync()) continue;
        final img = await _decodeFileToUiImage(pth);
        if (img == null || !mounted) continue;

        final fitScale = math.min(
          _docWidth / math.max(1, img.width),
          _docHeight / math.max(1, img.height),
        );
        final w = (img.width * fitScale).clamp(48.0, _docWidth.toDouble());
        final h = (img.height * fitScale).clamp(48.0, _docHeight.toDouble());
        final layer = PsLayer(
          id: 'img_${DateTime.now().microsecondsSinceEpoch}_$i',
          name: p.basenameWithoutExtension(pth),
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: w,
          height: h,
          imagePath: pth,
          originalImagePath: pth,
          decodedImage: img,
        );
        _layers.add(layer);
        lastAdded = layer;
        addedCount++;

        if (i % 2 == 0 || i == batch.length - 1) {
          setState(() {
            _busyProgress = ((i + 1) / batch.length).clamp(0.05, 1.0);
            _statusText = 'Placing ${i + 1}/${batch.length}: ${p.basename(pth)}...';
          });
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (mounted) {
        setState(() {
          _sanitizeClippingMasks();
          if (lastAdded != null) {
            _setSingleLayerSelection(lastAdded.id);
          }
          _transformHandlesDismissed = true;
          _statusText =
              'Placed $addedCount image(s) into Layers Panel! (Ctrl+Z Undo)';
        });
        _scheduleCanvasTick();
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
      if (mounted) _studioFocusNode.requestFocus();
    }
  }

  void _stopPlaceQueue() {
    final rem = _pendingPlaceQueue.length;
    setState(() {
      _pendingPlaceQueue.clear();
      _pendingPlaceTotal = 0;
      _pendingPlaceCurrent = 0;
    });
    if (_transformSessionActive && _transformSessionIsPlace) {
      _cancelTransformSession();
    } else if (rem > 0) {
      _setStatus('Stopped Place Queue ($rem remaining image(s) skipped).');
    }
  }

  void _finalizeTransformSessionFieldsSilent({required bool hideHandles}) {
    if (_transformSessionActive) {
      if (_transformSessionUndoSnap != null) {
        _hasUnsavedChanges = true;
        _undoStack.add(_transformSessionUndoSnap!);
        if (_undoStack.length > _maxHistorySteps) _undoStack.removeAt(0);
        _redoStack.clear();
      }
      _transformSessionActive = false;
      _transformSessionLayerId = null;
      _transformSessionBackup = null;
      _transformSessionUndoSnap = null;
      _transformSessionIsPlace = false;
      _activeTransformHandle = null;
      _hoverTransformHandle = null;
      _perspectiveEditMode = false;
    }
    _transformHandlesDismissed = hideHandles;
  }

  void _beginTransformSessionIfNeeded(
    PsLayer sel, {
    bool isPlace = false,
    _PsHistorySnapshot? undoSnapOverride,
  }) {
    if (_transformSessionActive && _transformSessionLayerId == sel.id) {
      _transformHandlesDismissed = false;
      if (isPlace) _transformSessionIsPlace = true;
      return;
    }
    if (_transformSessionActive) {
      _finalizeTransformSessionFieldsSilent(hideHandles: false);
    }
    _transformSessionActive = true;
    _transformSessionLayerId = sel.id;
    _transformSessionBackup = sel.copy();
    _transformSessionUndoSnap =
        undoSnapOverride ?? _captureHistory(label: 'Transform "${sel.name}"');
    _transformSessionIsPlace = isPlace;
    _transformHandlesDismissed = false;
  }

  void _commitTransformSession({
    bool hideHandles = true,
    bool updateStatus = true,
    bool advancePlaceQueue = true,
  }) {
    final targetId = _transformSessionLayerId ?? _selectedLayerId;
    final targetLayer = targetId == null
        ? null
        : _layers.where((l) => l.id == targetId).firstOrNull;
    final wasActive = _transformSessionActive;
    final hasNextQueued = advancePlaceQueue && _pendingPlaceQueue.isNotEmpty;

    setState(() {
      _finalizeTransformSessionFieldsSilent(
          hideHandles: hasNextQueued ? false : hideHandles);
      if (!hasNextQueued) {
        _pendingPlaceTotal = 0;
        _pendingPlaceCurrent = 0;
      }
      if (updateStatus && !hasNextQueued) {
        if (wasActive && targetLayer != null) {
          _statusText = hideHandles
              ? 'Committed "${targetLayer.name}" (Handles hidden • Click layer or Ctrl+T to transform again)'
              : 'Committed "${targetLayer.name}" (Ctrl+Z Undo)';
        } else if (hideHandles && targetLayer != null) {
          _statusText =
              'Transform Handles hidden on "${targetLayer.name}" (Click layer or Ctrl+T to show again)';
        }
      }
    });
    _scheduleCanvasTick();

    if (hasNextQueued) {
      Future.microtask(_placeNextQueuedImage);
    }
  }

  void _cancelTransformSession() {
    if (!_transformSessionActive) return;
    final backup = _transformSessionBackup;
    final targetId = _transformSessionLayerId;
    final wasPlace = _transformSessionIsPlace;
    final targetLayer = targetId == null
        ? null
        : _layers.where((l) => l.id == targetId).firstOrNull;
    final hasNextQueued = _pendingPlaceQueue.isNotEmpty;

    setState(() {
      if (wasPlace && targetLayer != null) {
        // Photoshop Place Cancel: remove the un-committed dropped image layer cleanly!
        _layers.remove(targetLayer);
        _sanitizeClippingMasks();
        _selectedLayerIds.remove(targetLayer.id);
        if (_selectedLayerId == targetLayer.id) {
          _selectedLayerId = _layers.isNotEmpty ? _layers.last.id : null;
          if (_selectedLayerId != null) {
            _selectedLayerIds
              ..clear()
              ..add(_selectedLayerId!);
          }
        }
      } else if (backup != null && targetLayer != null) {
        targetLayer.x = backup.x;
        targetLayer.y = backup.y;
        targetLayer.width = backup.width;
        targetLayer.height = backup.height;
        targetLayer.scale = backup.scale;
        targetLayer.fontSize = backup.fontSize;
        targetLayer.rotationDeg = backup.rotationDeg;
        targetLayer.anchorX = backup.anchorX;
        targetLayer.anchorY = backup.anchorY;
        targetLayer.perspectiveCorners = backup.perspectiveCorners == null
            ? null
            : List<Offset>.from(backup.perspectiveCorners!);
      }
      _transformSessionActive = false;
      _transformSessionLayerId = null;
      _transformSessionBackup = null;
      _transformSessionUndoSnap = null;
      _transformSessionIsPlace = false;
      _activeTransformHandle = null;
      _hoverTransformHandle = null;
      _perspectiveEditMode = false;
      _transformHandlesDismissed = false;
      if (!hasNextQueued) {
        _pendingPlaceTotal = 0;
        _pendingPlaceCurrent = 0;
        _statusText = wasPlace
            ? 'Cancelled placing "${targetLayer?.name ?? "image"}".'
            : (targetLayer != null
                ? 'Cancelled Transform — restored "${targetLayer.name}" to previous size!'
                : 'Cancelled Transform.');
      }
    });
    _scheduleCanvasTick();

    if (hasNextQueued) {
      Future.microtask(_placeNextQueuedImage);
    }
  }

  void _setSingleLayerSelection(String? id, {bool clearMaskMode = false}) {
    if (_transformSessionActive && _transformSessionLayerId != id) {
      _finalizeTransformSessionFieldsSilent(hideHandles: false);
    }
    _selectedLayerId = id;
    _selectedLayerIds.clear();
    if (id != null) {
      _selectedLayerIds.add(id);
    }
    _layerSelectionAnchorId = id;
    _transformHandlesDismissed = false;
    if (clearMaskMode) _editingMask = false;
  }

  /// Returns the drawable (non-group) layer directly beneath [layer] in `_layers`, or null.
  PsLayer? _drawableLayerBelow(PsLayer layer) {
    if (layer.type == 'group') return null;
    final idx = _layers.indexOf(layer);
    if (idx <= 0) return null;
    for (int i = idx - 1; i >= 0; i--) {
      if (_layers[i].type != 'group') return _layers[i];
    }
    return null;
  }

  bool _canClipLayerToBelow(PsLayer? layer) =>
      layer != null && _drawableLayerBelow(layer) != null;

  /// True if [layer] is the base layer of a Photoshop Clipping Mask (has >=1 clipped layer above it).
  bool _isBaseOfClippingMask(PsLayer layer) {
    if (layer.type == 'group' || layer.clippedToBelow) return false;
    final idx = _layers.indexOf(layer);
    if (idx == -1) return false;
    for (int i = idx + 1; i < _layers.length; i++) {
      final above = _layers[i];
      if (above.type == 'group') continue;
      return above.clippedToBelow;
    }
    return false;
  }

  /// Ensures no group header or bottom-most drawable layer is ever left in an invalid clipped state.
  void _sanitizeClippingMasks() {
    bool hasValidBase = false;
    for (final l in _layers) {
      if (l.type == 'group') {
        l.clippedToBelow = false;
        continue;
      }
      if (!hasValidBase) {
        l.clippedToBelow = false;
      }
      hasValidBase = true;
    }
  }

  /// Creates or Releases a Photoshop-style Clipping Mask on [target] (or active selected layer).
  void _toggleClippingMask([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null || l.type == 'group') {
      _setStatus('Select an image, text, shape, gradient, or paint layer to clip.');
      return;
    }
    final below = _drawableLayerBelow(l);
    if (!l.clippedToBelow && below == null) {
      _setStatus('Place another layer below "${l.name}" first to create a Clipping Mask.');
      return;
    }
    final nextVal = !l.clippedToBelow;
    _pushUndo(nextVal ? 'Create Clipping Mask' : 'Release Clipping Mask');
    setState(() {
      l.clippedToBelow = nextVal;
      _sanitizeClippingMasks();
      _statusText = nextVal
          ? 'Clipped "${l.name}" to "${below?.name ?? 'layer below'}" (${_sc('layer_clipping_mask')} or Alt+Click to release)'
          : 'Released Clipping Mask on "${l.name}"';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Starts inline renaming for ANY layer (Image, Text, Shape, Group, Smart Object, Adjustment)
  void _startRenamingLayer(PsLayer layer) {
    _layerRenameCtrl.value = TextEditingValue(
      text: layer.name,
      selection: TextSelection(baseOffset: 0, extentOffset: layer.name.length),
    );
    setState(() {
      _renamingLayerId = layer.id;
      if (!_isLayerSelected(layer.id)) {
        _setSingleLayerSelection(layer.id);
      }
      _statusText = 'Renaming "${layer.name}" — Press Enter to save or Esc to cancel';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _layerRenameFocusNode.requestFocus();
    });
  }

  void _startEditingLayerOpacity(PsLayer layer) {
    final pct = (layer.opacity * 100).round().clamp(0, 100).toString();
    _layerOpacityCtrl.value = TextEditingValue(
      text: pct,
      selection: TextSelection(baseOffset: 0, extentOffset: pct.length),
    );
    setState(() => _editingLayerOpacity = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _layerOpacityFocusNode.requestFocus();
    });
  }

  void _commitLayerOpacityInput(PsLayer? layer, {bool cancel = false}) {
    if (!_editingLayerOpacity) return;
    if (!cancel && layer != null) {
      final raw = _layerOpacityCtrl.text.replaceAll('%', '').trim();
      final parsed = double.tryParse(raw);
      if (parsed != null) {
        final nextOpac = (parsed.clamp(0.0, 100.0)) / 100.0;
        if ((nextOpac - layer.opacity).abs() > 0.001) {
          _pushUndo('Layer Opacity');
          setState(() {
            layer.opacity = nextOpac;
            _editingLayerOpacity = false;
            _statusText =
                'Set "${layer.name}" Opacity to ${(nextOpac * 100).round()}%';
          });
          _scheduleCanvasTick();
          _studioFocusNode.requestFocus();
          return;
        }
      }
    }
    setState(() => _editingLayerOpacity = false);
    _studioFocusNode.requestFocus();
  }

  /// Commits or cancels the active inline layer rename (with full Undo support!)
  void _commitLayerRename({bool cancel = false}) {
    final targetId = _renamingLayerId;
    if (targetId == null) return;
    final layer = _layers.where((l) => l.id == targetId).firstOrNull;
    final trimmed = _layerRenameCtrl.text.trim();
    if (!cancel && layer != null && trimmed.isNotEmpty && trimmed != layer.name) {
      _pushUndo('Rename Layer');
      setState(() {
        layer.name = trimmed;
        _renamingLayerId = null;
        _statusText = 'Renamed layer to "$trimmed"';
      });
    } else {
      setState(() {
        _renamingLayerId = null;
        if (cancel) _statusText = 'Layer rename cancelled.';
      });
    }
    _studioFocusNode.requestFocus();
  }

  /// Shows Photoshop-Style Right-Click Context Menu on any Layer Row (Create/Release Clipping Mask, Mask, Duplicate, Delete)
  Future<void> _showLayerContextMenu(PsLayer layer, Offset globalPos) async {
    final canClip = _canClipLayerToBelow(layer);
    final isGroup = layer.type == 'group';
    final chosen = await showMenu<String>(
      context: context,
      color: _proBgPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: const BorderSide(color: _proBorder),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        const PopupMenuItem<String>(
          value: 'rename',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.drive_file_rename_outline_rounded,
                  size: 14, color: _proAccentLight),
              SizedBox(width: 8),
              Expanded(
                child: Text('Rename Layer',
                    style: TextStyle(fontSize: 11, color: _proText)),
              ),
              Text(
                'Dbl-Click',
                style: TextStyle(
                    fontSize: 9.2,
                    fontFamily: 'Consolas',
                    color: _proTextDim),
              ),
            ],
          ),
        ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'clip',
            enabled: canClip || layer.clippedToBelow,
            height: 32,
            child: Row(
              children: [
                Icon(
                  Icons.subdirectory_arrow_right_rounded,
                  size: 14,
                  color: (canClip || layer.clippedToBelow)
                      ? _proAccentLight
                      : _proTextDim,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.clippedToBelow
                        ? 'Release Clipping Mask'
                        : 'Create Clipping Mask',
                    style: TextStyle(
                      fontSize: 11,
                      color: (canClip || layer.clippedToBelow)
                          ? _proText
                          : _proTextDim,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _sc('layer_clipping_mask'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'mask',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.masks_outlined,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.hasMask ? 'Paint Layer Mask' : 'Add Layer Mask',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
                Text(
                  _sc('layer_toggle_mask'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup && layer.hasMask)
          PopupMenuItem<String>(
            value: 'toggle_mask_link',
            height: 32,
            child: Row(
              children: [
                Icon(
                  layer.maskLinked ? Icons.link_off_rounded : Icons.link_rounded,
                  size: 14,
                  color: _proAccentLight,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.maskLinked
                        ? 'Unlink Mask from Layer'
                        : 'Link Mask to Layer',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup && layer.hasMask)
          const PopupMenuItem<String>(
            value: 'del_mask_only',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.layers_clear_outlined,
                    size: 14, color: _proDanger),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Delete Layer Mask Only',
                    style: TextStyle(fontSize: 11, color: _proDanger),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'dup',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.copy_outlined,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Duplicate Layer',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                Text(
                  _sc('layer_duplicate'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (layer.type == 'shape')
          const PopupMenuItem<String>(
            value: 'place_in_frame',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.add_photo_alternate_outlined,
                    size: 14, color: _proAccentLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Place Photo Inside Frame...',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        if (layer.type != 'adjustment')
          PopupMenuItem<String>(
            value: 'fx',
            height: 32,
            child: Row(
              children: [
                const Text('fx',
                    style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w800,
                        color: _proAccentLight)),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                      isGroup
                          ? 'Group Layer Style (All Layers)...'
                          : 'Blending Options / Layer Style...',
                      style: const TextStyle(fontSize: 11, color: _proText)),
                ),
                const Text(
                  'Dbl-Click',
                  style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (layer.type != 'adjustment' && layer.hasAnyFx)
          const PopupMenuItem<String>(
            value: 'copy_fx',
            height: 30,
            child: Row(
              children: [
                Icon(Icons.content_copy_rounded,
                    size: 13.5, color: _proTextMuted),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Copy Layer Style',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        if (layer.type != 'adjustment' && _copiedLayerStyle != null)
          const PopupMenuItem<String>(
            value: 'paste_fx',
            height: 30,
            child: Row(
              children: [
                Icon(Icons.content_paste_rounded,
                    size: 13.5, color: _proAccentLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Paste Layer Style',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        if (layer.type != 'adjustment' && layer.hasAnyFx)
          const PopupMenuItem<String>(
            value: 'clear_fx',
            height: 30,
            child: Row(
              children: [
                Icon(Icons.layers_clear_outlined,
                    size: 13.5, color: _proDanger),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Clear Layer Style',
                      style: TextStyle(fontSize: 11, color: _proDanger)),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: layer.type == 'smart_object' ? 'unpack_smart' : 'to_smart',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.inventory_2_outlined,
                    size: 14, color: _proAccentLight),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.type == 'smart_object'
                        ? 'Unpack / Edit Smart Object'
                        : 'Convert to Smart Object',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'merge',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.merge_type_rounded,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Merge Selected / Down',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                Text(
                  _sc('layer_merge_selected'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'export_layer',
            height: 32,
            child: const Row(
              children: [
                Icon(Icons.save_alt_rounded, size: 14, color: _proAccentLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Export This Layer As...',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(height: 6),
        PopupMenuItem<String>(
          enabled: false,
          height: 30,
          child: Row(
            children: [
              const Text('Tag:',
                  style: TextStyle(fontSize: 10, color: _proTextMuted)),
              const SizedBox(width: 6),
              for (final tg in const <(String?, Color)>[
                (null, Color(0xFF4B5563)),
                ('red', Color(0xFFEF4444)),
                ('orange', Color(0xFFF97316)),
                ('yellow', Color(0xFFEAB308)),
                ('green', Color(0xFF22C55E)),
                ('blue', Color(0xFF3B82F6)),
                ('purple', Color(0xFFA855F7)),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: InkWell(
                    onTap: () => Navigator.pop(context, 'tag:${tg.$1 ?? "none"}'),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        color: tg.$1 == null ? Colors.transparent : tg.$2,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: layer.colorTag == tg.$1
                              ? Colors.white
                              : tg.$2,
                          width: layer.colorTag == tg.$1 ? 2.0 : 1.2,
                        ),
                      ),
                      child: tg.$1 == null
                          ? const Icon(Icons.close_rounded,
                              size: 9.5, color: _proTextMuted)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const PopupMenuDivider(height: 6),
        PopupMenuItem<String>(
          value: 'del',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.delete_outline_rounded,
                  size: 14, color: _proDanger),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Delete Layer',
                    style: TextStyle(fontSize: 11, color: _proDanger)),
              ),
              Text(
                _sc('edit_delete'),
                style: const TextStyle(
                    fontSize: 9.5,
                    fontFamily: 'Consolas',
                    color: _proTextDim),
              ),
            ],
          ),
        ),
      ],
    );
    if (!mounted || chosen == null) return;
    if (!_isLayerSelected(layer.id)) {
      setState(() => _setSingleLayerSelection(layer.id));
    }
    if (chosen.startsWith('tag:')) {
      final tVal = chosen.substring(4);
      _pushUndo('Layer Color Tag');
      setState(() {
        layer.colorTag = tVal == 'none' ? null : tVal;
        _statusText = tVal == 'none'
            ? 'Cleared color tag on "${layer.name}"'
            : 'Tagged "${layer.name}" ($tVal)';
      });
      return;
    }
    switch (chosen) {
      case 'rename':
        _startRenamingLayer(layer);
        break;
      case 'clip':
        _toggleClippingMask(layer);
        break;
      case 'mask':
        _addOrToggleLayerMask();
        break;
      case 'toggle_mask_link':
        setState(() {
          layer.maskLinked = !layer.maskLinked;
          _statusText = layer.maskLinked
              ? 'Linked Mask to "${layer.name}"'
              : 'Unlinked Mask from "${layer.name}" — move layer or mask independently!';
        });
        break;
      case 'del_mask_only':
        _deleteLayerMaskOnly(layer);
        break;
      case 'dup':
        _duplicateSelectedLayer();
        break;
      case 'place_in_frame':
        _placePhotoIntoSelectedFrame(layer);
        break;
      case 'fx':
        _showLayerStylesFxDialog(layer);
        break;
      case 'copy_fx':
        setState(() {
          _copiedLayerStyle = layer.copy();
          _statusText = 'Copied Layer Style from "${layer.name}"';
        });
        break;
      case 'paste_fx':
        if (_copiedLayerStyle != null) {
          final targets = _selectedLayerIds.length > 1
              ? _layers
                  .where((x) =>
                      _selectedLayerIds.contains(x.id) &&
                      x.type != 'adjustment')
                  .toList()
              : [layer];
          _pushUndo('Paste Layer Style');
          setState(() {
            int styledCount = 0;
            for (final t in targets) {
              t.copyFxFrom(_copiedLayerStyle!);
              if (t.type == 'group') {
                final children = _getStyleableChildrenOfGroup(t);
                for (final c in children) {
                  c.copyFxFrom(_copiedLayerStyle!);
                }
                styledCount += children.length;
              } else {
                styledCount++;
              }
            }
            _statusText = layer.type == 'group' && targets.length == 1
                ? 'Pasted Layer Style onto Group "${layer.name}" ($styledCount layer(s))!'
                : (styledCount > 1
                    ? 'Pasted Layer Style to $styledCount layer(s)!'
                    : 'Pasted Layer Style onto "${layer.name}"!');
          });
          _scheduleCanvasTick();
        }
        break;
      case 'clear_fx':
        _pushUndo('Clear Layer Style');
        setState(() {
          layer.clearAllFx();
          if (layer.type == 'group') {
            final children = _getStyleableChildrenOfGroup(layer);
            for (final c in children) {
              c.clearAllFx();
            }
            _statusText =
                'Cleared all Layer Styles on Group "${layer.name}" (${children.length} layer(s))';
          } else {
            _statusText = 'Cleared all Layer Styles on "${layer.name}"';
          }
        });
        _scheduleCanvasTick();
        break;
      case 'to_smart':
        _convertSelectedToSmartObject();
        break;
      case 'unpack_smart':
        _unpackSmartObject(layer);
        break;
      case 'merge':
        _mergeOrStampLayers(stampAllVisible: false);
        break;
      case 'export_layer':
        _openProExportDialogAndSave(defaultSelectedLayerOnly: true);
        break;
      case 'del':
        _deleteSelectedLayers();
        break;
    }
  }

  /// Photoshop-Style Layer Row Click:
  /// - Shift + Click: selects continuous range from anchor layer to clicked layer (inclusive!)
  /// - Ctrl / Cmd + Click: toggles individual layer in/out of multi-selection
  /// - Normal Click: selects single layer & updates anchor
  void _handleLayerRowClick(PsLayer layer, {bool fromMaskThumb = false}) {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final isAlt = HardwareKeyboard.instance.isAltPressed ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final isGroup = layer.type == 'group';

    // Photoshop Shift+Click on Mask Thumbnail -> Temporarily Disable / Enable Mask (Red X)!
    if (fromMaskThumb && isShift && layer.hasMask && !isGroup) {
      _pushUndo(layer.maskDisabled ? 'Enable Layer Mask' : 'Disable Layer Mask');
      setState(() {
        layer.maskDisabled = !layer.maskDisabled;
        _statusText = layer.maskDisabled
            ? 'Mask Disabled on "${layer.name}" (Red X — Shift+Click mask again to re-enable)'
            : 'Mask Re-Enabled on "${layer.name}"';
      });
      _studioFocusNode.requestFocus();
      _scheduleCanvasTick();
      return;
    }

    // Photoshop Alt+Click on upper layer -> instant Clip / Unclip to layer below!
    if (isAlt && !isCtrl && !isShift && !fromMaskThumb && !isGroup) {
      _toggleClippingMask(layer);
      return;
    }

    setState(() {
      _layersPanelFocused = !fromMaskThumb;
      if (isShift && !fromMaskThumb) {
        final rows = _buildVisibleLayerDisplayRows();
        final anchorId = _layerSelectionAnchorId ?? _selectedLayerId ?? layer.id;
        final idxA = rows.indexWhere((r) => r.layer.id == anchorId);
        final idxB = rows.indexWhere((r) => r.layer.id == layer.id);
        if (idxA != -1 && idxB != -1) {
          final lo = math.min(idxA, idxB);
          final hi = math.max(idxA, idxB);
          _selectedLayerIds.clear();
          for (int k = lo; k <= hi; k++) {
            _selectedLayerIds.add(rows[k].layer.id);
          }
          // Keep full range in _selectedLayerIds and preserve original anchor!
          _selectedLayerId = layer.id;
          _layerSelectionAnchorId ??= anchorId;
          _editingMask = false;
          _statusText =
              'Selected ${_selectedLayerIds.length} layers (Press Backspace / Delete to remove)';
        } else {
          _setSingleLayerSelection(layer.id, clearMaskMode: true);
        }
      } else if (isCtrl && !fromMaskThumb) {
        if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
          _selectedLayerIds.add(_selectedLayerId!);
        }
        if (_selectedLayerIds.contains(layer.id)) {
          _selectedLayerIds.remove(layer.id);
          if (_selectedLayerId == layer.id) {
            _selectedLayerId =
                _selectedLayerIds.isNotEmpty ? _selectedLayerIds.last : null;
          }
        } else {
          _selectedLayerIds.add(layer.id);
          // Do NOT clear _selectedLayerIds — keep multi-selection intact!
          _selectedLayerId = layer.id;
          _layerSelectionAnchorId = layer.id;
        }
        _editingMask = false;
        _statusText = _selectedLayerIds.length > 1
            ? 'Selected ${_selectedLayerIds.length} layers (Backspace to delete)'
            : 'Selected "${layer.name}"';
      } else {
        _setSingleLayerSelection(layer.id);
        if (fromMaskThumb && layer.hasMask && !isGroup) {
          _editingMask = true;
          _activeTool = PsTool.brush;
        } else if (layer.hasMask &&
            layer.type != 'paint' &&
            !isGroup &&
            (_activeTool == PsTool.brush || _activeTool == PsTool.eraser)) {
          _editingMask = true;
        } else {
          _editingMask = false;
        }
      }

      if (layer.type == 'text') {
        _textEditCtrl.text = layer.text;
      }
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Selects ALL layers in the document (e.g. for instant bulk Delete or Grouping)
  void _selectAllLayers() {
    if (_layers.isEmpty) return;
    setState(() {
      _selectedLayerIds
        ..clear()
        ..addAll(_layers.map((l) => l.id));
      _selectedLayerId = _layers.last.id;
      _layerSelectionAnchorId = _layers.first.id;
      _editingMask = false;
      _statusText =
          'Selected all ${_selectedLayerIds.length} layers (Press Backspace to delete all)';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Auto-scrolls the Layers Panel so the newly selected layer stays cleanly visible even with 50+ layers!
  void _scrollLayerRowIntoView(int rowIndex) {
    if (!_layersScrollCtrl.hasClients) return;
    final double estRowH = _layerRowSizeMode == 0
        ? 26.0
        : (_layerRowSizeMode == 1 ? 33.0 : 42.0);
    final double targetTop = rowIndex * estRowH;
    final double targetBottom = targetTop + estRowH + 8.0;
    final pos = _layersScrollCtrl.position;
    final double viewTop = pos.pixels;
    final double viewBottom = viewTop + pos.viewportDimension;

    if (targetTop < viewTop) {
      _layersScrollCtrl.jumpTo(targetTop.clamp(0.0, pos.maxScrollExtent));
    } else if (targetBottom > viewBottom) {
      final nextOffset = (targetBottom - pos.viewportDimension)
          .clamp(0.0, pos.maxScrollExtent);
      _layersScrollCtrl.jumpTo(nextOffset);
    }
  }

  /// Photoshop-Style Layer Stack Navigation (↑ = Select Layer Above, ↓ = Select Layer Below, Shift+↑/↓ = Multi-Select!)
  bool _selectAdjacentLayer({
    required bool moveUp,
    bool extendSelection = false,
  }) {
    final displayRows = _buildVisibleLayerDisplayRows();
    if (displayRows.isEmpty) return false;

    final int curIdx =
        displayRows.indexWhere((r) => r.layer.id == _selectedLayerId);
    final int nextIdx;
    if (curIdx == -1) {
      nextIdx = moveUp ? displayRows.length - 1 : 0;
    } else {
      nextIdx = (moveUp ? (curIdx - 1) : (curIdx + 1))
          .clamp(0, displayRows.length - 1);
    }

    final target = displayRows[nextIdx].layer;
    setState(() {
      _layersPanelFocused = true;
      _editingMask = false;
      if (extendSelection) {
        final anchorId =
            _layerSelectionAnchorId ?? _selectedLayerId ?? target.id;
        final anchorIdx =
            displayRows.indexWhere((r) => r.layer.id == anchorId);
        if (anchorIdx != -1) {
          final lo = math.min(anchorIdx, nextIdx);
          final hi = math.max(anchorIdx, nextIdx);
          _selectedLayerIds.clear();
          for (int k = lo; k <= hi; k++) {
            _selectedLayerIds.add(displayRows[k].layer.id);
          }
          _selectedLayerId = target.id;
          _layerSelectionAnchorId = anchorId;
        } else {
          _setSingleLayerSelection(target.id, clearMaskMode: true);
        }
      } else {
        _setSingleLayerSelection(target.id, clearMaskMode: true);
      }
      if (target.type == 'text') {
        _textEditCtrl.text = target.text;
      }
      final stackNum = displayRows.length - nextIdx;
      _statusText = _selectedLayerIds.length > 1
          ? 'Selected ${_selectedLayerIds.length} layers (Active: "${target.name}" • ↑↓ Navigate • Backspace Delete)'
          : 'Layer $stackNum/${displayRows.length}: "${target.name}" (↑↓ Switch Layer • Click Canvas to Move with Arrows)';
    });
    _scrollLayerRowIntoView(nextIdx);
    _scheduleCanvasTick(invalidateArtwork: false);
    return true;
  }

  /// Reorders one dragged layer (or ALL Shift/Ctrl multi-selected layers, plus any group children!)
  /// relative to [targetLayerId] with placement: 'above' | 'below' | 'into' (for groups).
  void _reorderDraggedLayers({
    required String draggedId,
    required String targetLayerId,
    required String placement, // 'above' | 'below' | 'into'
  }) {
    if (draggedId == targetLayerId) return;
    final targetLayer =
        _layers.where((l) => l.id == targetLayerId).firstOrNull;
    if (targetLayer == null) return;

    // Determine exact set of layer IDs to move (multi-select block OR single layer)
    final moveIds = <String>{};
    if (_selectedLayerIds.contains(draggedId) && _selectedLayerIds.length > 1) {
      moveIds.addAll(_selectedLayerIds);
    } else {
      moveIds.add(draggedId);
    }

    // If any moved item is a Group folder, bring all of its child layers along so the group stays intact!
    final movedGroupIds = _layers
        .where((l) => moveIds.contains(l.id) && l.type == 'group')
        .map((l) => l.id)
        .toSet();
    if (movedGroupIds.isNotEmpty) {
      for (final l in _layers) {
        if (l.groupId != null && movedGroupIds.contains(l.groupId)) {
          moveIds.add(l.id);
        }
      }
    }

    // Never allow dropping onto one of the dragged layers themselves
    if (moveIds.contains(targetLayerId)) return;

    // Extract moved layers preserving their existing relative z-order in _layers
    final movedLayers =
        _layers.where((l) => moveIds.contains(l.id)).toList();
    if (movedLayers.isEmpty) return;

    final movingAnyGroup = movedLayers.any((l) => l.type == 'group');
    final draggedPrimary =
        movedLayers.where((l) => l.id == draggedId).firstOrNull ??
            movedLayers.first;

    _pushUndo(movedLayers.length == 1
        ? 'Move "${draggedPrimary.name}"'
        : 'Reorder ${movedLayers.length} Layers');

    setState(() {
      _layers.removeWhere((l) => moveIds.contains(l.id));

      final tIdx = _layers.indexWhere((l) => l.id == targetLayerId);
      if (tIdx == -1) {
        _layers.addAll(movedLayers);
      } else {
        // Update group membership cleanly for non-group dragged layers
        if (!movingAnyGroup) {
          if (targetLayer.type == 'group' && placement == 'into') {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.id;
            }
            targetLayer.groupExpanded = true;
          } else if (targetLayer.type == 'group' &&
              placement == 'below' &&
              targetLayer.groupExpanded) {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.id;
            }
          } else if (targetLayer.type != 'group' &&
              targetLayer.groupId != null) {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.groupId;
            }
          } else {
            for (final ml in movedLayers) {
              ml.groupId = null;
            }
          }
        }

        // Remember: _layers is bottom-to-top (0 = back, length = front),
        // while the Layers Panel displays top-to-bottom!
        // So 'above' in display => HIGHER index (tIdx + 1) in _layers.
        // And 'below' / 'into' in display => LOWER index (tIdx) in _layers.
        final int insertIdx =
            (placement == 'above') ? (tIdx + 1) : tIdx;
        _layers.insertAll(insertIdx.clamp(0, _layers.length), movedLayers);
      }

      _sanitizeClippingMasks();

      // Keep selection focused on the dragged layer(s)
      if (movedLayers.length == 1) {
        _setSingleLayerSelection(draggedPrimary.id);
      } else {
        _selectedLayerId = draggedPrimary.id;
      }

      _draggingLayerId = null;
      _dragHoverLayerId = null;
      _dragHoverPlacement = null;

      final posWord = placement == 'into'
          ? 'into "${targetLayer.name}"'
          : (placement == 'above'
              ? 'above "${targetLayer.name}"'
              : 'below "${targetLayer.name}"');
      _statusText = movedLayers.length == 1
          ? 'Moved "${draggedPrimary.name}" $posWord'
          : 'Moved ${movedLayers.length} layers $posWord';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Deselects active layer(s) and hides Free-Transform bounding box (just like Photoshop!)
  void _deselectActiveLayer() {
    if (_selectedLayerId == null &&
        _selectedLayerIds.isEmpty &&
        !_editingMask &&
        !_perspectiveEditMode &&
        _inlineEditingTextLayerId == null) {
      return;
    }
    setState(() {
      _selectedLayerId = null;
      _selectedLayerIds.clear();
      _layerSelectionAnchorId = null;
      _editingMask = false;
      _perspectiveEditMode = false;
      _hoverTransformHandle = null;
      _activeTransformHandle = null;
      _inlineEditingTextLayerId = null;
    });
    _scheduleCanvasTick();
  }

  /// Deletes ONLY the Layer Mask on [target] without deleting the Layer itself!
  void _deleteLayerMaskOnly([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null || !l.hasMask) {
      _setStatus('Selected layer has no mask to delete.');
      return;
    }
    _pushUndo('Delete Layer Mask');
    setState(() {
      l.hasMask = false;
      l.maskDisabled = false;
      l.maskInverted = false;
      l.maskLinked = true;
      l.baseMaskPath = null;
      l.baseMaskImage = null;
      l.baseMaskOffsetX = 0.0;
      l.baseMaskOffsetY = 0.0;
      l.maskStrokes.clear();
      l.invalidateMaskCache();
      _editingMask = false;
      _statusText = 'Deleted Layer Mask only — "${l.name}" restored intact (Ctrl+Z Undo)';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Deletes a Layer (or its Mask only if payload starts with `mask:`) when dragged onto the Recycle Bin!
  void _deleteDraggedLayerOrMask(String draggedPayload) {
    if (draggedPayload.startsWith('mask:')) {
      final lid = draggedPayload.substring(5);
      final target = _layers.where((l) => l.id == lid).firstOrNull;
      if (target != null && target.hasMask) {
        _deleteLayerMaskOnly(target);
      }
      return;
    }
    if (_selectedLayerIds.contains(draggedPayload) && _selectedLayerIds.length > 1) {
      _deleteSelectedLayers();
      return;
    }
    final target = _layers.where((l) => l.id == draggedPayload).firstOrNull;
    if (target == null) return;
    setState(() => _setSingleLayerSelection(target.id));
    _deleteSelectedLayers();
  }

  /// Photoshop Shift-Constraint Helper: snaps [rawPt] relative to [anchor] to exact 0° / 45° / 90° / 135° / 180° increments!
  Offset _snapPointTo45Deg(Offset anchor, Offset rawPt) {
    final delta = rawPt - anchor;
    final dist = delta.distance;
    if (dist < 0.5) return rawPt;
    final angle = math.atan2(delta.dy, delta.dx);
    const step = math.pi / 4.0; // 45 degrees
    final snappedAngle = (angle / step).round() * step;
    return Offset(
      anchor.dx + math.cos(snappedAngle) * dist,
      anchor.dy + math.sin(snappedAngle) * dist,
    );
  }

  /// Shifts all stroke points & paths of a layer's mask by (dx, dy) in document coordinates
  void _shiftLayerMaskStrokes(PsLayer layer, double dx, double dy,
      {bool shiftBaseMaskOffset = false}) {
    if (!layer.hasMask || (dx.abs() < 0.001 && dy.abs() < 0.001)) return;
    for (final st in layer.maskStrokes) {
      for (int i = 0; i < st.points.length; i++) {
        st.points[i] = Offset(st.points[i].dx + dx, st.points[i].dy + dy);
      }
      if (st.customPath != null) {
        st.customPath = st.customPath!.shift(Offset(dx, dy));
      }
      st.invalidateDabs();
    }
    if (shiftBaseMaskOffset && layer.baseMaskImage != null) {
      layer.baseMaskOffsetX += dx;
      layer.baseMaskOffsetY += dy;
    }
    layer.invalidateMaskCache();
  }

  /// Shifts all strokes & compound filled paths of a Paint / Selection Fill layer by (dx, dy)
  void _shiftLayerPaintStrokes(PsLayer layer, double dx, double dy) {
    if (layer.type != 'paint' || (dx.abs() < 0.001 && dy.abs() < 0.001)) return;
    layer.invalidatePaintCache();
    for (final st in layer.paintStrokes) {
      for (int i = 0; i < st.points.length; i++) {
        st.points[i] = Offset(st.points[i].dx + dx, st.points[i].dy + dy);
      }
      if (st.customPath != null) {
        st.customPath = st.customPath!.shift(Offset(dx, dy));
      }
      st.invalidateDabs();
    }
  }

  /// Recomputes tight document bounding box for a Paint / Selection Fill layer so Move & Transform hug it!
  void _recomputePaintLayerTightBounds(PsLayer layer) {
    if (layer.type != 'paint' || layer.paintStrokes.isEmpty) return;
    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final st in layer.paintStrokes) {
      if (st.isEraser) continue;
      if (st.customPath != null) {
        final b = st.customPath!.getBounds();
        if (!b.isEmpty) {
          minX = math.min(minX, b.left);
          minY = math.min(minY, b.top);
          maxX = math.max(maxX, b.right);
          maxY = math.max(maxY, b.bottom);
        }
      } else if (st.points.isNotEmpty) {
        final pad = st.isFilledShape ? 0.0 : (st.size * 0.5);
        for (final pt in st.points) {
          minX = math.min(minX, pt.dx - pad);
          minY = math.min(minY, pt.dy - pad);
          maxX = math.max(maxX, pt.dx + pad);
          maxY = math.max(maxY, pt.dy + pad);
        }
      }
    }
    if (minX.isFinite && maxX > minX && maxY > minY) {
      layer.x = (minX + maxX) * 0.5;
      layer.y = (minY + maxY) * 0.5;
      layer.width = math.max(24.0, maxX - minX);
      layer.height = math.max(24.0, maxY - minY);
    }
  }

  /// Deletes 1 selected layer, a Shift-selected range, OR all selected layers in one Undo step!
  void _deleteSelectedLayers() {
    final targetIds = <String>{..._selectedLayerIds};
    if (targetIds.isEmpty && _selectedLayerId != null) {
      targetIds.add(_selectedLayerId!);
    }
    if (targetIds.isEmpty) return;

    final toDelete = _layers.where((l) => targetIds.contains(l.id)).toList();
    if (toDelete.isEmpty) return;

    final delCount = toDelete.length;
    _pushUndo(delCount == 1 ? 'Delete ${toDelete.first.name}' : 'Delete $delCount Layers');

    setState(() {
      // If any deleted item is a group folder, release remaining children to top-level
      final deletedGroupIds =
          toDelete.where((l) => l.type == 'group').map((l) => l.id).toSet();
      if (deletedGroupIds.isNotEmpty) {
        for (final l in _layers) {
          if (l.groupId != null && deletedGroupIds.contains(l.groupId)) {
            l.groupId = null;
          }
        }
      }
      _layers.removeWhere((l) => targetIds.contains(l.id));
      _sanitizeClippingMasks();
      _selectedLayerIds.clear();
      if (_layers.isNotEmpty) {
        _selectedLayerId = _layers.last.id;
        _selectedLayerIds.add(_layers.last.id);
        _layerSelectionAnchorId = _layers.last.id;
      } else {
        _selectedLayerId = null;
        _layerSelectionAnchorId = null;
      }
      _editingMask = false;
      _inlineEditingTextLayerId = null;
      _statusText = delCount == 1
          ? 'Deleted "${toDelete.first.name}" (Ctrl+Z Undo)'
          : 'Deleted $delCount layers (Ctrl+Z Undo)';
    });
    _scheduleCanvasTick();
  }

  /// Creates a classic Photoshop Single Empty Transparent Layer (`Layer 1`, `Layer 2`...)
  void _addNewEmptyLayer({String? targetGroupId}) {
    _pushUndo('New Empty Layer');
    final nextNum = _layers.where((l) => l.type == 'paint').length + 1;
    final parentGrp = targetGroupId ??
        (_selectedLayer?.type == 'group'
            ? _selectedLayer!.id
            : _selectedLayer?.groupId);
    final layer = PsLayer(
      id: 'layer_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Layer $nextNum',
      type: 'paint',
      groupId: parentGrp,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      if (parentGrp != null) {
        final gIdx = _layers.indexWhere((e) => e.id == parentGrp);
        if (gIdx != -1) {
          _layers.insert(gIdx, layer);
        } else {
          _layers.add(layer);
        }
      } else {
        _layers.add(layer);
      }
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Empty Layer "${layer.name}" — ready to paint, mask, or fill!';
    });
  }

  /// Creates a Photoshop Layer Group Folder (and optionally wraps the selected layer inside it!)
  void _addLayerGroup({bool wrapSelected = false}) {
    _pushUndo('New Layer Group');
    final grpNum = _layers.where((l) => l.type == 'group').length + 1;
    final grp = PsLayer(
      id: 'grp_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Group $grpNum',
      type: 'group',
      groupExpanded: true,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      final targetIds = <String>{..._selectedLayerIds};
      if (targetIds.isEmpty && _selectedLayerId != null) {
        targetIds.add(_selectedLayerId!);
      }
      final targets = _layers
          .where((l) => targetIds.contains(l.id) && l.type != 'group')
          .toList();
      if (wrapSelected && targets.isNotEmpty) {
        int topIdx = 0;
        for (final t in targets) {
          t.groupId = grp.id;
          final i = _layers.indexOf(t);
          if (i > topIdx) topIdx = i;
        }
        _layers.insert((topIdx + 1).clamp(0, _layers.length), grp);
        _setSingleLayerSelection(grp.id);
        _statusText = targets.length == 1
            ? 'Grouped "${targets.first.name}" inside "${grp.name}"!'
            : 'Grouped ${targets.length} layers inside "${grp.name}"!';
      } else {
        _layers.add(grp);
        _setSingleLayerSelection(grp.id);
        _statusText =
            'Created "${grp.name}" — Shift+Select layers & click Group to organize!';
      }
    });
  }

  /// Toggles moving [layer] into an existing Group or back out to Top Level
  void _toggleLayerGroupMembership(PsLayer layer) {
    if (layer.type == 'group') return;
    final groups = _layers.where((l) => l.type == 'group').toList();
    if (layer.groupId != null) {
      _pushUndo('Ungroup Layer');
      setState(() {
        layer.groupId = null;
        _statusText = 'Moved "${layer.name}" out of group.';
      });
      return;
    }
    if (groups.isEmpty) {
      _addLayerGroup(wrapSelected: false);
      final created = _layers.lastWhere((l) => l.type == 'group');
      setState(() {
        layer.groupId = created.id;
        _statusText = 'Moved "${layer.name}" into "${created.name}".';
      });
      return;
    }
    _pushUndo('Add to Group');
    final targetGrp = groups.last;
    setState(() {
      layer.groupId = targetGrp.id;
      targetGrp.groupExpanded = true;
      _statusText = 'Moved "${layer.name}" into "${targetGrp.name}".';
    });
  }

  void _addEmptyPaintLayer() => _addNewEmptyLayer();

  void _addShapeLayer({String? kind}) {
    _pushUndo();
    final k = kind ?? _newShapeKind;
    final sz = math.min(_docWidth, _docHeight) * 0.34;
    final layer = PsLayer(
      id: 'shp_${DateTime.now().microsecondsSinceEpoch}',
      name: '${k[0].toUpperCase()}${k.substring(1)} Shape',
      type: 'shape',
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: k == 'line' || k == 'arrow' ? sz * 1.4 : sz,
      height: k == 'line' || k == 'arrow' ? sz * 0.25 : sz,
      shapeKind: k,
      fillColor: _activeColor,
      hasFill: _newShapeHasFill,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      cornerRadius: _newShapeCornerRadius,
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _activeTool = PsTool.move;
      _statusText = 'Added ${layer.name}';
    });
  }

  /// Selects a tool and immediately opens & scrolls its Properties panel to the top!
  void _selectTool(PsTool tool, {bool hideFlyout = true}) {
    setState(() {
      if (_transformSessionActive &&
          tool != PsTool.move &&
          tool != PsTool.text &&
          tool != PsTool.verticalText) {
        _finalizeTransformSessionFieldsSilent(hideHandles: false);
      }
      _activeTool = tool;
      if (tool == PsTool.pen || tool == PsTool.curvature) {
        _lastPenSubTool = tool;
      }
      if (tool == PsTool.pathSelect || tool == PsTool.directSelect) {
        _lastPathSelSubTool = tool;
      }
      if (tool == PsTool.text || tool == PsTool.verticalText) {
        _lastTextSubTool = tool;
      }
      if (_isHealingGroupTool(tool)) {
        _lastHealingSubTool = tool;
      }
      if (hideFlyout) {
        _showMarqueeFlyout = false;
        _showPenFlyout = false;
        _showPathSelFlyout = false;
        _showTextFlyout = false;
        _showShapeFlyout = false;
        _showHealingFlyout = false;
      }
      if (tool != PsTool.text && tool != PsTool.verticalText) {
        _inlineEditingTextLayerId = null;
      }
      _rightPanelTab = 0;
      _showPropsPanel = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rightPropsScrollCtrl.hasClients) {
        _rightPropsScrollCtrl.jumpTo(0);
      }
    });
  }

  /// Dynamically loads ANY `.ttf` / `.otf` file (App Pack, Urdu Nastaleeq, or Windows System Font)
  Future<String?> _loadFontFamilyFromFile(String fontPath) async {
    if (!File(fontPath).existsSync()) return null;
    if (_fontPathFamilyCache.containsKey(fontPath)) {
      return _fontPathFamilyCache[fontPath];
    }
    // Try StudioFontManager first (shares cache with Video Editor)
    try {
      final studioFam = await StudioFontManager.loadFontFamily(fontPath);
      if (studioFam != null && studioFam.isNotEmpty) {
        _fontPathFamilyCache[fontPath] = studioFam;
        return studioFam;
      }
    } catch (_) {}

    // Direct Flutter FontLoader fallback for ANY Windows / User font file
    try {
      final bytes = await File(fontPath).readAsBytes();
      final familyName =
          'ps_font_${fontPath.toLowerCase().hashCode.abs()}';
      final loader = FontLoader(familyName)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      _fontPathFamilyCache[fontPath] = familyName;
      return familyName;
    } catch (e) {
      _setStatus('Could not load font ${p.basename(fontPath)}: $e');
      return null;
    }
  }

  /// Scans ALL installed Windows System Fonts + User Installed Fonts + App Pro Fonts!
  List<({String name, String path, bool isUrdu})> _getAvailableSystemAndAppFonts() {
    if (_scannedSystemFonts != null) return _scannedSystemFonts!;
    final seenPaths = <String>{};
    final list = <({String name, String path, bool isUrdu})>[];

    bool looksUrdu(String nameLower) {
      return nameLower.contains('urdu') ||
          nameLower.contains('nastaliq') ||
          nameLower.contains('nastaleeq') ||
          nameLower.contains('jameel') ||
          nameLower.contains('noori') ||
          nameLower.contains('mehr') ||
          nameLower.contains('alvi') ||
          nameLower.contains('gulzar') ||
          nameLower.contains('amiri') ||
          nameLower.contains('cairo') ||
          nameLower.contains('tajawal') ||
          nameLower.contains('arabic') ||
          nameLower.contains('kufi') ||
          nameLower.contains('scheherazade') ||
          nameLower.contains('lateef') ||
          nameLower.contains('tahoma');
    }

    String cleanFontDisplayName(String filePath) {
      final base = p.basenameWithoutExtension(filePath);
      final spaced = base
          .replaceAll('_', ' ')
          .replaceAll('-', ' ')
          .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'), (m) => '${m.group(1)} ${m.group(2)}')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return spaced.isEmpty ? base : spaced;
    }

    // 1. Add App StudioFontManager fonts first (Pro Pack + Urdu Nastaleeq + Viral Fonts)
    try {
      for (final f in StudioFontManager.allFonts) {
        final lp = f.localPath;
        if (lp != null && File(lp).existsSync()) {
          final norm = lp.toLowerCase();
          if (seenPaths.add(norm)) {
            list.add((
              name: f.name,
              path: lp,
              isUrdu: looksUrdu(f.name.toLowerCase()),
            ));
          }
        }
      }
    } catch (_) {}

    // 2. Scan Windows System Fonts + User AppData Fonts (captures Jameel Noori Nastaleeq, etc.!)
    final fontDirs = <String>[
      r'C:\Windows\Fonts',
      if (Platform.environment['LOCALAPPDATA'] != null)
        p.join(
          Platform.environment['LOCALAPPDATA']!,
          'Microsoft',
          'Windows',
          'Fonts',
        ),
      if (Platform.environment['LOCALAPPDATA'] != null)
        p.join(Platform.environment['LOCALAPPDATA']!, 'FFmpegStudioPro', 'fonts'),
    ];

    for (final dirPath in fontDirs) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      try {
        for (final ent in dir.listSync(followLinks: false)) {
          if (ent is! File) continue;
          final ext = p.extension(ent.path).toLowerCase();
          if (ext != '.ttf' && ext != '.otf') continue;
          final norm = ent.path.toLowerCase();
          if (!seenPaths.add(norm)) continue;
          final disp = cleanFontDisplayName(ent.path);
          list.add((
            name: disp,
            path: ent.path,
            isUrdu: looksUrdu(disp.toLowerCase()),
          ));
        }
      } catch (_) {}
    }

    list.sort((a, b) {
      if (a.isUrdu != b.isUrdu) return a.isUrdu ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _scannedSystemFonts = list;
    return list;
  }

  /// Applies a picked font (name + file path) to the selected Text Layer AND saves as active default!
  Future<void> _applyFontToActiveText({
    required String displayName,
    required String fontPath,
    PsLayer? targetLayer,
  }) async {
    final fam = await _loadFontFamilyFromFile(fontPath);
    if (fam == null || !mounted) return;
    final sel = targetLayer ??
        (_selectedLayer?.type == 'text' ? _selectedLayer : null);
    if (sel != null) _pushUndo();
    setState(() {
      _defaultFontFamily = fam;
      _defaultFontDisplayName = displayName;
      _defaultFontPath = fontPath;
      if (sel != null && sel.type == 'text') {
        sel.fontFamily = fam;
        sel.fontDisplayName = displayName;
        sel.fontPath = fontPath;
      }
      _statusText = 'Font applied: $displayName';
    });
  }

  /// Opens the Video Editor's built-in Studio Pro Font Picker (48+ Pro Fonts + Urdu Nastaleeq + Viral Fonts)
  Future<void> _openAppStudioFontPicker() async {
    final sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    final curName = sel?.fontDisplayName ?? _defaultFontDisplayName;
    final curPath = sel?.fontPath ?? _defaultFontPath;
    final isRtl = sel?.isRtl ?? _defaultTextRtl;

    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: curName,
      currentFontPath: curPath,
      initialCategory: isRtl ? 'urdu' : 'all',
      onPickCustomTtf: _pickCustomFontFile,
    );
    if (picked == null || picked.localPath == null || !mounted) return;
    await _applyFontToActiveText(
      displayName: picked.name,
      fontPath: picked.localPath!,
      targetLayer: sel,
    );
  }

  /// Opens a Searchable Browser of ALL Windows Laptop Fonts + Urdu Nastaleeq + App Fonts!
  Future<void> _openSystemFontsDialog() async {
    final allFonts = _getAvailableSystemAndAppFonts();
    final sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    final currentPath = (sel?.fontPath ?? _defaultFontPath ?? '').toLowerCase();
    final searchCtrl = TextEditingController();
    String query = '';
    bool onlyUrdu = false;

    final chosen = await showDialog<({String name, String path})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          final q = query.trim().toLowerCase();
          final filtered = allFonts.where((f) {
            if (onlyUrdu && !f.isUrdu) return false;
            if (q.isEmpty) return true;
            return f.name.toLowerCase().contains(q) ||
                p.basename(f.path).toLowerCase().contains(q);
          }).toList();

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.font_download_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'All System & App Fonts (${allFonts.length})',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx, null);
                    _pickCustomFontFile();
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 14),
                  label: const Text('+ .TTF/.OTF', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              height: 410,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          autofocus: true,
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.white),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText:
                                'Search font (e.g. Nastaliq, Jameel, Urdu, Impact, Arial, Bold)...',
                            prefixIcon: Icon(Icons.search_rounded, size: 16),
                          ),
                          onChanged: (v) => setDlg(() => query = v),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Urdu / Arabic',
                            style: TextStyle(fontSize: 10)),
                        selected: onlyUrdu,
                        selectedColor: _proAccent,
                        onSelected: (v) => setDlg(() => onlyUrdu = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching fonts found — click + .TTF/.OTF to load any font file.',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.white54),
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final item = filtered[idx];
                              final isCur =
                                  item.path.toLowerCase() == currentPath;
                              return InkWell(
                                onTap: () => Navigator.pop(
                                  ctx,
                                  (name: item.name, path: item.path),
                                ),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: isCur
                                        ? const Color(0xFF06B6D4).withAlpha(38)
                                        : th.bgInput,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isCur
                                          ? const Color(0xFF22D3EE)
                                          : th.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white,
                                              ),
                                            ),
                                            Text(
                                              p.basename(item.path),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9.2,
                                                fontFamily: 'Consolas',
                                                color: Colors.white38,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (item.isUrdu)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF10B981)
                                                .withAlpha(36),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'URDU / RTL',
                                            style: TextStyle(
                                              fontSize: 8.8,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF4ADE80),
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
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (chosen != null && mounted) {
      await _applyFontToActiveText(
        displayName: chosen.name,
        fontPath: chosen.path,
        targetLayer: sel,
      );
    }
  }

  /// Picks any custom `.ttf` / `.otf` font from PC
  Future<void> _pickCustomFontFile() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Load Custom Font (.ttf / .otf)',
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf'],
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    final name = p.basenameWithoutExtension(pth).replaceAll('_', ' ');
    await _applyFontToActiveText(displayName: name, fontPath: pth);
  }

  /// Applies ANY of the 160+ Editable Text Style Presets & auto-opens its live editable properties!
  Future<void> _applyTextStylePreset(PsTextStylePreset preset) async {
    PsLayer? sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    if (sel == null) {
      _addTextLayerAt(
        Offset(_docWidth / 2.0, _docHeight / 2.0),
        initialText: preset.sampleText,
      );
      sel = _selectedLayer;
    }
    if (sel == null) return;
    _pushUndo('Text Style: ${preset.name}');

    // Auto-match best installed System / App font for this preset
    String? preferredFontPath;
    String? preferredFontName;
    final allFonts = _getAvailableSystemAndAppFonts();
    for (final kw in preset.fontHints) {
      final hit = allFonts
          .where((f) => f.name.toLowerCase().contains(kw.toLowerCase()))
          .firstOrNull;
      if (hit != null) {
        preferredFontPath = hit.path;
        preferredFontName = hit.name;
        break;
      }
    }

    setState(() {
      sel!.appliedTextStyleId = preset.id;
      sel.isRtl = preset.isRtl || RegExp(r'[\u0600-\u06FF]').hasMatch(sel.text);
      sel.textCase = preset.textCase;
      sel.fontSize = preset.fontSize;
      sel.fontWeightVal = preset.fontWeightVal;
      sel.isBold = preset.fontWeightVal >= 600;
      sel.isItalic = preset.isItalic;
      sel.isUnderline = preset.isUnderline;
      sel.lineHeight = preset.lineHeight;
      sel.letterSpacing = preset.letterSpacing;

      sel.textColor = preset.textColor;
      sel.textHasGradient = preset.hasGradient;
      sel.textGradColor1 = preset.gradColor1;
      sel.textGradColor2 = preset.gradColor2;
      sel.textGradAngleDeg = preset.gradAngleDeg;

      sel.strokeColor = preset.strokeColor;
      sel.strokeWidth = preset.strokeWidth;

      sel.textGlowEnabled = preset.glowEnabled;
      sel.textGlowColor = preset.glowColor;
      sel.textGlowBlur = preset.glowBlur;
      sel.textGlowOpacity = preset.glowOpacity;
      sel.textGlowPasses = preset.glowPasses;

      sel.dropShadowEnabled = preset.dropShadowEnabled;
      sel.dropShadowColor = preset.dropShadowColor;
      sel.dropShadowBlur = preset.dropShadowBlur;
      sel.dropShadowOffsetX = preset.dropShadowOffsetX;
      sel.dropShadowOffsetY = preset.dropShadowOffsetY;
      sel.dropShadowOpacity = preset.dropShadowOpacity;

      sel.textHasBg = preset.textHasBg;
      sel.textBgColor = preset.textBgColor;
      sel.textBgOpacity = preset.textBgOpacity;
      sel.textBgRadius = preset.textBgRadius;

      _showStyleLiveEditor = true;
      _statusText =
          'Applied "${preset.name}" — Edit Glow, Shadow, Stroke, Font & Colors live below!';
    });

    if (preferredFontPath != null && preferredFontName != null) {
      await _applyFontToActiveText(
        displayName: preferredFontName,
        fontPath: preferredFontPath,
        targetLayer: sel,
      );
    }

    _recordActionStep(
      'apply_text_style',
      'Text Style: ${preset.name}',
      {'styleId': preset.id},
    );
    _scheduleCanvasTick();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rightPropsScrollCtrl.hasClients) {
        _rightPropsScrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// 1-Click Thumbnail Typography Presets (YouTube Bold, Urdu Nastaleeq, Outlined Pop)
  Future<void> _applyThumbnailTextPreset(String presetId) async {
    PsLayer? sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    if (sel == null) {
      _addTextLayerAt(
        Offset(_docWidth / 2.0, _docHeight / 2.0),
        initialText: presetId == 'urdu' ? 'خوبصورت اردو تھمب نیل' : 'VIRAL THUMBNAIL',
      );
      sel = _selectedLayer;
    }
    if (sel == null) return;
    _pushUndo();

    String? preferredFontPath;
    String? preferredFontName;
    if (presetId == 'urdu') {
      final all = _getAvailableSystemAndAppFonts();
      for (final kw in ['jameel', 'nastaliq', 'nastaleeq', 'gulzar', 'amiri']) {
        final hit = all.where((f) => f.name.toLowerCase().contains(kw)).firstOrNull;
        if (hit != null) {
          preferredFontPath = hit.path;
          preferredFontName = hit.name;
          break;
        }
      }
      setState(() {
        sel!.isRtl = true;
        sel.textCase = 'normal';
        sel.fontSize = 96;
        sel.lineHeight = 1.65;
        sel.letterSpacing = 0.0;
        sel.fontWeightVal = 700;
        sel.isBold = true;
        sel.textColor = Colors.white;
        sel.strokeColor = Colors.black;
        sel.strokeWidth = 5.0;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 16;
        sel.dropShadowOpacity = 0.80;
        sel.textHasBg = true;
        sel.textBgColor = const Color(0xFF0B1120);
        sel.textBgOpacity = 0.72;
      });
    } else if (presetId == 'youtube') {
      final all = _getAvailableSystemAndAppFonts();
      for (final kw in ['montserrat black', 'anton', 'impact', 'poppins extrabold', 'arial black']) {
        final hit = all.where((f) => f.name.toLowerCase().contains(kw)).firstOrNull;
        if (hit != null) {
          preferredFontPath = hit.path;
          preferredFontName = hit.name;
          break;
        }
      }
      setState(() {
        sel!.isRtl = false;
        sel.textCase = 'upper';
        sel.fontSize = 118;
        sel.lineHeight = 1.05;
        sel.letterSpacing = 2.0;
        sel.fontWeightVal = 900;
        sel.isBold = true;
        sel.textColor = const Color(0xFFFACC15);
        sel.strokeColor = Colors.black;
        sel.strokeWidth = 7.0;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 22;
        sel.dropShadowOffsetY = 10;
        sel.dropShadowOpacity = 0.85;
        sel.textHasBg = false;
      });
    } else {
      setState(() {
        sel!.textCase = 'upper';
        sel.fontSize = 104;
        sel.lineHeight = 1.12;
        sel.letterSpacing = 1.5;
        sel.fontWeightVal = 800;
        sel.isBold = true;
        sel.textColor = Colors.white;
        sel.strokeColor = const Color(0xFF06B6D4);
        sel.strokeWidth = 4.0;
        sel.textGlowEnabled = true;
        sel.textGlowColor = const Color(0xFF22D3EE);
        sel.textGlowBlur = 32.0;
        sel.textGlowOpacity = 0.92;
        sel.textGlowPasses = 3;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 16;
        sel.dropShadowOpacity = 0.75;
        sel.textHasBg = false;
      });
    }

    if (preferredFontPath != null && preferredFontName != null) {
      await _applyFontToActiveText(
        displayName: preferredFontName,
        fontPath: preferredFontPath,
        targetLayer: sel,
      );
    }
  }

  /// Opens the Direct On-Canvas Inline Text Editor right over [layer] (Photoshop Style!)
  void _openInlineCanvasTextEditor(PsLayer layer, {bool selectAll = false}) {
    if (layer.type != 'text' || layer.locked) return;
    _textEditCtrl.value = TextEditingValue(
      text: layer.text,
      selection: selectAll
          ? TextSelection(baseOffset: 0, extentOffset: layer.text.length)
          : TextSelection.collapsed(offset: layer.text.length),
    );
    setState(() {
      _setSingleLayerSelection(layer.id);
      _inlineEditingTextLayerId = layer.id;
      _editingMask = false;
      _showTextFlyout = false;
      _showPenFlyout = false;
      _statusText =
          'Editing Text on Canvas — drag across text to select, type to edit, or press Esc / ✓ Done';
    });
    _scheduleCanvasTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineCanvasTextFocusNode.requestFocus();
    });
  }

  /// Commits & closes the Direct On-Canvas Inline Text Editor
  void _commitInlineCanvasTextEditor({bool restoreCanvasFocus = true}) {
    if (_inlineEditingTextLayerId == null) return;
    setState(() {
      _inlineEditingTextLayerId = null;
      _statusText = 'Text updated.';
    });
    _scheduleCanvasTick();
    if (restoreCanvasFocus) {
      _studioFocusNode.requestFocus();
    }
  }

  void _addTextLayerAt(
    Offset docPos, {
    String? initialText,
    bool? forceVertical,
    bool openInlineOnCanvas = true,
  }) {
    _pushUndo('Add Text Layer');
    final txt = initialText ?? 'NEW TEXT';
    final isRtl = _defaultTextRtl || RegExp(r'[\u0600-\u06FF]').hasMatch(txt);
    final vert = forceVertical ?? (_activeTool == PsTool.verticalText);
    final padX = math.min(60.0, _docWidth * 0.5);
    final padY = math.min(60.0, _docHeight * 0.5);
    final minTxtW = math.min(240.0, _docWidth.toDouble());
    final layer = PsLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      name: txt.length > 20 ? '${txt.substring(0, 19)}…' : txt,
      type: 'text',
      x: docPos.dx
          .clamp(padX, math.max<double>(padX, _docWidth - padX))
          .toDouble(),
      y: docPos.dy
          .clamp(padY, math.max<double>(padY, _docHeight - padY))
          .toDouble(),
      width: (_docWidth * 0.65).clamp(minTxtW, _docWidth.toDouble()).toDouble(),
      height: 160.0,
      text: txt,
      fontSize: _defaultFontSize.clamp(8.0, 4000.0),
      fontFamily: _defaultFontFamily,
      fontDisplayName: _defaultFontDisplayName,
      fontPath: _defaultFontPath,
      fontWeightVal: _defaultFontWeightVal,
      isBold: _defaultFontWeightVal >= 600,
      isItalic: _defaultTextItalic,
      isUnderline: _defaultTextUnderline,
      isStrikethrough: _defaultTextStrikethrough,
      isOverline: _defaultTextOverline,
      textCase: _defaultTextCase,
      lineHeight: _defaultLineHeight,
      letterSpacing: _defaultLetterSpacing,
      wordSpacing: _defaultWordSpacing,
      textAlign: _defaultTextAlign,
      isRtl: isRtl,
      isVertical: vert,
      textColor: _activeColor,
      strokeColor: _secondaryColor,
      strokeWidth: 0.0,
      dropShadowEnabled: false,
    );
    _textEditCtrl.value = TextEditingValue(
      text: txt,
      selection: TextSelection(baseOffset: 0, extentOffset: txt.length),
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _rightPanelTab = 0;
      if (openInlineOnCanvas) {
        _inlineEditingTextLayerId = layer.id;
        _statusText =
            'Type directly on canvas (drag text to select • Backspace to remove • Esc when done)';
      } else {
        _statusText = 'Added Text Layer "${layer.name}"';
      }
    });
    _scheduleCanvasTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (_rightPropsScrollCtrl.hasClients) _rightPropsScrollCtrl.jumpTo(0);
        if (openInlineOnCanvas) {
          _inlineCanvasTextFocusNode.requestFocus();
        } else {
          _textEditFocusNode.requestFocus();
        }
      }
    });
  }

  void _addGradientLayer({
    Offset? startFrac,
    Offset? endFrac,
    String? styleOverride,
    Color? c1,
    Color? c2,
    Color? cMid,
    bool? hasMid,
  }) {
    _pushUndo('Add Gradient Layer');
    final st = styleOverride ?? _newGradStyle;
    final layer = PsLayer(
      id: 'grad_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Gradient Fill ${_layers.where((l) => l.type == 'gradient').length + 1}',
      type: 'gradient',
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
      opacity: 1.0,
      gradColor1: c1 ?? (_newGradColors.isNotEmpty ? _newGradColors.first : _activeColor),
      gradColor2: c2 ?? (_newGradColors.length >= 2 ? _newGradColors.last : _secondaryColor),
      gradHasMidColor: hasMid ?? _newGradHasMid,
      gradMidColor: cMid ?? _newGradMidColor,
      gradColors: (c1 != null && c2 != null)
          ? (cMid != null ? [c1, cMid, c2] : [c1, c2])
          : List<Color>.from(_newGradColors),
      gradStops: (c1 != null && c2 != null)
          ? (cMid != null ? [0.0, 0.5, 1.0] : [0.0, 1.0])
          : List<double>.from(_newGradStops),
      gradStyle: st,
      gradReverse: _newGradReverse,
      gradIsRadial: st == 'radial',
      gradStartFrac: startFrac ?? const Offset(0.0, 0.0),
      gradEndFrac: endFrac ?? const Offset(1.0, 1.0),
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Gradient Layer';
    });
  }

  void _addWatermarkStampLayer({bool isLogo = false}) async {
    if (isLogo) {
      final res = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select Watermark Logo (PNG)',
        type: FileType.image,
      );
      final pth = res?.files.single.path;
      if (pth == null || !File(pth).existsSync()) return;
      final img = await _decodeFileToUiImage(pth);
      if (img == null || !mounted) return;
      _pushUndo();
      final targetW = (_docWidth * 0.16).clamp(80.0, 420.0);
      final targetH = targetW * (img.height / math.max(1, img.width));
      final layer = PsLayer(
        id: 'wm_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Watermark Logo',
        type: 'image',
        x: _docWidth - targetW / 2 - 48,
        y: _docHeight - targetH / 2 - 48,
        width: targetW,
        height: targetH,
        opacity: 0.78,
        imagePath: pth,
        originalImagePath: pth,
        decodedImage: img,
      );
      setState(() {
        _layers.add(layer);
        _setSingleLayerSelection(layer.id);
        _editingMask = false;
        _statusText = 'Added Logo Watermark Stamp (drag to reposition!)';
      });
    } else {
      final txt = _wmStampCtrl.text.trim().isEmpty
          ? '© My Brand'
          : _wmStampCtrl.text.trim();
      _pushUndo();
      final layer = PsLayer(
        id: 'wmt_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Watermark: $txt',
        type: 'text',
        x: _docWidth * 0.82,
        y: _docHeight * 0.92,
        width: _docWidth * 0.34,
        height: 80,
        opacity: 0.72,
        text: txt,
        fontSize: (math.min(_docWidth, _docHeight) * 0.036).clamp(18.0, 56.0),
        isBold: true,
        textColor: Colors.white,
        strokeColor: Colors.black,
        strokeWidth: 2.0,
        dropShadowEnabled: true,
      );
      _textEditCtrl.text = txt;
      setState(() {
        _layers.add(layer);
        _setSingleLayerSelection(layer.id);
        _editingMask = false;
        _statusText = 'Added Text Watermark Stamp!';
      });
      _recordActionStep('add_watermark', 'Add Text Watermark', {'isLogo': false});
    }
  }

  // ===========================================================================
  // 1-CLICK AI BACKGROUND REMOVAL + PHOTOSHOP LAYER MASK ACTIONS
  // ===========================================================================
  PsLayer? get _targetImageLayer {
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'image' && sel.imagePath != null) {
      return sel;
    }
    for (final l in _layers.reversed) {
      if (l.type == 'image' && l.imagePath != null) return l;
    }
    return null;
  }

  Future<void> _handleRemoveBackgroundOnSelected() async {
    final layer = _targetImageLayer;
    if (_isBusy || layer == null || layer.imagePath == null) {
      _setStatus('Open an image first to run 1-Click AI Background Removal.');
      return;
    }
    setState(() {
      _setSingleLayerSelection(layer.id);
      _isBusy = true;
      _busyProgress = 0.12;
      _statusText = '1-Click AI Background Removal: ${layer.name}...';
    });
    try {
      final sourcePath = (layer.originalImagePath != null &&
              File(layer.originalImagePath!).existsSync())
          ? layer.originalImagePath!
          : layer.imagePath!;
      final origImg = (layer.originalImagePath != null &&
              layer.originalImagePath != layer.imagePath &&
              File(layer.originalImagePath!).existsSync())
          ? await _decodeFileToUiImage(layer.originalImagePath!)
          : layer.decodedImage;

      final outPath = await AiToolsService.removeImageBackground(
        sourcePath,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusText = msg;
              _busyProgress = prog;
            });
          }
        },
      );
      final cutoutImg = await _decodeFileToUiImage(outPath);
      if (cutoutImg == null || !mounted) {
        cutoutImg?.dispose();
        if (origImg != null && !identical(origImg, layer.decodedImage)) {
          origImg.dispose();
        }
        return;
      }
      {
        // Extract true Photoshop B&W Alpha Mask (White = Revealed Subject, Black = Hidden Background!)
        final mw = cutoutImg.width;
        final mh = cutoutImg.height;
        final maskRec = ui.PictureRecorder();
        final mRect = Rect.fromLTWH(0, 0, mw.toDouble(), mh.toDouble());
        Canvas(maskRec, mRect).drawImage(
          cutoutImg,
          Offset.zero,
          Paint()
            ..colorFilter = const ColorFilter.mode(
              Colors.white,
              BlendMode.srcIn,
            ),
        );
        final maskPic = maskRec.endRecording();
        final baseMaskUiImg = await maskPic.toImage(mw, mh);
        maskPic.dispose();

        String? savedMaskPath;
        try {
          final mbd = await baseMaskUiImg.toByteData(format: ui.ImageByteFormat.png);
          if (mbd != null) {
            savedMaskPath = p.join(
              Directory.systemTemp.path,
              'ps_bgmask_${DateTime.now().microsecondsSinceEpoch}.png',
            );
            await File(savedMaskPath)
                .writeAsBytes(mbd.buffer.asUint8List(), flush: true);
          }
        } catch (_) {}

        if (!mounted) {
          baseMaskUiImg.dispose();
          cutoutImg.dispose();
          if (origImg != null && !identical(origImg, layer.decodedImage)) {
            origImg.dispose();
          }
          return;
        }

        _pushUndo('Remove Background (Mask)');
        setState(() {
          if (origImg != null) {
            layer.imagePath = sourcePath;
            layer.decodedImage = origImg;
            cutoutImg.dispose();
          } else {
            layer.imagePath = outPath;
            layer.decodedImage = cutoutImg;
          }
          layer.hasMask = true;
          layer.maskDisabled = false;
          layer.maskInverted = false;
          layer.maskStrokes.clear();
          layer.baseMaskImage = baseMaskUiImg;
          layer.baseMaskPath = savedMaskPath;
          layer.baseMaskOffsetX = 0.0;
          layer.baseMaskOffsetY = 0.0;
          layer.invalidateMaskCache();
          _showCheckerboard = true;
          _statusText =
              'Background Removed as B&W Layer Mask! White=Subject, Black=Hidden BG — Paint White to restore or Black to hide!';
        });
        _bakeLayerMaskCache(layer);
        _recordActionStep('remove_bg', '1-Click Remove Background');
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Remove BG Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _addOrToggleLayerMask({bool inverted = false}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or add a layer first to attach a Photoshop Layer Mask.');
      return;
    }
    _pushUndo(inverted ? 'Add Black Mask' : 'Add Layer Mask');
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      layer.maskInverted = inverted;
      layer.invalidateMaskCache();
      _editingMask = true;
      _activeTool = PsTool.brush;
      _maskBrushReveal = inverted; // If Black Mask (Hide All), default brush to White (Reveal)!
      _statusText = inverted
          ? 'Added Black Mask (Hide All) — Paint with WHITE brush to reveal!'
          : 'Added Layer Mask — Paint with BLACK brush to erase/hide, WHITE to restore!';
    });
  }

  void _clearPenPath() {
    setState(() {
      _penNodes.clear();
      _penPathClosed = false;
      _penEditingShapeLayerId = null;
      _penSelectedNodeIdx = null;
      _penDraggingNodeIdx = null;
      _penDraggingNewHandle = false;
      _penHoverClosesPath = false;
      _penHoverDocPt = null;
    });
  }

  /// Photoshop Ctrl+Enter / Right-Click "Make Selection":
  /// Converts active Pen / Curvature path into a dotted marching-ants selection!
  bool get _hasActiveSelection =>
      _selectionPath != null ||
      (_selectionRect != null &&
          _selectionRect!.width.abs() > 2.0 &&
          _selectionRect!.height.abs() > 2.0) ||
      _lassoPoints.length >= 3;

  /// Photoshop Ctrl+D: Deselects any active Marquee, Lasso, Pen or Magic Wand selection!
  void _deselectAllSelections() {
    if (!_hasActiveSelection && _penNodes.isEmpty && _wandResult == null) return;
    setState(() {
      _selectionPath = null;
      _selectionRect = null;
      _marqueeAnchor = null;
      _selectionInverted = false;
      _lassoPoints.clear();
      _lassoClosed = false;
      _disposeWandResult();
      _penNodes.clear();
      _penPathClosed = false;
      _penEditingShapeLayerId = null;
      _penSelectedNodeIdx = null;
      _penDraggingNodeIdx = null;
      _penHoverClosesPath = false;
      _statusText = 'Deselected (${_sc('select_deselect')})';
    });
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Combines a newly drawn Marquee / Lasso / Pen shape with `_selectionPath`
  /// using Photoshop Boolean modes: New | Add (+) | Subtract (-) | Intersect (∩)!
  void _commitSelectionShapeToPath(Path newShape, {String? modeOverride}) {
    String mode = modeOverride ?? _selectionBoolMode;
    // Live Photoshop modifier overrides: Shift = Add, Alt = Subtract, Shift+Alt = Intersect!
    if (modeOverride == null) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final isAlt = HardwareKeyboard.instance.isAltPressed;
      if (isShift && isAlt) {
        mode = 'intersect';
      } else if (isShift) {
        mode = 'add';
      } else if (isAlt) {
        mode = 'subtract';
      }
    }

    Path? existing = _selectionPath;
    if (existing == null && _lassoPoints.length >= 3) {
      existing = Path()..addPolygon(_lassoPoints, true);
    }

    Path? combined;
    if (mode == 'new' || existing == null) {
      if (mode == 'subtract' || mode == 'intersect') {
        combined = null;
      } else {
        combined = newShape;
      }
    } else if (mode == 'add') {
      combined = Path.combine(PathOperation.union, existing, newShape);
    } else if (mode == 'subtract') {
      combined = Path.combine(PathOperation.difference, existing, newShape);
    } else if (mode == 'intersect') {
      combined = Path.combine(PathOperation.intersect, existing, newShape);
    } else {
      combined = newShape;
    }

    final bounds = combined?.getBounds();
    final isEmpty =
        combined == null || bounds == null || bounds.width < 2.0 || bounds.height < 2.0;

    setState(() {
      _lassoPoints.clear();
      _lassoClosed = false;
      if (isEmpty) {
        _selectionPath = null;
        _selectionRect = null;
        _selectionInverted = false;
        _statusText = 'Selection cleared.';
      } else {
        _selectionPath = combined;
        _selectionRect = bounds;
        if (mode == 'new') _selectionInverted = false;
        final modeLabel = switch (mode) {
          'add' => 'Added to Selection (+)',
          'subtract' => 'Subtracted from Selection (−)',
          'intersect' => 'Intersected Selection (∩)',
          _ => 'Selection Created',
        };
        _statusText =
            '$modeLabel (${bounds.width.round()}×${bounds.height.round()}px • ${_sc('select_deselect')} to Deselect)';
      }
    });
    _scheduleCanvasTick();
  }

  void _convertPenPathToSelection({bool inverse = false}) {
    if (_penNodes.length < 3) {
      _setStatus('Draw at least 3 Pen / Curvature points first to Make Selection.');
      return;
    }
    final pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    if (pts.length < 3) return;
    final penPath = Path()..addPolygon(pts, true);
    setState(() {
      _lassoPoints.clear();
      _lassoClosed = false;
      _selectionPath = penPath;
      _selectionRect = penPath.getBounds();
      _selectionInverted = inverse;
      _penNodes.clear();
      _penPathClosed = false;
      _penEditingShapeLayerId = null;
      _penSelectedNodeIdx = null;
      _penDraggingNodeIdx = null;
      _penHoverClosesPath = false;
      _statusText = inverse
          ? 'Inverse Selection active (${_sc('select_inverse')} to flip • ${_sc('select_deselect')} to Deselect)'
          : 'Selection active (Dotted Marching Ants • ${_sc('select_deselect')} to Deselect)';
    });
    _scheduleCanvasTick();
  }

  /// Photoshop Ctrl+Shift+I: Inverts the active Marquee, Lasso, or Pen Selection!
  void _invertActiveSelection() {
    if (_penNodes.length >= 3) {
      _convertPenPathToSelection(inverse: true);
      return;
    }
    if (!_hasActiveSelection) {
      _setStatus('Make a Marquee, Lasso, or Pen Selection first to invert.');
      return;
    }
    setState(() {
      _selectionInverted = !_selectionInverted;
      _statusText = _selectionInverted
          ? 'Selection Inverted (Outer area selected • Ctrl+Shift+I to flip back)'
          : 'Selection Normal (Inner area selected)';
    });
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Photoshop Right-Click Canvas Context Menu for Pen Paths & Active Selections!
  Future<void> _showCanvasSelectionContextMenu(Offset globalPos) async {
    final hasPen = _penNodes.length >= 3;
    final hasSel = _selectionRect != null || _lassoPoints.length >= 3;
    if (!hasPen && !hasSel) return;

    final chosen = await showMenu<String>(
      context: context,
      color: _proBgPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: const BorderSide(color: _proBorder),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        const PopupMenuItem<String>(
          value: 'content_aware_fill',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.auto_fix_high_rounded,
                  size: 14, color: Color(0xFF34D399)),
              SizedBox(width: 8),
              Expanded(
                child: Text('Content-Aware Fill (Remove)',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _proText)),
              ),
              Text('Shift+F5',
                  style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: Color(0xFF34D399))),
            ],
          ),
        ),
        if (hasPen)
          const PopupMenuItem<String>(
            value: 'make_selection',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.select_all_rounded, size: 14, color: _proAccentLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Make Selection',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                Text('Ctrl+Enter',
                    style: TextStyle(
                        fontSize: 9.2,
                        fontFamily: 'Consolas',
                        color: _proTextDim)),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'inverse_selection',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.flip_to_back_rounded,
                  size: 14, color: _proAccentLight),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _selectionInverted ? 'Invert Selection (Normal)' : 'Inverse Selection',
                  style: const TextStyle(fontSize: 11, color: _proText),
                ),
              ),
              const Text('Ctrl+Shift+I',
                  style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: _proTextDim)),
            ],
          ),
        ),
        const PopupMenuDivider(height: 6),
        const PopupMenuItem<String>(
          value: 'mask_keep',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.masks_outlined, size: 14, color: _proTextMuted),
              SizedBox(width: 8),
              Text('Mask: Keep Inside',
                  style: TextStyle(fontSize: 11, color: _proText)),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'mask_cut',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.content_cut_rounded, size: 14, color: _proTextMuted),
              SizedBox(width: 8),
              Text('Mask: Cut Out',
                  style: TextStyle(fontSize: 11, color: _proText)),
            ],
          ),
        ),
        if (hasPen || _lassoPoints.length >= 3)
          const PopupMenuItem<String>(
            value: 'to_shape',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.category_outlined, size: 14, color: _proTextMuted),
                SizedBox(width: 8),
                Text('Create Vector Shape',
                    style: TextStyle(fontSize: 11, color: _proText)),
              ],
            ),
          ),
        const PopupMenuDivider(height: 6),
        const PopupMenuItem<String>(
          value: 'deselect',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.close_rounded, size: 14, color: _proDanger),
              SizedBox(width: 8),
              Expanded(
                child: Text('Deselect / Clear',
                    style: TextStyle(fontSize: 11, color: _proDanger)),
              ),
              Text('Esc',
                  style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: _proTextDim)),
            ],
          ),
        ),
      ],
    );
    if (!mounted || chosen == null) return;
    switch (chosen) {
      case 'content_aware_fill':
        _handleContentAwareFill();
        break;
      case 'make_selection':
        _convertPenPathToSelection(inverse: false);
        break;
      case 'inverse_selection':
        _invertActiveSelection();
        break;
      case 'mask_keep':
        if (_lassoPoints.length >= 3 && _penNodes.length < 3) {
          _applyLassoAsMask(keepInside: true);
        } else {
          _applyPathOrSelectionAsMask(keepInside: true);
        }
        break;
      case 'mask_cut':
        if (_lassoPoints.length >= 3 && _penNodes.length < 3) {
          _applyLassoAsMask(keepInside: false);
        } else {
          _applyPathOrSelectionAsMask(keepInside: false);
        }
        break;
      case 'to_shape':
        if (_penNodes.length >= 3) {
          _convertPenPathToVectorShape();
        } else {
          _convertLassoToShape();
        }
        break;
      case 'deselect':
        setState(() {
          _clearPenPath();
          _selectionRect = null;
          _selectionInverted = false;
          _lassoPoints.clear();
          _lassoClosed = false;
          _wandResult = null;
          _statusText = 'Deselected.';
        });
        _scheduleCanvasTick();
        break;
    }
  }

  /// Enters live Bezier / Curvature anchor editing on any Vector Shape Layer (via Double-Click or Inspector button!).
  void _enterVectorShapeAnchorEditMode(PsLayer shapeLayer) {
    if (shapeLayer.type != 'shape' || shapeLayer.locked) return;
    _pushUndo('Edit Vector Path "${shapeLayer.name}"');
    if (_loadShapeLayerIntoCurvatureNodes(shapeLayer)) {
      setState(() {
        _setSingleLayerSelection(shapeLayer.id);
        _editingMask = false;
        if (_activeTool != PsTool.directSelect &&
            _activeTool != PsTool.pen &&
            _activeTool != PsTool.curvature) {
          _activeTool = PsTool.curvature;
        }
        _penSelectedNodeIdx = 0;
        _penSelectedNodeIndices
          ..clear()
          ..add(0);
        _statusText =
            'Vector Path Edit "${shapeLayer.name}" (${_penNodes.length} anchors): Drag points/handles or click any edge to bend • Esc when done!';
      });
      _scheduleCanvasTick(invalidateArtwork: false);
    }
  }

  /// Transforms a layer-local delta vector (e.g. Bezier handle) into document space (scale + flip + rotation).
  Offset _layerLocalDeltaToDoc(PsLayer l, Offset localVec) {
    final sx = l.scale * (l.flipH ? -1.0 : 1.0);
    final sy = l.scale * (l.flipV ? -1.0 : 1.0);
    final vx = localVec.dx * sx;
    final vy = localVec.dy * sy;
    if (l.rotationDeg.abs() <= 0.01) return Offset(vx, vy);
    final rad = l.rotationDeg * math.pi / 180.0;
    final c = math.cos(rad);
    final s = math.sin(rad);
    return Offset(vx * c - vy * s, vx * s + vy * c);
  }

  /// Loads an existing Vector Shape Layer into live editable Curvature / Bezier Pen anchor nodes!
  bool _loadShapeLayerIntoCurvatureNodes(PsLayer shapeLayer) {
    if (shapeLayer.type != 'shape' || shapeLayer.locked) return false;
    final nodes = <PsPenNode>[];

    // 1. Lossless Bezier / Curvature Pen Path Restoration!
    if (shapeLayer.vectorPenNodes.length >= 2) {
      for (final vn in shapeLayer.vectorPenNodes) {
        nodes.add(PsPenNode(
          pos: _layerLocalToDoc(shapeLayer, vn.pos),
          handleIn: vn.handleIn == null
              ? null
              : _layerLocalDeltaToDoc(shapeLayer, vn.handleIn!),
          handleOut: vn.handleOut == null
              ? null
              : _layerLocalDeltaToDoc(shapeLayer, vn.handleOut!),
          isSmooth: vn.isSmooth,
        ));
      }
      _penNodes
        ..clear()
        ..addAll(nodes);
      _penPathClosed = shapeLayer.vectorPenClosed;
      _penEditingShapeLayerId = shapeLayer.id;
      return true;
    }

    // 2. Legacy Polygon or Geometric Parametric Shape -> Convert to Crisp Editable Anchors!
    if (shapeLayer.shapeKind == 'polygon' &&
        shapeLayer.customPolygonPts.length >= 3) {
      final raw = shapeLayer.customPolygonPts;
      final int stride = math.max(1, (raw.length / 12).floor());
      for (int i = 0; i < raw.length; i += stride) {
        nodes.add(PsPenNode(
          pos: _layerLocalToDoc(shapeLayer, raw[i]),
          isSmooth: true,
        ));
      }
    } else if (shapeLayer.shapeKind == 'circle') {
      final hw = shapeLayer.width.abs() * 0.5;
      final hh = shapeLayer.height.abs() * 0.5;
      const k = 0.55228475;
      final circleLocal = <({Offset p, Offset hIn, Offset hOut})>[
        (p: Offset(0, -hh), hIn: Offset(-hw * k, 0), hOut: Offset(hw * k, 0)),
        (p: Offset(hw, 0), hIn: Offset(0, -hh * k), hOut: Offset(0, hh * k)),
        (p: Offset(0, hh), hIn: Offset(hw * k, 0), hOut: Offset(-hw * k, 0)),
        (p: Offset(-hw, 0), hIn: Offset(0, hh * k), hOut: Offset(0, -hh * k)),
      ];
      for (final cn in circleLocal) {
        nodes.add(PsPenNode(
          pos: _layerLocalToDoc(shapeLayer, cn.p),
          handleIn: _layerLocalDeltaToDoc(shapeLayer, cn.hIn),
          handleOut: _layerLocalDeltaToDoc(shapeLayer, cn.hOut),
          isSmooth: true,
        ));
      }
    } else {
      final hw = shapeLayer.width.abs() * 0.5;
      final hh = shapeLayer.height.abs() * 0.5;
      for (final c in [
        Offset(-hw, -hh),
        Offset(hw, -hh),
        Offset(hw, hh),
        Offset(-hw, hh),
      ]) {
        nodes.add(PsPenNode(
          pos: _layerLocalToDoc(shapeLayer, c),
          isSmooth: false,
        ));
      }
    }
    if (nodes.length < 3) return false;
    _penNodes
      ..clear()
      ..addAll(nodes);
    _penPathClosed = true;
    _penEditingShapeLayerId = shapeLayer.id;
    return true;
  }

  /// Syncs live Curvature/Pen anchor edits directly back to the bound Shape Layer (preserving exact Bezier handles)!
  void _syncPenNodesToEditingShapeLayer() {
    final targetId = _penEditingShapeLayerId;
    if (targetId == null || _penNodes.length < 2) return;
    final layer = _layers.where((l) => l.id == targetId).firstOrNull;
    if (layer == null || layer.type != 'shape') return;
    final sampled = PsPenPathHelper.sampleSmoothPoints(
      _penNodes,
      closed: _penPathClosed,
    );
    if (sampled.length < 2) return;
    double minX = sampled.first.dx, maxX = minX;
    double minY = sampled.first.dy, maxY = minY;
    for (final pt in sampled) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    layer.shapeKind = 'polygon';
    layer.x = cx;
    layer.y = cy;
    layer.width = math.max(20.0, maxX - minX);
    layer.height = math.max(20.0, maxY - minY);
    layer.scale = 1.0;
    layer.rotationDeg = 0.0;
    layer.flipH = false;
    layer.flipV = false;
    layer.customPolygonPts =
        sampled.map((pt) => Offset(pt.dx - cx, pt.dy - cy)).toList();
    layer.vectorPenClosed = _penPathClosed;
    layer.vectorPenNodes = _penNodes
        .map((n) => PsPenNode(
              pos: Offset(n.pos.dx - cx, n.pos.dy - cy),
              handleIn: n.handleIn,
              handleOut: n.handleOut,
              isSmooth: n.isSmooth,
            ))
        .toList();
  }

  void _applyPathOrSelectionAsMask({required bool keepInside}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or select a layer first.');
      return;
    }
    List<Offset> pts = [];
    Path? compoundPath;
    bool isOval = false;
    if (_penNodes.length >= 3) {
      pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    } else if (_selectionPath != null) {
      compoundPath = Path.from(_selectionPath!);
      final b = compoundPath.getBounds();
      pts = [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft];
    } else if (_selectionRect != null &&
        _selectionRect!.width.abs() > 4 &&
        _selectionRect!.height.abs() > 4) {
      final r = _selectionRect!;
      if (_marqueeIsEllipse) {
        pts = [r.topLeft, r.bottomRight];
        isOval = true;
      } else {
        pts = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
      }
    } else {
      _setStatus('Draw a Pen / Curvature Path (P / Shift+P) or Selection (M) first.');
      return;
    }

    final effKeepInside = _selectionInverted ? !keepInside : keepInside;
    _pushUndo();
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      layer.maskDisabled = false;
      layer.invalidateMaskCache();
      if (effKeepInside) {
        layer.maskInverted = true;
        layer.maskStrokes.clear();
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: true,
          isFilledShape: true,
          isEllipse: isOval,
          customPath: compoundPath,
          feather: _brushFeather,
        ));
      } else {
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: false,
          isFilledShape: true,
          isEllipse: isOval,
          customPath: compoundPath,
          feather: _brushFeather,
        ));
      }
      _penNodes.clear();
      _penPathClosed = false;
      _penSelectedNodeIdx = null;
      _penHoverClosesPath = false;
      _selectionPath = null;
      _selectionRect = null;
      _marqueeAnchor = null;
      _selectionInverted = false;
      _editingMask = true;
      _statusText = effKeepInside
          ? 'Applied Smooth Cutout Mask (Kept Inside) — refine edges with Brush (B)!'
          : 'Masked Out Selected Area (Non-Destructive)!';
    });
  }

  void _convertPenPathToVectorShape() {
    if (_penNodes.length < 3) {
      _setStatus('Place at least 3 Pen / Curvature points on canvas first.');
      return;
    }
    final sampled = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    if (sampled.length < 3) return;
    _pushUndo();
    double minX = sampled.first.dx, maxX = minX;
    double minY = sampled.first.dy, maxY = minY;
    for (final pt in sampled) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    final relPts = sampled.map((pt) => Offset(pt.dx - cx, pt.dy - cy)).toList();
    final localPenNodes = _penNodes
        .map((n) => PsPenNode(
              pos: Offset(n.pos.dx - cx, n.pos.dy - cy),
              handleIn: n.handleIn,
              handleOut: n.handleOut,
              isSmooth: n.isSmooth,
            ))
        .toList();

    final layer = PsLayer(
      id: 'pen_${DateTime.now().microsecondsSinceEpoch}',
      name: _activeTool == PsTool.curvature
          ? 'Curvature Vector Shape'
          : 'Pen Vector Shape',
      type: 'shape',
      x: cx,
      y: cy,
      width: math.max(20.0, maxX - minX),
      height: math.max(20.0, maxY - minY),
      shapeKind: 'polygon',
      fillColor: _activeColor,
      hasFill: _newShapeHasFill,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      customPolygonPts: relPts,
      vectorPenNodes: localPenNodes,
      vectorPenClosed: true,
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _penNodes.clear();
      _penPathClosed = false;
      _penEditingShapeLayerId = null;
      _penSelectedNodeIdx = null;
      _penHoverClosesPath = false;
      _activeTool = PsTool.move;
      _statusText =
          'Created Re-Editable Vector Shape (${localPenNodes.length} Bezier anchors saved — Double-Click shape anytime to re-edit curves)!';
    });
  }

  // ===========================================================================
  // RULERS & GUIDES ACTIONS (Add Guide, Center Crosshair, Snap Helper)
  // ===========================================================================
  Future<void> _showAddNewGuideDialog() async {
    bool isHorizontal = true;
    bool usePercent = true;
    final posCtrl = TextEditingController(text: '50');
    final th = StudioTheme.current;

    final res = await showDialog<({bool horizontal, double docCoord})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: th.borderStrong),
          ),
          title: const Row(
            children: [
              Icon(Icons.straighten_rounded,
                  size: 17, color: Color(0xFF22D3EE)),
              SizedBox(width: 8),
              Text('New Guide', style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Horizontal',
                                style: TextStyle(fontSize: 10.5))),
                        selected: isHorizontal,
                        selectedColor: _proAccent,
                        onSelected: (_) =>
                            setDlg(() => isHorizontal = true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Vertical',
                                style: TextStyle(fontSize: 10.5))),
                        selected: !isHorizontal,
                        selectedColor: _proAccent,
                        onSelected: (_) =>
                            setDlg(() => isHorizontal = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: posCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        style: const TextStyle(
                            fontSize: 12, fontFamily: 'Consolas'),
                        decoration: InputDecoration(
                          labelText: usePercent ? 'Position (%)' : 'Position (px)',
                          hintText: usePercent ? '50' : '540',
                          isDense: true,
                        ),
                        onSubmitted: (_) {
                          final v = double.tryParse(posCtrl.text.trim()) ?? 50.0;
                          final maxDim = isHorizontal
                              ? _docHeight.toDouble()
                              : _docWidth.toDouble();
                          final coord = usePercent
                              ? (v.clamp(0.0, 100.0) / 100.0) * maxDim
                              : v.clamp(0.0, maxDim);
                          Navigator.pop(
                              ctx, (horizontal: isHorizontal, docCoord: coord));
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    ToggleButtons(
                      isSelected: [usePercent, !usePercent],
                      onPressed: (idx) => setDlg(() => usePercent = idx == 0),
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 32),
                      borderRadius: BorderRadius.circular(6),
                      children: const [
                        Text('%', style: TextStyle(fontSize: 11)),
                        Text('px', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(posCtrl.text.trim()) ?? 50.0;
                final maxDim =
                    isHorizontal ? _docHeight.toDouble() : _docWidth.toDouble();
                final coord = usePercent
                    ? (v.clamp(0.0, 100.0) / 100.0) * maxDim
                    : v.clamp(0.0, maxDim);
                Navigator.pop(ctx, (horizontal: isHorizontal, docCoord: coord));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              child: const Text('Add Guide',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    posCtrl.dispose();
    if (res != null && mounted) {
      _pushUndo('Add Guide');
      setState(() {
        _showGuides = true;
        if (res.horizontal) {
          _hGuides.add(res.docCoord);
        } else {
          _vGuides.add(res.docCoord);
        }
        _statusText =
            'Added ${res.horizontal ? "Horizontal" : "Vertical"} Guide at ${res.docCoord.round()}px';
      });
    }
  }

  void _addCenterCrosshairGuides() {
    _pushUndo('Center Guides');
    setState(() {
      _showGuides = true;
      final cx = _docWidth / 2.0;
      final cy = _docHeight / 2.0;
      if (!_vGuides.any((g) => (g - cx).abs() < 2)) _vGuides.add(cx);
      if (!_hGuides.any((g) => (g - cy).abs() < 2)) _hGuides.add(cy);
      _statusText = 'Added 50% Center Horizontal & Vertical Guides!';
    });
  }

  Offset _snapLayerPositionToGuides(PsLayer layer, double targetX, double targetY) {
    _smartSnapX.clear();
    _smartSnapY.clear();
    if (!_snapToGuides) return Offset(targetX, targetY);

    final thresh = (10.0 / _zoom).clamp(4.0, 26.0);
    final effSz = _getEffectiveLayerBoxSize(layer);
    final halfW = effSz.width * 0.5;
    final halfH = effSz.height * 0.5;

    // Collect vertical & horizontal targets: Canvas edges/center + User Guides + Other Visible Layers!
    final xTargets = <double>[
      0.0,
      _docWidth / 2.0,
      _docWidth.toDouble(),
      if (_showGuides) ..._vGuides,
    ];
    final yTargets = <double>[
      0.0,
      _docHeight / 2.0,
      _docHeight.toDouble(),
      if (_showGuides) ..._hGuides,
    ];
    for (final other in _layers) {
      if (other.id == layer.id ||
          !other.visible ||
          other.type == 'group' ||
          other.type == 'adjustment' ||
          (other.type == 'paint' && other.paintStrokes.isEmpty) ||
          other.type == 'gradient') {
        continue;
      }
      final osz = _getEffectiveLayerBoxSize(other);
      xTargets.addAll([other.x - osz.width * 0.5, other.x, other.x + osz.width * 0.5]);
      yTargets.addAll([other.y - osz.height * 0.5, other.y, other.y + osz.height * 0.5]);
    }

    double sx = targetX;
    double bestDx = thresh;
    double? hitX;
    for (final gx in xTargets) {
      final dCenter = (targetX - gx).abs();
      if (dCenter < bestDx) {
        bestDx = dCenter;
        sx = gx;
        hitX = gx;
      }
      final dLeft = ((targetX - halfW) - gx).abs();
      if (dLeft < bestDx) {
        bestDx = dLeft;
        sx = gx + halfW;
        hitX = gx;
      }
      final dRight = ((targetX + halfW) - gx).abs();
      if (dRight < bestDx) {
        bestDx = dRight;
        sx = gx - halfW;
        hitX = gx;
      }
    }
    if (hitX != null) _smartSnapX.add(hitX);

    double sy = targetY;
    double bestDy = thresh;
    double? hitY;
    for (final gy in yTargets) {
      final dCenter = (targetY - gy).abs();
      if (dCenter < bestDy) {
        bestDy = dCenter;
        sy = gy;
        hitY = gy;
      }
      final dTop = ((targetY - halfH) - gy).abs();
      if (dTop < bestDy) {
        bestDy = dTop;
        sy = gy + halfH;
        hitY = gy;
      }
      final dBottom = ((targetY + halfH) - gy).abs();
      if (dBottom < bestDy) {
        bestDy = dBottom;
        sy = gy - halfH;
        hitY = gy;
      }
    }
    if (hitY != null) _smartSnapY.add(hitY);

    return Offset(sx, sy);
  }

  // ===========================================================================
  // CROP & CANVAS PRESET OPERATIONS
  // ===========================================================================
  void _applyCropAspectPreset(String lock) {
    setState(() {
      _cropAspectLock = lock;
      if (lock == 'free') return;
      final targetRatio = switch (lock) {
        '1:1' => 1.0,
        '4:5' => 4.0 / 5.0,
        '9:16' => 9.0 / 16.0,
        '16:9' => 16.0 / 9.0,
        _ => _docWidth / math.max(1, _docHeight),
      };
      final curRatio = _docWidth / math.max(1, _docHeight);
      if (curRatio > targetRatio) {
        final keepW = targetRatio / curRatio;
        final trim = ((1.0 - keepW) / 2.0).clamp(0.0, 0.45);
        _cropLeft = trim;
        _cropRight = trim;
        _cropTop = 0.0;
        _cropBottom = 0.0;
      } else {
        final keepH = curRatio / targetRatio;
        final trim = ((1.0 - keepH) / 2.0).clamp(0.0, 0.45);
        _cropTop = trim;
        _cropBottom = trim;
        _cropLeft = 0.0;
        _cropRight = 0.0;
      }
    });
  }

  void _commitCropToCanvas() {
    final l = _cropLeft.clamp(0.0, 0.85);
    final r = _cropRight.clamp(0.0, (0.90 - l).clamp(0.0, 0.85));
    final t = _cropTop.clamp(0.0, 0.85);
    final b = _cropBottom.clamp(0.0, (0.90 - t).clamp(0.0, 0.85));
    if (l < 0.002 && r < 0.002 && t < 0.002 && b < 0.002) {
      _setStatus('Adjust Top/Bottom/Left/Right crop sliders first.');
      return;
    }
    _pushUndo();
    final offX = _docWidth * l;
    final offY = _docHeight * t;
    final newW = (_docWidth * (1.0 - l - r)).round().clamp(64, 4096);
    final newH = (_docHeight * (1.0 - t - b)).round().clamp(64, 4096);

    PsStroke shiftStroke(PsStroke st, double sx, double sy) => PsStroke(
          points: st.points.map((pt) => Offset(pt.dx + sx, pt.dy + sy)).toList(),
          color: st.color,
          size: st.size,
          opacity: st.opacity,
          hardness: st.hardness,
          flow: st.flow,
          feather: st.feather,
          isEraser: st.isEraser,
          isReveal: st.isReveal,
          isFilledShape: st.isFilledShape,
          isEllipse: st.isEllipse,
          customPath: st.customPath?.shift(Offset(sx, sy)),
        );

    setState(() {
      for (final layer in _layers) {
        layer.x -= offX;
        layer.y -= offY;
        layer.paintStrokes = layer.paintStrokes.map((st) => shiftStroke(st, -offX, -offY)).toList();
        layer.maskStrokes = layer.maskStrokes.map((st) => shiftStroke(st, -offX, -offY)).toList();
        layer.invalidateMaskCache();
      }
      for (int i = 0; i < _hGuides.length; i++) {
        _hGuides[i] -= offY;
      }
      for (int i = 0; i < _vGuides.length; i++) {
        _vGuides[i] -= offX;
      }
      _docWidth = newW;
      _docHeight = newH;
      _docPresetId = 'custom';
      _customWCtrl.text = '$newW';
      _customHCtrl.text = '$newH';
      _cropTop = _cropBottom = _cropLeft = _cropRight = 0.0;
      _autoFitPending = true;
      _statusText = 'Cropped Canvas to ${newW}×$newH (Ctrl+Z Undo)';
    });
  }

  void _applyCanvasSize(int newW, int newH, {String? presetId}) {
    final safeW = newW.clamp(64, 4096);
    final safeH = newH.clamp(64, 4096);
    if (safeW == _docWidth && safeH == _docHeight) {
      _customWCtrl.text = '$safeW';
      _customHCtrl.text = '$safeH';
      return;
    }
    _prevDocWidth = _docWidth;
    _prevDocHeight = _docHeight;
    _pushUndo('Canvas Size ${safeW}×$safeH');
    final dx = (safeW - _docWidth) / 2.0;
    final dy = (safeH - _docHeight) / 2.0;
    PsStroke shiftStroke(PsStroke st, double sx, double sy) => PsStroke(
          points: st.points.map((pt) => Offset(pt.dx + sx, pt.dy + sy)).toList(),
          color: st.color,
          size: st.size,
          opacity: st.opacity,
          hardness: st.hardness,
          flow: st.flow,
          feather: st.feather,
          isEraser: st.isEraser,
          isReveal: st.isReveal,
          isFilledShape: st.isFilledShape,
          isEllipse: st.isEllipse,
          customPath: st.customPath?.shift(Offset(sx, sy)),
        );
    setState(() {
      for (final layer in _layers) {
        layer.x += dx;
        layer.y += dy;
        if (layer.paintStrokes.isNotEmpty) {
          layer.paintStrokes = layer.paintStrokes.map((st) => shiftStroke(st, dx, dy)).toList();
        }
        if (layer.maskStrokes.isNotEmpty) {
          layer.maskStrokes = layer.maskStrokes.map((st) => shiftStroke(st, dx, dy)).toList();
        }
        layer.invalidateMaskCache();
      }
      for (int i = 0; i < _hGuides.length; i++) {
        _hGuides[i] += dy;
      }
      for (int i = 0; i < _vGuides.length; i++) {
        _vGuides[i] += dx;
      }
      _docWidth = safeW;
      _docHeight = safeH;
      if (presetId != null) _docPresetId = presetId;
      _customWCtrl.text = '$safeW';
      _customHCtrl.text = '$safeH';
      _autoFitPending = true;
      _statusText = 'Canvas resized to ${safeW}×$safeH';
    });
    _recordActionStep('canvas_resize', 'Resize Canvas ${safeW}×$safeH', {'w': safeW, 'h': safeH});
  }

  void _fitOrFillSelectedLayer({required bool fill}) {
    final l = _selectedLayer;
    if (l == null) return;
    _pushUndo();
    final sx = _docWidth / math.max(1.0, l.width);
    final sy = _docHeight / math.max(1.0, l.height);
    setState(() {
      l.x = _docWidth / 2.0;
      l.y = _docHeight / 2.0;
      l.scale = fill ? math.max(sx, sy) : math.min(sx, sy);
      l.rotationDeg = 0.0;
      _statusText = fill ? 'Filled "${l.name}" to canvas' : 'Fit "${l.name}" inside canvas';
    });
    _recordActionStep('layer_fit_fill', fill ? 'Fill Canvas' : 'Fit Canvas', {'fill': fill});
  }

  // ===========================================================================
  // COLOR GRADING, AUTO ENHANCE & LUT ENGINE
  // ===========================================================================
  List<double> _multiplyMatrices(List<double> a, List<double> b) {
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

  bool _isCurveEdited(List<double> c) {
    const def = [0.0, 0.25, 0.50, 0.75, 1.0];
    for (int i = 0; i < 5; i++) {
      if ((c[i] - def[i]).abs() > 0.006) return true;
    }
    return false;
  }

  bool get _hasActiveCurves =>
      !_showBeforeOriginal &&
      _PsCurvesEngine.hasAnyCurve(_curveMaster, _curveR, _curveG, _curveB);

  void _applyCurvePreset(String presetId) {
    final preset = _PsCurvesPresets.byId(presetId);
    if (preset == null) return;
    _pushUndo('Curves Preset: ${preset.name}');
    setState(() {
      _selectedCurvePresetId = preset.id;
      _curveMaster = List<double>.from(preset.master);
      _curveR = List<double>.from(preset.r);
      _curveG = List<double>.from(preset.g);
      _curveB = List<double>.from(preset.b);
      _statusText = preset.id == 'default'
          ? 'Reset Curves to Default (Linear)'
          : 'Applied Curves Preset: ${preset.name}';
    });
    _scheduleCanvasTick();
  }

  void _resetCurves({bool activeChannelOnly = false}) {
    _pushUndo(activeChannelOnly ? 'Reset Curve Channel' : 'Reset All Curves');
    setState(() {
      const def = [0.0, 0.25, 0.50, 0.75, 1.0];
      if (activeChannelOnly) {
        if (_curveChannel == 'r') {
          _curveR = List<double>.from(def);
        } else if (_curveChannel == 'g') {
          _curveG = List<double>.from(def);
        } else if (_curveChannel == 'b') {
          _curveB = List<double>.from(def);
        } else {
          _curveMaster = List<double>.from(def);
        }
        if (!_PsCurvesEngine.hasAnyCurve(_curveMaster, _curveR, _curveG, _curveB)) {
          _selectedCurvePresetId = 'default';
        } else {
          _selectedCurvePresetId = 'custom';
        }
      } else {
        _curveMaster = List<double>.from(def);
        _curveR = List<double>.from(def);
        _curveG = List<double>.from(def);
        _curveB = List<double>.from(def);
        _selectedCurvePresetId = 'default';
      }
      _statusText = activeChannelOnly
          ? 'Reset ${_curveChannel.toUpperCase()} curve channel.'
          : 'Reset all RGB Curves to Linear.';
    });
    _scheduleCanvasTick();
  }

  List<double>? _buildGlobalColorMatrix() {
    if (_showBeforeOriginal) return null;
    final hasCore = _brightness.abs() > 0.005 ||
        (_contrast - 1.0).abs() > 0.005 ||
        (_saturation - 1.0).abs() > 0.005 ||
        _warmth.abs() > 0.005 ||
        _highlights.abs() > 0.005 ||
        _shadows.abs() > 0.005 ||
        _dehaze.abs() > 0.005;
    final hasLut = _activeLutMatrix != null && _lutIntensity > 0.01;
    if (!hasCore && !hasLut) return null;

    const identity = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    final effB = (_brightness + _shadows * 0.14 + _highlights * 0.08 - _dehaze * 0.08) * 255.0;
    final effC = (_contrast + _highlights * 0.18 - _shadows * 0.10 + _dehaze * 0.34).clamp(0.4, 2.4);
    final s = (_saturation + _dehaze * 0.28).clamp(0.0, 2.6);
    final sr = (1.0 - s) * 0.2126;
    final sg = (1.0 - s) * 0.7152;
    final sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - effC) + effB;
    final wShift = _warmth * 28.0;
    final baseMat = <double>[
      (sr + s) * effC, sg * effC, sb * effC, 0, t + wShift,
      sr * effC, (sg + s) * effC, sb * effC, 0, t + wShift * 0.15,
      sr * effC, sg * effC, (sb + s) * effC, 0, t - wShift,
      0, 0, 0, 1, 0,
    ];

    if (!hasLut) return baseMat;
    final a = _lutIntensity.clamp(0.0, 1.0);
    final blended = List<double>.generate(
      20,
      (i) => identity[i] * (1.0 - a) + _activeLutMatrix![i] * a,
    );
    return _multiplyMatrices(blended, baseMat);
  }

  Future<void> _handleOneTapAutoEnhance() async {
    if (_isBusy) return;
    PsLayer? imgLayer = _selectedLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      for (final l in _layers.reversed) {
        if (l.type == 'image' && l.imagePath != null) {
          imgLayer = l;
          break;
        }
      }
    }
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Import an image layer first to run One-Tap Auto Enhance.');
      return;
    }
    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Analyzing exposure, contrast & white balance...';
    });
    try {
      final res = await FFmpegService.analyzeAutoColorGrade(imgLayer.imagePath!);
      if (!mounted) return;
      _pushUndo('Auto Enhance');
      setState(() {
        _brightness = res.brightness;
        _contrast = res.contrast;
        _saturation = res.saturation;
        _warmth = res.warmth;
        _sharpen = res.sharpen;
        _statusText = 'Auto Enhanced! ${res.summary}';
      });
      _recordActionStep('auto_enhance', 'One-Tap Auto Enhance');
    } catch (e) {
      _setStatus('Auto Enhance Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _selectBuiltInLut(String lutId, String lutName) async {
    if (_isBusy) return;
    if (_selectedLutId == lutId) {
      _pushUndo();
      setState(() {
        _selectedLutId = null;
        _customLutPath = null;
        _activeLutMatrix = null;
        _statusText = 'Cleared LUT filter';
      });
      return;
    }
    try {
      final lutPath = await FFmpegService.ensureBuiltInLutFile(lutId);
      final mat = await FFmpegService.parseCubeLutPreviewMatrix(lutPath);
      if (!mounted) return;
      _pushUndo('LUT: $lutName');
      setState(() {
        _selectedLutId = lutId;
        _customLutPath = lutPath;
        _activeLutMatrix = mat;
        _statusText = 'Applied LUT: $lutName';
      });
      _recordActionStep('apply_lut', 'LUT: $lutName', {'lutId': lutId, 'lutName': lutName});
    } catch (e) {
      _setStatus('LUT Error: $e');
    }
  }

  Future<void> _pickCustomLut() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Custom LUT (.cube)',
      type: FileType.custom,
      allowedExtensions: ['cube', '3dl'],
    );
    final pth = res?.files.single.path;
    if (pth == null) return;
    final mat = await FFmpegService.parseCubeLutPreviewMatrix(pth);
    if (!mounted) return;
    _pushUndo();
    setState(() {
      _selectedLutId = 'custom';
      _customLutPath = pth;
      _activeLutMatrix = mat;
      _statusText = 'Loaded Custom LUT: ${p.basename(pth)}';
    });
  }

  void _resetAllColorGrading() {
    _pushUndo();
    setState(() {
      _brightness = 0.0;
      _contrast = 1.0;
      _saturation = 1.0;
      _warmth = 0.0;
      _highlights = 0.0;
      _shadows = 0.0;
      _vignette = 0.0;
      _sharpen = 0.0;
      _dehaze = 0.0;
      _noiseReduction = 0.0;
      _filmGrain = 0.0;
      _bloomStrength = 0.0;
      _halationStrength = 0.0;
      _relightEnabled = false;
      _selectedLutId = null;
      _customLutPath = null;
      _activeLutMatrix = null;
      _lutIntensity = 1.0;
      _curveMaster = [0.0, 0.25, 0.50, 0.75, 1.0];
      _curveR = [0.0, 0.25, 0.50, 0.75, 1.0];
      _curveG = [0.0, 0.25, 0.50, 0.75, 1.0];
      _curveB = [0.0, 0.25, 0.50, 0.75, 1.0];
      _selectedCurvePresetId = 'default';
      _statusText = 'Color grading & Curves reset.';
    });
  }

  // ===========================================================================
  // FULL-RESOLUTION NON-DESTRUCTIVE RENDER & EXPORT (PNG / JPG / WEBP + TIMELINE)
  // ===========================================================================
  /// Renders any subset of layers directly into a GPU ui.Image (zero PNG encode/decode overhead!)
  Future<ui.Image> _renderDocumentToUiImage({
    int? overrideW,
    int? overrideH,
    List<PsLayer>? overrideLayers,
    String? overrideBgMode,
    bool includeGlobalColorGrade = true,
  }) async {
    final w = overrideW ?? _docWidth;
    final h = overrideH ?? _docHeight;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    );
    if (w != _docWidth || h != _docHeight) {
      canvas.scale(w / _docWidth, h / _docHeight);
    }

    final painter = _PsDocumentPainter(
      docWidth: _docWidth,
      docHeight: _docHeight,
      layers: overrideLayers ?? _layers,
      getActiveStroke: () => null,
      getActiveStrokeLayerId: () => null,
      getActiveStrokeOnMask: () => false,
      showMaskOverlay: false,
      canvasBgMode: overrideBgMode ?? _canvasBgMode,
      canvasBgColor1: _canvasBgColor1,
      canvasBgColor2: _canvasBgColor2,
      canvasBgGradColors: _canvasBgGradColors,
      canvasBgGradStops: _canvasBgGradStops,
      canvasBgGradStyle: _canvasBgGradStyle,
      canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
      canvasBgGradReverse: _canvasBgGradReverse,
      canvasBgBlur: _canvasBgBlur,
      showCheckerboard: false,
      colorMatrix: includeGlobalColorGrade ? _buildGlobalColorMatrix() : null,
      vignette: includeGlobalColorGrade ? _vignette : 0.0,
      showBeforeOriginal: false,
      selectedLayerId: null,
      selectionRect: null,
      marqueeIsEllipse: false,
      penNodes: const [],
      penPathClosed: false,
      penSelectedNodeIdx: null,
      getPenHoverPt: () => null,
      penHoverClosesPath: false,
      showGuides: false,
      filmGrain: includeGlobalColorGrade ? _filmGrain : 0.0,
      bloomStrength: includeGlobalColorGrade ? _bloomStrength : 0.0,
      halationStrength: includeGlobalColorGrade ? _halationStrength : 0.0,
      relightEnabled: includeGlobalColorGrade && _relightEnabled,
      relightPosFrac: Offset(_relightX, _relightY),
      relightColor: _relightColor,
      relightIntensity: _relightIntensity,
      relightSpread: _relightSpread,
      hGuides: const [],
      vGuides: const [],
      showCropOverlay: false,
      cropTop: 0,
      cropBottom: 0,
      cropLeft: 0,
      cropRight: 0,
      gradPreviewStart: null,
      gradPreviewEnd: null,
      gradPreviewC1: _activeColor,
      gradPreviewC2: _secondaryColor,
    );
    painter.paint(canvas, Size(_docWidth.toDouble(), _docHeight.toDouble()));
    final picture = recorder.endRecording();
    ui.Image uiImage = await picture.toImage(w, h);
    picture.dispose();
    if (includeGlobalColorGrade && _hasActiveCurves) {
      final curved = await _PsCurvesEngine.applyExactCurvesLutToImage(
        uiImage,
        master: _curveMaster,
        r: _curveR,
        g: _curveG,
        b: _curveB,
      );
      if (!identical(curved, uiImage)) {
        uiImage.dispose();
        uiImage = curved;
      }
    }
    return uiImage;
  }

  Future<Uint8List> _renderDocumentToPngBytes({
    int? overrideW,
    int? overrideH,
    List<PsLayer>? overrideLayers,
    String? overrideBgMode,
    bool includeGlobalColorGrade = true,
    bool forceBeforeOriginal = false,
  }) async {
    final w = math.max(1, overrideW ?? _docWidth);
    final h = math.max(1, overrideH ?? _docHeight);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    );
    if (w != _docWidth || h != _docHeight) {
      canvas.scale(w / _docWidth, h / _docHeight);
    }

    final useGrade = includeGlobalColorGrade && !forceBeforeOriginal;
    final painter = _PsDocumentPainter(
      docWidth: _docWidth,
      docHeight: _docHeight,
      layers: overrideLayers ?? _layers,
      getActiveStroke: () => null,
      getActiveStrokeLayerId: () => null,
      getActiveStrokeOnMask: () => false,
      showMaskOverlay: false,
      canvasBgMode: overrideBgMode ?? _canvasBgMode,
      canvasBgColor1: _canvasBgColor1,
      canvasBgColor2: _canvasBgColor2,
      canvasBgGradColors: _canvasBgGradColors,
      canvasBgGradStops: _canvasBgGradStops,
      canvasBgGradStyle: _canvasBgGradStyle,
      canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
      canvasBgGradReverse: _canvasBgGradReverse,
      canvasBgBlur: _canvasBgBlur,
      showCheckerboard: false, // NEVER bake checkerboard into exported image!
      colorMatrix: useGrade ? _buildGlobalColorMatrix() : null,
      vignette: useGrade ? _vignette : 0.0,
      showBeforeOriginal: forceBeforeOriginal,
      selectedLayerId: null,
      selectionRect: null,
      marqueeIsEllipse: false,
      penNodes: const [],
      penPathClosed: false,
      penSelectedNodeIdx: null,
      getPenHoverPt: () => null,
      penHoverClosesPath: false,
      showGuides: false,
      filmGrain: useGrade ? _filmGrain : 0.0,
      bloomStrength: useGrade ? _bloomStrength : 0.0,
      halationStrength: useGrade ? _halationStrength : 0.0,
      relightEnabled: useGrade && _relightEnabled,
      relightPosFrac: Offset(_relightX, _relightY),
      relightColor: _relightColor,
      relightIntensity: _relightIntensity,
      relightSpread: _relightSpread,
      hGuides: const [],
      vGuides: const [],
      showCropOverlay: false,
      cropTop: 0,
      cropBottom: 0,
      cropLeft: 0,
      cropRight: 0,
      gradPreviewStart: null,
      gradPreviewEnd: null,
      gradPreviewC1: _activeColor,
      gradPreviewC2: _secondaryColor,
    );
    painter.paint(canvas, Size(_docWidth.toDouble(), _docHeight.toDouble()));
    final picture = recorder.endRecording();
    ui.Image uiImage = await picture.toImage(w, h);
    picture.dispose();
    if (includeGlobalColorGrade && _hasActiveCurves) {
      final curved = await _PsCurvesEngine.applyExactCurvesLutToImage(
        uiImage,
        master: _curveMaster,
        r: _curveR,
        g: _curveG,
        b: _curveB,
      );
      if (!identical(curved, uiImage)) {
        uiImage.dispose();
        uiImage = curved;
      }
    }
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    uiImage.dispose();
    return byteData!.buffer.asUint8List();
  }

  /// Opens the Full Pro Export Dialog (PNG/JPG/WEBP/GIF/MPG/BMP + Quality + Dimensions + Layer Scope!)
  Future<String?> _openProExportDialogAndSave({
    bool defaultSelectedLayerOnly = false,
  }) async {
    if (_isBusy) return null;
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Canvas is empty — import an image or add a layer first.');
      return null;
    }
    final sel = _selectedLayer;
    final hasSel = sel != null && sel.type != 'group';
    final cfg = await showPsProExportDialog(
      context,
      docWidth: _docWidth,
      docHeight: _docHeight,
      initialFormat: _exportFormat,
      initialQuality: _exportQuality,
      hasSelectedLayer: hasSel,
      selectedLayerName: sel?.name,
      defaultSelectedLayerOnly: defaultSelectedLayerOnly,
    );
    if (cfg == null || !mounted) return null;
    setState(() {
      _exportFormat = cfg.format;
      _exportQuality = cfg.qualityValue;
    });
    return _exportDocument(
      sendToTimeline: false,
      saveAsDialog: true,
      configOverride: cfg,
    );
  }

  Future<String?> _exportDocument({
    required bool sendToTimeline,
    bool saveAsDialog = false,
    PsExportConfig? configOverride,
  }) async {
    if (_isBusy) return null;
    if (_transformSessionActive) {
      _commitTransformSession(hideHandles: false, updateStatus: false);
    }
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Canvas is empty — import an image or add a layer first.');
      return null;
    }

    final fmt = sendToTimeline
        ? 'png'
        : (configOverride?.format ?? _exportFormat);
    final qVal = configOverride?.qualityValue ?? _exportQuality;
    final outW = configOverride?.width ?? _docWidth;
    final outH = configOverride?.height ?? _docHeight;
    final layerOnly = configOverride?.selectedLayerOnly == true;

    String outPath;
    if (saveAsDialog) {
      final baseName = layerOnly && _selectedLayer != null
          ? _selectedLayer!.name.replaceAll(RegExp(r'[^\w\- ]'), '_')
          : 'studio_image_${DateTime.now().millisecondsSinceEpoch % 100000}';
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export ${fmt.toUpperCase()} ($outW×$outH)',
        fileName: '$baseName.$fmt',
        type: FileType.custom,
        allowedExtensions: [fmt, if (fmt == 'jpg') 'jpeg', if (fmt == 'mpg') 'mpeg'],
      );
      if (chosen == null) return null;
      outPath = chosen.toLowerCase().endsWith('.$fmt') ? chosen : '$chosen.$fmt';
    } else {
      final baseDir = FFmpegService.customOutputDir ??
          (_layers.where((l) => l.imagePath != null).firstOrNull?.imagePath != null
              ? p.dirname(
                  _layers.where((l) => l.imagePath != null).first.imagePath!)
              : Directory.systemTemp.path);
      outPath = FFmpegService.uniqueOutputPath(
        p.join(
          baseDir,
          'studio_img_${DateTime.now().millisecondsSinceEpoch % 100000}.$fmt',
        ),
      );
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText =
          'Exporting ${layerOnly ? "Selected Layer" : "Canvas"} $outW×$outH (${fmt.toUpperCase()} • Q:$qVal%)...';
    });

    try {
      List<PsLayer>? targetLayers;
      if (layerOnly && _selectedLayer != null) {
        final sel = _selectedLayer!;
        final selIdx = _layers.indexOf(sel);
        final list = <PsLayer>[sel];
        // Include any layers clipped directly to this selected base layer!
        if (selIdx != -1) {
          for (int k = selIdx + 1; k < _layers.length; k++) {
            if (_layers[k].type == 'group') continue;
            if (_layers[k].clippedToBelow) {
              list.add(_layers[k]);
            } else {
              break;
            }
          }
        }
        targetLayers = list;
      }

      final pngBytes = await _renderDocumentToPngBytes(
        overrideW: outW,
        overrideH: outH,
        overrideLayers: targetLayers,
        overrideBgMode: layerOnly ? 'transparent' : _canvasBgMode,
        includeGlobalColorGrade: !layerOnly,
      );
      final needsFfmpegPost =
          fmt != 'png' ||
          _sharpen > 0.02 ||
          (!layerOnly && _noiseReduction > 0.02) ||
          _layers.any((l) => l.spillClean > 0.02);

      if (!needsFfmpegPost) {
        await File(outPath).writeAsBytes(pngBytes, flush: true);
      } else {
        final tmpPng = p.join(
          Directory.systemTemp.path,
          'ps_export_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(tmpPng).writeAsBytes(pngBytes, flush: true);
        final vfParts = <String>[];
        if (!layerOnly && _noiseReduction > 0.02) {
          final nrLuma = (_noiseReduction * 7.5).toStringAsFixed(2);
          final nrChroma = (_noiseReduction * 5.0).toStringAsFixed(2);
          vfParts.add('hqdn3d=$nrLuma:$nrChroma:0:0');
        }
        if (!layerOnly && _sharpen > 0.02) {
          final amt = (_sharpen * 1.6).toStringAsFixed(2);
          vfParts.add('unsharp=5:5:$amt:5:5:0.0');
        }
        final maxSpill = _layers.fold<double>(
            0.0, (m, l) => l.spillClean > m ? l.spillClean : m);
        if (maxSpill > 0.02) {
          vfParts.add(
              'despill=type=green:mix=${(maxSpill * 0.85).toStringAsFixed(2)}:expand=0');
        }

        final args = <String>['-y'];
        if (fmt == 'mpg') {
          // Export clean 3-second MPEG-2 video still (even dimensions required by MPEG)
          args.addAll(['-loop', '1', '-i', tmpPng, '-t', '3', '-r', '30']);
          vfParts.add('scale=trunc(iw/2)*2:trunc(ih/2)*2');
          args.addAll(['-vf', vfParts.join(',')]);
          final qMpg = ((100 - qVal) * 0.25 + 2).round().clamp(2, 28);
          args.addAll(['-c:v', 'mpeg2video', '-q:v', '$qMpg', outPath]);
        } else if (fmt == 'gif') {
          args.addAll(['-i', tmpPng]);
          final pre = vfParts.isEmpty ? '' : '${vfParts.join(',')},';
          args.addAll([
            '-vf',
            '${pre}split[s0][s1];[s0]palettegen=reserve_transparent=on[p];[s1][p]paletteuse',
            outPath,
          ]);
        } else {
          args.addAll(['-i', tmpPng]);
          if (vfParts.isNotEmpty) {
            args.addAll(['-vf', vfParts.join(',')]);
          }
          if (fmt == 'jpg') {
            final q = ((100 - qVal) * 0.28 + 2).round().clamp(2, 31);
            args.addAll(['-q:v', '$q']);
          } else if (fmt == 'webp') {
            args.addAll(['-quality', '$qVal']);
          }
          args.add(outPath);
        }

        final res = await Process.run(FFmpegService.ffmpegPath, args);
        try {
          if (File(tmpPng).existsSync()) File(tmpPng).deleteSync();
        } catch (_) {}
        if (res.exitCode != 0 || !File(outPath).existsSync()) {
          await File(outPath).writeAsBytes(pngBytes, flush: true);
        }
      }

      widget.onImageExported(outPath);
      _recordActionStep(
        'export_image',
        sendToTimeline
            ? 'Send PNG to Timeline'
            : 'Export ${fmt.toUpperCase()} Copy',
        {'format': fmt, 'sendToTimeline': sendToTimeline},
      );
      if (sendToTimeline) {
        final hasAlpha = _canvasBgMode == 'transparent';
        await widget.onSendToTimeline(outPath, addAsOverlay: hasAlpha);
        _setStatus('Sent "${p.basename(outPath)}" to Video Timeline!');
      } else {
        _setStatus('Exported: ${p.basename(outPath)} ($outW×$outH • ${fmt.toUpperCase()} • Q:$qVal%)');
      }
      return outPath;
    } catch (e) {
      _setStatus('Export Error: $e');
      return null;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  // ===========================================================================
  // BATCH IMAGE ENHANCER (Resize + Remove BG + Color/LUT + Watermark -> Export)
  // ===========================================================================
  Future<void> _runBatchImageEnhancer() async {
    if (_isBusy || _batchImagePaths.isEmpty) {
      _setStatus('Add at least 1 image to the Batch queue first.');
      return;
    }
    final outDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Output Folder for Batch Enhanced Images',
    );
    if (outDir == null || !mounted) return;

    setState(() {
      _isBusy = true;
      _busyProgress = 0.04;
      _statusText = 'Starting Batch Enhancer (${_batchImagePaths.length} images)...';
    });

    int doneCount = 0;
    String? lastSaved;
    ui.Image? sharedLogoImg;
    try {
      if (_batchApplyWatermark &&
          _batchWatermarkLogoPath != null &&
          File(_batchWatermarkLogoPath!).existsSync()) {
        sharedLogoImg = await _decodeFileToUiImage(_batchWatermarkLogoPath!);
      }
      for (int i = 0; i < _batchImagePaths.length; i++) {
        if (!mounted) break;
        final src = _batchImagePaths[i];
        if (!File(src).existsSync()) continue;
        setState(() {
          _busyProgress = ((i + 0.2) / _batchImagePaths.length).clamp(0.05, 0.98);
          _statusText = 'Batch (${i + 1}/${_batchImagePaths.length}): ${p.basename(src)}...';
        });

        String workPath = src;
        if (_batchApplyRemoveBg) {
          try {
            workPath = await AiToolsService.removeImageBackground(src, onProgress: (_, __) {});
          } catch (_) {}
        }

        final img = await _decodeFileToUiImage(workPath);
        if (img == null) continue;

        int tw = img.width, th = img.height;
        if (_batchResizePreset == '1920x1080') {
          tw = 1920; th = 1080;
        } else if (_batchResizePreset == '1080x1080') {
          tw = 1080; th = 1080;
        } else if (_batchResizePreset == '1080x1920') {
          tw = 1080; th = 1920;
        } else if (_batchResizePreset == '1080x1350') {
          tw = 1080; th = 1350;
        }

        final fitScale = math.min(tw / math.max(1, img.width), th / math.max(1, img.height));
        final batchLayers = <PsLayer>[
          PsLayer(
            id: 'b_img',
            name: 'Base',
            type: 'image',
            x: tw / 2.0,
            y: th / 2.0,
            width: img.width * fitScale,
            height: img.height * fitScale,
            decodedImage: img,
            imagePath: workPath,
          ),
        ];

        if (_batchApplyWatermark) {
          if (sharedLogoImg != null) {
            final lw = (tw * 0.16).clamp(60.0, 360.0);
            final lh = lw * (sharedLogoImg.height / math.max(1, sharedLogoImg.width));
            batchLayers.add(PsLayer(
              id: 'b_wm',
              name: 'Logo',
              type: 'image',
              x: tw - lw / 2 - 36,
              y: th - lh / 2 - 36,
              width: lw,
              height: lh,
              opacity: 0.78,
              decodedImage: sharedLogoImg,
            ));
          } else if (_batchWatermarkText.trim().isNotEmpty) {
            batchLayers.add(PsLayer(
              id: 'b_wmt',
              name: 'Watermark',
              type: 'text',
              x: tw * 0.80,
              y: th * 0.92,
              width: tw * 0.36,
              height: 80,
              opacity: 0.75,
              text: _batchWatermarkText.trim(),
              fontSize: (math.min(tw, th) * 0.036).clamp(18.0, 56.0),
              textColor: Colors.white,
              strokeColor: Colors.black,
              strokeWidth: 2.0,
              dropShadowEnabled: true,
            ));
          }
        }

        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()));
        final painter = _PsDocumentPainter(
          docWidth: tw,
          docHeight: th,
          layers: batchLayers,
          getActiveStroke: () => null,
          getActiveStrokeLayerId: () => null,
          getActiveStrokeOnMask: () => false,
          showMaskOverlay: false,
          canvasBgMode: _batchApplyRemoveBg ? 'transparent' : _canvasBgMode,
          canvasBgColor1: _canvasBgColor1,
          canvasBgColor2: _canvasBgColor2,
          canvasBgGradColors: _canvasBgGradColors,
          canvasBgGradStops: _canvasBgGradStops,
          canvasBgGradStyle: _canvasBgGradStyle,
          canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
          canvasBgGradReverse: _canvasBgGradReverse,
          canvasBgBlur: _canvasBgBlur,
          showCheckerboard: false,
          colorMatrix: _batchApplyColorGrade ? _buildGlobalColorMatrix() : null,
          vignette: _batchApplyColorGrade ? _vignette : 0.0,
          showBeforeOriginal: false,
          selectedLayerId: null,
          selectionRect: null,
          marqueeIsEllipse: false,
          penNodes: const [],
          penPathClosed: false,
          penSelectedNodeIdx: null,
          getPenHoverPt: () => null,
          penHoverClosesPath: false,
          showGuides: false,
          hGuides: const [],
          vGuides: const [],
          showCropOverlay: false,
          cropTop: 0,
          cropBottom: 0,
          cropLeft: 0,
          cropRight: 0,
          gradPreviewStart: null,
          gradPreviewEnd: null,
          gradPreviewC1: _activeColor,
          gradPreviewC2: _secondaryColor,
        );
        painter.paint(c, Size(tw.toDouble(), th.toDouble()));
        final pic = rec.endRecording();
        ui.Image outImg = await pic.toImage(tw, th);
        pic.dispose();
        if (_batchApplyColorGrade && _hasActiveCurves) {
          final curved = await _PsCurvesEngine.applyExactCurvesLutToImage(
            outImg,
            master: _curveMaster,
            r: _curveR,
            g: _curveG,
            b: _curveB,
          );
          if (!identical(curved, outImg)) {
            outImg.dispose();
            outImg = curved;
          }
        }
        final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
        outImg.dispose();
        img.dispose();

        final outName = '${p.basenameWithoutExtension(src)}_enhanced.$_exportFormat';
        final outPath = FFmpegService.uniqueOutputPath(p.join(outDir, outName));
        if (_exportFormat == 'png' && _sharpen <= 0.02) {
          await File(outPath).writeAsBytes(bd!.buffer.asUint8List(), flush: true);
        } else {
          final tmp = p.join(Directory.systemTemp.path, 'ps_b_$i.png');
          await File(tmp).writeAsBytes(bd!.buffer.asUint8List(), flush: true);
          final args = <String>['-y', '-i', tmp];
          if (_batchApplyColorGrade && _sharpen > 0.02) {
            args.addAll(['-vf', 'unsharp=5:5:${(_sharpen * 1.5).toStringAsFixed(2)}:5:5:0.0']);
          }
          if (_exportFormat == 'jpg') {
            final q = ((100 - _exportQuality) * 0.28 + 2).round().clamp(2, 31);
            args.addAll(['-q:v', '$q']);
          } else if (_exportFormat == 'webp') {
            args.addAll(['-quality', '$_exportQuality']);
          }
          args.add(outPath);
          await Process.run(FFmpegService.ffmpegPath, args);
          try {
            if (File(tmp).existsSync()) File(tmp).deleteSync();
          } catch (_) {}
        }
        doneCount++;
        lastSaved = outPath;
      }

      if (lastSaved != null) widget.onImageExported(lastSaved);
      _setStatus('Batch Done! Enhanced $doneCount image(s) saved to $outDir');
    } catch (e) {
      _setStatus('Batch Error: $e');
    } finally {
      try { sharedLogoImg?.dispose(); } catch (_) {}
      if (mounted) setState(() => _isBusy = false);
    }
  }

  // ===========================================================================
  // PRO PHOTOSHOP FEATURES: SMART OBJECTS, MERGE/STAMP, .FSPIMG PROJECT IO,
  // ADJUSTMENT LAYERS, LAYER STYLES (fx), ALIGN/DISTRIBUTE, MAGIC WAND,
  // CLONE STAMP, SPOT HEALING & PERSPECTIVE FREE DISTORT
  // ===========================================================================

  /// Adds a Non-Destructive Adjustment Layer (Brightness/Contrast, Hue/Sat, Color Balance, Curves/Levels, Solid Color)
  void _addAdjustmentLayer(String adjKind) {
    _pushUndo('Add Adjustment Layer');
    final titles = <String, String>{
      'brightness_contrast': 'Brightness / Contrast',
      'hue_saturation': 'Hue / Saturation',
      'color_balance': 'Color Balance',
      'curves_levels': 'Curves / Levels',
      'solid_color': 'Solid Color Fill',
    };
    final layer = PsLayer(
      id: 'adj_${DateTime.now().microsecondsSinceEpoch}',
      name: titles[adjKind] ?? 'Adjustment',
      type: 'adjustment',
      adjKind: adjKind,
      adjColor: _activeColor,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      final sel = _selectedLayer;
      final idx = sel != null ? _layers.indexOf(sel) : -1;
      if (idx != -1) {
        _layers.insert(idx + 1, layer);
      } else {
        _layers.add(layer);
      }
      _setSingleLayerSelection(layer.id);
      _rightPanelTab = 0;
      _showPropsPanel = true;
      _statusText =
          'Added ${layer.name} — Alt+Click below to clip to 1 layer only!';
    });
    _scheduleCanvasTick();
  }

  /// Converts 1 or multiple selected layers into a Non-Destructive SMART OBJECT (with embedded smartChildren!)
  Future<void> _convertSelectedToSmartObject() async {
    if (_isBusy) return;
    final targetIds = <String>{..._selectedLayerIds};
    if (targetIds.isEmpty && _selectedLayerId != null) {
      targetIds.add(_selectedLayerId!);
    }
    final picked = _layers
        .where((l) => targetIds.contains(l.id) && l.type != 'group')
        .toList();
    if (picked.isEmpty) {
      _setStatus('Select 1 or more layers (Shift+Click / Ctrl+Click) to Convert to Smart Object.');
      return;
    }
    // If a single Smart Object is selected, unpack it instead!
    if (picked.length == 1 && picked.first.type == 'smart_object') {
      _unpackSmartObject(picked.first);
      return;
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Creating Smart Object (${picked.length} layer(s))...';
    });
    try {
      final pngBytes = await _renderDocumentToPngBytes(
        overrideLayers: picked,
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_smart_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(pngBytes, flush: true);
      final uiImg = await _decodeFileToUiImage(outPath);
      if (uiImg == null || !mounted) return;

      _pushUndo('Convert to Smart Object');
      final insertIdx = _layers.indexOf(picked.first).clamp(0, _layers.length);
      final smartName = picked.length == 1
          ? '${picked.first.name} (Smart)'
          : 'Smart Object (${picked.length} Layers)';
      final smartLayer = PsLayer(
        id: 'smart_${DateTime.now().microsecondsSinceEpoch}',
        name: smartName,
        type: 'smart_object',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
        imagePath: outPath,
        originalImagePath: outPath,
        decodedImage: uiImg,
        smartChildren: picked.map((l) => l.copy()).toList(),
      );

      setState(() {
        _layers.removeWhere((l) => targetIds.contains(l.id));
        _layers.insert(insertIdx.clamp(0, _layers.length), smartLayer);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(smartLayer.id);
        _statusText =
            'Created Smart Object ($smartName) — Right-Click → Unpack anytime to edit original layers!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Smart Object Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Unpacks a Smart Object back into its original individual editable layers!
  void _unpackSmartObject(PsLayer smartLayer) {
    if (smartLayer.type != 'smart_object' || smartLayer.smartChildren.isEmpty) {
      _setStatus('No embedded layers inside "${smartLayer.name}".');
      return;
    }
    _pushUndo('Unpack Smart Object');
    final idx = _layers.indexOf(smartLayer);
    if (idx == -1) return;
    final restored = smartLayer.smartChildren.map((c) => c.copy()).toList();
    setState(() {
      _layers.removeAt(idx);
      _layers.insertAll(idx, restored);
      _sanitizeClippingMasks();
      _selectedLayerIds
        ..clear()
        ..addAll(restored.map((r) => r.id));
      _selectedLayerId = restored.last.id;
      _statusText =
          'Unpacked "${smartLayer.name}" → restored ${restored.length} editable layer(s)!';
    });
    _scheduleCanvasTick();
  }

  /// Merges selected layers (Ctrl+E) OR Stamps all visible layers (Ctrl+Shift+Alt+E) into 1 raster layer!
  Future<void> _mergeOrStampLayers({required bool stampAllVisible}) async {
    if (_isBusy) return;
    List<PsLayer> targets;
    if (stampAllVisible) {
      targets = _layers.where((l) => l.visible && l.type != 'group').toList();
      if (targets.isEmpty) {
        _setStatus('No visible layers to Stamp.');
        return;
      }
    } else {
      final ids = <String>{..._selectedLayerIds};
      if (ids.isEmpty && _selectedLayerId != null) ids.add(_selectedLayerId!);
      targets = _layers.where((l) => ids.contains(l.id) && l.type != 'group').toList();
      if (targets.length < 2) {
        // If only 1 layer selected, merge it down with the layer directly below it (classic Photoshop Ctrl+E!)
        if (targets.length == 1) {
          final below = _drawableLayerBelow(targets.first);
          if (below != null) {
            targets = [below, targets.first];
          } else {
            _setStatus('Select 2+ layers (or select a layer above another) to Merge (Ctrl+E).');
            return;
          }
        } else {
          return;
        }
      }
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = stampAllVisible
          ? 'Stamping ${targets.length} visible layers...'
          : 'Merging ${targets.length} layers...';
    });
    try {
      final pngBytes = await _renderDocumentToPngBytes(
        overrideLayers: targets,
        overrideBgMode: stampAllVisible ? _canvasBgMode : 'transparent',
        includeGlobalColorGrade: stampAllVisible,
      );
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_${stampAllVisible ? "stamp" : "merge"}_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(pngBytes, flush: true);
      final uiImg = await _decodeFileToUiImage(outPath);
      if (uiImg == null || !mounted) return;

      _pushUndo(stampAllVisible ? 'Stamp Visible' : 'Merge Layers');
      final mergedLayer = PsLayer(
        id: 'mrg_${DateTime.now().microsecondsSinceEpoch}',
        name: stampAllVisible
            ? 'Stamped Visible'
            : 'Merged (${targets.length} Layers)',
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
        imagePath: outPath,
        originalImagePath: outPath,
        decodedImage: uiImg,
      );

      setState(() {
        if (stampAllVisible) {
          _layers.add(mergedLayer);
        } else {
          final tIds = targets.map((e) => e.id).toSet();
          final insertIdx = _layers.indexOf(targets.first).clamp(0, _layers.length);
          _layers.removeWhere((l) => tIds.contains(l.id));
          _layers.insert(insertIdx.clamp(0, _layers.length), mergedLayer);
        }
        _sanitizeClippingMasks();
        _setSingleLayerSelection(mergedLayer.id);
        _statusText = stampAllVisible
            ? 'Stamped all visible layers onto top layer!'
            : 'Merged ${targets.length} layers into 1 layer (Ctrl+Z Undo)';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Merge Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Serializes the complete Image Studio project (layers, masks, fonts, guides, grades, LUTs) to [targetPath].
  Future<void> _writeProjectFileToPath(String targetPath) async {
    final snapshotLayers = _layers.map((l) => l.cowSnapshot()).toList();
    final layersJson = <Map<String, dynamic>>[];
    final layerExtras = <String, Map<String, dynamic>>{};
    for (final l in snapshotLayers) {
      layersJson.add(await PsProjectCodec.layerToJson(l));
      layerExtras[l.id] = {
        'textOuterStrokeEnabled': l.textOuterStrokeEnabled,
        'textOuterStrokeColor': l.textOuterStrokeColor.value,
        'textOuterStrokeWidth': l.textOuterStrokeWidth,
        'textBgSkew': l.textBgSkew,
        'textBgPadX': l.textBgPadX,
        'textBgPadY': l.textBgPadY,
        'vectorPenClosed': l.vectorPenClosed,
        if (l.vectorPenNodes.isNotEmpty)
          'vectorPenNodes': l.vectorPenNodes.map((n) => n.toJson()).toList(),
      };
    }
    final payload = {
      'version': 3,
      'savedAt': DateTime.now().toIso8601String(),
      if (_linkedTimelinePngPath != null)
        'linkedTimelinePngPath': _linkedTimelinePngPath,
      'layerExtras': layerExtras,
      'docWidth': _docWidth,
      'docHeight': _docHeight,
      'canvasBgMode': _canvasBgMode,
      'canvasBgColor1': _canvasBgColor1.value,
      'canvasBgColor2': _canvasBgColor2.value,
      'canvasBgGradColors': _canvasBgGradColors.map((c) => c.value).toList(),
      'canvasBgGradStops': List<double>.from(_canvasBgGradStops),
      'canvasBgGradStyle': _canvasBgGradStyle,
      'canvasBgGradAngleDeg': _canvasBgGradAngleDeg,
      'canvasBgGradReverse': _canvasBgGradReverse,
      'canvasBgBlur': _canvasBgBlur,
      'brightness': _brightness,
      'contrast': _contrast,
      'saturation': _saturation,
      'warmth': _warmth,
      'highlights': _highlights,
      'shadows': _shadows,
      'vignette': _vignette,
      'sharpen': _sharpen,
      'dehaze': _dehaze,
      'noiseReduction': _noiseReduction,
      'filmGrain': _filmGrain,
      'bloomStrength': _bloomStrength,
      'halationStrength': _halationStrength,
      'relightEnabled': _relightEnabled,
      'relightX': _relightX,
      'relightY': _relightY,
      'relightColor': _relightColor.value,
      'relightIntensity': _relightIntensity,
      'relightSpread': _relightSpread,
      'curveMaster': List<double>.from(_curveMaster),
      'curveR': List<double>.from(_curveR),
      'curveG': List<double>.from(_curveG),
      'curveB': List<double>.from(_curveB),
      'selectedLutId': _selectedLutId,
      'customLutPath': _customLutPath,
      'lutIntensity': _lutIntensity,
      'hGuides': List<double>.from(_hGuides),
      'vGuides': List<double>.from(_vGuides),
      'layers': layersJson,
    };
    await File(targetPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
  }

  /// Runs silently every 60 seconds (or on manual click) to protect all layers against crashes & power outages!
  Future<void> _runBackgroundImageAutosave({bool manualTrigger = false}) async {
    if (!mounted || _isBusy || _isAutosaving) return;
    if (!_hasEditableCanvasContent) return;
    if (!manualTrigger && !_hasUnsavedChanges) return;

    setState(() => _isAutosaving = true);
    try {
      await ProjectRecoveryService.saveImageAutosaveSnapshot(
        _writeProjectFileToPath,
        maxVersions: 5,
      );
      if (mounted) {
        final now = DateTime.now();
        final hh = now.hour.toString().padLeft(2, '0');
        final mm = now.minute.toString().padLeft(2, '0');
        setState(() {
          _lastAutosaveAt = now;
          _imageAutosaveTime = now;
          if (manualTrigger) {
            _statusText = 'Auto-Save backup updated ($hh:$mm) — ${_layers.length} layer(s) protected!';
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isAutosaving = false);
    }
  }

  /// Saves full editable multi-layer project to `.fspimg` file! Returns true if saved successfully.
  Future<bool> _saveEditableProject({bool forceSaveAs = false}) async {
    if (_isBusy) return false;
    String? savePath = forceSaveAs ? null : _currentProjectPath;
    if (savePath == null) {
      savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Editable Image Studio Project (.fspimg)',
        fileName: 'project_${DateTime.now().millisecondsSinceEpoch % 100000}.fspimg',
        type: FileType.custom,
        allowedExtensions: ['fspimg'],
      );
      if (savePath == null) return false;
    }
    final outPath = savePath.toLowerCase().endsWith('.fspimg')
        ? savePath
        : '$savePath.fspimg';

    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'Saving editable project (${_layers.length} layers)...';
    });
    try {
      await _writeProjectFileToPath(outPath);
      ProjectRecoveryService.clearImageAutosave();

      // LIVE TIMELINE HOT-SYNC: If this `.fspimg` is linked to a rendered Timeline PNG, re-render in-place!
      String? syncedTimelinePng;
      final candidatePng = _linkedTimelinePngPath ??
          (() {
            final sib = '${p.withoutExtension(outPath)}.png';
            return File(sib).existsSync() ? sib : null;
          })();
      if (candidatePng != null) {
        final pngBytes = await _renderDocumentToPngBytes();
        await File(candidatePng).writeAsBytes(pngBytes, flush: true);
        widget.onImageExported(candidatePng);
        syncedTimelinePng = candidatePng;
      }

      if (mounted) {
        setState(() {
          _currentProjectPath = outPath;
          if (syncedTimelinePng != null) {
            _linkedTimelinePngPath = syncedTimelinePng;
          }
          _hasUnsavedChanges = false;
          _hasImageAutosaveRecovery = false;
          _lastAutosaveAt = DateTime.now();
          _statusText = syncedTimelinePng != null
              ? 'Live-Synced Project & Updated Video Timeline PNG: ${p.basename(syncedTimelinePng)} (${_layers.length} layers)!'
              : 'Saved Editable Project: ${p.basename(outPath)} (${_layers.length} layers)';
        });
      }
      return true;
    } catch (e) {
      _setStatus('Project Save Error: $e');
      return false;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// FEATURE 1: Sends a Live-Linked Editable Graphic (`<name>.png` + `<name>.fspimg` sidecar) directly to Video Timeline!
  /// Re-opening the PNG from Timeline automatically restores all layers, and pressing Save updates Timeline in-place!
  Future<void> _sendLiveEditableGraphicToTimeline() async {
    if (_isBusy) return;
    if (_transformSessionActive) {
      _commitTransformSession(hideHandles: false, updateStatus: false);
    }
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Add at least one layer before sending a Live Graphic to Timeline.');
      return;
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.20;
      _statusText = 'Saving Live Editable Graphic (.png + .fspimg sidecar) for Video Timeline...';
    });

    try {
      String pngPath;
      String fspimgPath;
      if (_linkedTimelinePngPath != null && _currentProjectPath != null) {
        pngPath = _linkedTimelinePngPath!;
        fspimgPath = _currentProjectPath!;
      } else {
        final baseDir = FFmpegService.customOutputDir ??
            (_layers.where((l) => l.imagePath != null).firstOrNull?.imagePath !=
                    null
                ? p.dirname(
                    _layers.where((l) => l.imagePath != null).first.imagePath!)
                : Directory.systemTemp.path);
        pngPath = FFmpegService.uniqueOutputPath(
          p.join(
            baseDir,
            'live_graphic_${DateTime.now().millisecondsSinceEpoch % 100000}.png',
          ),
        );
        fspimgPath = '${p.withoutExtension(pngPath)}.fspimg';
      }

      setState(() => _busyProgress = 0.50);
      final pngBytes = await _renderDocumentToPngBytes();
      await File(pngPath).writeAsBytes(pngBytes, flush: true);

      _linkedTimelinePngPath = pngPath;
      _currentProjectPath = fspimgPath;
      setState(() => _busyProgress = 0.80);
      await _writeProjectFileToPath(fspimgPath);
      ProjectRecoveryService.clearImageAutosave();

      widget.onImageExported(pngPath);
      if (widget.onSendLiveProjectToTimeline != null) {
        await widget.onSendLiveProjectToTimeline!(pngPath, fspimgPath);
      } else {
        await widget.onSendToTimeline(pngPath, addAsOverlay: true);
      }

      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
          _statusText =
              'Sent Live Editable Graphic "${p.basename(pngPath)}" (+ .fspimg link) to Video Timeline! Click "Live Sync ✓" anytime to hot-update.';
        });
      }
    } catch (e) {
      _setStatus('Live Timeline Link Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// FEATURE 2: 1-Click "Send 2.5D Parallax Scene to Video Timeline"
  /// Separates Background Plate + Middle Text + Foreground Subject Cutout and renders a 5s 3D Ken Burns `.mp4` OR 3 PNG Tracks!
  Future<void> _exportAndSend25DParallaxToTimeline() async {
    if (_isBusy) return;
    if (_layers.isEmpty) {
      _setStatus('Open an image or create layers first to build a 2.5D Parallax Scene.');
      return;
    }

    final mode = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.view_in_ar_rounded, size: 19, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '2.5D Parallax Scene → Video Timeline',
                style: TextStyle(fontSize: 13.5, color: _proText),
              ),
            ),
          ],
        ),
        content: const SizedBox(
          width: 410,
          child: Text(
            'Automatically separates your canvas into Depth Planes (Background Plate • Middle Text • Foreground Subject Cutout):\n\n'
            '• 5s 2.5D Parallax Video (.mp4): Renders smooth 30fps multi-plane 3D camera motion & sends straight to Timeline.\n'
            '• 3 Separated PNG Overlay Tracks: Sends Background, Text & Subject Cutout as 3 independent transparent layers to animate manually.',
            style: TextStyle(fontSize: 11.2, color: _proTextMuted, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'three_tracks'),
            icon: const Icon(Icons.layers_rounded, size: 14),
            label: const Text('Send 3 PNG Tracks', style: TextStyle(fontSize: 11)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'video_mp4'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.movie_creation_rounded, size: 15),
            label: const Text('Render 5s 2.5D Video',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;

    setState(() {
      _isBusy = true;
      _busyProgress = 0.12;
      _statusText = '2.5D Parallax: Separating Background, Text & Subject depth planes...';
    });

    try {
      final workDir = Directory(
        p.join(Directory.systemTemp.path, 'studio_parallax_tmp'),
      );
      if (!workDir.existsSync()) workDir.createSync(recursive: true);
      final ts = DateTime.now().millisecondsSinceEpoch % 1000000;

      // Ensure even dimensions for H.264 yuv420p encoding
      final outW = (_docWidth ~/ 2) * 2;
      final outH = (_docHeight ~/ 2) * 2;

      final visibleDrawable =
          _layers.where((l) => l.visible && l.type != 'group').toList();
      final textLayers =
          visibleDrawable.where((l) => l.type == 'text').toList();
      final nonTextLayers =
          visibleDrawable.where((l) => l.type != 'text').toList();

      String bgPngPath = p.join(workDir.path, 'parallax_bg_$ts.png');
      String? midTextPngPath;
      String fgPngPath = p.join(workDir.path, 'parallax_fg_$ts.png');

      if (nonTextLayers.length >= 2) {
        // Top non-text layer = Foreground Subject; lower non-text layers = Background Plate!
        final fgLayer = nonTextLayers.last;
        final bgLayers =
            nonTextLayers.sublist(0, nonTextLayers.length - 1);
        final bgBytes = await _renderDocumentToPngBytes(
          overrideW: outW,
          overrideH: outH,
          overrideLayers: bgLayers,
          overrideBgMode:
              _canvasBgMode == 'transparent' ? 'solid' : _canvasBgMode,
        );
        await File(bgPngPath).writeAsBytes(bgBytes, flush: true);

        final fgBytes = await _renderDocumentToPngBytes(
          overrideW: outW,
          overrideH: outH,
          overrideLayers: [fgLayer],
          overrideBgMode: 'transparent',
        );
        await File(fgPngPath).writeAsBytes(fgBytes, flush: true);
      } else {
        // Single image/composite: auto-split into DSLR Bokeh Background + AI Subject Cutout!
        final flatSrc = p.join(workDir.path, 'parallax_src_$ts.png');
        final srcBytes = await _renderDocumentToPngBytes(
          overrideW: outW,
          overrideH: outH,
          overrideLayers: nonTextLayers,
          overrideBgMode:
              _canvasBgMode == 'transparent' ? 'solid' : _canvasBgMode,
        );
        await File(flatSrc).writeAsBytes(srcBytes, flush: true);
        setState(() {
          _busyProgress = 0.28;
          _statusText = '2.5D Parallax: Extracting foreground subject & clean depth plate...';
        });
        final split = await AiImageService.buildDepthBokehAndSubjectSplit(
          flatSrc,
          bokehSigma: 14.0,
          onProgress: (m, pr) {
            if (mounted) {
              setState(() {
                _statusText = m;
                _busyProgress = 0.28 + pr * 0.30;
              });
            }
          },
        );
        bgPngPath = split.blurredBgPath;
        fgPngPath = split.foregroundSubjectPath;
      }

      if (textLayers.isNotEmpty) {
        midTextPngPath = p.join(workDir.path, 'parallax_txt_$ts.png');
        final txtBytes = await _renderDocumentToPngBytes(
          overrideW: outW,
          overrideH: outH,
          overrideLayers: textLayers,
          overrideBgMode: 'transparent',
          includeGlobalColorGrade: false,
        );
        await File(midTextPngPath).writeAsBytes(txtBytes, flush: true);
      }

      final outDir = FFmpegService.customOutputDir ?? workDir.path;

      if (mode == 'three_tracks') {
        final savedBg = FFmpegService.uniqueOutputPath(
            p.join(outDir, 'parallax_1_bg_$ts.png'));
        final savedFg = FFmpegService.uniqueOutputPath(
            p.join(outDir, 'parallax_3_subject_$ts.png'));
        await File(bgPngPath).copy(savedBg);
        await File(fgPngPath).copy(savedFg);
        await widget.onSendToTimeline(savedBg, addAsOverlay: true);
        if (midTextPngPath != null && File(midTextPngPath).existsSync()) {
          final savedTxt = FFmpegService.uniqueOutputPath(
              p.join(outDir, 'parallax_2_text_$ts.png'));
          await File(midTextPngPath).copy(savedTxt);
          await widget.onSendToTimeline(savedTxt, addAsOverlay: true);
        }
        await widget.onSendToTimeline(savedFg, addAsOverlay: true);
        if (mounted) {
          setState(() {
            _statusText =
                'Sent 2.5D Parallax Depth Planes (BG + Text + Subject) to Video Timeline!';
          });
        }
        return;
      }

      // Render 5-Second 30fps H.264 2.5D Multi-Plane Camera Parallax MP4 via FFmpeg!
      setState(() {
        _busyProgress = 0.68;
        _statusText = 'Rendering 5s 30fps 2.5D Multi-Plane Parallax Video (.mp4)...';
      });
      final mp4Out = FFmpegService.uniqueOutputPath(
        p.join(outDir, 'parallax_25d_$ts.mp4'),
      );

      final inputs = <String>[
        '-y',
        '-loop',
        '1',
        '-t',
        '5',
        '-i',
        bgPngPath,
        if (midTextPngPath != null) ...[
          '-loop',
          '1',
          '-t',
          '5',
          '-i',
          midTextPngPath,
        ],
        '-loop',
        '1',
        '-t',
        '5',
        '-i',
        fgPngPath,
      ];

      final String fc;
      if (midTextPngPath != null) {
        fc =
            "[0:v]scale=${(outW * 1.06).round()}:${(outH * 1.06).round()},crop=$outW:$outH:'(iw-ow)/2':'(ih-oh)/2'[bg];"
            "[1:v]format=rgba,scale='trunc($outW*(1+0.014*t)/2)*2':'trunc($outH*(1+0.014*t)/2)*2':eval=frame[txt];"
            "[2:v]format=rgba,scale='trunc($outW*(1+0.028*t)/2)*2':'trunc($outH*(1+0.028*t)/2)*2':eval=frame[fg];"
            "[bg][txt]overlay='(W-w)/2':'(H-h)/2':format=auto[bgt];"
            "[bgt][fg]overlay='(W-w)/2':'(H-h)/2':format=auto,format=yuv420p[v]";
      } else {
        fc =
            "[0:v]scale=${(outW * 1.06).round()}:${(outH * 1.06).round()},crop=$outW:$outH:'(iw-ow)/2':'(ih-oh)/2'[bg];"
            "[1:v]format=rgba,scale='trunc($outW*(1+0.028*t)/2)*2':'trunc($outH*(1+0.028*t)/2)*2':eval=frame[fg];"
            "[bg][fg]overlay='(W-w)/2':'(H-h)/2':format=auto,format=yuv420p[v]";
      }

      final res = await Process.run(FFmpegService.ffmpegPath, [
        ...inputs,
        '-filter_complex',
        fc,
        '-map',
        '[v]',
        '-r',
        '30',
        '-t',
        '5',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '18',
        '-movflags',
        '+faststart',
        mp4Out,
      ]);

      if (res.exitCode != 0 || !File(mp4Out).existsSync()) {
        throw Exception('FFmpeg 2.5D render failed: ${res.stderr}');
      }

      widget.onImageExported(mp4Out);
      await widget.onSendToTimeline(mp4Out, addAsOverlay: false);
      if (mounted) {
        setState(() {
          _busyProgress = 1.0;
          _statusText =
              'Sent 5s 2.5D Parallax Video "${p.basename(mp4Out)}" directly to Video Timeline!';
        });
      }
    } catch (e) {
      _setStatus('2.5D Parallax Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// FEATURE 4: 1-Click Freeze-Frame Callout / Thumbnail Subject Pop Kit!
  /// Cuts out foreground subject, applies white outer pop stroke + shadow, blurs/dims background, and adds Callout Arrow + Double-Border Headline!
  Future<void> _runOneClickFreezeFrameCalloutKit() async {
    final baseImg = (_selectedLayer != null &&
            _selectedLayer!.type == 'image' &&
            _selectedLayer!.decodedImage != null)
        ? _selectedLayer!
        : _targetImageLayer;
    if (_isBusy || baseImg == null || baseImg.imagePath == null || !File(baseImg.imagePath!).existsSync()) {
      _setStatus('Open or select a video frame / photo layer first to run 1-Click Freeze-Frame Callout!');
      return;
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = 'Freeze-Frame Callout: Cutting out subject & building pop outline...';
    });

    try {
      final cutoutPath = await AiImageService.smartSelectSubjectCutout(
        baseImg.imagePath!,
        onProgress: (m, pr) {
          if (mounted) {
            setState(() {
              _statusText = m;
              _busyProgress = 0.18 + pr * 0.62;
            });
          }
        },
      );
      final cutoutUi = await _decodeFileToUiImage(cutoutPath);
      if (!mounted) {
        cutoutUi?.dispose();
        return;
      }
      if (cutoutUi == null) {
        throw Exception('Could not decode subject cutout PNG.');
      }

      _pushUndo('1-Click Freeze-Frame Callout Kit');
      final ts = DateTime.now().microsecondsSinceEpoch;
      final baseIdx = _layers.indexOf(baseImg);

      // 1. Dim & softly blur original background frame so cutout subject & callout text pop!
      baseImg.smartBlurEnabled = true;
      baseImg.smartBlurSigma = 5.5;

      final dimLayer = PsLayer(
        id: 'ff_dim_$ts',
        name: 'Freeze-Frame Contrast Dim',
        type: 'adjustment',
        adjKind: 'brightness_contrast',
        adjBrightness: -0.18,
        adjContrast: 0.12,
        opacity: 0.85,
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
      );

      // 2. Foreground Subject Pop Layer (Crisp White Outer Stroke + Deep Shadow)
      final subjLayer = baseImg.copy(
        newId: 'ff_subj_$ts',
        newName: '${baseImg.name} (Subject Pop)',
      )
        ..imagePath = cutoutPath
        ..originalImagePath = cutoutPath
        ..decodedImage = cutoutUi
        ..smartBlurEnabled = false
        ..hasMask = false
        ..maskStrokes.clear()
        ..fxStrokeEnabled = true
        ..fxStrokeColor = const Color(0xFFFFFFFF)
        ..fxStrokeWidth = (_docWidth / 190.0).clamp(5.0, 14.0)
        ..fxStrokePosition = 'outside'
        ..dropShadowEnabled = true
        ..dropShadowColor = const Color(0xFF000000)
        ..dropShadowBlur = 28.0
        ..dropShadowOffsetY = 12.0
        ..dropShadowOpacity = 0.82;

      // 3. Callout Pointer Arrow Shape
      final arrowLayer = PsLayer(
        id: 'ff_arr_$ts',
        name: 'Callout Arrow',
        type: 'shape',
        shapeKind: 'arrow',
        x: _docWidth * 0.34,
        y: _docHeight * 0.42,
        width: (_docWidth * 0.13).clamp(110.0, 320.0),
        height: 54.0,
        rotationDeg: 18.0,
        fillColor: const Color(0xFFFACC15),
        hasFill: true,
        strokeColor: const Color(0xFF000000),
        strokeWidth: 6.0,
        dropShadowEnabled: true,
        dropShadowBlur: 14.0,
        dropShadowOpacity: 0.75,
      );

      // 4. Bold Double-Border Callout Title (Ready for Urdu or English!)
      final titleLayer = PsLayer(
        id: 'ff_txt_$ts',
        name: 'Callout Headline',
        type: 'text',
        x: _docWidth * 0.27,
        y: _docHeight * 0.26,
        width: (_docWidth * 0.44).clamp(240.0, 960.0),
        height: 140.0,
        text: 'LOOK HERE!',
        fontSize: (_docHeight * 0.082).clamp(38.0, 128.0),
        fontFamily: _defaultFontFamily,
        fontDisplayName: _defaultFontDisplayName,
        fontPath: _defaultFontPath,
        fontWeightVal: 900,
        isBold: true,
        textColor: const Color(0xFFFACC15),
        strokeColor: const Color(0xFF000000),
        strokeWidth: 7.0,
        textOuterStrokeEnabled: true,
        textOuterStrokeColor: const Color(0xFFFFFFFF),
        textOuterStrokeWidth: 5.0,
        dropShadowEnabled: true,
        dropShadowBlur: 20.0,
        dropShadowOffsetY: 10.0,
        dropShadowOpacity: 0.85,
      );

      setState(() {
        final insertAt = (baseIdx >= 0 ? baseIdx + 1 : _layers.length)
            .clamp(0, _layers.length);
        _layers.insertAll(
            insertAt, [dimLayer, subjLayer, arrowLayer, titleLayer]);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(titleLayer.id);
        _textEditCtrl.text = titleLayer.text;
        _statusText =
            'Freeze-Frame Callout Ready! Double-click headline to type Urdu/English or send straight to Timeline!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Freeze-Frame Callout Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Opens file picker and loads an editable `.fspimg` multi-layer project file!
  Future<void> _loadEditableProject() async {
    if (_isBusy) return;
    if (_hasUnsavedChanges && _hasEditableCanvasContent) {
      final decision = await _showUnsavedCloseDialog(
        title: 'Unsaved Changes Before Opening',
        message:
            'Your current canvas (${_layers.length} layer(s)) has unsaved edits. Save before opening another project?',
        primaryCloseLabel: 'Discard & Open',
        showExport: false,
      );
      if (decision == 'cancel' || decision == null) return;
      if (decision == 'save') {
        final ok = await _saveEditableProject();
        if (!ok) return;
      }
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Editable Image Studio Project (.fspimg)',
      type: FileType.custom,
      allowedExtensions: ['fspimg'],
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    await _loadEditableProjectFromPath(pth, isRecovery: false);
  }

  /// Picks and opens a real Adobe Photoshop (.psd / .psb) template as editable layers!
  Future<void> _pickAndOpenPsdFile() async {
    if (_isBusy) return;
    if (_hasUnsavedChanges && _hasEditableCanvasContent) {
      final decision = await _showUnsavedCloseDialog(
        title: 'Unsaved Changes Before Opening PSD',
        message:
            'Your current canvas (${_layers.length} layer(s)) has unsaved edits. Save before opening a Photoshop (.psd) file?',
        primaryCloseLabel: 'Discard & Open',
        showExport: false,
      );
      if (decision == 'cancel' || decision == null) return;
      if (decision == 'save') {
        final ok = await _saveEditableProject();
        if (!ok) return;
      }
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Adobe Photoshop File (.psd / .psb)',
      type: FileType.custom,
      allowedExtensions: ['psd', 'psb'],
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    await _openPsdFileFromPath(pth);
  }

  Future<ui.Image> _decodePremulRgbaToUiImage(
      Uint8List straightRgba, int w, int h) async {
    final premul = PsdParserService.premultiplyRgba(straightRgba);
    final buf = await ui.ImmutableBuffer.fromUint8List(premul);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return frame.image;
  }

  /// Parses & loads an Adobe Photoshop (.psd / .psb) file into editable PsLayers (Images, Groups, Masks, Editable Text & fx!)
  Future<void> _openPsdFileFromPath(String pth) async {
    if (_isBusy || !File(pth).existsSync()) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.14;
      _statusText = 'Parsing Photoshop file "${p.basename(pth)}"...';
    });

    try {
      final doc = await PsdParserService.parseFile(pth);
      if (!mounted) return;

      double docScale = 1.0;
      int canvasW = doc.width;
      int canvasH = doc.height;
      if (canvasW > 4096 || canvasH > 4096) {
        docScale = 4096.0 / math.max(canvasW, canvasH);
        canvasW = (canvasW * docScale).round().clamp(64, 4096);
        canvasH = (canvasH * docScale).round().clamp(64, 4096);
      }

      final sessionDir = Directory(p.join(
        Directory.systemTemp.path,
        'studio_psd_imports',
        'psd_${DateTime.now().microsecondsSinceEpoch}',
      ));
      if (!sessionDir.existsSync()) sessionDir.createSync(recursive: true);

      final allFonts = _getAvailableSystemAndAppFonts();
      final builtLayers = <PsLayer>[];
      int textLayerCount = 0;

      for (int i = 0; i < doc.layers.length; i++) {
        final pl = doc.layers[i];
        if (mounted && (i % 4 == 0 || i == doc.layers.length - 1)) {
          setState(() {
            _busyProgress =
                (0.24 + (i / math.max(1, doc.layers.length)) * 0.72)
                    .clamp(0.24, 0.96);
            _statusText =
                'Loading PSD layer ${i + 1}/${doc.layers.length}: ${pl.name}...';
          });
        }

        if (pl.kind == 'group') {
          builtLayers.add(PsLayer(
            id: pl.id,
            name: pl.name,
            type: 'group',
            visible: pl.visible,
            locked: pl.locked,
            opacity: pl.opacity,
            blendModeId: pl.blendModeId,
            groupExpanded: pl.groupExpanded,
            x: canvasW / 2.0,
            y: canvasH / 2.0,
            width: canvasW.toDouble(),
            height: canvasH.toDouble(),
          ));
          continue;
        }

        if (pl.kind == 'solid_color' && pl.solidColorValue != null) {
          builtLayers.add(PsLayer(
            id: pl.id,
            name: pl.name,
            type: 'adjustment',
            adjKind: 'solid_color',
            adjColor: Color(pl.solidColorValue!),
            visible: pl.visible,
            locked: pl.locked,
            opacity: pl.opacity,
            blendModeId: pl.blendModeId,
            clippedToBelow: pl.clippedToBelow,
            groupId: pl.groupId,
            x: canvasW / 2.0,
            y: canvasH / 2.0,
            width: canvasW.toDouble(),
            height: canvasH.toDouble(),
          ));
          continue;
        }

        if (pl.kind == 'text' && pl.textData != null) {
          final td = pl.textData!;
          textLayerCount++;

          String fam = _defaultFontFamily;
          String dispName = td.fontName;
          String? fontPath;
          final rawKey = td.fontName
              .toLowerCase()
              .replaceAll(RegExp(r'[\-_]'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final baseKey = rawKey.split(' ').first;
          ({String name, String path, bool isUrdu})? matchedFont;
          for (final f in allFonts) {
            final fl = f.name.toLowerCase();
            if (fl == rawKey || fl.contains(rawKey)) {
              matchedFont = f;
              break;
            }
          }
          if (matchedFont == null && baseKey.length >= 3) {
            for (final f in allFonts) {
              if (f.name.toLowerCase().contains(baseKey)) {
                matchedFont = f;
                break;
              }
            }
          }
          if (matchedFont != null) {
            final loadedFam = await _loadFontFamilyFromFile(matchedFont.path);
            if (loadedFam != null) {
              fam = loadedFam;
              dispName = matchedFont.name;
              fontPath = matchedFont.path;
            }
          }

          final isRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(td.text);
          final align = td.alignIndex == 1
              ? TextAlign.right
              : (td.alignIndex == 2 ? TextAlign.center : TextAlign.left);
          final fx = pl.fx;
          final boxW = (math.max(pl.width, 80) * docScale * 1.15)
              .clamp(80.0, canvasW * 1.5);
          final boxH = (math.max(pl.height, 40) * docScale)
              .clamp(40.0, canvasH * 1.5);

          builtLayers.add(PsLayer(
            id: pl.id,
            name: pl.name,
            type: 'text',
            visible: pl.visible,
            locked: pl.locked,
            opacity: pl.opacity,
            blendModeId: pl.blendModeId,
            clippedToBelow: pl.clippedToBelow,
            groupId: pl.groupId,
            x: (pl.left + pl.width / 2.0) * docScale,
            y: (pl.top + pl.height / 2.0) * docScale,
            width: boxW,
            height: boxH,
            text: td.text,
            fontSize: (td.fontSize * docScale).clamp(8.0, 900.0),
            fontFamily: fam,
            fontDisplayName: dispName,
            fontPath: fontPath,
            fontWeightVal: td.isBold ? 700 : 400,
            isBold: td.isBold,
            isItalic: td.isItalic,
            letterSpacing: (td.letterSpacing * docScale).clamp(-100.0, 150.0),
            lineHeight: td.lineHeight.clamp(0.5, 3.5),
            isRtl: isRtl,
            textAlign: align,
            textColor: Color(td.colorValue),
            strokeColor: Color(fx.strokeColor),
            strokeWidth: fx.strokeEnabled ? (fx.strokeWidth * docScale) : 0.0,
            textGlowEnabled: fx.outerGlowEnabled,
            textGlowColor: Color(fx.outerGlowColor),
            textGlowBlur: fx.outerGlowBlur * docScale,
            textGlowOpacity: fx.outerGlowOpacity,
            dropShadowEnabled: fx.dropShadowEnabled,
            dropShadowColor: Color(fx.dropShadowColor),
            dropShadowBlur: fx.dropShadowBlur * docScale,
            dropShadowOffsetX: fx.dropShadowOffsetX * docScale,
            dropShadowOffsetY: fx.dropShadowOffsetY * docScale,
            dropShadowOpacity: fx.dropShadowOpacity,
            fxColorOverlayEnabled: fx.colorOverlayEnabled,
            fxColorOverlayColor: Color(fx.colorOverlayColor),
            fxColorOverlayOpacity: fx.colorOverlayOpacity,
          ));
          continue;
        }

        if (pl.rgbaPixels != null && pl.width > 0 && pl.height > 0) {
          final uiImg = await _decodePremulRgbaToUiImage(
            pl.rgbaPixels!,
            pl.width,
            pl.height,
          );
          String? savedPngPath;
          try {
            final bd = await uiImg.toByteData(format: ui.ImageByteFormat.png);
            if (bd != null) {
              savedPngPath = p.join(sessionDir.path, 'layer_$i.png');
              await File(savedPngPath)
                  .writeAsBytes(bd.buffer.asUint8List(), flush: true);
            }
          } catch (_) {}

          final fx = pl.fx;
          builtLayers.add(PsLayer(
            id: pl.id,
            name: pl.name,
            type: 'image',
            visible: pl.visible,
            locked: pl.locked,
            opacity: pl.opacity,
            blendModeId: pl.blendModeId,
            clippedToBelow: pl.clippedToBelow,
            groupId: pl.groupId,
            x: (pl.left + pl.width / 2.0) * docScale,
            y: (pl.top + pl.height / 2.0) * docScale,
            width: pl.width * docScale,
            height: pl.height * docScale,
            imagePath: savedPngPath,
            originalImagePath: savedPngPath,
            decodedImage: uiImg,
            dropShadowEnabled: fx.dropShadowEnabled,
            dropShadowColor: Color(fx.dropShadowColor),
            dropShadowBlur: fx.dropShadowBlur * docScale,
            dropShadowOffsetX: fx.dropShadowOffsetX * docScale,
            dropShadowOffsetY: fx.dropShadowOffsetY * docScale,
            dropShadowOpacity: fx.dropShadowOpacity,
            fxStrokeEnabled: fx.strokeEnabled,
            fxStrokeColor: Color(fx.strokeColor),
            fxStrokeWidth: fx.strokeWidth * docScale,
            fxColorOverlayEnabled: fx.colorOverlayEnabled,
            fxColorOverlayColor: Color(fx.colorOverlayColor),
            fxColorOverlayOpacity: fx.colorOverlayOpacity,
          ));
        }
      }

      if (!mounted) return;
      _pushUndo('Open PSD: ${p.basename(pth)}');
      setState(() {
        _docWidth = canvasW;
        _docHeight = canvasH;
        _origDocWidth = canvasW;
        _origDocHeight = canvasH;
        _prevDocWidth = canvasW;
        _prevDocHeight = canvasH;
        _docPresetId = 'custom';
        _customWCtrl.text = '$canvasW';
        _customHCtrl.text = '$canvasH';
        _canvasBgMode = 'transparent';
        _showCheckerboard = true;
        _layers
          ..clear()
          ..addAll(builtLayers);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(_layers.isNotEmpty ? _layers.last.id : null);
        _clearAllSelectionStates();
        _currentProjectPath = null;
        _hasUnsavedChanges = true;
        _autoFitPending = true;
        final warnSuffix =
            doc.warnings.isNotEmpty ? ' • Note: ${doc.warnings.first}' : '';
        _statusText =
            'Opened PSD "${p.basename(pth)}" (${canvasW}×$canvasH • ${_layers.length} layers, $textLayerCount editable text)$warnSuffix';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('PSD Open Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Loads any `.fspimg` file (manual project OR crash auto-save recovery snapshot)!
  Future<void> _loadEditableProjectFromPath(
    String pth, {
    bool isRecovery = false,
  }) async {
    if (_isBusy || !File(pth).existsSync()) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = isRecovery
          ? 'Recovering auto-saved Image Studio project...'
          : 'Opening project ${p.basename(pth)}...';
    });
    try {
      final raw = jsonDecode(await File(pth).readAsString());
      if (raw is! Map) throw Exception('Invalid .fspimg project format.');
      final loadedLayers = <PsLayer>[];
      if (raw['layers'] is List) {
        for (final item in (raw['layers'] as List)) {
          if (item is Map) {
            final l = await PsProjectCodec.layerFromJson(
              Map<String, dynamic>.from(item),
              decodeFile: _decodeFileToUiImage,
            );
            if (l.fontPath != null && File(l.fontPath!).existsSync()) {
              final fam = await _loadFontFamilyFromFile(l.fontPath!);
              if (fam != null) l.fontFamily = fam;
            }
            if (raw['layerExtras'] is Map) {
              final ex = (raw['layerExtras'] as Map)[l.id];
              if (ex is Map) {
                l.textOuterStrokeEnabled = ex['textOuterStrokeEnabled'] == true;
                if (ex['textOuterStrokeColor'] is num) {
                  l.textOuterStrokeColor =
                      Color((ex['textOuterStrokeColor'] as num).toInt());
                }
                if (ex['textOuterStrokeWidth'] is num) {
                  l.textOuterStrokeWidth =
                      (ex['textOuterStrokeWidth'] as num).toDouble();
                }
                if (ex['textBgSkew'] is num) {
                  l.textBgSkew = (ex['textBgSkew'] as num).toDouble();
                }
                if (ex['textBgPadX'] is num) {
                  l.textBgPadX = (ex['textBgPadX'] as num).toDouble();
                }
                if (ex['textBgPadY'] is num) {
                  l.textBgPadY = (ex['textBgPadY'] as num).toDouble();
                }
                if (ex['vectorPenClosed'] is bool) {
                  l.vectorPenClosed = ex['vectorPenClosed'] == true;
                }
                if (ex['vectorPenNodes'] is List) {
                  l.vectorPenNodes = (ex['vectorPenNodes'] as List)
                      .whereType<Map>()
                      .map((m) =>
                          PsPenNode.fromJson(Map<String, dynamic>.from(m)))
                      .toList();
                }
              }
            }
            loadedLayers.add(l);
          }
        }
      }
      String? loadedLutId = raw['selectedLutId']?.toString();
      String? loadedLutPath = raw['customLutPath']?.toString();
      List<double>? loadedLutMat;
      if (loadedLutId != null &&
          loadedLutId.isNotEmpty &&
          loadedLutId != 'custom') {
        try {
          loadedLutPath = await FFmpegService.ensureBuiltInLutFile(loadedLutId);
        } catch (_) {}
      }
      if (loadedLutPath != null &&
          loadedLutPath.isNotEmpty &&
          File(loadedLutPath).existsSync()) {
        loadedLutMat = await FFmpegService.parseCubeLutPreviewMatrix(loadedLutPath);
      } else {
        loadedLutPath = null;
      }

      if (!mounted) {
        for (final l in loadedLayers) {
          l.invalidateMaskCache();
          try {
            l.decodedImage?.dispose();
          } catch (_) {}
          try {
            l.baseMaskImage?.dispose();
          } catch (_) {}
        }
        return;
      }
      _pushUndo(isRecovery ? 'Recover Auto-Save' : 'Load Project');
      setState(() {
        _docWidth = ((raw['docWidth'] as num?)?.toInt() ?? 1920).clamp(64, 4096);
        _docHeight = ((raw['docHeight'] as num?)?.toInt() ?? 1080).clamp(64, 4096);
        _origDocWidth = _docWidth;
        _origDocHeight = _docHeight;
        _prevDocWidth = _docWidth;
        _prevDocHeight = _docHeight;
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _canvasBgMode = (raw['canvasBgMode'] ?? 'transparent').toString();
        _canvasBgColor1 = Color((raw['canvasBgColor1'] as num?)?.toInt() ?? 0xFF0F172A);
        _canvasBgColor2 = Color((raw['canvasBgColor2'] as num?)?.toInt() ?? 0xFF1E1B4B);
        final parsedGradColors = (raw['canvasBgGradColors'] is List)
            ? (raw['canvasBgGradColors'] as List)
                .whereType<num>()
                .map((v) => Color(v.toInt()))
                .toList()
            : <Color>[];
        if (parsedGradColors.length >= 2) {
          _canvasBgGradColors = parsedGradColors;
          final parsedStops = (raw['canvasBgGradStops'] is List)
              ? (raw['canvasBgGradStops'] as List)
                  .whereType<num>()
                  .map((v) => v.toDouble().clamp(0.0, 1.0))
                  .toList()
              : <double>[];
          if (parsedStops.length == _canvasBgGradColors.length) {
            _canvasBgGradStops = parsedStops;
          } else {
            _canvasBgGradStops = List.generate(
              _canvasBgGradColors.length,
              (i) => i / math.max(1, _canvasBgGradColors.length - 1),
            );
          }
        } else {
          _canvasBgGradColors = [_canvasBgColor1, _canvasBgColor2];
          _canvasBgGradStops = [0.0, 1.0];
        }
        _canvasBgGradStyle = (raw['canvasBgGradStyle'] ?? 'linear').toString();
        _canvasBgGradAngleDeg =
            (raw['canvasBgGradAngleDeg'] as num?)?.toDouble() ?? 135.0;
        _canvasBgGradReverse = raw['canvasBgGradReverse'] == true;
        _canvasBgBlur = (raw['canvasBgBlur'] as num?)?.toDouble() ?? 24.0;
        _brightness = (raw['brightness'] as num?)?.toDouble() ?? 0.0;
        _contrast = (raw['contrast'] as num?)?.toDouble() ?? 1.0;
        _saturation = (raw['saturation'] as num?)?.toDouble() ?? 1.0;
        _warmth = (raw['warmth'] as num?)?.toDouble() ?? 0.0;
        _highlights = (raw['highlights'] as num?)?.toDouble() ?? 0.0;
        _shadows = (raw['shadows'] as num?)?.toDouble() ?? 0.0;
        _vignette = (raw['vignette'] as num?)?.toDouble() ?? 0.0;
        _sharpen = (raw['sharpen'] as num?)?.toDouble() ?? 0.0;
        _dehaze = (raw['dehaze'] as num?)?.toDouble() ?? 0.0;
        _noiseReduction = (raw['noiseReduction'] as num?)?.toDouble() ?? 0.0;
        _filmGrain = (raw['filmGrain'] as num?)?.toDouble() ?? 0.0;
        _bloomStrength = (raw['bloomStrength'] as num?)?.toDouble() ?? 0.0;
        _halationStrength = (raw['halationStrength'] as num?)?.toDouble() ?? 0.0;
        _relightEnabled = raw['relightEnabled'] == true;
        _relightX = (raw['relightX'] as num?)?.toDouble() ?? 0.50;
        _relightY = (raw['relightY'] as num?)?.toDouble() ?? 0.30;
        _relightColor = Color((raw['relightColor'] as num?)?.toInt() ?? 0xFFFFD166);
        _relightIntensity = (raw['relightIntensity'] as num?)?.toDouble() ?? 0.45;
        _relightSpread = (raw['relightSpread'] as num?)?.toDouble() ?? 0.55;
        List<double> loadCurve(dynamic v) {
          if (v is List && v.length == 5) {
            return v.map((e) => (e is num ? e.toDouble() : 0.5).clamp(0.0, 1.0)).toList();
          }
          return [0.0, 0.25, 0.50, 0.75, 1.0];
        }
        _curveMaster = loadCurve(raw['curveMaster']);
        _curveR = loadCurve(raw['curveR']);
        _curveG = loadCurve(raw['curveG']);
        _curveB = loadCurve(raw['curveB']);
        _selectedLutId = loadedLutId;
        _customLutPath = loadedLutPath;
        _activeLutMatrix = loadedLutMat;
        _lutIntensity = (raw['lutIntensity'] as num?)?.toDouble() ?? 1.0;
        _hGuides
          ..clear()
          ..addAll(((raw['hGuides'] as List?) ?? const [])
              .whereType<num>()
              .map((n) => n.toDouble()));
        _vGuides
          ..clear()
          ..addAll(((raw['vGuides'] as List?) ?? const [])
              .whereType<num>()
              .map((n) => n.toDouble()));
        for (final oldL in _layers) {
          oldL.invalidateMaskCache();
        }
        _layers
          ..clear()
          ..addAll(loadedLayers);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(_layers.isNotEmpty ? _layers.last.id : null);
        _autoFitPending = true;
        _hasImageAutosaveRecovery = false;
        if (isRecovery) {
          _hasUnsavedChanges = true;
          _statusText =
              'Recovered auto-saved session (${_layers.length} layer(s)) — Save Project (.fspimg) to keep permanently!';
        } else {
          _currentProjectPath = pth;
          if (_linkedTimelinePngPath == null &&
              raw['linkedTimelinePngPath'] is String &&
              File(raw['linkedTimelinePngPath'] as String).existsSync()) {
            _linkedTimelinePngPath = raw['linkedTimelinePngPath'] as String;
          }
          _hasUnsavedChanges = false;
          _statusText =
              'Opened Project "${p.basename(pth)}" (${_layers.length} layers)!';
        }
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Project Open Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Startup Crash / Power-Cut Recovery Dialog when an unsaved Image Studio auto-save is detected!
  Future<void> _promptRecoverUnsavedImageSession() async {
    if (!mounted || !_hasImageAutosaveRecovery) return;
    final dt = _imageAutosaveTime;
    String timeStr = 'recent session';
    if (dt != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      timeStr =
          '${dt.year}-${two(dt.month)}-${two(dt.day)} at ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.restore_rounded, size: 20, color: Color(0xFFFBBF24)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Recover Unsaved Image Project?',
                style: TextStyle(fontSize: 13.5, color: _proText),
              ),
            ),
          ],
        ),
        content: Text(
          'An auto-saved Image Studio session from $timeStr was found (possibly from a crash or power cut).\n\nWould you like to restore all your layers and edits?',
          style: const TextStyle(fontSize: 11.5, color: _proTextMuted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            style: TextButton.styleFrom(foregroundColor: _proDanger),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'versions'),
            child: const Text('All Backups', style: TextStyle(color: _proTextMuted)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'recover'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _proAccent,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.restore_rounded, size: 15),
            label: const Text('Recover Layers'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'recover') {
      await _loadEditableProjectFromPath(
        ProjectRecoveryService.imageAutosavePath,
        isRecovery: true,
      );
    } else if (action == 'versions') {
      await _showImageAutosaveVersionsDialog();
    } else if (action == 'discard') {
      ProjectRecoveryService.clearImageAutosave();
      setState(() {
        _hasImageAutosaveRecovery = false;
        _statusText = 'Discarded previous auto-save recovery.';
      });
    }
  }

  /// Rolling 5-Version Image Studio Auto-Save History Restore Dialog (Matches Video Editor!)
  Future<void> _showImageAutosaveVersionsDialog() async {
    final versions = ProjectRecoveryService.listImageAutosaveVersions();
    if (versions.isEmpty) {
      _setStatus('No Image Studio auto-save backups available yet (auto-saves every 60s).');
      return;
    }
    String fmtDate(DateTime dt) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)}  ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }

    final chosen = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.history_rounded, size: 18, color: _proAccentLight),
            SizedBox(width: 8),
            Text('Restore Image Auto-Save Version',
                style: TextStyle(fontSize: 13.5, color: _proText)),
          ],
        ),
        content: SizedBox(
          width: 410,
          height: 265,
          child: ListView.separated(
            itemCount: versions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final v = versions[i];
              return InkWell(
                onTap: () => Navigator.pop(ctx, v.path),
                borderRadius: BorderRadius.circular(7),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: _proBgCard,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: i == 0 ? _proAccent : _proBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        i == 0 ? Icons.restore_rounded : Icons.schedule_rounded,
                        size: 16,
                        color: i == 0 ? _proAccentLight : _proTextMuted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i == 0
                                  ? 'Latest Backup (${fmtDate(v.savedAt)})'
                                  : 'Backup #${i + 1} (${fmtDate(v.savedAt)})',
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w600,
                                color: _proText,
                              ),
                            ),
                            Text(
                              'Size: ${v.formattedSize}',
                              style: const TextStyle(
                                fontSize: 10.2,
                                color: _proTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          size: 16, color: _proTextMuted),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Close', style: TextStyle(color: _proTextMuted)),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) {
      await _loadEditableProjectFromPath(chosen, isRecovery: true);
    }
  }

  /// Unified Photoshop-Style Unsaved Changes Confirmation Dialog!
  Future<String?> _showUnsavedCloseDialog({
    required String title,
    required String message,
    String primaryCloseLabel = "Don't Save",
    bool showExport = true,
  }) async {
    if (!mounted || _isClosePromptOpen) return 'cancel';
    _isClosePromptOpen = true;
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFFBBF24), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontSize: 13.5, color: _proText)),
              ),
            ],
          ),
          content: Text(
            message,
            style: const TextStyle(
                fontSize: 11.8, color: _proTextMuted, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'close'),
              style: TextButton.styleFrom(foregroundColor: _proDanger),
              child: Text(primaryCloseLabel),
            ),
            if (showExport)
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'export'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _proBorder),
                  foregroundColor: _proText,
                ),
                child: const Text('Export Image'),
              ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, 'save'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _proAccent,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.save_outlined, size: 15),
              label: const Text('Save Project & Close'),
            ),
          ],
        ),
      );
    } finally {
      _isClosePromptOpen = false;
    }
  }

  /// Intercepts Windows Main Window [X] Close Button when user has unsaved Image Studio layers!
  Future<ui.AppExitResponse> _handleWindowCloseRequest() async {
    if (!_hasEditableCanvasContent || !_hasUnsavedChanges) {
      return ui.AppExitResponse.exit;
    }
    if (!mounted) return ui.AppExitResponse.exit;

    final action = await _showUnsavedCloseDialog(
      title: 'Unsaved Image Studio Project',
      message:
          'You have unsaved edits (${_layers.length} layer(s)) in Image Studio.\nWould you like to Save Project (.fspimg) or Export before closing?',
      primaryCloseLabel: 'Close Anyway',
      showExport: true,
    );

    if (action == 'close') {
      ProjectRecoveryService.clearImageAutosave();
      return ui.AppExitResponse.exit;
    }
    if (action == 'save') {
      final saved = await _saveEditableProject();
      return saved ? ui.AppExitResponse.exit : ui.AppExitResponse.cancel;
    }
    if (action == 'export') {
      await _openProExportDialogAndSave();
      return ui.AppExitResponse.cancel;
    }
    return ui.AppExitResponse.cancel;
  }

  /// Intercepts Image Studio's Top-Right [X] Button so accidental clicks never lose layers!
  Future<void> _handleStudioCloseButton() async {
    if (_isBusy) return;
    if (!_hasEditableCanvasContent || !_hasUnsavedChanges) {
      widget.onClose();
      return;
    }

    final action = await _showUnsavedCloseDialog(
      title: 'Save Image Project Before Closing?',
      message:
          'You have unsaved work (${_layers.length} layer(s)) in Image Studio.\nSave as editable project (.fspimg) so you can continue editing later?',
      primaryCloseLabel: "Don't Save",
      showExport: true,
    );

    if (!mounted) return;
    if (action == 'close') {
      ProjectRecoveryService.clearImageAutosave();
      widget.onClose();
    } else if (action == 'save') {
      final saved = await _saveEditableProject();
      if (saved && mounted) widget.onClose();
    } else if (action == 'export') {
      await _openProExportDialogAndSave();
    }
  }

  /// Returns all unlocked, alignable child layers belonging to [group].
  List<PsLayer> _getAlignableChildrenOfGroup(PsLayer group) {
    if (group.type != 'group') return const [];
    return _layers
        .where((l) =>
            l.groupId == group.id &&
            !l.locked &&
            l.type != 'group' &&
            l.type != 'adjustment' &&
            (l.type != 'paint' || l.paintStrokes.isNotEmpty) &&
            l.type != 'gradient')
        .toList();
  }

  /// Returns all styleable child layers belonging to [group] (for Group Layer Styles `fx`).
  List<PsLayer> _getStyleableChildrenOfGroup(PsLayer group) {
    if (group.type != 'group') return const [];
    return _layers
        .where((l) =>
            l.groupId == group.id &&
            l.type != 'group' &&
            l.type != 'adjustment')
        .toList();
  }

  /// Propagates a Group Folder's Layer Styles (`fx`) onto every styleable layer inside that group.
  void _propagateGroupFxToChildren(PsLayer group, {bool includeBlendMode = false}) {
    if (group.type != 'group') return;
    for (final child in _getStyleableChildrenOfGroup(group)) {
      child.copyFxFrom(group, includeBlending: false);
      if (includeBlendMode) {
        child.blendModeId = group.blendModeId;
      }
    }
  }

  /// Computes the axis-aligned bounding box in Document coordinates for [l] (accounts for rotation!).
  Rect _getLayerAxisAlignedDocBounds(PsLayer l) {
    final sz = _getEffectiveLayerBoxSize(l);
    final hw = sz.width * 0.5;
    final hh = sz.height * 0.5;
    if (l.rotationDeg.abs() <= 0.01) {
      return Rect.fromLTRB(l.x - hw, l.y - hh, l.x + hw, l.y + hh);
    }
    final rad = l.rotationDeg * math.pi / 180.0;
    final c = math.cos(rad).abs();
    final s = math.sin(rad).abs();
    final rx = hw * c + hh * s;
    final ry = hw * s + hh * c;
    return Rect.fromLTRB(l.x - rx, l.y - ry, l.x + rx, l.y + ry);
  }

  /// Photoshop-Exact Alignment & Distribution Engine (Supports Single Layers, Multi-Select & Group Folders!):
  /// - Each selected Group Folder moves as ONE cohesive unit (preserving internal relative spacing of its children!).
  /// - Honors user choice `_alignTargetMode`:
  ///   - `'canvas'`: Aligns & distributes selected layer(s) / group(s) relative to the full Document Canvas!
  ///   - `'selection'`: Aligns & distributes 2+ selected layers/groups relative to each other (1 unit falls back to Canvas).
  void _alignSelectedLayers(String mode) {
    final ids = <String>{..._selectedLayerIds};
    if (ids.isEmpty && _selectedLayerId != null) ids.add(_selectedLayerId!);

    // 1. Collect Group Units first so children of a selected group move together as 1 unit (never double-counted!)
    final selectedGroupIds = <String>{};
    final units = <({String label, List<PsLayer> members, Rect bounds})>[];

    for (final l in _layers) {
      if (ids.contains(l.id) && l.type == 'group' && !l.locked) {
        selectedGroupIds.add(l.id);
        final children = _getAlignableChildrenOfGroup(l);
        if (children.isEmpty) continue;
        double minL = double.infinity, maxR = -double.infinity;
        double minT = double.infinity, maxB = -double.infinity;
        for (final c in children) {
          final b = _getLayerAxisAlignedDocBounds(c);
          minL = math.min(minL, b.left);
          maxR = math.max(maxR, b.right);
          minT = math.min(minT, b.top);
          maxB = math.max(maxB, b.bottom);
        }
        units.add((
          label: l.name,
          members: children,
          bounds: Rect.fromLTRB(minL, minT, maxR, maxB),
        ));
      }
    }

    // 2. Collect standalone selected layers not already owned by a selected group
    for (final l in _layers) {
      if (!ids.contains(l.id) || l.locked) continue;
      if (l.type == 'group' ||
          l.type == 'adjustment' ||
          l.type == 'gradient' ||
          (l.type == 'paint' && l.paintStrokes.isEmpty)) {
        continue;
      }
      if (l.groupId != null && selectedGroupIds.contains(l.groupId)) continue;
      units.add((
        label: l.name,
        members: [l],
        bounds: _getLayerAxisAlignedDocBounds(l),
      ));
    }

    if (units.isEmpty) {
      _setStatus(
          selectedGroupIds.isNotEmpty
              ? 'Selected Group has no unlocked movable layers to align.'
              : 'Select 1 or more layers (or a Group Folder) to Align / Distribute.');
      return;
    }

    final bool alignToCanvas =
        _alignTargetMode == 'canvas' || units.length == 1;

    if ((mode == 'dist_h' || mode == 'dist_v') &&
        !alignToCanvas &&
        units.length < 3) {
      _setStatus(
          'Select 3+ layers/groups to distribute between items, or switch "Align To: Canvas" for 2 items.');
      return;
    }
    if ((mode == 'dist_h' || mode == 'dist_v') &&
        alignToCanvas &&
        units.length < 2) {
      _setStatus(
          'Select 2+ layers/groups (Shift+Click / Ctrl+Click) to distribute across Canvas.');
      return;
    }

    void moveUnitBy(List<PsLayer> members, double dx, double dy) {
      if (dx.abs() < 0.0001 && dy.abs() < 0.0001) return;
      for (final m in members) {
        m.x += dx;
        m.y += dy;
        if (m.type == 'paint') _shiftLayerPaintStrokes(m, dx, dy);
        if (m.hasMask && m.maskLinked) _shiftLayerMaskStrokes(m, dx, dy);
      }
    }

    _pushUndo('Align: $mode (${alignToCanvas ? "Canvas" : "Layers"})');
    setState(() {
      if (alignToCanvas) {
        // ALIGN / DISTRIBUTE UNITS RELATIVE TO FULL CANVAS (0.._docWidth, 0.._docHeight)
        if (mode == 'dist_h') {
          units.sort((a, b) => a.bounds.center.dx.compareTo(b.bounds.center.dx));
          double sumW = 0.0;
          for (final u in units) {
            sumW += u.bounds.width;
          }
          final gap = (_docWidth - sumW) / (units.length + 1);
          double cursor = gap;
          for (final u in units) {
            final targetLeft = cursor;
            moveUnitBy(u.members, targetLeft - u.bounds.left, 0.0);
            cursor += u.bounds.width + gap;
          }
        } else if (mode == 'dist_v') {
          units.sort((a, b) => a.bounds.center.dy.compareTo(b.bounds.center.dy));
          double sumH = 0.0;
          for (final u in units) {
            sumH += u.bounds.height;
          }
          final gap = (_docHeight - sumH) / (units.length + 1);
          double cursor = gap;
          for (final u in units) {
            final targetTop = cursor;
            moveUnitBy(u.members, 0.0, targetTop - u.bounds.top);
            cursor += u.bounds.height + gap;
          }
        } else {
          for (final u in units) {
            double dx = 0.0, dy = 0.0;
            switch (mode) {
              case 'left':
                dx = -u.bounds.left;
                break;
              case 'center_h':
                dx = (_docWidth * 0.5) - u.bounds.center.dx;
                break;
              case 'right':
                dx = _docWidth - u.bounds.right;
                break;
              case 'top':
                dy = -u.bounds.top;
                break;
              case 'center_v':
                dy = (_docHeight * 0.5) - u.bounds.center.dy;
                break;
              case 'bottom':
                dy = _docHeight - u.bounds.bottom;
                break;
            }
            moveUnitBy(u.members, dx, dy);
          }
        }
      } else {
        // ALIGN / DISTRIBUTE UNITS RELATIVE TO OVERALL SELECTION BOUNDING BOX
        double minL = double.infinity, maxR = -double.infinity;
        double minT = double.infinity, maxB = -double.infinity;
        for (final u in units) {
          minL = math.min(minL, u.bounds.left);
          maxR = math.max(maxR, u.bounds.right);
          minT = math.min(minT, u.bounds.top);
          maxB = math.max(maxB, u.bounds.bottom);
        }
        final midX = (minL + maxR) * 0.5;
        final midY = (minT + maxB) * 0.5;

        if (mode == 'dist_h' && units.length >= 3) {
          units.sort((a, b) => a.bounds.center.dx.compareTo(b.bounds.center.dx));
          final startX = units.first.bounds.center.dx;
          final endX = units.last.bounds.center.dx;
          final step = (endX - startX) / (units.length - 1);
          for (int k = 1; k < units.length - 1; k++) {
            final targetCx = startX + step * k;
            moveUnitBy(units[k].members, targetCx - units[k].bounds.center.dx, 0.0);
          }
        } else if (mode == 'dist_v' && units.length >= 3) {
          units.sort((a, b) => a.bounds.center.dy.compareTo(b.bounds.center.dy));
          final startY = units.first.bounds.center.dy;
          final endY = units.last.bounds.center.dy;
          final step = (endY - startY) / (units.length - 1);
          for (int k = 1; k < units.length - 1; k++) {
            final targetCy = startY + step * k;
            moveUnitBy(units[k].members, 0.0, targetCy - units[k].bounds.center.dy);
          }
        } else {
          for (final u in units) {
            double dx = 0.0, dy = 0.0;
            switch (mode) {
              case 'left':
                dx = minL - u.bounds.left;
                break;
              case 'center_h':
                dx = midX - u.bounds.center.dx;
                break;
              case 'right':
                dx = maxR - u.bounds.right;
                break;
              case 'top':
                dy = minT - u.bounds.top;
                break;
              case 'center_v':
                dy = midY - u.bounds.center.dy;
                break;
              case 'bottom':
                dy = maxB - u.bounds.bottom;
                break;
            }
            moveUnitBy(u.members, dx, dy);
          }
        }
      }

      final refLabel = alignToCanvas ? 'Canvas' : 'Selected Layers';
      if (selectedGroupIds.isNotEmpty && units.length == 1) {
        _statusText =
            'Aligned Group "${units.first.label}" (${units.first.members.length} layers) to $refLabel ($mode)';
      } else {
        _statusText =
            'Aligned ${units.length} item(s) to $refLabel ($mode)';
      }
    });
    _scheduleCanvasTick();
  }

  /// Toggles Perspective / Free Distort Mode (Ctrl+T) on the selected layer!
  void _togglePerspectiveMode([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null ||
        l.type == 'group' ||
        l.type == 'paint' ||
        l.type == 'gradient' ||
        l.type == 'adjustment') {
      _setStatus('Select an Image, Text, Shape, or Smart Object layer for Perspective / Free Distort.');
      return;
    }
    setState(() {
      _setSingleLayerSelection(l.id);
      _activeTool = PsTool.move;
      _showTransformControls = true;
      _transformHandlesDismissed = false;
      _perspectiveEditMode = !_perspectiveEditMode;
      if (_perspectiveEditMode) {
        _beginTransformSessionIfNeeded(l);
      }
      if (_perspectiveEditMode && l.perspectiveCorners == null) {
        final sz = _getEffectiveLayerBoxSize(l);
        final hw = sz.width * 0.5;
        final hh = sz.height * 0.5;
        l.perspectiveCorners = [
          Offset(-hw, -hh), // TL
          Offset(hw, -hh),  // TR
          Offset(hw, hh),   // BR
          Offset(-hw, hh),  // BL
        ];
      }
      _statusText = _perspectiveEditMode
          ? 'Perspective / Free Distort ON — Drag any of the 4 golden corners independently!'
          : 'Perspective / Free Distort Mode OFF';
    });
    _scheduleCanvasTick();
  }

  /// Magic Wand Click Handler (W)
  Future<void> _runMagicWandAt(Offset docPt) async {
    if (_isBusy || _layers.isEmpty) return;
    try {
      const sampleW = 512;
      final sampleH = math
          .max(64, (sampleW * _docHeight / math.max(1, _docWidth)).round())
          .clamp(64, 1024);
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, sampleW.toDouble(), sampleH.toDouble()));
      c.scale(sampleW / _docWidth, sampleH / _docHeight);
      final painter = _PsDocumentPainter(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers,
        getActiveStroke: () => null,
        getActiveStrokeLayerId: () => null,
        getActiveStrokeOnMask: () => false,
        showMaskOverlay: false,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgGradColors: _canvasBgGradColors,
        canvasBgGradStops: _canvasBgGradStops,
        canvasBgGradStyle: _canvasBgGradStyle,
        canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
        canvasBgGradReverse: _canvasBgGradReverse,
        canvasBgBlur: _canvasBgBlur,
        showCheckerboard: false,
        colorMatrix: _buildGlobalColorMatrix(),
        vignette: 0.0,
        showBeforeOriginal: false,
        selectedLayerId: null,
        selectionRect: null,
        marqueeIsEllipse: false,
        penNodes: const [],
        penPathClosed: false,
        penSelectedNodeIdx: null,
        getPenHoverPt: () => null,
        penHoverClosesPath: false,
        showGuides: false,
        hGuides: const [],
        vGuides: const [],
        showCropOverlay: false,
        cropTop: 0,
        cropBottom: 0,
        cropLeft: 0,
        cropRight: 0,
        gradPreviewStart: null,
        gradPreviewEnd: null,
        gradPreviewC1: _activeColor,
        gradPreviewC2: _secondaryColor,
      );
      painter.paint(c, Size(_docWidth.toDouble(), _docHeight.toDouble()));
      final pic = rec.endRecording();
      final img = await pic.toImage(sampleW, sampleH);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      pic.dispose();
      if (bd == null) return;

      final res = await PsMagicWandEngine.selectAt(
        rgbaPixels: bd,
        sampleW: sampleW,
        sampleH: sampleH,
        docWidth: _docWidth,
        docHeight: _docHeight,
        docPoint: docPt,
        tolerance: _wandTolerance,
        contiguous: _wandContiguous,
      );
      if (mounted) {
        setState(() {
          _disposeWandResult();
          _wandResult = res;
          _selectionRect = res?.docBounds;
          _statusText = res == null
              ? 'Magic Wand: No matching region found.'
              : 'Magic Wand selected region (Tolerance: $_wandTolerance) — Mask Inside, Cut Out, or Clear!';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Magic Wand Error: $e');
    }
  }

  /// Applies active Magic Wand pixel selection as a crisp Non-Destructive Layer Mask!
  Future<void> _applyMagicWandAsMask({required bool keepInside}) async {
    final wand = _wandResult;
    final layer = _selectedLayer ?? _targetImageLayer;
    if (wand == null || layer == null || layer.type == 'group') {
      _setStatus('Click on canvas with Magic Wand (W) first.');
      return;
    }
    _pushUndo(keepInside ? 'Magic Wand Keep Inside' : 'Magic Wand Cut Out');
    try {
      // Bake exact pixel-accurate mask bitmap from wand.maskImage directly into layer's baked mask!
      final w = _docWidth.clamp(64, 4096);
      final h = _docHeight.clamp(64, 4096);
      final rec = ui.PictureRecorder();
      final docRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, docRect);
      if (keepInside) {
        // Reveal ONLY inside wand selection
        c.drawImageRect(
          wand.maskImage,
          Rect.fromLTWH(0, 0, wand.maskImage.width.toDouble(),
              wand.maskImage.height.toDouble()),
          docRect,
          Paint()..filterQuality = FilterQuality.medium,
        );
      } else {
        // White everywhere EXCEPT erase inside wand selection
        c.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
        c.drawImageRect(
          wand.maskImage,
          Rect.fromLTWH(0, 0, wand.maskImage.width.toDouble(),
              wand.maskImage.height.toDouble()),
          docRect,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..filterQuality = FilterQuality.medium,
        );
      }
      final pic = rec.endRecording();
      final baked = await pic.toImage(w, h);
      pic.dispose();

      // Render raw unstyled layer geometry + mask so live Opacity, Blend Mode, FX & Smart Filters stay non-destructive!
      final cleanLayer = layer.copy()
        ..opacity = 1.0
        ..blendModeId = 'normal'
        ..groupId = null
        ..clearAllFx()
        ..clearSmartFilters();
      final renderedBytes = await _renderDocumentToPngBytes(
        overrideLayers: [cleanLayer],
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      final codec = await ui.instantiateImageCodec(renderedBytes);
      final baseFrame = await codec.getNextFrame();
      codec.dispose();

      final compRec = ui.PictureRecorder();
      final compC = Canvas(compRec, docRect);
      compC.saveLayer(docRect, Paint());
      compC.drawImage(baseFrame.image, Offset.zero, Paint());
      compC.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
      compC.drawImage(baked, Offset.zero, Paint());
      compC.restore();
      compC.restore();
      final compPic = compRec.endRecording();
      final finalImg = await compPic.toImage(w, h);
      final finalBd = await finalImg.toByteData(format: ui.ImageByteFormat.png);
      baseFrame.image.dispose();
      baked.dispose();
      compPic.dispose();

      if (finalBd == null || !mounted) {
        finalImg.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_wand_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(finalBd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        finalImg.dispose();
        return;
      }
      setState(() {
        layer.type = 'image';
        layer.imagePath = outPath;
        layer.decodedImage = finalImg;
        layer.x = _docWidth / 2.0;
        layer.y = _docHeight / 2.0;
        layer.width = _docWidth.toDouble();
        layer.height = _docHeight.toDouble();
        layer.scale = 1.0;
        layer.rotationDeg = 0.0;
        layer.flipH = false;
        layer.flipV = false;
        layer.anchorX = 0.0;
        layer.anchorY = 0.0;
        layer.perspectiveCorners = null;
        layer.hasMask = false;
        layer.maskInverted = false;
        layer.baseMaskImage = null;
        layer.baseMaskPath = null;
        layer.maskStrokes.clear();
        layer.invalidateMaskCache();
        _disposeWandResult();
        _selectionRect = null;
        _statusText = keepInside
            ? 'Magic Wand Kept Selected Area!'
            : 'Magic Wand Cut Out Selected Area!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Magic Wand Apply Error: $e');
    }
  }


  // ===========================================================================
  // 9 NEW PHOTOSHOP TOOLS HANDLERS (Lasso, Paint Bucket, Blur/Sharpen, Dodge,
  // Burn, Sponge, Smudge, Clipping Frame Placeholder & Measure/Straighten!)
  // ===========================================================================
  bool get _isExtraPixelBrushTool =>
      _activeTool == PsTool.blurBrush ||
      _activeTool == PsTool.dodge ||
      _activeTool == PsTool.burn ||
      _activeTool == PsTool.sponge ||
      _activeTool == PsTool.smudge ||
      _activeTool == PsTool.liquify;

  /// Applies Freehand Lasso polygon (_lassoPoints) as a Non-Destructive Layer Mask!
  void _applyLassoAsMask({required bool keepInside}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or select a layer first.');
      return;
    }
    if (_lassoPoints.length < 3) {
      _setStatus('Draw a Freehand Lasso selection (L) on canvas first.');
      return;
    }
    final effKeepInside = _selectionInverted ? !keepInside : keepInside;
    _pushUndo(effKeepInside ? 'Lasso Keep Inside' : 'Lasso Cut Out');
    final pts = List<Offset>.from(_lassoPoints);
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      layer.maskDisabled = false;
      if (effKeepInside) {
        layer.maskInverted = true;
        layer.maskStrokes.clear();
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: true,
          isFilledShape: true,
          feather: _brushFeather,
        ));
      } else {
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: false,
          isFilledShape: true,
          feather: _brushFeather,
        ));
      }
      layer.invalidateMaskCache();
      _lassoPoints.clear();
      _lassoClosed = false;
      _selectionInverted = false;
      _editingMask = true;
      _statusText = effKeepInside
          ? 'Applied Lasso Cutout Mask (Kept Inside)!'
          : 'Masked Out Lasso Region (Non-Destructive)!';
    });
    _scheduleCanvasTick();
  }

  /// Converts active Lasso polygon into a solid editable Vector Shape Layer!
  void _convertLassoToShape() {
    if (_lassoPoints.length < 3) return;
    _pushUndo('Lasso to Shape');
    double minX = _lassoPoints.first.dx, maxX = minX;
    double minY = _lassoPoints.first.dy, maxY = minY;
    for (final pt in _lassoPoints) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    final relPts =
        _lassoPoints.map((pt) => Offset(pt.dx - cx, pt.dy - cy)).toList();
    final shp = PsLayer(
      id: 'lasso_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Lasso Shape',
      type: 'shape',
      x: cx,
      y: cy,
      width: math.max(20.0, maxX - minX),
      height: math.max(20.0, maxY - minY),
      shapeKind: 'polygon',
      fillColor: _activeColor,
      hasFill: true,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      customPolygonPts: relPts,
    );
    setState(() {
      _layers.add(shp);
      _setSingleLayerSelection(shp.id);
      _lassoPoints.clear();
      _lassoClosed = false;
      _activeTool = PsTool.move;
      _statusText = 'Created Vector Shape from Lasso Selection!';
    });
    _scheduleCanvasTick();
  }

  /// Paint Bucket Flood Fill (K): fills matching pixel region on selected Image Layer,
  /// OR fills selected Shape Layer, OR creates a filled raster layer if canvas is empty!
  Future<void> _runPaintBucketAt(Offset docPt) async {
    if (_isBusy) return;
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'shape' && !sel.locked) {
      _pushUndo('Paint Bucket Fill Shape');
      setState(() {
        sel.fillColor = _activeColor;
        sel.hasFill = true;
        _statusText =
            'Filled "${sel.name}" with ${ColorUtils.toHex(_activeColor)}!';
      });
      _scheduleCanvasTick();
      return;
    }

    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      final rec = ui.PictureRecorder();
      final r = Rect.fromLTWH(0, 0, _docWidth.toDouble(), _docHeight.toDouble());
      Canvas(rec, r).drawRect(
        r,
        Paint()..color = _activeColor.withOpacity(_brushOpacity.clamp(0.05, 1.0)),
      );
      final pic = rec.endRecording();
      final img = await pic.toImage(_docWidth, _docHeight);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      pic.dispose();
      if (bd == null || !mounted) {
        img.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_fill_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        img.dispose();
        return;
      }
      _pushUndo('Paint Bucket Fill Canvas');
      final layer = PsLayer(
        id: 'fill_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Color Fill (${ColorUtils.toHex(_activeColor)})',
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
        imagePath: outPath,
        originalImagePath: outPath,
        decodedImage: img,
      );
      setState(() {
        _layers.add(layer);
        _setSingleLayerSelection(layer.id);
        _statusText = 'Filled new layer with ${ColorUtils.toHex(_activeColor)}!';
      });
      _scheduleCanvasTick();
      return;
    }

    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());
    final loc = _docToLayerLocal(target, docPt);
    final lx = target.flipH ? -loc.dx : loc.dx;
    final ly = target.flipV ? -loc.dy : loc.dy;
    final imgPt = Offset(
      (lx + target.width * target.scale.abs() * 0.5) * sx,
      (ly + target.height * target.scale.abs() * 0.5) * sy,
    );

    setState(() {
      _isBusy = true;
      _busyProgress = 0.45;
      _statusText = 'Paint Bucket filling region...';
    });
    try {
      final updated = await PsExtraPixelToolsEngine.applyPaintBucket(
        sourceImage: srcImg,
        imgPixelPoint: imgPt,
        fillColor: _activeColor,
        tolerance: _bucketTolerance,
        contiguous: _bucketContiguous,
        opacity: _brushOpacity,
      );
      final bd = await updated.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) {
        if (!identical(updated, srcImg)) updated.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_bucket_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        if (!identical(updated, srcImg)) updated.dispose();
        return;
      }
      _pushUndo('Paint Bucket Fill');
      setState(() {
        target.imagePath = outPath;
        target.decodedImage = updated;
        _statusText =
            'Paint Bucket filled with ${ColorUtils.toHex(_activeColor)} (Ctrl+Z Undo)';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Paint Bucket Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Commits Blur/Sharpen (R), Dodge (O), Burn (Shift+O), Sponge (Shift+S), or Smudge (N) brush stroke!
  Future<void> _commitExtraPixelBrushStroke() async {
    if (_retouchLivePoints.isEmpty) return;
    final pts = List<Offset>.from(_retouchLivePoints);
    _retouchLivePoints.clear();

    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _setStatus('Open or select an Image layer first to use this brush tool.');
      return;
    }

    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());
    final imgPts = pts.map((docPt) {
      final loc = _docToLayerLocal(target, docPt);
      final lx = target.flipH ? -loc.dx : loc.dx;
      final ly = target.flipV ? -loc.dy : loc.dy;
      return Offset(
        (lx + target.width * target.scale.abs() * 0.5) * sx,
        (ly + target.height * target.scale.abs() * 0.5) * sy,
      );
    }).toList();
    final radiusImgPx = (_brushSize * 0.5) * ((sx + sy) * 0.5);

    final toolLabel = switch (_activeTool) {
      PsTool.blurBrush => _blurBrushIsSharpen ? 'Sharpen Brush' : 'Blur Brush',
      PsTool.dodge => 'Dodge Brush',
      PsTool.burn => 'Burn Brush',
      PsTool.sponge => _spongeSaturate ? 'Sponge Saturate' : 'Sponge Desaturate',
      PsTool.smudge => 'Smudge Brush',
      PsTool.liquify => 'Liquify (${_liquifyMode.toUpperCase()})',
      _ => 'Retouch Brush',
    };

    setState(() {
      _isBusy = true;
      _busyProgress = 0.45;
      _statusText = 'Applying $toolLabel...';
    });
    try {
      ui.Image updated;
      switch (_activeTool) {
        case PsTool.blurBrush:
          updated = await PsExtraPixelToolsEngine.applyBlurOrSharpenBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
            isSharpen: _blurBrushIsSharpen,
          );
          break;
        case PsTool.dodge:
        case PsTool.burn:
          updated = await PsExtraPixelToolsEngine.applyDodgeOrBurnBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            exposure: _pixelBrushStrength,
            isBurn: _activeTool == PsTool.burn,
            range: _dodgeBurnRange,
          );
          break;
        case PsTool.sponge:
          updated = await PsExtraPixelToolsEngine.applySpongeBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
            saturate: _spongeSaturate,
          );
          break;
        case PsTool.smudge:
          updated = await PsExtraPixelToolsEngine.applySmudgeBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
          );
          break;
        case PsTool.liquify:
          updated = await _PsLiquifyEngine.applyLiquifyWarp(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
            mode: _liquifyMode,
          );
          break;
        default:
          return;
      }

      final bd = await updated.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) {
        if (!identical(updated, srcImg)) updated.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_pxtool_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        if (!identical(updated, srcImg)) updated.dispose();
        return;
      }
      _pushUndo(toolLabel);
      setState(() {
        target.imagePath = outPath;
        target.decodedImage = updated;
        _statusText = '$toolLabel applied! (Ctrl+Z Undo)';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('$toolLabel Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  bool _isFrameLayer(PsLayer? l) =>
      l != null &&
      l.type == 'shape' &&
      (l.id.startsWith('frm_') || l.name.startsWith('Frame ('));

  /// Clips an ALREADY EXISTING image layer on the canvas (e.g. AI Gen / opened photo) directly inside [frameLayer]!
  Future<void> _clipExistingImageIntoFrame(PsLayer frameLayer) async {
    final candidates = _layers
        .where((l) =>
            l.type == 'image' &&
            l.decodedImage != null &&
            l.id != frameLayer.id)
        .toList()
        .reversed
        .toList();
    if (candidates.isEmpty) {
      _setStatus(
          'No existing image layer on canvas — click "Place Photo from PC" instead!');
      return;
    }

    PsLayer? chosen = candidates.first;
    if (candidates.length > 1) {
      chosen = await showDialog<PsLayer?>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: Text(
            'Choose Image for "${frameLayer.name}"',
            style: const TextStyle(fontSize: 13, color: _proText),
          ),
          content: SizedBox(
            width: 300,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: candidates.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, idx) {
                final item = candidates[idx];
                return InkWell(
                  onTap: () => Navigator.pop(ctx, item),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: _proBgCard,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _proBorderSubtle),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: RawImage(
                            image: item.decodedImage,
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: _proText),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel',
                  style: TextStyle(color: _proTextMuted)),
            ),
          ],
        ),
      );
    }
    if (chosen == null || !mounted) return;

    final img = chosen.decodedImage!;
    _pushUndo('Place Canvas Image in Frame');
    final fW = (frameLayer.width * frameLayer.scale).abs();
    final fH = (frameLayer.height * frameLayer.scale).abs();
    final coverScale = math.max(
      fW / math.max(1, img.width),
      fH / math.max(1, img.height),
    );
    setState(() {
      chosen!.visible = true;
      chosen.clippedToBelow = true;
      chosen.x = frameLayer.x;
      chosen.y = frameLayer.y;
      chosen.width = img.width * coverScale;
      chosen.height = img.height * coverScale;
      chosen.scale = 1.0;
      chosen.rotationDeg = 0.0;
      chosen.groupId = frameLayer.groupId;

      _layers.remove(chosen);
      final fIdx = _layers.indexOf(frameLayer);
      if (fIdx != -1) {
        _layers.insert(fIdx + 1, chosen);
      } else {
        _layers.add(chosen);
      }
      _sanitizeClippingMasks();
      _setSingleLayerSelection(chosen.id);
      _activeTool = PsTool.move;
      _statusText =
          'Placed "${chosen.name}" inside "${frameLayer.name}"! Drag or resize photo freely inside the frame.';
    });
    _scheduleCanvasTick();
  }

  /// Frame Tool (F): Imports any photo and auto-clips it cleanly inside the selected Frame Shape layer!
  Future<void> _placePhotoIntoSelectedFrame([PsLayer? frameLayer]) async {
    final targetFrame = frameLayer ?? _selectedLayer;
    if (targetFrame == null || targetFrame.type != 'shape') {
      _setStatus('Draw or select a Frame Shape layer first (Frame Tool F).');
      return;
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Place Photo Inside "${targetFrame.name}"',
      type: FileType.image,
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    final img = await _decodeFileToUiImage(pth);
    if (img == null || !mounted) return;

    _pushUndo('Place Photo in Frame');
    final fW = (targetFrame.width * targetFrame.scale).abs();
    final fH = (targetFrame.height * targetFrame.scale).abs();
    final coverScale = math.max(
      fW / math.max(1, img.width),
      fH / math.max(1, img.height),
    );
    final photoLayer = PsLayer(
      id: 'frmimg_${DateTime.now().microsecondsSinceEpoch}',
      name: '${p.basenameWithoutExtension(pth)} (In Frame)',
      type: 'image',
      clippedToBelow: true,
      x: targetFrame.x,
      y: targetFrame.y,
      width: img.width * coverScale,
      height: img.height * coverScale,
      imagePath: pth,
      originalImagePath: pth,
      decodedImage: img,
    );
    setState(() {
      final fIdx = _layers.indexOf(targetFrame);
      if (fIdx != -1) {
        _layers.insert(fIdx + 1, photoLayer);
      } else {
        _layers.add(photoLayer);
      }
      _sanitizeClippingMasks();
      _setSingleLayerSelection(photoLayer.id);
      _activeTool = PsTool.move;
      _statusText =
          'Placed photo inside "${targetFrame.name}"! Drag or resize photo freely inside the frame.';
    });
    _scheduleCanvasTick();
  }

  /// Ruler / Measure Tool (Shift+I): 1-Click Straighten active layer by measured horizon angle!
  void _straightenLayerFromMeasure() {
    if (_measureStartDoc == null || _measureEndDoc == null) {
      _setStatus('Drag along a tilted horizon line with Measure Tool (Shift+I) first.');
      return;
    }
    final delta = _measureEndDoc! - _measureStartDoc!;
    if (delta.distance < 6.0) return;
    double angleDeg = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
    if (angleDeg > 45 && angleDeg <= 135) {
      angleDeg -= 90.0;
    } else if (angleDeg < -45 && angleDeg >= -135) {
      angleDeg += 90.0;
    } else if (angleDeg > 135) {
      angleDeg -= 180.0;
    } else if (angleDeg < -135) {
      angleDeg += 180.0;
    }
    final sel = _selectedLayer ?? _targetImageLayer;
    if (sel == null || sel.locked) {
      _setStatus('Select a layer to straighten.');
      return;
    }
    _pushUndo('Straighten Layer');
    setState(() {
      sel.rotationDeg = ((sel.rotationDeg - angleDeg + 180) % 360) - 180;
      _measureStartDoc = null;
      _measureEndDoc = null;
      _statusText =
          'Straightened "${sel.name}" by ${(-angleDeg).toStringAsFixed(1)}°!';
    });
    _scheduleCanvasTick();
  }

  bool _isHealingGroupTool(PsTool t) =>
      t == PsTool.spotHealing ||
      t == PsTool.healingBrush ||
      t == PsTool.removeTool ||
      t == PsTool.patchTool ||
      t == PsTool.contentAwareMove;

  String _healingToolTitle(PsTool t) => switch (t) {
        PsTool.healingBrush => 'Healing Brush Tool (Alt+Click Source)',
        PsTool.removeTool => 'Remove Tool (Smart Watermark/Object Remover)',
        PsTool.patchTool => 'Patch Tool (Select & Drag to Clean Area)',
        PsTool.contentAwareMove => 'Content-Aware Move Tool',
        _ => 'Spot Healing Brush Tool',
      };

  IconData _healingToolIcon(PsTool t) => switch (t) {
        PsTool.healingBrush => Icons.medical_services_outlined,
        PsTool.removeTool => Icons.auto_fix_high_rounded,
        PsTool.patchTool => Icons.texture_rounded,
        PsTool.contentAwareMove => Icons.control_camera_rounded,
        _ => Icons.healing_rounded,
      };

  Offset _docPtToImagePx(PsLayer target, Offset docPt) {
    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());
    final loc = _docToLayerLocal(target, docPt);
    final lx = target.flipH ? -loc.dx : loc.dx;
    final ly = target.flipV ? -loc.dy : loc.dy;
    return Offset(
      (lx + target.width * target.scale.abs() * 0.5) * sx,
      (ly + target.height * target.scale.abs() * 0.5) * sy,
    );
  }

  String _retouchSampleModeLabel([String? mode]) => switch (mode ?? _retouchSampleMode) {
        'current' => 'Current Layer',
        'all' => 'All Layers',
        _ => 'Current & Below',
      };

  String _retouchSampleModeShort([String? mode]) => switch (mode ?? _retouchSampleMode) {
        'current' => 'Current',
        'all' => 'All Layers',
        _ => 'Current & Below',
      };

  Offset _docPtToSamplePx(
    PsLayer? directTargetLayer,
    bool isDocSpaceComposite,
    Offset docPt,
  ) {
    if (isDocSpaceComposite || directTargetLayer == null) {
      return docPt;
    }
    return _docPtToImagePx(directTargetLayer, docPt);
  }

  double _scaleToSamplePx(
    PsLayer? directTargetLayer,
    bool isDocSpaceComposite,
    ui.Image sampleImage,
    double docRadius,
  ) {
    if (isDocSpaceComposite || directTargetLayer == null) {
      return docRadius;
    }
    final sx = sampleImage.width /
        math.max(1.0, directTargetLayer.width * directTargetLayer.scale.abs());
    final sy = sampleImage.height /
        math.max(1.0, directTargetLayer.height * directTargetLayer.scale.abs());
    return docRadius * ((sx + sy) * 0.5);
  }

  /// Prepares the exact Photoshop Sample Context (`Current Layer` | `Current & Below` | `All Layers`)
  /// Works seamlessly on Image Layers, Multi-Layer Stacks, AND Empty Transparent Layers (Non-Destructive Retouching)!
  Future<
      ({
        ui.Image sampleImage,
        ui.Image? existingLayerCanvasImg,
        PsLayer? directTargetLayer,
        PsLayer? activeTargetLayer,
        bool isDocSpaceComposite,
        bool createNewLayer,
        int insertAboveIdx,
        String modeLabel,
      })?> _prepareRetouchSampleContext(String opName) async {
    final sel = _selectedLayer;
    final selIdx = sel != null ? _layers.indexOf(sel) : -1;
    final mode = _retouchSampleMode;
    final modeLabel = _retouchSampleModeLabel(mode);

    // 1. CURRENT LAYER ONLY
    if (mode == 'current') {
      PsLayer? target;
      if (sel != null &&
          sel.type == 'image' &&
          sel.decodedImage != null &&
          !sel.locked) {
        target = sel;
      } else if (sel != null &&
          sel.type == 'paint' &&
          sel.paintStrokes.isEmpty) {
        _setStatus(
            '$opName: "${sel.name}" is an empty layer — switch Sample to "Current & Below" or "All Layers" to retouch non-destructively!');
        return null;
      } else {
        target = _targetImageLayer;
      }
      if (target == null || target.decodedImage == null) {
        _setStatus('Open or select an Image layer first for $opName.');
        return null;
      }
      if (target.locked) {
        _setStatus('Layer "${target.name}" is locked.');
        return null;
      }

      if (_retouchOutputNewLayer) {
        final sampleImg = await _renderDocumentToUiImage(
          overrideLayers: [target],
          overrideBgMode: 'transparent',
          includeGlobalColorGrade: false,
        );
        return (
          sampleImage: sampleImg,
          existingLayerCanvasImg: null,
          directTargetLayer: null,
          activeTargetLayer: null,
          isDocSpaceComposite: true,
          createNewLayer: true,
          insertAboveIdx: (_layers.indexOf(target) + 1).clamp(0, _layers.length),
          modeLabel: '$modeLabel → New Layer',
        );
      }

      return (
        sampleImage: target.decodedImage!,
        existingLayerCanvasImg: null,
        directTargetLayer: target,
        activeTargetLayer: target,
        isDocSpaceComposite: false,
        createNewLayer: false,
        insertAboveIdx: (_layers.indexOf(target) + 1).clamp(0, _layers.length),
        modeLabel: modeLabel,
      );
    }

    // 2. CURRENT & BELOW OR ALL LAYERS (True Multi-Layer Photoshop Sampling!)
    final List<PsLayer> subsetLayers;
    if (mode == 'all') {
      subsetLayers = _layers.where((l) => l.visible).toList();
    } else {
      // 'current_below': visible layers from bottom (0) up to & including active selected layer!
      if (selIdx != -1) {
        subsetLayers =
            _layers.sublist(0, selIdx + 1).where((l) => l.visible).toList();
      } else {
        subsetLayers = _layers.where((l) => l.visible).toList();
      }
    }

    if (subsetLayers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus(
          'No visible layers to sample for $opName ($modeLabel). Make at least one layer visible.');
      return null;
    }

    // Fast Native Path optimization: if sampling ONLY 1 single unlocked unmasked image layer & no bg & not forcing new layer
    if (!_retouchOutputNewLayer &&
        sel != null &&
        sel.type == 'image' &&
        sel.decodedImage != null &&
        !sel.locked &&
        !sel.hasMask &&
        subsetLayers.length == 1 &&
        subsetLayers.first.id == sel.id &&
        _canvasBgMode == 'transparent') {
      return (
        sampleImage: sel.decodedImage!,
        existingLayerCanvasImg: null,
        directTargetLayer: sel,
        activeTargetLayer: sel,
        isDocSpaceComposite: false,
        createNewLayer: false,
        insertAboveIdx: (selIdx + 1).clamp(0, _layers.length),
        modeLabel: modeLabel,
      );
    }

    // Render full-resolution composite of sampled layers!
    final sampleImg = await _renderDocumentToUiImage(
      overrideLayers: subsetLayers,
      overrideBgMode: _canvasBgMode,
      includeGlobalColorGrade: false,
    );

    // Determine exact non-destructive output target:
    // - If user selected an empty Paint layer -> write ONLY patched/healed pixels onto that empty layer!
    // - If user selected an existing unmasked Image layer (and New Layer is OFF) -> preserve its pixels & stamp healed pixels onto it!
    // - If New Layer is ON, OR active layer is Text/Shape/Group/Locked/Masked -> create a clean transparent Retouch Layer above it!
    final bool canWriteIntoEmptyPaint = !_retouchOutputNewLayer &&
        sel != null &&
        !sel.locked &&
        sel.type == 'paint' &&
        sel.paintStrokes.isEmpty;
    final bool canWriteIntoImage = !_retouchOutputNewLayer &&
        sel != null &&
        !sel.locked &&
        !sel.hasMask &&
        sel.type == 'image' &&
        sel.decodedImage != null;

    if (canWriteIntoEmptyPaint) {
      return (
        sampleImage: sampleImg,
        existingLayerCanvasImg: null,
        directTargetLayer: null,
        activeTargetLayer: sel,
        isDocSpaceComposite: true,
        createNewLayer: false,
        insertAboveIdx: (selIdx + 1).clamp(0, _layers.length),
        modeLabel: modeLabel,
      );
    }

    if (canWriteIntoImage) {
      final existingCanvasImg = await _renderDocumentToUiImage(
        overrideLayers: [sel],
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      return (
        sampleImage: sampleImg,
        existingLayerCanvasImg: existingCanvasImg,
        directTargetLayer: null,
        activeTargetLayer: sel,
        isDocSpaceComposite: true,
        createNewLayer: false,
        insertAboveIdx: (selIdx + 1).clamp(0, _layers.length),
        modeLabel: modeLabel,
      );
    }

    return (
      sampleImage: sampleImg,
      existingLayerCanvasImg: null,
      directTargetLayer: null,
      activeTargetLayer: null,
      isDocSpaceComposite: true,
      createNewLayer: true,
      insertAboveIdx: selIdx != -1 ? (selIdx + 1) : _layers.length,
      modeLabel: '$modeLabel → New Layer',
    );
  }

  /// Commits a retouched image result cleanly according to Sample Mode (Direct vs Non-Destructive Delta Layer!)
  Future<void> _commitRetouchSampleResult({
    required ({
      ui.Image sampleImage,
      ui.Image? existingLayerCanvasImg,
      PsLayer? directTargetLayer,
      PsLayer? activeTargetLayer,
      bool isDocSpaceComposite,
      bool createNewLayer,
      int insertAboveIdx,
      String modeLabel,
    }) ctx,
    required ui.Image processedImage,
    required String opName,
    required String statusMessage,
    Uint8List? restrictToMask,
    VoidCallback? onAfterStateUpdate,
  }) async {
    ui.Image finalImg = processedImage;
    bool assignedToLayer = false;
    try {
      if (ctx.isDocSpaceComposite) {
        finalImg = await _PsContentAwareHealingEngine.compositeRetouchDeltaOntoLayer(
          compositeBefore: ctx.sampleImage,
          compositeAfter: processedImage,
          existingLayerCanvasImg: ctx.existingLayerCanvasImg,
          restrictToMask: restrictToMask,
        );
      }

      final bd = await finalImg.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) return;
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_retouch_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) return;

      _pushUndo('$opName (${ctx.modeLabel})');
      setState(() {
        if (!ctx.isDocSpaceComposite && ctx.directTargetLayer != null) {
          ctx.directTargetLayer!.imagePath = outPath;
          ctx.directTargetLayer!.decodedImage = finalImg;
          assignedToLayer = true;
        } else if (ctx.createNewLayer || ctx.activeTargetLayer == null) {
          final newLayer = PsLayer(
            id: 'rt_${DateTime.now().microsecondsSinceEpoch}',
            name: '$opName (${ctx.modeLabel})',
            type: 'image',
            x: _docWidth / 2.0,
            y: _docHeight / 2.0,
            width: _docWidth.toDouble(),
            height: _docHeight.toDouble(),
            imagePath: outPath,
            originalImagePath: outPath,
            decodedImage: finalImg,
          );
          final idx = ctx.insertAboveIdx.clamp(0, _layers.length);
          _layers.insert(idx, newLayer);
          _sanitizeClippingMasks();
          _setSingleLayerSelection(newLayer.id);
          assignedToLayer = true;
        } else {
          final t = ctx.activeTargetLayer!;
          t.type = 'image';
          t.imagePath = outPath;
          t.originalImagePath ??= outPath;
          t.decodedImage = finalImg;
          t.x = _docWidth / 2.0;
          t.y = _docHeight / 2.0;
          t.width = _docWidth.toDouble();
          t.height = _docHeight.toDouble();
          t.scale = 1.0;
          t.rotationDeg = 0.0;
          t.flipH = false;
          t.flipV = false;
          t.paintStrokes.clear();
          t.invalidateMaskCache();
          assignedToLayer = true;
        }
        onAfterStateUpdate?.call();
        _statusText = '$statusMessage [Sample: ${ctx.modeLabel}]';
      });
      _scheduleCanvasTick();
    } finally {
      if (ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
        if (!identical(processedImage, finalImg)) {
          try { processedImage.dispose(); } catch (_) {}
        }
      }
      if (!assignedToLayer && !identical(finalImg, ctx.sampleImage)) {
        try { finalImg.dispose(); } catch (_) {}
      }
    }
  }

  /// Commits Clone Stamp (S), Crisp Texture Spot Healing (J), or Healing Brush (Alt+Click) with full Sample Mode!
  Future<void> _commitRetouchStroke({required PsTool modeTool}) async {
    if (_retouchLivePoints.isEmpty) return;
    final pts = List<Offset>.from(_retouchLivePoints);
    _retouchLivePoints.clear();

    final isClone = modeTool == PsTool.cloneStamp;
    final isHealBrush = modeTool == PsTool.healingBrush;
    final isRemove = modeTool == PsTool.removeTool;
    final opName = isClone
        ? 'Clone Stamp'
        : (isHealBrush
            ? 'Healing Brush'
            : (isRemove ? 'Remove Tool' : 'Spot Healing'));

    if ((isClone || isHealBrush) &&
        (_cloneSourceDocPt == null || _cloneStrokeStartDocPt == null)) {
      _setStatus(
          'Hold Alt + Click on a clean area first to set the $opName source!');
      return;
    }

    final ctx = await _prepareRetouchSampleContext(opName);
    if (ctx == null || !mounted) return;

    final srcImg = ctx.sampleImage;
    final imgPts = pts
        .map((p0) => _docPtToSamplePx(
            ctx.directTargetLayer, ctx.isDocSpaceComposite, p0))
        .toList();
    final radiusImgPx = _scaleToSamplePx(
      ctx.directTargetLayer,
      ctx.isDocSpaceComposite,
      srcImg,
      _brushSize * 0.5,
    );

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Applying $opName (${ctx.modeLabel})...';
    });

    bool committed = false;
    try {
      ui.Image updated;
      if (isClone) {
        final deltaImg = _docPtToSamplePx(ctx.directTargetLayer,
                ctx.isDocSpaceComposite, _cloneStrokeStartDocPt!) -
            _docPtToSamplePx(ctx.directTargetLayer, ctx.isDocSpaceComposite,
                _cloneSourceDocPt!);
        updated = await PsRetouchEngine.applyCloneStamp(
          sourceImage: srcImg,
          layerLocalStrokePoints: imgPts,
          layerLocalDelta: deltaImg,
          radiusImgPx: radiusImgPx,
          hardness: _brushHardness,
          opacity: _brushOpacity,
        );
      } else if (isHealBrush) {
        final deltaImg = _docPtToSamplePx(ctx.directTargetLayer,
                ctx.isDocSpaceComposite, _cloneStrokeStartDocPt!) -
            _docPtToSamplePx(ctx.directTargetLayer, ctx.isDocSpaceComposite,
                _cloneSourceDocPt!);
        updated = await _PsContentAwareHealingEngine.applyHealingBrush(
          sourceImage: srcImg,
          strokePoints: imgPts,
          deltaImg: deltaImg,
          radiusImgPx: radiusImgPx,
          hardness: _brushHardness,
        );
      } else {
        updated = await _PsContentAwareHealingEngine.applyTextureSpotHealing(
          sourceImage: srcImg,
          points: imgPts,
          radiusImgPx: radiusImgPx,
          isRemoveTool: isRemove,
        );
      }

      committed = true;
      await _commitRetouchSampleResult(
        ctx: ctx,
        processedImage: updated,
        opName: opName,
        statusMessage: isHealBrush
            ? 'Healing Brush blended texture + lighting cleanly! (Alt+Click to pick new source • Ctrl+Z Undo)'
            : (isClone
                ? 'Clone Stamp applied! (Alt+Click to pick new source)'
                : '$opName removed cleanly with matched texture! (Ctrl+Z Undo)'),
      );
    } catch (e) {
      if (!committed && ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      _setStatus('$opName Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Checks if a Remove Tool stroke forms a closed loop around an object (Photoshop 2024/2025 Auto-Loop Fill!)
  bool _isRemoveStrokeClosedLoop(List<Offset> pts, double radiusDoc) {
    if (!_removeAutoCloseLoop || pts.length < 10) return false;
    double totalLen = 0.0;
    for (int i = 1; i < pts.length; i++) {
      totalLen += (pts[i] - pts[i - 1]).distance;
    }
    if (totalLen < math.max(radiusDoc * 4.5, 55.0)) return false;
    final closeDist = (pts.first - pts.last).distance;
    return closeDist <= math.max(radiusDoc * 1.9, 44.0);
  }

  /// Applies ALL accumulated Photoshop Remove Tool pink strokes with full Sample Mode
  /// (`Current Layer` | `Current & Below` | `All Layers` + `Output to New Layer`)!
  Future<void> _applyPendingRemoveToolStrokes() async {
    if (_isBusy || _removeToolStrokes.isEmpty) return;

    final ctx = await _prepareRetouchSampleContext('Remove Tool');
    if (ctx == null || !mounted) return;

    final strokesCopy = List.of(_removeToolStrokes);
    final srcImg = ctx.sampleImage;
    final w = srcImg.width;
    final h = srcImg.height;

    final mask = Uint8List(w * h);
    int minX = w, minY = h, maxX = -1, maxY = -1;

    for (final st in strokesCopy) {
      final imgPts = st.points
          .map((pt) => _docPtToSamplePx(
              ctx.directTargetLayer, ctx.isDocSpaceComposite, pt))
          .toList();
      final rPx = _scaleToSamplePx(
        ctx.directTargetLayer,
        ctx.isDocSpaceComposite,
        srcImg,
        st.radiusDoc,
      ).clamp(2.0, 320.0);
      final sm = _PsContentAwareHealingEngine.buildStrokeMask(
        w: w,
        h: h,
        points: imgPts,
        radiusPx: rPx,
      );
      if (st.isSubtract) {
        for (int y = sm.minY; y <= sm.maxY; y++) {
          final r = y * w;
          for (int x = sm.minX; x <= sm.maxX; x++) {
            if (sm.mask[r + x] != 0) mask[r + x] = 0;
          }
        }
      } else {
        for (int y = sm.minY; y <= sm.maxY; y++) {
          final r = y * w;
          for (int x = sm.minX; x <= sm.maxX; x++) {
            if (sm.mask[r + x] != 0) mask[r + x] = 1;
          }
        }
        if (st.isClosedLoop && imgPts.length >= 3) {
          final pm = _PsContentAwareHealingEngine.buildPolygonMask(
            w: w,
            h: h,
            poly: imgPts,
          );
          for (int y = pm.minY; y <= pm.maxY; y++) {
            final r = y * w;
            for (int x = pm.minX; x <= pm.maxX; x++) {
              if (pm.mask[r + x] != 0) mask[r + x] = 1;
            }
          }
        }
      }
    }

    for (int y = 0; y < h; y++) {
      final r = y * w;
      for (int x = 0; x < w; x++) {
        if (mask[r + x] != 0) {
          if (x < minX) minX = x;
          if (y < minY) minY = y;
          if (x > maxX) maxX = x;
          if (y > maxY) maxY = y;
        }
      }
    }

    if (maxX < minX || maxY < minY) {
      if (ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      setState(() {
        _removeToolStrokes.clear();
        _statusText = 'Remove Tool mask was empty.';
      });
      _scheduleCanvasTick();
      return;
    }

    // Smart 3px edge dilation to completely eat dark/light object edge halos!
    final dilated = _PsContentAwareHealingEngine.dilateBinaryMask(
      mask: mask,
      w: w,
      h: h,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
      radiusPx: 3,
    );

    final hasGeminiKey = AiToolsService.geminiApiKey.trim().isNotEmpty;
    final useCloudAi = _removeEngineMode == 'ai' ||
        (_removeEngineMode == 'auto' && hasGeminiKey);

    await _captureBeforeCompareSnapshot();
    if (!mounted) {
      if (ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      return;
    }
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = useCloudAi
          ? 'Remove Tool (AI Generative • ${ctx.modeLabel}): Reconstructing background...'
          : 'Remove Tool (Crisp Texture • ${ctx.modeLabel}): Removing object seamlessly...';
    });

    bool committed = false;
    try {
      ui.Image? updated;
      String engineTag = 'Crisp Texture Synthesis';

      if (useCloudAi && hasGeminiKey) {
        try {
          final maskRgba = Uint8List(w * h * 4);
          for (int i = 0; i < w * h; i++) {
            final v = dilated.mask[i] != 0 ? 255 : 0;
            final o = i * 4;
            maskRgba[o] = v;
            maskRgba[o + 1] = v;
            maskRgba[o + 2] = v;
            maskRgba[o + 3] = 255;
          }
          final maskUiImg = await _PsContentAwareHealingEngine.rgbaToUiImagePublic(
              maskRgba, w, h);
          final maskBd =
              await maskUiImg.toByteData(format: ui.ImageByteFormat.png);
          maskUiImg.dispose();

          final srcBd =
              await srcImg.toByteData(format: ui.ImageByteFormat.png);
          if (maskBd != null && srcBd != null) {
            final ts = DateTime.now().microsecondsSinceEpoch;
            final tmpSrc = p.join(Directory.systemTemp.path, 'ps_rm_src_$ts.png');
            final tmpMsk = p.join(Directory.systemTemp.path, 'ps_rm_msk_$ts.png');
            await File(tmpSrc)
                .writeAsBytes(srcBd.buffer.asUint8List(), flush: true);
            await File(tmpMsk)
                .writeAsBytes(maskBd.buffer.asUint8List(), flush: true);

            final aiRes = await AiImageService.magicEraseObject(
              tmpSrc,
              tmpMsk,
              onProgress: (m, pr) {
                if (mounted) {
                  setState(() {
                    _statusText = m;
                    _busyProgress = pr;
                  });
                }
              },
            );
            try { File(tmpSrc).deleteSync(); } catch (_) {}
            try { File(tmpMsk).deleteSync(); } catch (_) {}

            final decoded = await _decodeFileToUiImage(aiRes.outputPath);
            if (decoded != null) {
              updated = decoded;
              engineTag = aiRes.engineLabel;
            }
          }
        } catch (e) {
          if (mounted) {
            setState(() => _statusText =
                'AI Remove fallback ($e) — running Offline Crisp Texture Remove...');
          }
        }
      }

      if (updated == null) {
        updated = await _PsContentAwareHealingEngine.applyContentAwareFill(
          sourceImage: srcImg,
          binaryMask: dilated.mask,
          minX: dilated.minX,
          minY: dilated.minY,
          maxX: dilated.maxX,
          maxY: dilated.maxY,
        );
      }

      committed = true;
      await _commitRetouchSampleResult(
        ctx: ctx,
        processedImage: updated,
        opName: 'Remove Tool',
        statusMessage:
            'Removed cleanly ($engineTag)! (Ctrl+Z Undo • Click Split in top bar to compare)',
        restrictToMask: ctx.isDocSpaceComposite ? dilated.mask : null,
        onAfterStateUpdate: () {
          _removeToolStrokes.clear();
        },
      );
    } catch (e) {
      if (!committed && ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      _setStatus('Remove Tool Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Commits Photoshop Patch Tool OR Content-Aware Move Tool with full Sample Mode!
  Future<void> _commitPatchOrContentAwareMove({required bool isMoveMode}) async {
    if (_patchPolyPoints.length < 3 || _patchDragOffsetDoc.distance < 3.0) {
      return;
    }
    final opLabel = isMoveMode ? 'Content-Aware Move' : 'Patch Tool';
    final ctx = await _prepareRetouchSampleContext(opLabel);
    if (ctx == null || !mounted) return;

    final srcImg = ctx.sampleImage;
    final imgPoly = _patchPolyPoints
        .map((pt) => _docPtToSamplePx(
            ctx.directTargetLayer, ctx.isDocSpaceComposite, pt))
        .toList();
    final p0 = _docPtToSamplePx(
        ctx.directTargetLayer, ctx.isDocSpaceComposite, Offset.zero);
    final p1 = _docPtToSamplePx(
        ctx.directTargetLayer, ctx.isDocSpaceComposite, _patchDragOffsetDoc);
    final deltaImg = p1 - p0;

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = isMoveMode
          ? 'Content-Aware Move (${ctx.modeLabel}): relocating object & filling hole...'
          : 'Patch Tool (${ctx.modeLabel}): seamlessly blending clean texture...';
    });

    bool committed = false;
    try {
      final updated = isMoveMode
          ? await _PsContentAwareHealingEngine.applyContentAwareMove(
              sourceImage: srcImg,
              loopPointsImg: imgPoly,
              moveOffsetImg: deltaImg,
            )
          : await _PsContentAwareHealingEngine.applyPatchTool(
              sourceImage: srcImg,
              loopPointsImg: imgPoly,
              dragOffsetImg: deltaImg,
            );
      committed = true;
      await _commitRetouchSampleResult(
        ctx: ctx,
        processedImage: updated,
        opName: opLabel,
        statusMessage: '$opLabel applied seamlessly! (Ctrl+Z Undo)',
        onAfterStateUpdate: () {
          _patchPolyPoints.clear();
          _patchPolyClosed = false;
          _patchDragStartDoc = null;
          _patchDragOffsetDoc = Offset.zero;
          _isDraggingPatch = false;
        },
      );
    } catch (e) {
      if (!committed && ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      _setStatus('$opLabel Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 1-Click Offline Photoshop CONTENT-AWARE FILL (Shift+F5) with full Sample Mode
  /// (`Current Layer` | `Current & Below` | `All Layers` + `Output to New Layer`)!
  Future<void> _handleContentAwareFill() async {
    if (_isBusy) return;

    Path? selDocPath;
    if (_patchPolyPoints.length >= 3) {
      selDocPath = Path()..addPolygon(List<Offset>.from(_patchPolyPoints), true);
    } else if (_selectionPath != null) {
      selDocPath = Path.from(_selectionPath!);
    } else if (_selectionRect != null &&
        _selectionRect!.width.abs() > 2.0 &&
        _selectionRect!.height.abs() > 2.0) {
      final p0 = Path();
      if (_marqueeIsEllipse) {
        p0.addOval(_selectionRect!);
      } else {
        p0.addRect(_selectionRect!);
      }
      selDocPath = p0;
    } else if (_lassoPoints.length >= 3) {
      selDocPath = Path()..addPolygon(List<Offset>.from(_lassoPoints), true);
    } else if (_penNodes.length >= 3) {
      final pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
      if (pts.length >= 3) selDocPath = Path()..addPolygon(pts, true);
    }

    if (selDocPath == null && _wandResult == null) {
      _setStatus(
          'Select an area first (Marquee M, Lasso L, Patch, or Magic Wand W), then click Content-Aware Fill (Shift+F5)!');
      return;
    }

    final ctx = await _prepareRetouchSampleContext('Content-Aware Fill');
    if (ctx == null || !mounted) return;

    final srcImg = ctx.sampleImage;
    final w = srcImg.width;
    final h = srcImg.height;

    setState(() {
      _isBusy = true;
      _busyProgress = 0.30;
      _statusText =
          'Content-Aware Fill (${ctx.modeLabel}): synthesizing crisp surrounding texture...';
    });

    bool committed = false;
    try {
      final mask = Uint8List(w * h);
      int minX = w, minY = h, maxX = -1, maxY = -1;

      if (ctx.isDocSpaceComposite || ctx.directTargetLayer == null) {
        // Direct 1:1 Document Pixel Rasterization (Current & Below / All Layers / New Layer)
        if (selDocPath != null) {
          final db = selDocPath.getBounds();
          final bx0 = db.left.floor().clamp(0, w - 1);
          final by0 = db.top.floor().clamp(0, h - 1);
          final bx1 = db.right.ceil().clamp(0, w - 1);
          final by1 = db.bottom.ceil().clamp(0, h - 1);
          for (int y = by0; y <= by1; y++) {
            final r = y * w;
            for (int x = bx0; x <= bx1; x++) {
              if (selDocPath.contains(Offset(x.toDouble(), y.toDouble()))) {
                mask[r + x] = 1;
                if (x < minX) minX = x;
                if (y < minY) minY = y;
                if (x > maxX) maxX = x;
                if (y > maxY) maxY = y;
              }
            }
          }
        } else if (_wandResult != null) {
          final wImg = _wandResult!.maskImage;
          final wBd = await wImg.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (wBd != null) {
            final ww = wImg.width;
            final wh = wImg.height;
            for (int y = 0; y < h; y++) {
              final r = y * w;
              final wy = (y / math.max(1, h) * wh).round().clamp(0, wh - 1);
              for (int x = 0; x < w; x++) {
                final wx = (x / math.max(1, w) * ww).round().clamp(0, ww - 1);
                if (wBd.getUint8((wy * ww + wx) * 4 + 3) > 100) {
                  mask[r + x] = 1;
                  if (x < minX) minX = x;
                  if (y < minY) minY = y;
                  if (x > maxX) maxX = x;
                  if (y > maxY) maxY = y;
                }
              }
            }
          }
        }
      } else {
        // Native Current Layer Pixel Rasterization
        final target = ctx.directTargetLayer!;
        final invSx = math.max(1.0, target.width * target.scale.abs()) / w;
        final invSy = math.max(1.0, target.height * target.scale.abs()) / h;
        final halfW = target.width * target.scale.abs() * 0.5;
        final halfH = target.height * target.scale.abs() * 0.5;

        if (selDocPath != null) {
          final db = selDocPath.getBounds();
          final corners = [
            _docPtToImagePx(target, db.topLeft),
            _docPtToImagePx(target, db.topRight),
            _docPtToImagePx(target, db.bottomRight),
            _docPtToImagePx(target, db.bottomLeft),
          ];
          double fMinX = w.toDouble(), fMinY = h.toDouble(), fMaxX = 0, fMaxY = 0;
          for (final c in corners) {
            if (c.dx < fMinX) fMinX = c.dx;
            if (c.dy < fMinY) fMinY = c.dy;
            if (c.dx > fMaxX) fMaxX = c.dx;
            if (c.dy > fMaxY) fMaxY = c.dy;
          }
          final bx0 = fMinX.floor().clamp(0, w - 1);
          final by0 = fMinY.floor().clamp(0, h - 1);
          final bx1 = fMaxX.ceil().clamp(0, w - 1);
          final by1 = fMaxY.ceil().clamp(0, h - 1);

          for (int y = by0; y <= by1; y++) {
            final lyRaw = y * invSy - halfH;
            final ly = target.flipV ? -lyRaw : lyRaw;
            final r = y * w;
            for (int x = bx0; x <= bx1; x++) {
              final lxRaw = x * invSx - halfW;
              final lx = target.flipH ? -lxRaw : lxRaw;
              final dPt = _layerLocalToDoc(target, Offset(lx, ly));
              if (selDocPath.contains(dPt)) {
                mask[r + x] = 1;
                if (x < minX) minX = x;
                if (y < minY) minY = y;
                if (x > maxX) maxX = x;
                if (y > maxY) maxY = y;
              }
            }
          }
        } else if (_wandResult != null) {
          final wImg = _wandResult!.maskImage;
          final wBd = await wImg.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (wBd != null) {
            final ww = wImg.width;
            final wh = wImg.height;
            for (int y = 0; y < h; y++) {
              final lyRaw = y * invSy - halfH;
              final ly = target.flipV ? -lyRaw : lyRaw;
              final r = y * w;
              for (int x = 0; x < w; x++) {
                final lxRaw = x * invSx - halfW;
                final lx = target.flipH ? -lxRaw : lxRaw;
                final dPt = _layerLocalToDoc(target, Offset(lx, ly));
                final wx = (dPt.dx / _docWidth * ww).round().clamp(0, ww - 1);
                final wy = (dPt.dy / _docHeight * wh).round().clamp(0, wh - 1);
                if (wBd.getUint8((wy * ww + wx) * 4 + 3) > 100) {
                  mask[r + x] = 1;
                  if (x < minX) minX = x;
                  if (y < minY) minY = y;
                  if (x > maxX) maxX = x;
                  if (y > maxY) maxY = y;
                }
              }
            }
          }
        }
      }

      if (maxX < minX || maxY < minY) {
        if (ctx.isDocSpaceComposite) {
          try { ctx.sampleImage.dispose(); } catch (_) {}
          try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
        }
        _setStatus('Selection does not overlap the sampled layer(s).');
        return;
      }

      final updated = await _PsContentAwareHealingEngine.applyContentAwareFill(
        sourceImage: srcImg,
        binaryMask: mask,
        minX: minX,
        minY: minY,
        maxX: maxX,
        maxY: maxY,
      );
      committed = true;
      await _commitRetouchSampleResult(
        ctx: ctx,
        processedImage: updated,
        opName: 'Content-Aware Fill',
        statusMessage: 'Content-Aware Fill completed cleanly! (Ctrl+Z Undo)',
        restrictToMask: ctx.isDocSpaceComposite ? mask : null,
        onAfterStateUpdate: _clearAllSelectionStates,
      );
    } catch (e) {
      if (!committed && ctx.isDocSpaceComposite) {
        try { ctx.sampleImage.dispose(); } catch (_) {}
        try { ctx.existingLayerCanvasImg?.dispose(); } catch (_) {}
      }
      _setStatus('Content-Aware Fill Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Authentic 2-Pane Adobe Photoshop "Layer Style" Window (Opens on Double-Click of ANY Layer in Layers Panel!)
  /// Includes ALL 11 Photoshop Styles: Blending Options, Bevel & Emboss, Stroke, Inner Shadow, Inner Glow,
  /// Satin, Color Overlay, Gradient Overlay, Pattern Overlay, Outer Glow & Drop Shadow — with Live Canvas Preview & OK/Cancel!
  /// Imports any PNG/JPG/WEBP from PC into the persistent Custom Patterns Library (shared by fx & Pattern Fill!)
  Future<_PsCustomPatternItem?> _importCustomPatternFromPc() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Custom Pattern Image (PNG, JPG, WEBP)',
      type: FileType.image,
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return null;
    final item = await _PsCustomPatternStore.importFromFile(pth);
    if (item != null && mounted) {
      _setStatus('Added Custom Pattern "${item.name}" — available in fx Pattern Overlay & Pattern Library!');
      _scheduleCanvasTick();
    }
    return item;
  }

  /// Photoshop "Define Pattern": captures selected layer (or full canvas) into a reusable Custom Pattern tile!
  Future<_PsCustomPatternItem?> _defineCustomPatternFromCurrentLayer([PsLayer? target]) async {
    final sel = target ?? _selectedLayer;
    final defaultName = (sel != null && sel.type != 'group')
        ? '${sel.name} Pattern'
        : 'Canvas Pattern ${_PsCustomPatternStore.items.length + 1}';

    final nameCtrl = TextEditingController(text: defaultName);
    final chosenName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.texture_rounded, size: 17, color: Color(0xFF2DD4BF)),
            SizedBox(width: 8),
            Text('Define Custom Pattern',
                style: TextStyle(fontSize: 13, color: _proText)),
          ],
        ),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                (sel != null && sel.type != 'group')
                    ? 'Captures "${sel.name}" as a seamless repeating tile pattern:'
                    : 'Captures current canvas as a repeating tile pattern:',
                style: const TextStyle(fontSize: 10.5, color: _proTextMuted),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 11.5, color: _proText),
                decoration: const InputDecoration(
                  labelText: 'Pattern Name',
                  isDense: true,
                ),
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: _proAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save Pattern'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (chosenName == null || !mounted) return null;

    final finalName = chosenName.isEmpty ? defaultName : chosenName;
    try {
      ui.Image srcImg;
      if (sel != null &&
          sel.type == 'image' &&
          sel.decodedImage != null &&
          !sel.hasMask) {
        srcImg = sel.decodedImage!;
      } else {
        final tileW = math.min(_docWidth, 512);
        final tileH = math.min(
          _docHeight,
          math.max(64, (tileW * _docHeight / math.max(1, _docWidth)).round()),
        );
        srcImg = await _renderDocumentToUiImage(
          overrideW: tileW,
          overrideH: tileH,
          overrideLayers: (sel != null && sel.type != 'group') ? [sel] : null,
          overrideBgMode:
              (sel != null && sel.type != 'group') ? 'transparent' : _canvasBgMode,
          includeGlobalColorGrade: sel == null,
        );
      }

      // Normalize tile to <= 384px so repeating GPU shader stays ultra-fast
      final maxSide = math.max(srcImg.width, srcImg.height);
      ui.Image exportImg = srcImg;
      bool disposeExport = false;
      if (maxSide > 384) {
        final s = 384.0 / maxSide;
        final nw = (srcImg.width * s).round().clamp(32, 384);
        final nh = (srcImg.height * s).round().clamp(32, 384);
        final rec = ui.PictureRecorder();
        Canvas(rec, Rect.fromLTWH(0, 0, nw.toDouble(), nh.toDouble()))
            .drawImageRect(
          srcImg,
          Rect.fromLTWH(0, 0, srcImg.width.toDouble(), srcImg.height.toDouble()),
          Rect.fromLTWH(0, 0, nw.toDouble(), nh.toDouble()),
          Paint()..filterQuality = FilterQuality.high,
        );
        final pic = rec.endRecording();
        exportImg = await pic.toImage(nw, nh);
        pic.dispose();
        disposeExport = true;
      }

      final bd = await exportImg.toByteData(format: ui.ImageByteFormat.png);
      if (disposeExport) exportImg.dispose();
      if (sel == null || sel.type != 'image' || sel.hasMask) {
        try { srcImg.dispose(); } catch (_) {}
      }
      if (bd == null || !mounted) return null;

      final saved = await _PsCustomPatternStore.savePngBytesAsPattern(
        bd.buffer.asUint8List(),
        finalName,
      );
      if (saved != null && mounted) {
        _setStatus('Defined Custom Pattern "${saved.name}"!');
        _scheduleCanvasTick();
      }
      return saved;
    } catch (e) {
      _setStatus('Define Pattern Error: $e');
      return null;
    }
  }

  Future<void> _showLayerStylesFxDialog([PsLayer? target, String initialSection = 'blending', bool autoEnableInitial = false]) async {
    final l = target ?? _selectedLayer;
    if (l == null || l.type == 'adjustment') {
      _setStatus('Select an Image, Icon, Text, Shape, Paint, Smart Object, or Group Folder for Layer Styles (fx).');
      return;
    }

    final bool isGroupTarget = l.type == 'group';
    final List<PsLayer> groupChildren =
        isGroupTarget ? _getStyleableChildrenOfGroup(l) : const [];
    if (isGroupTarget && groupChildren.isEmpty) {
      _setStatus('Group "${l.name}" has no styleable layers inside yet — add layers to the group first.');
      return;
    }

    // Snapshot before opening so Cancel cleanly reverts BOTH the layer/group AND all group children!
    final beforeBackup = l.copy();
    final Map<String, PsLayer> childBackups = {
      for (final c in groupChildren) c.id: c.copy(),
    };
    final undoSnapBefore = _captureHistory(
      label: isGroupTarget
          ? 'Group Layer Style (${l.name})'
          : 'Layer Style (${l.name})',
    );
    bool changedAny = false;

    String activeSec = initialSection;
    String fxPatternCat = 'All';
    String fxPatternQuery = '';
    if (autoEnableInitial && initialSection != 'blending') {
      changedAny = true;
      setState(() {
        switch (initialSection) {
          case 'bevel':
            l.fxBevelEnabled = true;
            break;
          case 'stroke':
            l.fxStrokeEnabled = true;
            break;
          case 'inner_shadow':
            l.fxInnerShadowEnabled = true;
            break;
          case 'inner_glow':
            l.fxInnerGlowEnabled = true;
            break;
          case 'satin':
            l.fxSatinEnabled = true;
            break;
          case 'color_overlay':
            l.fxColorOverlayEnabled = true;
            break;
          case 'grad_overlay':
            l.fxGradOverlayEnabled = true;
            break;
          case 'pattern_overlay':
            l.fxPatternOverlayEnabled = true;
            break;
          case 'outer_glow':
            l.fxOuterGlowEnabled = true;
            break;
          case 'drop_shadow':
            l.dropShadowEnabled = true;
            break;
        }
        if (isGroupTarget) {
          _propagateGroupFxToChildren(l);
        }
      });
      _scheduleCanvasTick();
    } else if (initialSection == 'blending') {
      // Smart auto-focus: if it's an icon or already has Color Overlay, or keep Blending Options if nothing active
      if (l.fxColorOverlayEnabled) {
        activeSec = 'color_overlay';
      } else if (l.dropShadowEnabled) {
        activeSec = 'drop_shadow';
      } else if (l.fxOuterGlowEnabled) {
        activeSec = 'outer_glow';
      } else if (l.fxStrokeEnabled) {
        activeSec = 'stroke';
      } else if (l.fxBevelEnabled) {
        activeSec = 'bevel';
      } else if (l.fxPatternOverlayEnabled) {
        activeSec = 'pattern_overlay';
      } else if (l.name.startsWith('Icon:') || l.id.startsWith('ico_')) {
        activeSec = 'color_overlay';
      }
    }

    const quickPalette = <Color>[
      Color(0xFFFFFFFF),
      Color(0xFF000000),
      Color(0xFFFACC15),
      Color(0xFF22D3EE),
      Color(0xFF3B82F6),
      Color(0xFF22C55E),
      Color(0xFFEF4444),
      Color(0xFFF97316),
      Color(0xFFEC4899),
      Color(0xFFA855F7),
      Color(0xFF14B8A6),
      Color(0xFF94A3B8),
    ];

    final otherSelectedTargets = _layers
        .where((x) =>
            _selectedLayerIds.contains(x.id) &&
            x.id != l.id &&
            x.type != 'group' &&
            x.type != 'adjustment' &&
            (!isGroupTarget || x.groupId != l.id))
        .toList();

    final initScreenSz = MediaQuery.of(context).size;
    final double initMaxW = math.max(440.0, initScreenSz.width - 24.0);
    final double initMaxH = math.max(360.0, initScreenSz.height - 24.0);
    double dlgW = (_fxDialogSize?.width ?? 680.0).clamp(440.0, initMaxW);
    double dlgH = (_fxDialogSize?.height ?? 540.0).clamp(360.0, initMaxH);
    double dlgX = (_fxDialogPos?.dx ?? ((initScreenSz.width - dlgW) * 0.5))
        .clamp(8.0, math.max(8.0, initScreenSz.width - dlgW - 8.0));
    double dlgY = (_fxDialogPos?.dy ?? ((initScreenSz.height - dlgH) * 0.5))
        .clamp(8.0, math.max(8.0, initScreenSz.height - dlgH - 8.0));

    final result = await showDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void upd(
            VoidCallback fn, {
            bool propagateFx = true,
            bool syncGroupBlend = false,
          }) {
            changedAny = true;
            setState(() {
              fn();
              if (isGroupTarget) {
                if (propagateFx) {
                  _propagateGroupFxToChildren(l,
                      includeBlendMode: syncGroupBlend);
                } else if (syncGroupBlend) {
                  for (final c in groupChildren) {
                    c.blendModeId = l.blendModeId;
                  }
                }
              }
            });
            setDlg(() {});
            _scheduleCanvasTick();
          }

          bool isSecEnabled(String id) => switch (id) {
                'bevel' => l.fxBevelEnabled,
                'stroke' => l.fxStrokeEnabled,
                'inner_shadow' => l.fxInnerShadowEnabled,
                'inner_glow' => l.fxInnerGlowEnabled,
                'satin' => l.fxSatinEnabled,
                'color_overlay' => l.fxColorOverlayEnabled,
                'grad_overlay' => l.fxGradOverlayEnabled,
                'pattern_overlay' => l.fxPatternOverlayEnabled,
                'outer_glow' => l.fxOuterGlowEnabled,
                'drop_shadow' => l.dropShadowEnabled || l.contactShadowEnabled,
                _ => true,
              };

          void setSecEnabled(String id, bool v) {
            upd(() {
              switch (id) {
                case 'bevel':
                  l.fxBevelEnabled = v;
                  break;
                case 'stroke':
                  l.fxStrokeEnabled = v;
                  break;
                case 'inner_shadow':
                  l.fxInnerShadowEnabled = v;
                  break;
                case 'inner_glow':
                  l.fxInnerGlowEnabled = v;
                  break;
                case 'satin':
                  l.fxSatinEnabled = v;
                  break;
                case 'color_overlay':
                  l.fxColorOverlayEnabled = v;
                  break;
                case 'grad_overlay':
                  l.fxGradOverlayEnabled = v;
                  break;
                case 'pattern_overlay':
                  l.fxPatternOverlayEnabled = v;
                  break;
                case 'outer_glow':
                  l.fxOuterGlowEnabled = v;
                  break;
                case 'drop_shadow':
                  l.dropShadowEnabled = v;
                  if (!v) l.contactShadowEnabled = false;
                  break;
              }
              if (v) activeSec = id;
            });
          }

          Widget quickSwatchesRow(Color current, ValueChanged<Color> onPick) {
            return Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final sw in quickPalette)
                  InkWell(
                    onTap: () => onPick(sw),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: sw,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: current.value == sw.value
                              ? _proAccentLight
                              : Colors.white30,
                          width: current.value == sw.value ? 2.2 : 1.0,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }

          Widget sectionHeader(String title, String secId, {bool hasToggle = true}) {
            final on = isSecEnabled(secId);
            return Container(
              padding: const EdgeInsets.only(bottom: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _proBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _proText,
                      ),
                    ),
                  ),
                  if (hasToggle) ...[
                    Text(
                      on ? 'ON' : 'OFF',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: on ? _proAccentLight : _proTextDim,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 24,
                      child: Switch(
                        value: on,
                        activeColor: _proAccentLight,
                        activeTrackColor: _proAccent.withAlpha(110),
                        onChanged: (v) => setSecEnabled(secId, v),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }

          Widget buildRightPane() {
            switch (activeSec) {
              case 'blending':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Blending Options', 'blending', hasToggle: false),
                    const Text('Blend Mode',
                        style: TextStyle(fontSize: 10, color: _proTextMuted)),
                    const SizedBox(height: 4),
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: _proBgControl,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: _proBorder),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: PsLayer.blendModes.containsKey(l.blendModeId)
                              ? l.blendModeId
                              : 'normal',
                          isExpanded: true,
                          dropdownColor: _proBgPanel,
                          style: const TextStyle(fontSize: 11, color: _proText),
                          items: [
                            for (final e in PsLayer.blendModes.entries)
                              DropdownMenuItem(
                                  value: e.key, child: Text(e.value.label)),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              upd(
                                () => l.blendModeId = v,
                                propagateFx: false,
                                syncGroupBlend: true,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _miniSlider('Layer Opacity', l.opacity, 0.0, 1.0,
                        (v) => upd(() => l.opacity = v, propagateFx: false),
                        suffix: '%', recordUndo: false),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _proBgCard,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _proBorderSubtle),
                      ),
                      child: const Text(
                        'Tip: Click any style on the left (Color Overlay, Outer Glow, Drop Shadow, Stroke, Bevel & Emboss, Satin, Gradient or Pattern Overlay) to enable and customize it live on your canvas!',
                        style: TextStyle(
                            fontSize: 10.2, color: _proTextMuted, height: 1.4),
                      ),
                    ),
                  ],
                );

              case 'bevel':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Bevel & Emboss', 'bevel'),
                    const Text('Style',
                        style: TextStyle(fontSize: 10, color: _proTextMuted)),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final st in const [
                          (id: 'inner', lbl: 'Inner Bevel'),
                          (id: 'outer', lbl: 'Outer Bevel'),
                          (id: 'emboss', lbl: 'Emboss'),
                          (id: 'pillow', lbl: 'Pillow Emboss'),
                        ])
                          ChoiceChip(
                            label: Text(st.lbl, style: const TextStyle(fontSize: 9.8)),
                            selected: l.fxBevelStyle == st.id,
                            selectedColor: _proAccent,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => upd(() {
                              l.fxBevelEnabled = true;
                              l.fxBevelStyle = st.id;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _miniSlider('Depth / Size', l.fxBevelDepth, 1, 32,
                        (v) => upd(() { l.fxBevelEnabled = true; l.fxBevelDepth = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Light Angle', l.fxBevelAngleDeg, 0, 360,
                        (v) => upd(() { l.fxBevelEnabled = true; l.fxBevelAngleDeg = v; }),
                        suffix: '°', recordUndo: false),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Highlight',
                            color: l.fxBevelHighlightColor,
                            onColorPicked: (c) => upd(() {
                              l.fxBevelEnabled = true;
                              l.fxBevelHighlightColor = c;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Shadow',
                            color: l.fxBevelShadowColor,
                            onColorPicked: (c) => upd(() {
                              l.fxBevelEnabled = true;
                              l.fxBevelShadowColor = c;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _miniSlider('Highlight Opacity', l.fxBevelOpacity, 0.0, 1.0,
                        (v) => upd(() { l.fxBevelEnabled = true; l.fxBevelOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Shadow Opacity', l.fxBevelShadowOpacity, 0.0, 1.0,
                        (v) => upd(() { l.fxBevelEnabled = true; l.fxBevelShadowOpacity = v; }),
                        suffix: '%', recordUndo: false),
                  ],
                );

              case 'stroke':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Stroke', 'stroke'),
                    const Text('Position',
                        style: TextStyle(fontSize: 10, color: _proTextMuted)),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        for (final pos in const [
                          (id: 'outside', lbl: 'Outside'),
                          (id: 'inside', lbl: 'Inside'),
                          (id: 'center', lbl: 'Center'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: ChoiceChip(
                                label: Center(
                                    child: Text(pos.lbl,
                                        style: const TextStyle(fontSize: 9.8))),
                                selected: l.fxStrokePosition == pos.id,
                                selectedColor: _proAccent,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => upd(() {
                                  l.fxStrokeEnabled = true;
                                  l.fxStrokePosition = pos.id;
                                }),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _miniSlider('Size', l.fxStrokeWidth, 1, 50,
                        (v) => upd(() { l.fxStrokeEnabled = true; l.fxStrokeWidth = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Opacity', l.fxStrokeOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxStrokeEnabled = true; l.fxStrokeOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    const SizedBox(height: 6),
                    StudioColorSwatchButton(
                      label: 'Stroke Color',
                      color: l.fxStrokeColor,
                      onColorPicked: (c) => upd(() {
                        l.fxStrokeEnabled = true;
                        l.fxStrokeColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    quickSwatchesRow(l.fxStrokeColor, (c) => upd(() {
                      l.fxStrokeEnabled = true;
                      l.fxStrokeColor = c;
                    })),
                  ],
                );

              case 'inner_shadow':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Inner Shadow', 'inner_shadow'),
                    StudioColorSwatchButton(
                      label: 'Shadow Color',
                      color: l.fxInnerShadowColor,
                      onColorPicked: (c) => upd(() {
                        l.fxInnerShadowEnabled = true;
                        l.fxInnerShadowColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    _miniSlider('Opacity', l.fxInnerShadowOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxInnerShadowEnabled = true; l.fxInnerShadowOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Size / Blur', l.fxInnerShadowBlur, 0, 60,
                        (v) => upd(() { l.fxInnerShadowEnabled = true; l.fxInnerShadowBlur = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Distance X', l.fxInnerShadowOffsetX, -50, 50,
                        (v) => upd(() { l.fxInnerShadowEnabled = true; l.fxInnerShadowOffsetX = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Distance Y', l.fxInnerShadowOffsetY, -50, 50,
                        (v) => upd(() { l.fxInnerShadowEnabled = true; l.fxInnerShadowOffsetY = v; }),
                        suffix: 'px', recordUndo: false),
                  ],
                );

              case 'inner_glow':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Inner Glow', 'inner_glow'),
                    StudioColorSwatchButton(
                      label: 'Glow Color',
                      color: l.fxInnerGlowColor,
                      onColorPicked: (c) => upd(() {
                        l.fxInnerGlowEnabled = true;
                        l.fxInnerGlowColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    quickSwatchesRow(l.fxInnerGlowColor, (c) => upd(() {
                      l.fxInnerGlowEnabled = true;
                      l.fxInnerGlowColor = c;
                    })),
                    const SizedBox(height: 8),
                    _miniSlider('Opacity', l.fxInnerGlowOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxInnerGlowEnabled = true; l.fxInnerGlowOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Size / Blur', l.fxInnerGlowBlur, 2, 70,
                        (v) => upd(() { l.fxInnerGlowEnabled = true; l.fxInnerGlowBlur = v; }),
                        suffix: 'px', recordUndo: false),
                  ],
                );

              case 'satin':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Satin (Glossy Interior Sheen)', 'satin'),
                    StudioColorSwatchButton(
                      label: 'Satin Color',
                      color: l.fxSatinColor,
                      onColorPicked: (c) => upd(() {
                        l.fxSatinEnabled = true;
                        l.fxSatinColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    _miniSlider('Opacity', l.fxSatinOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxSatinEnabled = true; l.fxSatinOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Distance', l.fxSatinDistance, 2, 60,
                        (v) => upd(() { l.fxSatinEnabled = true; l.fxSatinDistance = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Size / Blur', l.fxSatinBlur, 2, 60,
                        (v) => upd(() { l.fxSatinEnabled = true; l.fxSatinBlur = v; }),
                        suffix: 'px', recordUndo: false),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: _proAccent,
                      value: l.fxSatinInvert,
                      onChanged: (v) => upd(() {
                        l.fxSatinEnabled = true;
                        l.fxSatinInvert = v == true;
                      }),
                      title: const Text('Invert Satin Contour',
                          style: TextStyle(fontSize: 10.5, color: _proText)),
                    ),
                  ],
                );

              case 'color_overlay':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Color Overlay (Recolor Icon / Layer)', 'color_overlay'),
                    StudioColorSwatchButton(
                      label: 'Overlay Color',
                      color: l.fxColorOverlayColor,
                      onColorPicked: (c) => upd(() {
                        l.fxColorOverlayEnabled = true;
                        l.fxColorOverlayColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    quickSwatchesRow(l.fxColorOverlayColor, (c) => upd(() {
                      l.fxColorOverlayEnabled = true;
                      l.fxColorOverlayColor = c;
                      if (l.fxColorOverlayOpacity < 0.05) {
                        l.fxColorOverlayOpacity = 1.0;
                      }
                    })),
                    const SizedBox(height: 10),
                    const Text('Blend Mode',
                        style: TextStyle(fontSize: 10, color: _proTextMuted)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final bm in const [
                          (id: 'normal', lbl: 'Normal'),
                          (id: 'multiply', lbl: 'Multiply'),
                          (id: 'screen', lbl: 'Screen'),
                          (id: 'overlay', lbl: 'Overlay'),
                          (id: 'softLight', lbl: 'Soft Light'),
                          (id: 'color', lbl: 'Color'),
                        ])
                          ChoiceChip(
                            label: Text(bm.lbl, style: const TextStyle(fontSize: 9.4)),
                            selected: l.fxColorOverlayBlendMode == bm.id,
                            selectedColor: _proAccent,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => upd(() {
                              l.fxColorOverlayEnabled = true;
                              l.fxColorOverlayBlendMode = bm.id;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _miniSlider('Opacity', l.fxColorOverlayOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxColorOverlayEnabled = true; l.fxColorOverlayOpacity = v; }),
                        suffix: '%', recordUndo: false),
                  ],
                );

              case 'grad_overlay':
                final fxGCols = l.fxGradOverlayColors.length >= 2
                    ? l.fxGradOverlayColors
                    : [l.fxGradOverlayColor1, l.fxGradOverlayColor2];
                final fxGStps = l.fxGradOverlayStops.length == fxGCols.length
                    ? l.fxGradOverlayStops
                    : List.generate(
                        fxGCols.length,
                        (i) => i / math.max(1, fxGCols.length - 1),
                      );
                final fxGStyle = l.fxGradOverlayStyle.isNotEmpty
                    ? l.fxGradOverlayStyle
                    : (l.fxGradOverlayIsRadial ? 'radial' : 'linear');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Gradient Overlay (Multi-Stop)', 'grad_overlay'),
                    _buildProMultiStopGradientEditor(
                      colors: fxGCols,
                      stops: fxGStps,
                      style: fxGStyle,
                      reverse: l.fxGradOverlayReverse,
                      angleDeg: l.fxGradOverlayAngleDeg,
                      selectedStopIdx: _selectedFxGradStopIdx,
                      recordUndo: false,
                      defaultAngleDeg: 90.0,
                      onSelectStop: (idx) =>
                          setDlg(() => _selectedFxGradStopIdx = idx),
                      onStopsChanged: (nc, ns) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayColors = List<Color>.from(nc);
                        l.fxGradOverlayStops = List<double>.from(ns);
                        l.fxGradOverlayColor1 = nc.first;
                        l.fxGradOverlayColor2 = nc.last;
                      }),
                      onStyleChanged: (st) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayStyle = st;
                        l.fxGradOverlayIsRadial = st == 'radial';
                      }),
                      onReverseChanged: (rev) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayReverse = rev;
                      }),
                      onAngleChanged: (deg) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayAngleDeg = deg;
                      }),
                      onApplyPreset: (gp) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayColors = List<Color>.from(gp.colors);
                        l.fxGradOverlayStops = List<double>.from(gp.stops);
                        l.fxGradOverlayColor1 = gp.colors.first;
                        l.fxGradOverlayColor2 = gp.colors.last;
                        l.fxGradOverlayStyle = gp.style;
                        l.fxGradOverlayIsRadial = gp.style == 'radial';
                        _selectedFxGradStopIdx = 0;
                      }),
                      onResetGradient: () => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayColors = [
                          const Color(0xFF06B6D4),
                          const Color(0xFFA855F7),
                        ];
                        l.fxGradOverlayStops = [0.0, 1.0];
                        l.fxGradOverlayColor1 = const Color(0xFF06B6D4);
                        l.fxGradOverlayColor2 = const Color(0xFFA855F7);
                        l.fxGradOverlayStyle = 'linear';
                        l.fxGradOverlayIsRadial = false;
                        l.fxGradOverlayReverse = false;
                        l.fxGradOverlayAngleDeg = 90.0;
                        l.fxGradOverlayOpacity = 0.90;
                        _selectedFxGradStopIdx = 0;
                      }),
                    ),
                    const SizedBox(height: 6),
                    _miniSlider(
                      'Opacity',
                      l.fxGradOverlayOpacity,
                      0.05,
                      1.0,
                      (v) => upd(() {
                        l.fxGradOverlayEnabled = true;
                        l.fxGradOverlayOpacity = v;
                      }),
                      suffix: '%',
                      recordUndo: false,
                      resetValue: 0.90,
                    ),
                  ],
                );

              case 'pattern_overlay':
                final normCurKind =
                    l.fxPatternKind == 'diag_stripes' ? 'diagonal' : l.fxPatternKind;
                final isCustomSelected = normCurKind.startsWith('custom:');
                final customItems = _PsCustomPatternStore.items;
                final qLow = fxPatternQuery.trim().toLowerCase();
                final allPatternEntries = <({String id, String label, String cat, bool isCustom, _PsCustomPatternItem? custom})>[
                  for (final cp in customItems)
                    (
                      id: cp.patternKindId,
                      label: cp.name,
                      cat: 'Custom',
                      isCustom: true,
                      custom: cp,
                    ),
                  for (final pt in _PsProStudioFxEngine.patternCatalog)
                    (
                      id: pt.id,
                      label: pt.label,
                      cat: pt.cat,
                      isCustom: false,
                      custom: null,
                    ),
                ];
                final filteredPatterns = allPatternEntries.where((e) {
                  if (fxPatternCat != 'All' && e.cat != fxPatternCat) {
                    return false;
                  }
                  if (qLow.isNotEmpty &&
                      !e.label.toLowerCase().contains(qLow) &&
                      !e.cat.toLowerCase().contains(qLow)) {
                    return false;
                  }
                  return true;
                }).toList();
                final curPatEntry = allPatternEntries
                    .where((e) => e.id == normCurKind)
                    .firstOrNull;
                const patCats = [
                  'All',
                  'Custom',
                  'Dots',
                  'Lines',
                  'Grid',
                  'Geometric',
                  'Ornament',
                  'Organic',
                  'Tech',
                  'Texture',
                  'Art',
                ];

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader(
                      'Pattern Overlay (${_PsProStudioFxEngine.patternCatalog.length} + ${customItems.length} Custom)',
                      'pattern_overlay',
                    ),
                    // Custom Pattern Creator / Importer Row!
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final item = await _importCustomPatternFromPc();
                              if (item != null) {
                                upd(() {
                                  l.fxPatternOverlayEnabled = true;
                                  l.fxPatternKind = item.patternKindId;
                                  l.fxPatternOverlayOpacity = math.max(
                                      l.fxPatternOverlayOpacity, 0.85);
                                  fxPatternCat = 'All';
                                });
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: _proAccent),
                              foregroundColor: _proAccentLight,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(0, 28),
                            ),
                            icon: const Icon(Icons.add_photo_alternate_outlined,
                                size: 13.5),
                            label: const Text('+ Import Pattern',
                                style: TextStyle(fontSize: 9.6)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final item =
                                  await _defineCustomPatternFromCurrentLayer(l);
                              if (item != null) {
                                upd(() {
                                  l.fxPatternOverlayEnabled = true;
                                  l.fxPatternKind = item.patternKindId;
                                  l.fxPatternOverlayOpacity = math.max(
                                      l.fxPatternOverlayOpacity, 0.85);
                                  fxPatternCat = 'All';
                                });
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: _proBorder),
                              foregroundColor: _proText,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(0, 28),
                            ),
                            icon: const Icon(Icons.dashboard_customize_outlined,
                                size: 13.5, color: Color(0xFF2DD4BF)),
                            label: const Text('Define from Layer',
                                style: TextStyle(fontSize: 9.6)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    // Search + Active Selected Pattern Indicator
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 28,
                            child: TextField(
                              style: const TextStyle(
                                  fontSize: 10.2, color: _proText),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: _proBgHeader,
                                hintText:
                                    'Search 52+ patterns (dots, brick, wood, carbon...)',
                                hintStyle: const TextStyle(
                                    fontSize: 9.5, color: _proTextDim),
                                prefixIcon: const Icon(Icons.search_rounded,
                                    size: 14, color: _proTextMuted),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 4),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(5),
                                  borderSide:
                                      const BorderSide(color: _proBorder),
                                ),
                              ),
                              onChanged: (v) =>
                                  setDlg(() => fxPatternQuery = v),
                            ),
                          ),
                        ),
                        if (curPatEntry != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            decoration: BoxDecoration(
                              color: _proAccent.withAlpha(38),
                              borderRadius: BorderRadius.circular(4),
                              border:
                                  Border.all(color: _proAccent.withAlpha(140)),
                            ),
                            child: Text(
                              curPatEntry.label.length > 16
                                  ? '${curPatEntry.label.substring(0, 15)}…'
                                  : curPatEntry.label,
                              style: const TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w600,
                                  color: _proAccentLight),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Category Filter Pills
                    SizedBox(
                      height: 24,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: patCats.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 4),
                        itemBuilder: (_, idx) {
                          final cat = patCats[idx];
                          final selCat = fxPatternCat == cat;
                          final label = cat == 'Custom'
                              ? 'Custom (${customItems.length})'
                              : cat;
                          return InkWell(
                            onTap: () => setDlg(() => fxPatternCat = cat),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selCat ? _proAccent : _proBgHeader,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color:
                                      selCat ? _proAccentLight : _proBorder,
                                ),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: selCat
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selCat ? Colors.white : _proTextMuted,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 7),
                    // Visual Scrollable Grid of All 52 Patterns + Custom Image Patterns!
                    Container(
                      height: 176,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _proBorder),
                      ),
                      child: filteredPatterns.isEmpty
                          ? Center(
                              child: Text(
                                fxPatternCat == 'Custom'
                                    ? 'No Custom Patterns yet — click "+ Import Pattern" or "Define from Layer" above!'
                                    : 'No patterns match "$fxPatternQuery".',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 10, color: _proTextMuted),
                              ),
                            )
                          : GridView.builder(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                mainAxisSpacing: 5,
                                crossAxisSpacing: 5,
                                childAspectRatio: 1.05,
                              ),
                              itemCount: filteredPatterns.length,
                              itemBuilder: (_, idx) {
                                final item = filteredPatterns[idx];
                                final isSel = normCurKind == item.id;
                                final shortName = item.label
                                    .replaceFirst(RegExp(r'^\d+\.\s*'), '');
                                return Tooltip(
                                  message: '${item.label} (${item.cat})',
                                  child: InkWell(
                                    onTap: () => upd(() {
                                      l.fxPatternOverlayEnabled = true;
                                      l.fxPatternKind = item.id;
                                    }),
                                    borderRadius: BorderRadius.circular(5),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: _proBgCanvas,
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: isSel
                                              ? _proAccentLight
                                              : _proBorder,
                                          width: isSel ? 1.8 : 1.0,
                                        ),
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            child: CustomPaint(
                                              painter: _PsPatternSwatchPainter(
                                                kind: item.id,
                                                fg: l.fxPatternColor,
                                                bg: const Color(0xFF1A1D24),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 3,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withAlpha(185),
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                  bottom: Radius.circular(4),
                                                ),
                                              ),
                                              child: Text(
                                                shortName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 8.0,
                                                  fontWeight: isSel
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: isSel
                                                      ? _proAccentLight
                                                      : Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (item.isCustom &&
                                              item.custom != null)
                                            Positioned(
                                              top: 2,
                                              right: 2,
                                              child: InkWell(
                                                onTap: () {
                                                  final delId =
                                                      item.custom!.id;
                                                  _PsCustomPatternStore
                                                      .deletePattern(delId);
                                                  if (normCurKind == item.id) {
                                                    upd(() => l.fxPatternKind =
                                                        'dots');
                                                  } else {
                                                    setDlg(() {});
                                                  }
                                                },
                                                child: Container(
                                                  width: 15,
                                                  height: 15,
                                                  decoration: BoxDecoration(
                                                    color: Colors.black
                                                        .withAlpha(200),
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                        color: _proDanger,
                                                        width: 0.8),
                                                  ),
                                                  child: const Icon(
                                                    Icons.close_rounded,
                                                    size: 10,
                                                    color: _proDanger,
                                                  ),
                                                ),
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
                    const SizedBox(height: 8),
                    if (!isCustomSelected) ...[
                      StudioColorSwatchButton(
                        label: 'Pattern Color',
                        color: l.fxPatternColor,
                        onColorPicked: (c) => upd(() {
                          l.fxPatternOverlayEnabled = true;
                          l.fxPatternColor = c;
                        }),
                      ),
                      const SizedBox(height: 6),
                      quickSwatchesRow(l.fxPatternColor, (c) => upd(() {
                        l.fxPatternOverlayEnabled = true;
                        l.fxPatternColor = c;
                      })),
                      const SizedBox(height: 6),
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: Text(
                          'Custom Image Pattern uses its original colors — adjust Scale & Opacity below.',
                          style: TextStyle(fontSize: 9.2, color: _proTextMuted),
                        ),
                      ),
                    _miniSlider('Scale / Tile Size', l.fxPatternScale, 8, 180,
                        (v) => upd(() { l.fxPatternOverlayEnabled = true; l.fxPatternScale = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Opacity', l.fxPatternOverlayOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxPatternOverlayEnabled = true; l.fxPatternOverlayOpacity = v; }),
                        suffix: '%', recordUndo: false),
                  ],
                );

              case 'outer_glow':
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Outer Glow', 'outer_glow'),
                    StudioColorSwatchButton(
                      label: 'Glow Color',
                      color: l.fxOuterGlowColor,
                      onColorPicked: (c) => upd(() {
                        l.fxOuterGlowEnabled = true;
                        l.fxOuterGlowColor = c;
                      }),
                    ),
                    const SizedBox(height: 8),
                    quickSwatchesRow(l.fxOuterGlowColor, (c) => upd(() {
                      l.fxOuterGlowEnabled = true;
                      l.fxOuterGlowColor = c;
                    })),
                    const SizedBox(height: 8),
                    _miniSlider('Opacity', l.fxOuterGlowOpacity, 0.05, 1.0,
                        (v) => upd(() { l.fxOuterGlowEnabled = true; l.fxOuterGlowOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Size / Blur', l.fxOuterGlowBlur, 2, 85,
                        (v) => upd(() { l.fxOuterGlowEnabled = true; l.fxOuterGlowBlur = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Spread / Intensity', l.fxOuterGlowPasses.toDouble(), 1, 4,
                        (v) => upd(() { l.fxOuterGlowEnabled = true; l.fxOuterGlowPasses = v.round(); }),
                        suffix: '×', recordUndo: false),
                  ],
                );

              case 'drop_shadow':
              default:
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionHeader('Drop Shadow', 'drop_shadow'),
                    StudioColorSwatchButton(
                      label: 'Shadow Color',
                      color: l.dropShadowColor,
                      onColorPicked: (c) => upd(() {
                        l.dropShadowEnabled = true;
                        l.dropShadowColor = c;
                      }),
                    ),
                    const SizedBox(height: 6),
                    _miniSlider('Opacity', l.dropShadowOpacity, 0.05, 1.0,
                        (v) => upd(() { l.dropShadowEnabled = true; l.dropShadowOpacity = v; }),
                        suffix: '%', recordUndo: false),
                    _miniSlider('Size / Blur', l.dropShadowBlur, 0, 90,
                        (v) => upd(() { l.dropShadowEnabled = true; l.dropShadowBlur = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Offset X', l.dropShadowOffsetX, -100, 100,
                        (v) => upd(() { l.dropShadowEnabled = true; l.dropShadowOffsetX = v; }),
                        suffix: 'px', recordUndo: false),
                    _miniSlider('Offset Y', l.dropShadowOffsetY, -100, 100,
                        (v) => upd(() { l.dropShadowEnabled = true; l.dropShadowOffsetY = v; }),
                        suffix: 'px', recordUndo: false),
                    const Divider(color: _proBorder, height: 18),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: _proAccent,
                      value: l.contactShadowEnabled,
                      onChanged: (v) => upd(() => l.contactShadowEnabled = v == true),
                      title: const Text('Ground / Contact Shadow (Studio Floor)',
                          style: TextStyle(fontSize: 10.2, color: _proText)),
                    ),
                    if (l.contactShadowEnabled) ...[
                      _miniSlider('Floor Opacity', l.contactShadowOpacity, 0.05, 1.0,
                          (v) => upd(() => l.contactShadowOpacity = v),
                          suffix: '%', recordUndo: false),
                      _miniSlider('Floor Offset Y', l.contactShadowOffsetY, -40, 100,
                          (v) => upd(() => l.contactShadowOffsetY = v),
                          suffix: 'px', recordUndo: false),
                    ],
                  ],
                );
            }
          }

          const styleMenu = <({String id, String label, bool hasCheck})>[
            (id: 'blending', label: 'Blending Options', hasCheck: false),
            (id: 'bevel', label: 'Bevel & Emboss', hasCheck: true),
            (id: 'stroke', label: 'Stroke', hasCheck: true),
            (id: 'inner_shadow', label: 'Inner Shadow', hasCheck: true),
            (id: 'inner_glow', label: 'Inner Glow', hasCheck: true),
            (id: 'satin', label: 'Satin', hasCheck: true),
            (id: 'color_overlay', label: 'Color Overlay', hasCheck: true),
            (id: 'grad_overlay', label: 'Gradient Overlay', hasCheck: true),
            (id: 'pattern_overlay', label: 'Pattern Overlay', hasCheck: true),
            (id: 'outer_glow', label: 'Outer Glow', hasCheck: true),
            (id: 'drop_shadow', label: 'Drop Shadow', hasCheck: true),
          ];

          final screenSz = MediaQuery.of(ctx).size;
          final double curMaxW = math.max(440.0, screenSz.width - 16.0);
          final double curMaxH = math.max(360.0, screenSz.height - 16.0);
          dlgW = dlgW.clamp(440.0, curMaxW);
          dlgH = dlgH.clamp(360.0, curMaxH);
          dlgX = dlgX.clamp(4.0, math.max(4.0, screenSz.width - 140.0));
          dlgY = dlgY.clamp(4.0, math.max(4.0, screenSz.height - 52.0));

          final double leftMenuW = dlgW < 540.0 ? 156.0 : 194.0;

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: dlgX,
                top: dlgY,
                width: dlgW,
                height: dlgH,
                child: Material(
                  color: _proBgPanel,
                  elevation: 22,
                  shadowColor: Colors.black87,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: _proBorder, width: 1.3),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // MOVABLE DRAG HEADER BAR (Grab anywhere on header to move freely!)
                          MouseRegion(
                            cursor: SystemMouseCursors.move,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (d) {
                                setDlg(() {
                                  dlgX = (dlgX + d.delta.dx).clamp(
                                    4.0,
                                    math.max(4.0, screenSz.width - 140.0),
                                  );
                                  dlgY = (dlgY + d.delta.dy).clamp(
                                    4.0,
                                    math.max(4.0, screenSz.height - 52.0),
                                  );
                                  _fxDialogPos = Offset(dlgX, dlgY);
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                decoration: const BoxDecoration(
                                  color: _proBgHeader,
                                  border: Border(bottom: BorderSide(color: _proBorder)),
                                ),
                                child: Row(
                                  children: [
                                    const Tooltip(
                                      message: 'Drag header to move • Drag corner/edges to resize',
                                      child: Icon(Icons.drag_indicator_rounded,
                                          size: 16, color: _proTextDim),
                                    ),
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: _proAccent,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('fx',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontStyle: FontStyle.italic,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white)),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isGroupTarget
                                            ? 'Group Style — ${l.name} (${groupChildren.length} layers)'
                                            : 'Layer Style — ${l.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: _proText),
                                      ),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                        minimumSize: const Size(0, 26),
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () {
                                        setState(() => _copiedLayerStyle = l.copy());
                                        setDlg(() {});
                                        _setStatus('Copied Layer Style from "${l.name}"');
                                      },
                                      icon: const Icon(Icons.content_copy_rounded, size: 12.5),
                                      label: const Text('Copy',
                                          style: TextStyle(fontSize: 9.8)),
                                    ),
                                    if (_copiedLayerStyle != null)
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          minimumSize: const Size(0, 26),
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () =>
                                            upd(() => l.copyFxFrom(_copiedLayerStyle!)),
                                        icon: const Icon(Icons.content_paste_rounded, size: 12.5),
                                        label: const Text('Paste',
                                            style: TextStyle(fontSize: 9.8)),
                                      ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => Navigator.pop(ctx, false),
                                      icon: const Icon(Icons.close_rounded,
                                          size: 17, color: _proTextMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // 2-PANE BODY (LEFT: 11 Photoshop Styles | RIGHT: Live Inspector)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // LEFT COLUMN: Classic Photoshop "Styles" Checklist!
                                  Container(
                                    width: leftMenuW,
                            decoration: BoxDecoration(
                              color: _proBgHeader,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _proBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: const BoxDecoration(
                                    border: Border(bottom: BorderSide(color: _proBorder)),
                                  ),
                                  child: const Text(
                                    'STYLES',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                      color: _proTextMuted,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ListView(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    children: [
                                      for (final item in styleMenu) ...[
                                        if (item.id == 'bevel')
                                          const Divider(color: _proBorderSubtle, height: 8),
                                        InkWell(
                                          onTap: () => setDlg(() => activeSec = item.id),
                                          child: Container(
                                            height: 33,
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                            decoration: BoxDecoration(
                                              color: activeSec == item.id
                                                  ? _proAccent.withAlpha(65)
                                                  : Colors.transparent,
                                              border: Border(
                                                left: BorderSide(
                                                  color: activeSec == item.id
                                                      ? _proAccentLight
                                                      : Colors.transparent,
                                                  width: 2.5,
                                                ),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                if (item.hasCheck)
                                                  SizedBox(
                                                    width: 22,
                                                    height: 22,
                                                    child: Checkbox(
                                                      value: isSecEnabled(item.id),
                                                      activeColor: _proAccent,
                                                      visualDensity: VisualDensity.compact,
                                                      materialTapTargetSize:
                                                          MaterialTapTargetSize.shrinkWrap,
                                                      onChanged: (v) =>
                                                          setSecEnabled(item.id, v == true),
                                                    ),
                                                  )
                                                else
                                                  const SizedBox(
                                                    width: 22,
                                                    child: Icon(Icons.tune_rounded,
                                                        size: 13.5, color: _proAccentLight),
                                                  ),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    item.label,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 10.8,
                                                      fontWeight: activeSec == item.id ||
                                                              (item.hasCheck &&
                                                                  isSecEnabled(item.id))
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                      color: activeSec == item.id
                                                          ? Colors.white
                                                          : (item.hasCheck &&
                                                                  isSecEnabled(item.id)
                                                              ? _proText
                                                              : _proTextMuted),
                                                    ),
                                                  ),
                                                ),
                                                if (item.hasCheck && isSecEnabled(item.id))
                                                  Container(
                                                    width: 5,
                                                    height: 5,
                                                    decoration: const BoxDecoration(
                                                      color: _proAccentLight,
                                                      shape: BoxShape.circle,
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
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),

                          // RIGHT COLUMN: Selected Style Live Inspector!
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _proBgCard.withAlpha(180),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _proBorder),
                              ),
                              child: SingleChildScrollView(
                                child: buildRightPane(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // FOOTER BAR (Proper Flex Row — Zero OverflowBar ParentData Error!)
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    decoration: const BoxDecoration(
                      color: _proBgHeader,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(9)),
                      border: Border(top: BorderSide(color: _proBorder)),
                    ),
                    child: Row(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 28),
                          ),
                          onPressed: () => upd(() => l.clearAllFx()),
                          child: const Text('Clear All',
                              style: TextStyle(fontSize: 10.2, color: _proDanger)),
                        ),
                        if (otherSelectedTargets.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          OutlinedButton(
                            onPressed: () => upd(() {
                              for (final other in otherSelectedTargets) {
                                other.copyFxFrom(l);
                              }
                              _statusText =
                                  'Applied Layer Style to all ${otherSelectedTargets.length + 1} selected layers!';
                            }),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: _proAccent),
                              foregroundColor: _proAccentLight,
                              minimumSize: const Size(0, 30),
                            ),
                            child: Text(
                              'Apply to All ${otherSelectedTargets.length + 1} Selected',
                              style: const TextStyle(fontSize: 10.2),
                            ),
                          ),
                        ],
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel',
                              style: TextStyle(fontSize: 11, color: _proTextMuted)),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _proAccent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            minimumSize: const Size(72, 30),
                          ),
                          child: const Text('OK',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // RIGHT EDGE RESIZE HANDLE
              Positioned(
                right: 0,
                top: 38,
                bottom: 18,
                width: 6,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanUpdate: (d) {
                      setDlg(() {
                        dlgW = (dlgW + d.delta.dx).clamp(440.0, curMaxW);
                        _fxDialogSize = Size(dlgW, dlgH);
                      });
                    },
                  ),
                ),
              ),

              // LEFT EDGE RESIZE HANDLE
              Positioned(
                left: 0,
                top: 38,
                bottom: 18,
                width: 6,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanUpdate: (d) {
                      setDlg(() {
                        final nextW = (dlgW - d.delta.dx).clamp(440.0, curMaxW);
                        final actualDelta = dlgW - nextW;
                        dlgW = nextW;
                        dlgX = (dlgX + actualDelta).clamp(
                          4.0,
                          math.max(4.0, screenSz.width - 140.0),
                        );
                        _fxDialogSize = Size(dlgW, dlgH);
                        _fxDialogPos = Offset(dlgX, dlgY);
                      });
                    },
                  ),
                ),
              ),

              // BOTTOM EDGE RESIZE HANDLE
              Positioned(
                left: 18,
                right: 18,
                bottom: 0,
                height: 6,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUpDown,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanUpdate: (d) {
                      setDlg(() {
                        dlgH = (dlgH + d.delta.dy).clamp(360.0, curMaxH);
                        _fxDialogSize = Size(dlgW, dlgH);
                      });
                    },
                  ),
                ),
              ),

              // BOTTOM-RIGHT CORNER RESIZE GRIP
              Positioned(
                right: 0,
                bottom: 0,
                width: 18,
                height: 18,
                child: Tooltip(
                  message: 'Drag corner to resize Layer Style window',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeftDownRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) {
                        setDlg(() {
                          dlgW = (dlgW + d.delta.dx).clamp(440.0, curMaxW);
                          dlgH = (dlgH + d.delta.dy).clamp(360.0, curMaxH);
                          _fxDialogSize = Size(dlgW, dlgH);
                        });
                      },
                      child: const Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: EdgeInsets.all(2.5),
                          child: Icon(
                            Icons.signal_cellular_4_bar_rounded,
                            size: 11,
                            color: _proTextDim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    if (!mounted) return;
    if (result == true) {
      if (changedAny) {
        _hasUnsavedChanges = true;
        _undoStack.add(undoSnapBefore);
        if (_undoStack.length > _maxHistorySteps) _undoStack.removeAt(0);
        _redoStack.clear();
        _setStatus(isGroupTarget
            ? 'Updated Group Layer Style on "${l.name}" (${groupChildren.length} layers • Ctrl+Z Undo)'
            : 'Updated Layer Style on "${l.name}" (Ctrl+Z Undo)');
      }
    } else if (changedAny) {
      // Cancel cleanly reverts the layer/group AND all group children back to before opening!
      setState(() {
        l.copyFxFrom(beforeBackup, includeBlending: true);
        if (isGroupTarget) {
          for (final child in groupChildren) {
            final orig = childBackups[child.id];
            if (orig != null) {
              child.copyFxFrom(orig, includeBlending: true);
            }
          }
        }
      });
      _scheduleCanvasTick();
    }
    _studioFocusNode.requestFocus();
  }

  // ===========================================================================
  // EYEDROPPER PIXEL SAMPLER
  // ===========================================================================
  Future<void> _sampleEyedropperAt(Offset docPt) async {
    try {
      const sampleW = 256;
      final sampleH = math.max(64, (sampleW * _docHeight / math.max(1, _docWidth)).round());
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, sampleW.toDouble(), sampleH.toDouble()));
      c.scale(sampleW / _docWidth, sampleH / _docHeight);
      final painter = _PsDocumentPainter(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers,
        getActiveStroke: () => null,
        getActiveStrokeLayerId: () => null,
        getActiveStrokeOnMask: () => false,
        showMaskOverlay: false,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgGradColors: _canvasBgGradColors,
        canvasBgGradStops: _canvasBgGradStops,
        canvasBgGradStyle: _canvasBgGradStyle,
        canvasBgGradAngleDeg: _canvasBgGradAngleDeg,
        canvasBgGradReverse: _canvasBgGradReverse,
        canvasBgBlur: _canvasBgBlur,
        showCheckerboard: false,
        colorMatrix: _buildGlobalColorMatrix(),
        curveMaster: _showBeforeOriginal ? null : _curveMaster,
        curveR: _showBeforeOriginal ? null : _curveR,
        curveG: _showBeforeOriginal ? null : _curveG,
        curveB: _showBeforeOriginal ? null : _curveB,
        vignette: _vignette,
        showBeforeOriginal: _showBeforeOriginal,
        selectedLayerId: null,
        selectionRect: null,
        marqueeIsEllipse: false,
        penNodes: const [],
        penPathClosed: false,
        penSelectedNodeIdx: null,
        getPenHoverPt: () => null,
        penHoverClosesPath: false,
        showGuides: false,
        hGuides: const [],
        vGuides: const [],
        showCropOverlay: false,
        cropTop: 0,
        cropBottom: 0,
        cropLeft: 0,
        cropRight: 0,
        gradPreviewStart: null,
        gradPreviewEnd: null,
        gradPreviewC1: _activeColor,
        gradPreviewC2: _secondaryColor,
      );
      painter.paint(c, Size(_docWidth.toDouble(), _docHeight.toDouble()));
      final pic = rec.endRecording();
      final img = await pic.toImage(sampleW, sampleH);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      pic.dispose();
      if (bd == null) return;
      final px = (docPt.dx / _docWidth * sampleW).round().clamp(0, sampleW - 1);
      final py = (docPt.dy / _docHeight * sampleH).round().clamp(0, sampleH - 1);
      final off = (py * sampleW + px) * 4;
      final r = bd.getUint8(off);
      final g = bd.getUint8(off + 1);
      final b = bd.getUint8(off + 2);
      final picked = Color.fromARGB(255, r, g, b);
      if (mounted) {
        setState(() {
          _activeColor = picked;
          _statusText = 'Sampled Color: ${ColorUtils.toHex(picked)}';
        });
      }
    } catch (_) {}
  }

  // ===========================================================================
  // CANVAS COORDINATE MAPPING & POINTER INTERACTIONS
  // ===========================================================================
  void _fitCanvasToViewport() {
    if (_viewportSize.width < 80 || _viewportSize.height < 80) return;
    final z = math.min(
      (_viewportSize.width - 56) / math.max(1, _docWidth),
      (_viewportSize.height - 56) / math.max(1, _docHeight),
    ).clamp(0.10, 3.0);
    setState(() {
      _zoom = z;
      _panOffset = Offset.zero;
    });
  }

  Offset _screenToDoc(Offset localPos) {
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final rel = localPos - center - _panOffset;
    return Offset(
      (rel.dx / _zoom) + (_docWidth / 2.0),
      (rel.dy / _zoom) + (_docHeight / 2.0),
    );
  }

  /// Returns the live document-space bounding box size (width, height) for any layer
  /// (for Text layers, computes exact rendered text bounds so the 4 corners hug the text tightly!)
  Size _getEffectiveLayerBoxSize(PsLayer l) {
    if (l.type == 'text') {
      return _PsDocumentPainter.measureTextVisualSize(l);
    }
    return Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
  }

  /// Transforms a document-space point into [l]'s unrotated local frame centered at (0,0)
  Offset _docToLayerLocal(PsLayer l, Offset docPt) {
    final dx = docPt.dx - l.x;
    final dy = docPt.dy - l.y;
    if (l.rotationDeg.abs() <= 0.01) return Offset(dx, dy);
    final rad = -l.rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    return Offset(dx * cosA - dy * sinA, dx * sinA + dy * cosA);
  }

  /// Transforms a local offset in [l]'s frame back into document coordinates
  Offset _layerLocalToDoc(PsLayer l, Offset localPt) {
    if (l.rotationDeg.abs() <= 0.01) {
      return Offset(l.x + localPt.dx, l.y + localPt.dy);
    }
    final rad = l.rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    return Offset(
      l.x + (localPt.dx * cosA - localPt.dy * sinA),
      l.y + (localPt.dx * sinA + localPt.dy * cosA),
    );
  }

  /// Hit-tests Perspective 4 corners (when Perspective Mode is ON) OR the 8 resize handles + top rotation knob!
  bool get _areTransformHandlesVisible =>
      (_showTransformControls && !_transformHandlesDismissed) ||
      _transformSessionActive ||
      _perspectiveEditMode;

  Offset _getLayerAnchorLocal(PsLayer l) {
    final sz = _getEffectiveLayerBoxSize(l);
    return Offset(l.anchorX * sz.width, l.anchorY * sz.height);
  }

  Offset _getLayerAnchorDoc(PsLayer l) =>
      _layerLocalToDoc(l, _getLayerAnchorLocal(l));

  String _anchorNameFor(double ax, double ay) {
    const eps = 0.03;
    String hx = (ax + 0.5).abs() < eps
        ? 'Left'
        : (ax.abs() < eps ? 'Center' : ((ax - 0.5).abs() < eps ? 'Right' : '${(ax * 100).round()}%'));
    String vy = (ay + 0.5).abs() < eps
        ? 'Top'
        : (ay.abs() < eps ? 'Middle' : ((ay - 0.5).abs() < eps ? 'Bottom' : '${(ay * 100).round()}%'));
    if (vy == 'Middle' && hx == 'Center') return 'Center';
    return '$vy-$hx';
  }

  void _setLayerAnchorNormalized(PsLayer l, double ax, double ay) {
    _set(() {
      l.anchorX = ax.clamp(-2.5, 2.5);
      l.anchorY = ay.clamp(-2.5, 2.5);
      _showAnchorPoint = true;
      _transformHandlesDismissed = false;
      _statusText =
          'Anchor Point: ${_anchorNameFor(l.anchorX, l.anchorY)} — Rotate & Scale now pivot around ⊕!';
    });
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Rotates [l] to [newRotDeg] while keeping its Anchor Point (⊕) pinned on the canvas!
  void _setLayerRotationAroundAnchor(PsLayer l, double newRotDeg) {
    final pivotBefore = _getLayerAnchorDoc(l);
    l.rotationDeg = ((newRotDeg + 180) % 360) - 180;
    final pivotAfter = _getLayerAnchorDoc(l);
    final corr = pivotBefore - pivotAfter;
    l.x += corr.dx;
    l.y += corr.dy;
    if (l.type == 'paint') _shiftLayerPaintStrokes(l, corr.dx, corr.dy);
    if (l.hasMask && l.maskLinked) _shiftLayerMaskStrokes(l, corr.dx, corr.dy);
  }

  /// Scales [l] to [newScale] while keeping its Anchor Point (⊕) pinned on the canvas!
  void _setLayerScaleAroundAnchor(PsLayer l, double newScale) {
    final pivotBefore = _getLayerAnchorDoc(l);
    l.scale = newScale.clamp(0.04, 12.0);
    final pivotAfter = _getLayerAnchorDoc(l);
    final corr = pivotBefore - pivotAfter;
    l.x += corr.dx;
    l.y += corr.dy;
    if (l.type == 'paint') _shiftLayerPaintStrokes(l, corr.dx, corr.dy);
    if (l.hasMask && l.maskLinked) _shiftLayerMaskStrokes(l, corr.dx, corr.dy);
  }

  String? _hitTestTransformHandle(PsLayer l, Offset docPt) {
    if (!_areTransformHandlesVisible) return null;
    if (!l.visible ||
        l.locked ||
        (l.type == 'paint' && l.paintStrokes.isEmpty) ||
        l.type == 'gradient' ||
        l.type == 'group' ||
        l.type == 'adjustment') {
      return null;
    }
    final local = _docToLayerLocal(l, docPt);
    final hitR = (16.0 / _zoom).clamp(8.0, 42.0);

    // Priority: 4 independent golden Perspective / Free-Distort corners!
    if (_perspectiveEditMode && l.perspectiveCorners != null && l.perspectiveCorners!.length == 4) {
      String? bestP;
      double bestD = hitR * 1.15;
      for (int i = 0; i < 4; i++) {
        final d = (local - l.perspectiveCorners![i]).distance;
        if (d <= bestD) {
          bestD = d;
          bestP = 'p$i';
        }
      }
      if (bestP != null) return bestP;
    }

    final sz = _getEffectiveLayerBoxSize(l);
    final hw = math.max(12.0, sz.width / 2.0);
    final hh = math.max(12.0, sz.height / 2.0);
    final rotStem = (28.0 / _zoom).clamp(16.0, 64.0);

    final handles = <String, Offset>{
      'tl': Offset(-hw, -hh),
      'tr': Offset(hw, -hh),
      'bl': Offset(-hw, hh),
      'br': Offset(hw, hh),
      'mt': Offset(0, -hh),
      'mb': Offset(0, hh),
      'ml': Offset(-hw, 0),
      'mr': Offset(hw, 0),
      'rot': Offset(0, -hh - rotStem),
    };
    String? bestKey;
    double bestDist = hitR;
    // If Alt is held, let user grab the Anchor Point even when it sits directly on a corner handle!
    final Offset anchorLocal = _getLayerAnchorLocal(l);
    if (_showAnchorPoint && HardwareKeyboard.instance.isAltPressed) {
      if ((local - anchorLocal).distance <= hitR * 1.1) {
        return 'anchor';
      }
    }
    for (final e in handles.entries) {
      final d = (local - e.value).distance;
      if (d <= bestDist) {
        bestDist = d;
        bestKey = e.key;
      }
    }
    if (bestKey == null && _showAnchorPoint) {
      if ((local - anchorLocal).distance <= hitR) {
        return 'anchor';
      }
    }
    return bestKey;
  }

  MouseCursor _cursorForTransformHandle(String handle) => switch (handle) {
        'tl' || 'br' => SystemMouseCursors.resizeUpLeftDownRight,
        'tr' || 'bl' => SystemMouseCursors.resizeUpRightDownLeft,
        'ml' || 'mr' => SystemMouseCursors.resizeLeftRight,
        'mt' || 'mb' => SystemMouseCursors.resizeUpDown,
        'rot' => SystemMouseCursors.grab,
        'anchor' => SystemMouseCursors.move,
        'p0' || 'p1' || 'p2' || 'p3' => SystemMouseCursors.grab,
        _ => SystemMouseCursors.move,
      };

  /// Returns the axis-aligned document-space bounding box of [l] (accounts for scale & rotation!)
  Rect _getLayerDocBoundingRect(PsLayer l) {
    final sz = _getEffectiveLayerBoxSize(l);
    final hw = sz.width * 0.5;
    final hh = sz.height * 0.5;
    if (l.rotationDeg.abs() <= 0.01) {
      return Rect.fromLTRB(l.x - hw, l.y - hh, l.x + hw, l.y + hh);
    }
    final rad = l.rotationDeg * math.pi / 180.0;
    final c = math.cos(rad).abs();
    final s = math.sin(rad).abs();
    final rotHalfW = hw * c + hh * s;
    final rotHalfH = hw * s + hh * c;
    return Rect.fromLTRB(
      l.x - rotHalfW,
      l.y - rotHalfH,
      l.x + rotHalfW,
      l.y + rotHalfH,
    );
  }

  /// Debounced micro-undo for Keyboard Arrow nudging (groups rapid arrow holds cleanly)
  void _pushDebouncedArrowUndo(String label) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastArrowUndoMs > 850) {
      _pushUndo(label);
    }
    _lastArrowUndoMs = now;
  }

  /// Nudges ALL selected Direct Selection anchor points OR selected unlocked layers by (dx, dy) via Arrow keys!
  bool _nudgeSelectedLayersByArrow(double dx, double dy) {
    if ((_activeTool == PsTool.directSelect ||
            _activeTool == PsTool.pen ||
            _activeTool == PsTool.curvature) &&
        _penNodes.isNotEmpty) {
      final targets = <int>{..._penSelectedNodeIndices};
      if (targets.isEmpty && _penSelectedNodeIdx != null) {
        targets.add(_penSelectedNodeIdx!);
      }
      if (targets.isNotEmpty) {
        _pushDebouncedArrowUndo('Nudge Anchor Point(s)');
        setState(() {
          for (final idx in targets) {
            if (idx >= 0 && idx < _penNodes.length) {
              _penNodes[idx].pos =
                  Offset(_penNodes[idx].pos.dx + dx, _penNodes[idx].pos.dy + dy);
            }
          }
          _syncPenNodesToEditingShapeLayer();
          _statusText =
              'Nudged ${targets.length} anchor point(s) (${dx.round()}px, ${dy.round()}px • Shift+Arrow = 10px)';
        });
        _scheduleCanvasTick();
        return true;
      }
    }
    final ids = <String>{..._selectedLayerIds};
    if (ids.isEmpty && _selectedLayerId != null) {
      ids.add(_selectedLayerId!);
    }
    if ((_activeTool == PsTool.marquee || _activeTool == PsTool.lasso) &&
        _hasActiveSelection) {
      setState(() {
        if (_selectionPath != null) {
          _selectionPath = _selectionPath!.shift(Offset(dx, dy));
        }
        if (_selectionRect != null) {
          _selectionRect = _selectionRect!.shift(Offset(dx, dy));
        }
        for (int i = 0; i < _lassoPoints.length; i++) {
          _lassoPoints[i] = _lassoPoints[i] + Offset(dx, dy);
        }
        _statusText =
            'Nudged Selection (${dx.round()}px, ${dy.round()}px • Shift+Arrow = 10px)';
      });
      _scheduleCanvasTick();
      return true;
    }

    if (ids.isEmpty) return false;

    final curSel = _selectedLayer;
    if (_editingMask &&
        curSel != null &&
        !curSel.locked &&
        curSel.hasMask &&
        !curSel.maskLinked) {
      _pushDebouncedArrowUndo('Nudge Mask');
      setState(() {
        _shiftLayerMaskStrokes(curSel, dx, dy, shiftBaseMaskOffset: true);
        _statusText =
            'Nudged Mask of "${curSel.name}" (${dx.round() >= 0 ? "+${dx.round()}" : "${dx.round()}"}, ${dy.round() >= 0 ? "+${dy.round()}" : "${dy.round()}"} px)';
      });
      _scheduleCanvasTick();
      return true;
    }

    // If any selected item is a Group folder, also nudge all unlocked child layers inside it!
    final selectedGroupIds = _layers
        .where((l) => ids.contains(l.id) && l.type == 'group' && !l.locked)
        .map((l) => l.id)
        .toSet();
    final targets = _layers
        .where((l) =>
            (ids.contains(l.id) ||
                (l.groupId != null && selectedGroupIds.contains(l.groupId))) &&
            !l.locked &&
            l.type != 'group' &&
            l.type != 'adjustment' &&
            (l.type != 'paint' || l.paintStrokes.isNotEmpty) &&
            l.type != 'gradient')
        .toList();
    if (targets.isEmpty) return false;

    _pushDebouncedArrowUndo(
      targets.length == 1
          ? 'Nudge "${targets.first.name}"'
          : 'Nudge ${targets.length} Layers',
    );
    setState(() {
      for (final l in targets) {
        l.x += dx;
        l.y += dy;
        if (l.type == 'paint') {
          _shiftLayerPaintStrokes(l, dx, dy);
        }
        if (l.hasMask && l.maskLinked) {
          _shiftLayerMaskStrokes(l, dx, dy);
        }
      }
      if (targets.length == 1) {
        final t = targets.first;
        _statusText =
            'Moved "${t.name}" → X: ${t.x.round()}, Y: ${t.y.round()} (Hold Shift+Arrow for 10px)';
      } else {
        _statusText =
            'Nudged ${targets.length} layers (${dx.round()}px, ${dy.round()}px • Shift+Arrow = 10px)';
      }
    });
    _scheduleCanvasTick();
    return true;
  }

  PsLayer? _hitTestLayer(Offset docPt) {
    for (int i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i];
      if (!l.visible || l.locked) continue;
      if ((l.type == 'paint' && l.paintStrokes.isEmpty) || l.type == 'gradient' || l.type == 'group' || l.type == 'adjustment') continue;
      final sz = _getEffectiveLayerBoxSize(l);
      final local = _docToLayerLocal(l, docPt);
      final halfW = sz.width * 0.5 + (10.0 / _zoom).clamp(4.0, 22.0);
      final halfH = sz.height * 0.5 + (10.0 / _zoom).clamp(4.0, 22.0);
      if (local.dx.abs() <= halfW && local.dy.abs() <= halfH) {
        return l;
      }
    }
    return null;
  }

  void _setBrushSize(double nextSize) {
    final clamped = nextSize.clamp(1.0, 3000.0);
    setState(() {
      _brushSize = clamped;
      final txt = clamped.round().toString();
      if (_brushSizeCtrl.text != txt) {
        _brushSizeCtrl.value = TextEditingValue(
          text: txt,
          selection: TextSelection.collapsed(offset: txt.length),
        );
      }
    });
    _cursorPosNotifier.value = _cursorPosNotifier.value;
  }

  /// Resolves whether Brush/Eraser should paint the Layer Mask on [target]
  PsLayer? _resolveMaskOrPaintTarget() {
    PsLayer? target = _selectedLayer;
    if (target != null) return target;
    for (final l in _layers.reversed) {
      if (l.hasMask && !l.locked) return l;
    }
    return null;
  }

  void _startDirectBrushStroke(Offset localPos) {
    if (_activeTool != PsTool.brush && _activeTool != PsTool.eraser) return;
    if (_layersPanelFocused) setState(() => _layersPanelFocused = false);
    _studioFocusNode.requestFocus();
    if (_showPenFlyout || _showTextFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
      });
    }

    _PsBrushSpriteCache.prewarm(_brushHardness, onReady: _scheduleCanvasTick);
    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    PsLayer? target = _resolveMaskOrPaintTarget();
    if (target != null && target.locked) {
      _setStatus('Layer "${target.name}" is locked.');
      return;
    }

    final shouldPaintMask = target != null &&
        target.type != 'paint' &&
        (target.hasMask || _editingMask || _activeTool == PsTool.eraser);

    if (shouldPaintMask) {
      final isReveal = _activeTool == PsTool.eraser ? false : _maskBrushReveal;
      _pushUndo(isReveal ? 'Mask Reveal Brush' : 'Mask Hide Brush');
      final needsUiSync =
          _selectedLayerId != target.id || !_editingMask || !target.hasMask;
      _selectedLayerId = target.id;
      if (!target.hasMask) {
        target.hasMask = true;
        target.maskInverted = false;
      }
      _editingMask = true;

      // Ensure previous strokes are baked into 1 single bitmap so painting is O(1) ultra-smooth!
      if (target.maskStrokes.isNotEmpty && target.cachedMaskImage == null) {
        _bakeLayerMaskCache(target);
      }

      _activeStrokeTargetsMask = true;
      _activeStrokeTargetLayerId = target.id;
      final stroke = PsStroke(
        points: [],
        color: isReveal ? Colors.white : Colors.black,
        size: _brushSize,
        opacity: _brushOpacity,
        hardness: _brushHardness,
        flow: _brushFlow,
        isReveal: isReveal,
      );
      stroke.appendSmoothPoint(docPt);
      _activeStroke = stroke;
      _isDirectBrushing = true;
      _scheduleCanvasTick();
      if (needsUiSync) setState(() {});
      return;
    }

    if (target == null || target.type != 'paint') {
      _pushUndo('Paint Brush');
      final newPaint = PsLayer(
        id: 'paint_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Paint Layer ${_layers.where((l) => l.type == 'paint').length + 1}',
        type: 'paint',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
      );
      _layers.add(newPaint);
      _setSingleLayerSelection(newPaint.id);
      _editingMask = false;
      target = newPaint;
      setState(() {});
    } else {
      _pushUndo(_activeTool == PsTool.eraser ? 'Eraser Stroke' : 'Paint Brush');
    }

    _activeStrokeTargetsMask = false;
    _activeStrokeTargetLayerId = target.id;
    final stroke = PsStroke(
      points: [],
      color: _activeColor,
      size: _brushSize,
      opacity: _brushOpacity,
      hardness: _brushHardness,
      flow: _brushFlow,
      isEraser: _activeTool == PsTool.eraser,
    );
    stroke.appendSmoothPoint(docPt);
    _activeStroke = stroke;
    _isDirectBrushing = true;
    _scheduleCanvasTick();
  }

  void _moveDirectBrushStroke(Offset localPos) {
    if (!_isDirectBrushing || _activeStroke == null) return;
    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    if (_activeStroke!.appendSmoothPoint(docPt)) {
      // Incremental chunk bake on super-long continuous rubs (> 240 dabs) so FPS stays locked forever!
      if (_activeStrokeTargetsMask &&
          !_isBakingMask &&
          _activeStroke!.getDabs().length > 240) {
        final targetId = _activeStrokeTargetLayerId ?? _selectedLayerId;
        PsLayer? target;
        for (final l in _layers) {
          if (l.id == targetId) {
            target = l;
            break;
          }
        }
        if (target != null) {
          final lastPt = _activeStroke!.points.last;
          target.maskStrokes.add(_activeStroke!);
          final cont = PsStroke(
            points: [],
            color: _activeStroke!.color,
            size: _activeStroke!.size,
            opacity: _activeStroke!.opacity,
            hardness: _activeStroke!.hardness,
            flow: _activeStroke!.flow,
            isReveal: _activeStroke!.isReveal,
          );
          cont.appendSmoothPoint(lastPt);
          _activeStroke = cont;
          _bakeLayerMaskCache(target);
        }
      }
      _scheduleCanvasTick();
    }
  }

  void _endDirectBrushStroke() {
    if (!_isDirectBrushing) return;
    _isDirectBrushing = false;
    final finished = _activeStroke;
    final targetId = _activeStrokeTargetLayerId ?? _selectedLayerId;
    final onMask = _activeStrokeTargetsMask;
    _activeStroke = null;
    _activeStrokeTargetLayerId = null;

    if (finished != null && targetId != null) {
      PsLayer? target;
      for (final l in _layers) {
        if (l.id == targetId) {
          target = l;
          break;
        }
      }
      if (target != null) {
        if (onMask) {
          target.maskStrokes.add(finished);
          _bakeLayerMaskCache(target);
        } else {
          target.paintStrokes.add(finished);
          // Symmetry / Mirror Drawing Mode (Vertical, Horizontal, or 4-Way Quad Mandala!)
          if (_brushSymmetryMode != 'off' && finished.points.isNotEmpty) {
            PsStroke mirrorStroke(List<Offset> pts) => PsStroke(
                  points: pts,
                  color: finished.color,
                  size: finished.size,
                  opacity: finished.opacity,
                  hardness: finished.hardness,
                  flow: finished.flow,
                  isEraser: finished.isEraser,
                );
            final w = _docWidth.toDouble();
            final h = _docHeight.toDouble();
            if (_brushSymmetryMode == 'vertical' || _brushSymmetryMode == 'quad') {
              target.paintStrokes.add(mirrorStroke(
                finished.points.map((pt) => Offset(w - pt.dx, pt.dy)).toList(),
              ));
            }
            if (_brushSymmetryMode == 'horizontal' || _brushSymmetryMode == 'quad') {
              target.paintStrokes.add(mirrorStroke(
                finished.points.map((pt) => Offset(pt.dx, h - pt.dy)).toList(),
              ));
            }
            if (_brushSymmetryMode == 'quad') {
              target.paintStrokes.add(mirrorStroke(
                finished.points.map((pt) => Offset(w - pt.dx, h - pt.dy)).toList(),
              ));
            }
          }
          _recomputePaintLayerTightBounds(target);
          _bakeLayerPaintCheckpoint(target);
        }
      }
    }
    _scheduleCanvasTick();
    if (mounted) setState(() {});
  }

  // ===========================================================================
  // FEATURE 5: ON-CANVAS INTERACTIVE MULTI-STOP GRADIENT LINE & COLOR PINS
  // ===========================================================================
  void _ensureGradientLayerStopsNormalized(PsLayer gl) {
    if (gl.gradColors.length >= 2 && gl.gradStops.length == gl.gradColors.length) {
      return;
    }
    if (gl.gradHasMidColor) {
      gl.gradColors = [gl.gradColor1, gl.gradMidColor, gl.gradColor2];
      gl.gradStops = [0.0, 0.5, 1.0];
    } else {
      gl.gradColors = [gl.gradColor1, gl.gradColor2];
      gl.gradStops = [0.0, 1.0];
    }
  }

  Color _sampleGradientLayerAt(PsLayer gl, double rawStop) {
    _ensureGradientLayerStopsNormalized(gl);
    final pairs = List.generate(
      gl.gradColors.length,
      (i) => (c: gl.gradColors[i], s: gl.gradStops[i].clamp(0.0, 1.0)),
    )..sort((a, b) => a.s.compareTo(b.s));
    final t = rawStop.clamp(0.0, 1.0);
    if (t <= pairs.first.s) return pairs.first.c;
    if (t >= pairs.last.s) return pairs.last.c;
    for (int i = 0; i < pairs.length - 1; i++) {
      if (t >= pairs[i].s && t <= pairs[i + 1].s) {
        final span = math.max(0.0001, pairs[i + 1].s - pairs[i].s);
        return Color.lerp(pairs[i].c, pairs[i + 1].c, (t - pairs[i].s) / span)!;
      }
    }
    return pairs.last.c;
  }

  ({String kind, int stopIdx, double projT})? _hitTestOnCanvasGradient(
    PsLayer gl,
    Offset docPt,
  ) {
    final p1 = Offset(
      gl.gradStartFrac.dx * _docWidth,
      gl.gradStartFrac.dy * _docHeight,
    );
    final p2 = Offset(
      gl.gradEndFrac.dx * _docWidth,
      gl.gradEndFrac.dy * _docHeight,
    );
    final hitR = (15.0 / _zoom).clamp(8.0, 38.0);
    _ensureGradientLayerStopsNormalized(gl);
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    // 1. Interior Color Stop Pins (or any stop pin when Alt is held!)
    int bestPin = -1;
    double bestPinDist = hitR;
    for (int i = 0; i < gl.gradColors.length; i++) {
      final visT = (gl.gradReverse ? (1.0 - gl.gradStops[i]) : gl.gradStops[i])
          .clamp(0.0, 1.0);
      final nearEndpoint = visT <= 0.035 || visT >= 0.965;
      if (nearEndpoint && !isAlt) continue;
      final pt = Offset.lerp(p1, p2, visT)!;
      final d = (docPt - pt).distance;
      if (d <= bestPinDist) {
        bestPinDist = d;
        bestPin = i;
      }
    }
    if (bestPin != -1) {
      return (kind: 'stop', stopIdx: bestPin, projT: gl.gradStops[bestPin]);
    }

    // 2. Start / End Diamond Handles (reposition gradient angle/span live on canvas!)
    if ((docPt - p1).distance <= hitR * 1.15) {
      return (kind: 'start', stopIdx: 0, projT: 0.0);
    }
    if ((docPt - p2).distance <= hitR * 1.15) {
      return (kind: 'end', stopIdx: gl.gradColors.length - 1, projT: 1.0);
    }

    // 3. Any remaining pin near endpoints
    for (int i = 0; i < gl.gradColors.length; i++) {
      final visT = (gl.gradReverse ? (1.0 - gl.gradStops[i]) : gl.gradStops[i])
          .clamp(0.0, 1.0);
      final pt = Offset.lerp(p1, p2, visT)!;
      if ((docPt - pt).distance <= hitR) {
        return (kind: 'stop', stopIdx: i, projT: gl.gradStops[i]);
      }
    }

    // 4. Point directly along the gradient line segment (click to insert a new color pin!)
    final seg = p2 - p1;
    final len2 = seg.dx * seg.dx + seg.dy * seg.dy;
    if (len2 > 16.0) {
      final visT = (((docPt.dx - p1.dx) * seg.dx + (docPt.dy - p1.dy) * seg.dy) /
              len2)
          .clamp(0.0, 1.0);
      final proj = Offset(p1.dx + seg.dx * visT, p1.dy + seg.dy * visT);
      if (visT > 0.04 && visT < 0.96 && (docPt - proj).distance <= hitR * 0.85) {
        final rawStop = gl.gradReverse ? (1.0 - visT) : visT;
        return (kind: 'line', stopIdx: -1, projT: rawStop.clamp(0.0, 1.0));
      }
    }
    return null;
  }

  /// Double-Click any Gradient Pin directly on Canvas to open the Color Picker!
  bool _handleOnCanvasGradientDoubleTap(Offset docPt) {
    final sel = _selectedLayer;
    if (sel == null || sel.type != 'gradient' || sel.locked) return false;
    _ensureGradientLayerStopsNormalized(sel);
    final p1 = Offset(
      sel.gradStartFrac.dx * _docWidth,
      sel.gradStartFrac.dy * _docHeight,
    );
    final p2 = Offset(
      sel.gradEndFrac.dx * _docWidth,
      sel.gradEndFrac.dy * _docHeight,
    );
    final hitR = (18.0 / _zoom).clamp(9.0, 42.0);
    int hitIdx = -1;
    double bestD = hitR;
    for (int i = 0; i < sel.gradColors.length; i++) {
      final visT = (sel.gradReverse ? (1.0 - sel.gradStops[i]) : sel.gradStops[i])
          .clamp(0.0, 1.0);
      final d = (docPt - Offset.lerp(p1, p2, visT)!).distance;
      if (d <= bestD) {
        bestD = d;
        hitIdx = i;
      }
    }
    if (hitIdx == -1) return false;
    setState(() => _selectedGradStopIdx = hitIdx);
    _showPsColorPickerDialog(
      title: 'Gradient Stop #${hitIdx + 1}',
      initialColor: sel.gradColors[hitIdx],
      onPicked: (c) {
        _pushUndo('Gradient Pin Color');
        setState(() {
          sel.gradColors[hitIdx] = c;
          sel.gradColor1 = sel.gradColors.first;
          sel.gradColor2 = sel.gradColors.last;
          _newGradColors = List<Color>.from(sel.gradColors);
          _newGradStops = List<double>.from(sel.gradStops);
          _statusText =
              'Updated Gradient Stop #${hitIdx + 1} to ${ColorUtils.toHex(c)}';
        });
        _scheduleCanvasTick();
      },
    );
    return true;
  }

  void _onCanvasPanStart(DragStartDetails d) {
    if (_isDraggingSplitDivider) return;
    if (_layersPanelFocused) _layersPanelFocused = false;
    if (_activeTool != PsTool.text) {
      _studioFocusNode.requestFocus();
    }
    _hoverCanvasPos = d.localPosition;
    _cursorPosNotifier.value = d.localPosition;
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.hand) {
      _handDragStartScreen = d.localPosition;
      _handPanStart = _panOffset;
      setState(() => _isHandDragging = true);
      return;
    }

    if (_activeTool == PsTool.zoom) {
      return;
    }

    if (_activeTool == PsTool.eyedropper) {
      _sampleEyedropperAt(docPt);
      return;
    }

    if (_activeTool == PsTool.magicWand) {
      _runMagicWandAt(docPt);
      return;
    }

    if (_activeTool == PsTool.cloneStamp || _activeTool == PsTool.healingBrush) {
      final isHeal = _activeTool == PsTool.healingBrush;
      if (HardwareKeyboard.instance.isAltPressed) {
        setState(() {
          _cloneSourceDocPt = docPt;
          _statusText = isHeal
              ? 'Healing Brush Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to transfer crisp texture with auto lighting blend!'
              : 'Clone Stamp Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to clone!';
        });
        _scheduleCanvasTick();
        return;
      }
      if (_cloneSourceDocPt == null) {
        _setStatus(isHeal
            ? 'Hold Alt + Click on a clean texture area first to set Healing Brush source!'
            : 'Hold Alt + Click on canvas first to sample a Clone Stamp source point!');
        return;
      }
      _cloneStrokeStartDocPt = docPt;
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.removeTool) {
      _removeStrokeIsSubtract = HardwareKeyboard.instance.isAltPressed;
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.spotHealing || _isExtraPixelBrushTool) {
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.patchTool || _activeTool == PsTool.contentAwareMove) {
      final isMove = _activeTool == PsTool.contentAwareMove;
      // If a closed patch loop already exists and user clicks INSIDE it -> drag loop to clean sample / destination!
      if (_patchPolyClosed && _patchPolyPoints.length >= 3) {
        final polyPath = Path()..addPolygon(_patchPolyPoints, true);
        if (polyPath.contains(docPt)) {
          setState(() {
            _isDraggingPatch = true;
            _patchDragStartDoc = docPt;
            _patchDragOffsetDoc = Offset.zero;
            _statusText = isMove
                ? 'Content-Aware Move: Dragging object to new location — release to move & auto-fill hole!'
                : 'Patch Tool: Drag onto a clean background area — release to patch seamlessly!';
          });
          _scheduleCanvasTick();
          return;
        }
      }
      // Otherwise start drawing a brand-new freehand Patch / Content-Aware Move loop!
      setState(() {
        _patchPolyPoints
          ..clear()
          ..add(docPt);
        _patchPolyClosed = false;
        _isDraggingPatch = false;
        _patchDragStartDoc = null;
        _patchDragOffsetDoc = Offset.zero;
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.paintBucket) {
      _runPaintBucketAt(docPt);
      return;
    }

    if (_activeTool == PsTool.lasso) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final isAlt = HardwareKeyboard.instance.isAltPressed;
      if (_selectionBoolMode == 'new' && !isShift && !isAlt) {
        final insideExisting = (_selectionPath != null && _selectionPath!.contains(docPt)) ||
            (_selectionPath == null &&
                _selectionRect != null &&
                _selectionRect!.contains(docPt));
        if (insideExisting) {
          _draggingExistingSelection = true;
          _selDragLastDocPt = docPt;
          return;
        }
      }
      if (_lassoMode == 'polygonal') {
        return; // Polygonal Lasso uses click-to-place corners in _onCanvasTapUp!
      }
      setState(() {
        _lassoPoints
          ..clear()
          ..add(docPt);
        _lassoClosed = false;
      });
      _scheduleCanvasTick();
      return;
    }

    // PATH SELECTION TOOL (A) & DIRECT SELECTION TOOL (Shift+A)
    if (_activeTool == PsTool.pathSelect || _activeTool == PsTool.directSelect) {
      if (_showPathSelFlyout) setState(() => _showPathSelFlyout = false);
      final hitR = (16.0 / _zoom).clamp(8.0, 36.0);

      if (_activeTool == PsTool.directSelect) {
        final isShift = HardwareKeyboard.instance.isShiftPressed;
        // 1. Check if grabbing an existing anchor point on active path
        for (int i = 0; i < _penNodes.length; i++) {
          if ((_penNodes[i].pos - docPt).distance <= hitR) {
            _pushUndo('Move Anchor Point(s)');
            setState(() {
              if (isShift) {
                if (_penSelectedNodeIndices.contains(i)) {
                  _penSelectedNodeIndices.remove(i);
                } else {
                  _penSelectedNodeIndices.add(i);
                }
              } else if (!_penSelectedNodeIndices.contains(i)) {
                _penSelectedNodeIndices
                  ..clear()
                  ..add(i);
              }
              _penSelectedNodeIdx = i;
              _penDraggingNodeIdx = i;
              _directDragLastDocPt = docPt;
              _penDraggingNewHandle = false;
              _statusText =
                  'Direct Selection: Moving ${_penSelectedNodeIndices.length} anchor(s) (Use Arrow keys ↑↓←→ to nudge!)';
            });
            _scheduleCanvasTick();
            return;
          }
        }
        // 2. If anchors exist, dragging on canvas starts Multi-Anchor Marquee Box!
        if (_penNodes.isNotEmpty) {
          setState(() {
            _directSelMarqueeStart = d.localPosition;
            _directSelMarqueeEnd = d.localPosition;
            if (!isShift) _penSelectedNodeIndices.clear();
          });
          _scheduleCanvasTick();
          return;
        }
        // 3. Otherwise click any Vector Shape Layer to load its editable anchors immediately!
        final hitShp = _hitTestLayer(docPt);
        if (hitShp != null && hitShp.type == 'shape' && !hitShp.locked) {
          _pushUndo('Direct Edit Shape Anchors');
          if (_loadShapeLayerIntoCurvatureNodes(hitShp)) {
            setState(() {
              _setSingleLayerSelection(hitShp.id);
              _penSelectedNodeIndices.clear();
              _statusText =
                  'Direct Selection: Loaded ${_penNodes.length} anchors — Drag box to select multiple anchors or click one!';
            });
            _scheduleCanvasTick();
          }
        }
        return;
      }

      // PATH SELECTION TOOL (A): Move entire Pen path OR entire Vector Shape!
      if (_penNodes.isNotEmpty) {
        _pushUndo('Move Path');
        _pathMoveLastDocPt = docPt;
        return;
      }
      final hitShp = _hitTestLayer(docPt);
      if (hitShp != null && hitShp.type == 'shape' && !hitShp.locked) {
        _pushUndo('Move Shape Path');
        setState(() => _setSingleLayerSelection(hitShp.id));
        _pathMoveLastDocPt = docPt;
        return;
      }
      return;
    }

    if (_activeTool == PsTool.measure) {
      setState(() {
        _measureStartDoc = docPt;
        _measureEndDoc = docPt;
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.frame) {
      _pushUndo('Add Clipping Frame');
      final frm = PsLayer(
        id: 'frm_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Frame (${PsCustomShapesLibrary.displayName(_frameShapeKind)})',
        type: 'shape',
        x: docPt.dx,
        y: docPt.dy,
        width: 16,
        height: 16,
        shapeKind: _frameShapeKind,
        fillColor: const Color(0xFF2D3036),
        hasFill: true,
        strokeColor: _proAccentLight,
        strokeWidth: 4.0,
        cornerRadius: _frameShapeKind == 'rounded' ? 28.0 : 0.0,
      );
      setState(() {
        _layers.add(frm);
        _setSingleLayerSelection(frm.id);
        _editingMask = false;
        _creatingShapeLayer = frm;
        _shapeDragOrigin = docPt;
        _isDraggingShapeCreate = true;
      });
      return;
    }

    if (_showPenFlyout || _showTextFlyout || _showShapeFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
        _showShapeFlyout = false;
      });
    }

    // Grab existing Guide line with Move Tool (V)
    if (_activeTool == PsTool.move && _showGuides && !_lockGuides) {
      final gThresh = (10.0 / _zoom).clamp(4.0, 24.0);
      for (int i = 0; i < _hGuides.length; i++) {
        if ((docPt.dy - _hGuides[i]).abs() <= gThresh) {
          setState(() => _draggingGuide = (isHorizontal: true, index: i));
          return;
        }
      }
      for (int i = 0; i < _vGuides.length; i++) {
        if ((docPt.dx - _vGuides[i]).abs() <= gThresh) {
          setState(() => _draggingGuide = (isHorizontal: false, index: i));
          return;
        }
      }
    }

    // PEN TOOL (P) & CURVATURE PEN TOOL (Shift+P) PAN INTERACTIONS
    if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) {
      // Curvature Tool: clicking/dragging on an existing Shape Layer loads it into live editable anchor nodes!
      if (_activeTool == PsTool.curvature && _penNodes.isEmpty) {
        final hitShp = _hitTestLayer(docPt);
        if (hitShp != null && hitShp.type == 'shape' && !hitShp.locked) {
          _pushUndo('Edit Shape with Curvature');
          if (_loadShapeLayerIntoCurvatureNodes(hitShp)) {
            setState(() => _setSingleLayerSelection(hitShp.id));
          }
        }
      }
      final hitR = (16.0 / _zoom).clamp(8.0, 36.0);

      int hitNode = -1;
      for (int i = 0; i < _penNodes.length; i++) {
        if ((_penNodes[i].pos - docPt).distance <= hitR) {
          hitNode = i;
          break;
        }
      }

      if (hitNode == 0 && _penNodes.length >= 3 && !_penPathClosed) {
        setState(() {
          _penPathClosed = true;
          _penHoverClosesPath = false;
          _penSelectedNodeIdx = 0;
          _penDraggingNodeIdx = _activeTool == PsTool.curvature ? 0 : null;
          _statusText =
              'Shape Closed! Click "Create Shape" or "Mask Subject" — or drag points/edges to refine curve!';
        });
        return;
      }

      if (hitNode != -1) {
        setState(() {
          _penSelectedNodeIdx = hitNode;
          _penDraggingNodeIdx = hitNode;
          _penDraggingNewHandle = false;
        });
        return;
      }

      // CURVATURE TOOL: click/drag on ANY segment (or inside closed shape) to add an anchor & drag live!
      if (_activeTool == PsTool.curvature && _penNodes.length >= 2) {
        final segHit = PsPenPathHelper.hitTestSegment(
          _penNodes,
          docPt,
          closed: _penPathClosed,
        );
        final segTol = _penPathClosed
            ? (90.0 / _zoom).clamp(24.0, 180.0)
            : (24.0 / _zoom).clamp(10.0, 48.0);
        if (segHit != null && segHit.distance <= segTol) {
          final insertIdx = segHit.insertAfterIndex + 1;
          setState(() {
            _penNodes.insert(
              insertIdx,
              PsPenNode(pos: docPt, isSmooth: true),
            );
            _penSelectedNodeIdx = insertIdx;
            _penDraggingNodeIdx = insertIdx;
            _penDraggingNewHandle = false;
            _syncPenNodesToEditingShapeLayer();
            _statusText =
                'Curvature Tool: Added Anchor (${_penNodes.length} pts) — drag in any direction!';
          });
          _scheduleCanvasTick();
          return;
        }
      }

      // CLASSIC PEN TOOL: click & drag pulls out symmetric Bezier handles (Shift = 45°/90°/180° Straight Snap!)
      if (_activeTool == PsTool.pen && !_penPathClosed) {
        final effPt = (HardwareKeyboard.instance.isShiftPressed && _penNodes.isNotEmpty)
            ? _snapPointTo45Deg(_penNodes.last.pos, docPt)
            : docPt;
        final node = PsPenNode(pos: effPt, isSmooth: false);
        setState(() {
          _penNodes.add(node);
          _penSelectedNodeIdx = _penNodes.length - 1;
          _penDraggingNodeIdx = _penNodes.length - 1;
          _penDraggingNewHandle = true;
          _statusText =
              'Pen Tool (${_penNodes.length} pts): Hold Shift for 45°/90° straight lines • Drag for curve!';
        });
        return;
      }

      // CURVATURE TOOL on open canvas: add smooth anchor & drag live (Shift = 45°/90°/180° Snap!)
      if (_activeTool == PsTool.curvature && !_penPathClosed) {
        final effPt = (HardwareKeyboard.instance.isShiftPressed && _penNodes.isNotEmpty)
            ? _snapPointTo45Deg(_penNodes.last.pos, docPt)
            : docPt;
        final node = PsPenNode(pos: effPt, isSmooth: true);
        setState(() {
          _penNodes.add(node);
          _penSelectedNodeIdx = _penNodes.length - 1;
          _penDraggingNodeIdx = _penNodes.length - 1;
          _penDraggingNewHandle = false;
          _statusText =
              'Curvature Tool (${_penNodes.length} pts): Hold Shift for straight alignment • Click start point to close!';
        });
        return;
      }
      return;
    }

    // PHOTOSHOP FREE-TRANSFORM HANDLE DRAG (Works in Move V, Text T & Vertical Text Shift+T!)
    if (_activeTool == PsTool.move ||
        _activeTool == PsTool.text ||
        _activeTool == PsTool.verticalText) {
      final sel = _selectedLayer;
      if (sel != null) {
        final handle = _hitTestTransformHandle(sel, docPt);
        if (handle != null) {
          _beginTransformSessionIfNeeded(sel);
          final effSz = _getEffectiveLayerBoxSize(sel);
          final hw = math.max(12.0, effSz.width / 2.0);
          final hh = math.max(12.0, effSz.height / 2.0);
          final bool useCustomAnchorScale =
              HardwareKeyboard.instance.isAltPressed &&
              (handle == 'tl' || handle == 'tr' || handle == 'bl' || handle == 'br');
          final anchorLocal = (handle == 'rot' || handle == 'anchor' || useCustomAnchorScale)
              ? _getLayerAnchorLocal(sel)
              : switch (handle) {
                  'tl' => Offset(hw, hh),
                  'tr' => Offset(-hw, hh),
                  'bl' => Offset(hw, -hh),
                  'br' => Offset(-hw, -hh),
                  'ml' => Offset(hw, 0),
                  'mr' => Offset(-hw, 0),
                  'mt' => Offset(0, hh),
                  'mb' => Offset(0, -hh),
                  _ => Offset.zero,
                };
          _activeTransformHandle = handle;
          _tfOrigX = sel.x;
          _tfOrigY = sel.y;
          _tfOrigW = effSz.width;
          _tfOrigH = effSz.height;
          _tfOrigLayerW = sel.width;
          _tfOrigLayerH = sel.height;
          _tfOrigScale = sel.scale;
          _tfOrigFontSize = sel.fontSize;
          _tfOrigRotDeg = sel.rotationDeg;
          _tfAnchorDoc = _layerLocalToDoc(sel, anchorLocal);
          _tfStartDist = math.max(12.0, (docPt - _tfAnchorDoc).distance);
          _tfStartAngleRad =
              math.atan2(docPt.dy - _tfAnchorDoc.dy, docPt.dx - _tfAnchorDoc.dx);
          _dragStartDoc = docPt;
          setState(() {});
          return;
        }
      }
    }

    // TEXT TOOL DRAG ON CANVAS: Selects the text layer & opens On-Canvas Inline Editor with all text highlighted!
    if (_activeTool == PsTool.text || _activeTool == PsTool.verticalText) {
      final hit = _hitTestLayer(docPt);
      if (hit != null && hit.type == 'text') {
        _openInlineCanvasTextEditor(hit, selectAll: true);
      } else if (_inlineEditingTextLayerId != null) {
        _commitInlineCanvasTextEditor(restoreCanvasFocus: false);
      }
      return;
    }

    if (_activeTool == PsTool.move) {
      // If user explicitly selected an UNLINKED Mask thumbnail and drags -> move ONLY the mask!
      final curSel = _selectedLayer;
      if (_editingMask &&
          curSel != null &&
          !curSel.locked &&
          curSel.hasMask &&
          !curSel.maskLinked) {
        _pushUndo('Move Layer Mask');
        _draggingMaskOnly = true;
        _dragStartDoc = docPt;
        _dragLastDocX = docPt.dx;
        _dragLastDocY = docPt.dy;
        return;
      }

      _draggingMaskOnly = false;
      _multiDragOrigPositions.clear();

      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final isAlt = HardwareKeyboard.instance.isAltPressed;
      final startedOutsideDoc = docPt.dx < 0 ||
          docPt.dx > _docWidth ||
          docPt.dy < 0 ||
          docPt.dy > _docHeight;

      // Start Photoshop Rubber-Band Drag-Select if:
      // 1) Drag starts outside canvas pasteboard, OR
      // 2) Holding Ctrl (forces drag-select even over an unlocked background), OR
      // 3) Drag starts on empty space / locked background layer!
      final hit = (startedOutsideDoc || isCtrl) ? null : _hitTestLayer(docPt);

      if (hit != null && !hit.locked && hit.type != 'group') {
        final alreadyInMulti =
            _selectedLayerIds.contains(hit.id) && _selectedLayerIds.length > 1;
        final keepMaskFocus = _editingMask && hit.id == curSel?.id && hit.hasMask;

        setState(() {
          if (isShift) {
            if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
              _selectedLayerIds.add(_selectedLayerId!);
            }
            _selectedLayerIds.add(hit.id);
            _selectedLayerId = hit.id;
            _editingMask = false;
          } else if (alreadyInMulti) {
            _selectedLayerId = hit.id;
            _editingMask = false;
          } else {
            _setSingleLayerSelection(hit.id);
            _editingMask = keepMaskFocus;
          }
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });

        final moveIds = <String>{..._selectedLayerIds};
        if (moveIds.isEmpty) moveIds.add(hit.id);

        // PHOTOSHOP ALT + DRAG TO DUPLICATE LAYER(S) LIVE ON CANVAS!
        if (isAlt && !isCtrl) {
          final sources = _layers
              .where((l) =>
                  moveIds.contains(l.id) &&
                  !l.locked &&
                  l.type != 'group' &&
                  l.type != 'adjustment' &&
                  (l.type != 'paint' || l.paintStrokes.isNotEmpty) &&
                  l.type != 'gradient')
              .toList();
          if (sources.isNotEmpty) {
            _pushUndo(sources.length > 1
                ? 'Alt+Drag Duplicate ${sources.length} Layers'
                : 'Alt+Drag Duplicate "${sources.first.name}"');
            final ts = DateTime.now().microsecondsSinceEpoch;
            final clones = <PsLayer>[];
            PsLayer? primaryClone;
            int topIdx = 0;
            for (int k = 0; k < sources.length; k++) {
              final srcL = sources[k];
              final sIdx = _layers.indexOf(srcL);
              if (sIdx > topIdx) topIdx = sIdx;
              final dup = srcL.copy(
                newId: 'dup_${ts}_$k',
                newName: '${srcL.name} Copy',
              );
              clones.add(dup);
              if (srcL.id == hit.id) primaryClone = dup;
            }
            primaryClone ??= clones.last;
            setState(() {
              _layers.insertAll((topIdx + 1).clamp(0, _layers.length), clones);
              _sanitizeClippingMasks();
              _selectedLayerIds
                ..clear()
                ..addAll(clones.map((c) => c.id));
              _selectedLayerId = primaryClone!.id;
              _layerSelectionAnchorId = primaryClone.id;
              _editingMask = false;
              if (primaryClone.type == 'text') {
                _textEditCtrl.text = primaryClone.text;
              }
              _statusText = clones.length > 1
                  ? 'Duplicated ${clones.length} layers (Alt+Drag) — moving copies!'
                  : 'Duplicated "${hit.name}" (Alt+Drag) — moving copy!';
            });
            for (final c in clones) {
              _multiDragOrigPositions[c.id] = Offset(c.x, c.y);
            }
            _dragStartDoc = docPt;
            _dragLayerOrigX = primaryClone.x;
            _dragLayerOrigY = primaryClone.y;
            _dragLastDocX = primaryClone.x;
            _dragLastDocY = primaryClone.y;
            _scheduleCanvasTick();
            return;
          }
        }

        for (final l in _layers) {
          if (moveIds.contains(l.id) &&
              !l.locked &&
              l.type != 'group' &&
              l.type != 'adjustment' &&
              (l.type != 'paint' || l.paintStrokes.isNotEmpty) &&
              l.type != 'gradient') {
            _multiDragOrigPositions[l.id] = Offset(l.x, l.y);
          }
        }
        _pushUndo(_multiDragOrigPositions.length > 1
            ? 'Move ${_multiDragOrigPositions.length} Layers'
            : 'Move ${hit.name}');
        _dragStartDoc = docPt;
        _dragLayerOrigX = hit.x;
        _dragLayerOrigY = hit.y;
        _dragLastDocX = hit.x;
        _dragLastDocY = hit.y;
      } else {
        setState(() {
          _moveRubberBandStartScreen = d.localPosition;
          _moveRubberBandEndScreen = d.localPosition;
          if (!isShift) {
            _selectedLayerId = null;
            _selectedLayerIds.clear();
            _layerSelectionAnchorId = null;
            _editingMask = false;
            _perspectiveEditMode = false;
            _inlineEditingTextLayerId = null;
          }
        });
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.marquee) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final isAlt = HardwareKeyboard.instance.isAltPressed;
      if (_selectionBoolMode == 'new' && !isShift && !isAlt) {
        final insideExisting = (_selectionPath != null && _selectionPath!.contains(docPt)) ||
            (_selectionPath == null &&
                _selectionRect != null &&
                _selectionRect!.width.abs() > 4 &&
                _selectionRect!.height.abs() > 4 &&
                _selectionRect!.contains(docPt));
        if (insideExisting) {
          _draggingExistingSelection = true;
          _selDragLastDocPt = docPt;
          return;
        }
      }
      setState(() {
        _marqueeAnchor = docPt;
        _marqueeLastDocPt = docPt;
        _selectionRect = Rect.fromPoints(docPt, docPt);
        if (_selectionBoolMode == 'new' && !isShift && !isAlt) {
          _selectionPath = null;
          _selectionInverted = false;
        }
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.gradient) {
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'gradient' && !sel.locked && sel.visible) {
        final hit = _hitTestOnCanvasGradient(sel, docPt);
        if (hit != null &&
            (hit.kind == 'stop' || hit.kind == 'start' || hit.kind == 'end')) {
          _pushUndo(hit.kind == 'stop'
              ? 'Move/Edit On-Canvas Gradient Pin'
              : 'Adjust Gradient Handle');
          setState(() {
            _gradCanvasDragKind = hit.kind;
            _selectedGradStopIdx =
                hit.stopIdx.clamp(0, sel.gradColors.length - 1);
            _gradCanvasStopDeleteHover = false;
            _gradDragStart = null;
            _gradDragEnd = null;
            _statusText = hit.kind == 'stop'
                ? 'Gradient Pin #${_selectedGradStopIdx + 1}: Drag along line to move • Pull off line to delete • Double-click for color!'
                : 'Dragging Gradient ${hit.kind == "start" ? "Start" : "End"} Handle (Hold Shift for 45° snap)';
          });
          _scheduleCanvasTick(invalidateArtwork: false);
          return;
        }
        if (hit != null && hit.kind == 'line') {
          // Click & drag on the gradient line itself -> insert a brand-new color pin right there & drag it live!
          _pushUndo('Add On-Canvas Gradient Pin');
          final sampled = _sampleGradientLayerAt(sel, hit.projT);
          setState(() {
            sel.gradColors.add(sampled);
            sel.gradStops.add(hit.projT);
            _selectedGradStopIdx = sel.gradColors.length - 1;
            _newGradColors = List<Color>.from(sel.gradColors);
            _newGradStops = List<double>.from(sel.gradStops);
            _gradCanvasDragKind = 'stop';
            _gradCanvasStopDeleteHover = false;
            _statusText =
                'Added Gradient Pin #${sel.gradColors.length} on canvas (${(hit.projT * 100).round()}%) — drag to adjust or double-click for color!';
          });
          _scheduleCanvasTick();
          return;
        }
      }
      setState(() {
        _gradCanvasDragKind = null;
        _gradCanvasStopDeleteHover = false;
        _gradDragStart = docPt;
        _gradDragEnd = docPt;
      });
      _scheduleCanvasTick(invalidateArtwork: false);
      return;
    }

    if (_activeTool == PsTool.shape) {
      _pushUndo();
      final shp = PsLayer(
        id: 'shp_${DateTime.now().microsecondsSinceEpoch}',
        name: PsCustomShapesLibrary.displayName(_newShapeKind),
        type: 'shape',
        x: docPt.dx,
        y: docPt.dy,
        width: 12,
        height: 12,
        shapeKind: _newShapeKind,
        fillColor: _activeColor,
        hasFill: _newShapeHasFill,
        strokeColor: _secondaryColor,
        strokeWidth: _newShapeStrokeWidth,
        cornerRadius: _newShapeCornerRadius,
      );
      setState(() {
        _layers.add(shp);
        _setSingleLayerSelection(shp.id);
        _editingMask = false;
        _creatingShapeLayer = shp;
        _shapeDragOrigin = docPt;
        _isDraggingShapeCreate = true;
      });
      return;
    }

    // Brush & Eraser strokes are handled directly via zero-lag Listener (onPointerDown/Move/Up)
    // so there is ZERO GestureArena drag-slop delay and 60-120 FPS smooth trackpad/mouse painting!
    if (_activeTool == PsTool.brush || _activeTool == PsTool.eraser) {
      return;
    }
  }

  void _onCanvasPanUpdate(DragUpdateDetails d) {
    if (_isDirectBrushing || _isDraggingSplitDivider) return;
    _hoverCanvasPos = d.localPosition;
    _cursorPosNotifier.value = d.localPosition;
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.hand && _handDragStartScreen != null) {
      setState(() {
        _panOffset = _handPanStart + (d.localPosition - _handDragStartScreen!);
      });
      return;
    }

    if (_draggingGuide != null) {
      final g = _draggingGuide!;
      setState(() {
        if (g.isHorizontal && g.index < _hGuides.length) {
          _hGuides[g.index] = docPt.dy;
          _statusText = 'Horizontal Guide: ${docPt.dy.round()}px (drag off-canvas to remove)';
        } else if (!g.isHorizontal && g.index < _vGuides.length) {
          _vGuides[g.index] = docPt.dx;
          _statusText = 'Vertical Guide: ${docPt.dx.round()}px (drag off-canvas to remove)';
        }
      });
      return;
    }

    if (_activeTool == PsTool.pathSelect && _pathMoveLastDocPt != null) {
      final delta = docPt - _pathMoveLastDocPt!;
      _pathMoveLastDocPt = docPt;
      setState(() {
        if (_penNodes.isNotEmpty) {
          for (final n in _penNodes) {
            n.pos = n.pos + delta;
          }
          _syncPenNodesToEditingShapeLayer();
        } else if (_selectedLayer != null &&
            _selectedLayer!.type == 'shape' &&
            !_selectedLayer!.locked) {
          _selectedLayer!.x += delta.dx;
          _selectedLayer!.y += delta.dy;
        }
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.directSelect && _directSelMarqueeStart != null) {
      final docA = _screenToDoc(_directSelMarqueeStart!);
      final box = Rect.fromPoints(docA, docPt);
      setState(() {
        _directSelMarqueeEnd = d.localPosition;
        if (!HardwareKeyboard.instance.isShiftPressed) {
          _penSelectedNodeIndices.clear();
        }
        for (int i = 0; i < _penNodes.length; i++) {
          if (box.contains(_penNodes[i].pos)) {
            _penSelectedNodeIndices.add(i);
          }
        }
        _penSelectedNodeIdx = _penSelectedNodeIndices.isNotEmpty
            ? _penSelectedNodeIndices.last
            : null;
        _statusText =
            'Direct Selection: ${_penSelectedNodeIndices.length} anchor(s) selected — Drag any selected anchor or press Arrow keys (↑↓←→)!';
      });
      _scheduleCanvasTick();
      return;
    }

    if ((_activeTool == PsTool.pen ||
            _activeTool == PsTool.curvature ||
            _activeTool == PsTool.directSelect) &&
        _penDraggingNodeIdx != null &&
        _penDraggingNodeIdx! < _penNodes.length) {
      final idx = _penDraggingNodeIdx!;
      setState(() {
        if (_activeTool == PsTool.directSelect &&
            _penSelectedNodeIndices.length > 1 &&
            _directDragLastDocPt != null) {
          final delta = docPt - _directDragLastDocPt!;
          _directDragLastDocPt = docPt;
          for (final si in _penSelectedNodeIndices) {
            if (si >= 0 && si < _penNodes.length) {
              _penNodes[si].pos = _penNodes[si].pos + delta;
            }
          }
        } else {
          final node = _penNodes[idx];
          final isShift = HardwareKeyboard.instance.isShiftPressed;
          if (_penDraggingNewHandle) {
            final targetPt = isShift ? _snapPointTo45Deg(node.pos, docPt) : docPt;
            final delta = targetPt - node.pos;
            if (delta.distance > 4.0) {
              node.handleOut = delta;
              node.handleIn = -delta;
              node.isSmooth = true;
            }
          } else {
            final targetPt = (isShift && idx > 0)
                ? _snapPointTo45Deg(_penNodes[idx - 1].pos, docPt)
                : docPt;
            node.pos = targetPt;
          }
          _directDragLastDocPt = docPt;
        }
        _syncPenNodesToEditingShapeLayer();
      });
      _scheduleCanvasTick();
      return;
    }

    // LIVE CLONE STAMP / HEALING BRUSH / SPOT HEALING / REMOVE TOOL / EXTRA BRUSH TRACKING
    if ((_activeTool == PsTool.cloneStamp ||
            _activeTool == PsTool.healingBrush ||
            _activeTool == PsTool.spotHealing ||
            _activeTool == PsTool.removeTool ||
            _isExtraPixelBrushTool) &&
        _retouchLivePoints.isNotEmpty) {
      if ((_retouchLivePoints.last - docPt).distance >= 2.0) {
        _retouchLivePoints.add(docPt);
        _scheduleCanvasTick();
      }
      return;
    }

    // LIVE PATCH TOOL & CONTENT-AWARE MOVE TOOL LOOP DRAW / DRAG!
    if (_activeTool == PsTool.patchTool || _activeTool == PsTool.contentAwareMove) {
      if (_isDraggingPatch && _patchDragStartDoc != null) {
        setState(() {
          _patchDragOffsetDoc = docPt - _patchDragStartDoc!;
        });
        _scheduleCanvasTick();
        return;
      }
      if (_patchPolyPoints.isNotEmpty && !_patchPolyClosed) {
        if ((_patchPolyPoints.last - docPt).distance >= 3.0) {
          _patchPolyPoints.add(docPt);
          _scheduleCanvasTick();
        }
        return;
      }
    }

    if (_activeTool == PsTool.lasso && _lassoPoints.isNotEmpty && !_lassoClosed) {
      if ((_lassoPoints.last - docPt).distance >= 3.0) {
        _lassoPoints.add(docPt);
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.measure && _measureStartDoc != null) {
      final effEnd = HardwareKeyboard.instance.isShiftPressed
          ? _snapPointTo45Deg(_measureStartDoc!, docPt)
          : docPt;
      final delta = effEnd - _measureStartDoc!;
      final dist = delta.distance;
      final ang = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
      setState(() {
        _measureEndDoc = effEnd;
        _statusText =
            'Measure: ${dist.toStringAsFixed(1)} px  |  ΔX: ${delta.dx.round()}  ΔY: ${delta.dy.round()}  |  Angle: ${ang.toStringAsFixed(1)}°';
      });
      _scheduleCanvasTick();
      return;
    }

    // LIVE FREE-TRANSFORM RESIZE / ROTATE / PERSPECTIVE CORNER WARP!
    if (_activeTransformHandle != null) {
      final sel = _selectedLayer;
      if (sel != null && !sel.locked) {
        final h = _activeTransformHandle!;
        if ((h == 'p0' || h == 'p1' || h == 'p2' || h == 'p3') &&
            sel.perspectiveCorners != null &&
            sel.perspectiveCorners!.length == 4) {
          final pIdx = int.parse(h.substring(1));
          final localPt = _docToLayerLocal(sel, docPt);
          sel.perspectiveCorners![pIdx] = localPt;
          _scheduleCanvasTick();
          return;
        }
        if (h == 'anchor') {
          final localPt = _docToLayerLocal(sel, docPt);
          final double w = math.max(24.0, _tfOrigW);
          final double hBox = math.max(24.0, _tfOrigH);
          double nx = (localPt.dx / w).clamp(-2.5, 2.5);
          double ny = (localPt.dy / hBox).clamp(-2.5, 2.5);
          final snapX = (10.0 / _zoom) / w;
          final snapY = (10.0 / _zoom) / hBox;
          for (final t in const [-0.5, 0.0, 0.5]) {
            if ((nx - t).abs() <= snapX) nx = t;
            if ((ny - t).abs() <= snapY) ny = t;
          }
          sel.anchorX = nx;
          sel.anchorY = ny;
          _statusText =
              'Anchor Point: ${_anchorNameFor(nx, ny)} (${(nx * 100).round()}%, ${(ny * 100).round()}%)';
          _scheduleCanvasTick(invalidateArtwork: false);
          return;
        }
        if (h == 'rot') {
          final curAngle =
              math.atan2(docPt.dy - _tfAnchorDoc.dy, docPt.dx - _tfAnchorDoc.dx);
          double nextDeg =
              _tfOrigRotDeg + (curAngle - _tfStartAngleRad) * 180.0 / math.pi;
          if (HardwareKeyboard.instance.isShiftPressed) {
            nextDeg = (nextDeg / 15.0).round() * 15.0;
          }
          final dRad = (nextDeg - _tfOrigRotDeg) * math.pi / 180.0;
          final vx = _tfOrigX - _tfAnchorDoc.dx;
          final vy = _tfOrigY - _tfAnchorDoc.dy;
          final cd = math.cos(dRad);
          final sd = math.sin(dRad);
          sel.x = _tfAnchorDoc.dx + (vx * cd - vy * sd);
          sel.y = _tfAnchorDoc.dy + (vx * sd + vy * cd);
          sel.rotationDeg = ((nextDeg + 180) % 360) - 180;
          _scheduleCanvasTick();
          return;
        }

        final isShiftFree = HardwareKeyboard.instance.isShiftPressed;
        final origRad = _tfOrigRotDeg * math.pi / 180.0;
        final origCos = math.cos(origRad);
        final origSin = math.sin(origRad);
        // Project cursor into ORIGINAL unrotated layer frame -> 100% zero drift!
        final relDx = docPt.dx - _tfOrigX;
        final relDy = docPt.dy - _tfOrigY;
        final origLocalPt = Offset(
          relDx * origCos + relDy * origSin,
          -relDx * origSin + relDy * origCos,
        );

        // 1. CORNER HANDLES (tl, tr, bl, br) — ZERO-REBUILD 120-240Hz Transform!
        if (h == 'tl' || h == 'tr' || h == 'bl' || h == 'br') {
          if (!isShiftFree) {
            final curDist = math.max(12.0, (docPt - _tfAnchorDoc).distance);
            final ratio = (curDist / _tfStartDist).clamp(0.08, 12.0);
            if (sel.type == 'text') {
              final nextFs = (_tfOrigFontSize * ratio).clamp(8.0, 4000.0);
              final effRatio = nextFs / math.max(1.0, _tfOrigFontSize);
              sel.fontSize = nextFs;
              sel.scale = _tfOrigScale;
              final sc = sel.scale.abs().clamp(0.05, 10.0);
              sel.width = ((_tfOrigW / sc) * effRatio).clamp(80.0, _docWidth * 2.5);
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            } else {
              sel.width = _tfOrigLayerW;
              sel.height = _tfOrigLayerH;
              final nextSc = (_tfOrigScale * ratio).clamp(0.04, 12.0);
              final effRatio = nextSc / math.max(0.01, _tfOrigScale);
              sel.scale = nextSc;
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            }
          } else {
            final signX = (h == 'tr' || h == 'br') ? 1.0 : -1.0;
            final signY = (h == 'bl' || h == 'br') ? 1.0 : -1.0;
            final anchorLocalX = -signX * (_tfOrigW * 0.5);
            final anchorLocalY = -signY * (_tfOrigH * 0.5);
            final newW = ((origLocalPt.dx - anchorLocalX) * signX).clamp(20.0, _docWidth * 3.0);
            final newH = ((origLocalPt.dy - anchorLocalY) * signY).clamp(20.0, _docHeight * 3.0);
            final shiftLocal = Offset(
              (newW - _tfOrigW) * 0.5 * signX,
              (newH - _tfOrigH) * 0.5 * signY,
            );
            sel.scale = _tfOrigScale;
            final sc = math.max(0.05, _tfOrigScale.abs());
            if (sel.type == 'text') {
              sel.width = (newW / sc).clamp(60.0, _docWidth * 3.0);
              final hRatio = (newH / math.max(12.0, _tfOrigH)).clamp(0.10, 12.0);
              sel.fontSize = (_tfOrigFontSize * hRatio).clamp(8.0, 4000.0);
            } else {
              sel.width = (newW / sc).clamp(16.0, 8000.0);
              sel.height = (newH / sc).clamp(16.0, 8000.0);
            }
            sel.x = _tfOrigX + (shiftLocal.dx * origCos - shiftLocal.dy * origSin);
            sel.y = _tfOrigY + (shiftLocal.dx * origSin + shiftLocal.dy * origCos);
          }
          _scheduleCanvasTick();
          return;
        }

        // 2. LEFT / RIGHT SIDE HANDLES (ml, mr) — ZERO-REBUILD 120-240Hz Transform!
        if (h == 'ml' || h == 'mr') {
          final sign = (h == 'mr') ? 1.0 : -1.0;
          final anchorLocalX = -sign * (_tfOrigW * 0.5);
          final newW = ((origLocalPt.dx - anchorLocalX) * sign).clamp(20.0, _docWidth * 3.0);
          if (!isShiftFree) {
            final ratio = (newW / math.max(12.0, _tfOrigW)).clamp(0.06, 12.0);
            if (sel.type == 'text') {
              final nextFs = (_tfOrigFontSize * ratio).clamp(8.0, 4000.0);
              final effRatio = nextFs / math.max(1.0, _tfOrigFontSize);
              sel.fontSize = nextFs;
              sel.scale = _tfOrigScale;
              final sc = sel.scale.abs().clamp(0.05, 10.0);
              sel.width = ((_tfOrigW / sc) * effRatio).clamp(60.0, _docWidth * 3.0);
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            } else {
              sel.width = _tfOrigLayerW;
              sel.height = _tfOrigLayerH;
              final nextSc = (_tfOrigScale * ratio).clamp(0.04, 12.0);
              final effRatio = nextSc / math.max(0.01, _tfOrigScale);
              sel.scale = nextSc;
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            }
          } else {
            final shiftLocal = Offset((newW - _tfOrigW) * 0.5 * sign, 0);
            sel.scale = _tfOrigScale;
            final sc = math.max(0.05, _tfOrigScale.abs());
            if (sel.type == 'text') {
              sel.width = (newW / sc).clamp(60.0, _docWidth * 3.0);
            } else {
              sel.width = (newW / sc).clamp(16.0, 8000.0);
              sel.height = _tfOrigLayerH;
            }
            sel.x = _tfOrigX + (shiftLocal.dx * origCos - shiftLocal.dy * origSin);
            sel.y = _tfOrigY + (shiftLocal.dx * origSin + shiftLocal.dy * origCos);
          }
          _scheduleCanvasTick();
          return;
        }

        // 3. TOP / BOTTOM SIDE HANDLES (mt, mb) — ZERO-REBUILD 120-240Hz Transform!
        if (h == 'mt' || h == 'mb') {
          final sign = (h == 'mb') ? 1.0 : -1.0;
          final anchorLocalY = -sign * (_tfOrigH * 0.5);
          final newH = ((origLocalPt.dy - anchorLocalY) * sign).clamp(20.0, _docHeight * 3.0);
          if (!isShiftFree) {
            final ratio = (newH / math.max(12.0, _tfOrigH)).clamp(0.06, 12.0);
            if (sel.type == 'text') {
              final nextFs = (_tfOrigFontSize * ratio).clamp(8.0, 4000.0);
              final effRatio = nextFs / math.max(1.0, _tfOrigFontSize);
              sel.fontSize = nextFs;
              sel.scale = _tfOrigScale;
              final sc = sel.scale.abs().clamp(0.05, 10.0);
              sel.width = ((_tfOrigW / sc) * effRatio).clamp(60.0, _docWidth * 3.0);
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            } else {
              sel.width = _tfOrigLayerW;
              sel.height = _tfOrigLayerH;
              final nextSc = (_tfOrigScale * ratio).clamp(0.04, 12.0);
              final effRatio = nextSc / math.max(0.01, _tfOrigScale);
              sel.scale = nextSc;
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
            }
          } else {
            final shiftLocal = Offset(0, (newH - _tfOrigH) * 0.5 * sign);
            sel.scale = _tfOrigScale;
            final sc = math.max(0.05, _tfOrigScale.abs());
            if (sel.type == 'text') {
              final hRatio = (newH / math.max(12.0, _tfOrigH)).clamp(0.10, 12.0);
              sel.fontSize = (_tfOrigFontSize * hRatio).clamp(8.0, 4000.0);
            } else {
              sel.width = _tfOrigLayerW;
              sel.height = (newH / sc).clamp(16.0, 8000.0);
            }
            sel.x = _tfOrigX + (shiftLocal.dx * origCos - shiftLocal.dy * origSin);
            sel.y = _tfOrigY + (shiftLocal.dx * origSin + shiftLocal.dy * origCos);
          }
          _scheduleCanvasTick();
          return;
        }
      }
      return;
    }

    if (_activeTool == PsTool.move && _moveRubberBandStartScreen != null) {
      final docA = _screenToDoc(_moveRubberBandStartScreen!);
      final docB = docPt;
      final dragDocRect = Rect.fromPoints(docA, docB);
      final hitIds = <String>{};
      PsLayer? topHit;
      if ((d.localPosition - _moveRubberBandStartScreen!).distance >= 4.0) {
        for (final l in _layers) {
          if (!l.visible || l.locked) continue;
          if (l.type == 'group' ||
              l.type == 'adjustment' ||
              (l.type == 'paint' && l.paintStrokes.isEmpty) ||
              l.type == 'gradient') {
            continue;
          }
          if (_getLayerDocBoundingRect(l).overlaps(dragDocRect)) {
            hitIds.add(l.id);
            topHit = l;
          }
        }
      }
      setState(() {
        _moveRubberBandEndScreen = d.localPosition;
        if (!HardwareKeyboard.instance.isShiftPressed) {
          _selectedLayerIds
            ..clear()
            ..addAll(hitIds);
        } else {
          _selectedLayerIds.addAll(hitIds);
        }
        _selectedLayerId = topHit?.id ??
            (_selectedLayerIds.isNotEmpty ? _selectedLayerIds.last : null);
        _statusText = _selectedLayerIds.isEmpty
            ? 'Drag box across unlocked layers to select them...'
            : 'Selecting ${_selectedLayerIds.length} layer(s) — release to move or nudge with Arrow keys';
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.move && _dragStartDoc != null) {
      final sel = _selectedLayer;
      if (sel != null && !sel.locked && sel.type != 'group') {
        if (_draggingMaskOnly && sel.hasMask) {
          final stepDx = docPt.dx - _dragLastDocX;
          final stepDy = docPt.dy - _dragLastDocY;
          _dragLastDocX = docPt.dx;
          _dragLastDocY = docPt.dy;
          _shiftLayerMaskStrokes(sel, stepDx, stepDy, shiftBaseMaskOffset: true);
          _scheduleCanvasTick();
          return;
        }
        final delta = docPt - _dragStartDoc!;
        final snapped = _snapLayerPositionToGuides(
          sel,
          _dragLayerOrigX + delta.dx,
          _dragLayerOrigY + delta.dy,
        );
        final moveDx = snapped.dx - _dragLastDocX;
        final moveDy = snapped.dy - _dragLastDocY;
        _dragLastDocX = snapped.dx;
        _dragLastDocY = snapped.dy;
        // ZERO-REBUILD 120-240Hz Layer Drag! Repaints ONLY canvas RepaintBoundary (no full-UI setState lag!)
        if (_multiDragOrigPositions.length > 1) {
          for (final l in _layers) {
            if (_multiDragOrigPositions.containsKey(l.id)) {
              l.x += moveDx;
              l.y += moveDy;
              if (l.type == 'paint') {
                _shiftLayerPaintStrokes(l, moveDx, moveDy);
              }
              if (l.hasMask && l.maskLinked) {
                _shiftLayerMaskStrokes(l, moveDx, moveDy);
              }
            }
          }
        } else {
          sel.x = snapped.dx;
          sel.y = snapped.dy;
          if (sel.type == 'paint') {
            _shiftLayerPaintStrokes(sel, moveDx, moveDy);
          }
          if (sel.hasMask && sel.maskLinked) {
            _shiftLayerMaskStrokes(sel, moveDx, moveDy);
          }
        }
        _scheduleCanvasTick();
      }
      return;
    }

    if (_draggingExistingSelection && _selDragLastDocPt != null) {
      final delta = docPt - _selDragLastDocPt!;
      _selDragLastDocPt = docPt;
      setState(() {
        if (_selectionPath != null) {
          _selectionPath = _selectionPath!.shift(delta);
        }
        if (_selectionRect != null) {
          _selectionRect = _selectionRect!.shift(delta);
        }
        for (int i = 0; i < _lassoPoints.length; i++) {
          _lassoPoints[i] = _lassoPoints[i] + delta;
        }
        final b = _selectionPath?.getBounds() ?? _selectionRect;
        if (b != null) {
          _statusText =
              'Moving Selection → X:${b.left.round()}, Y:${b.top.round()} (${b.width.round()}×${b.height.round()}px)';
        }
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.marquee && _marqueeAnchor != null) {
      final spaceNow = _spaceHeld ||
          HardwareKeyboard.instance.logicalKeysPressed
              .contains(LogicalKeyboardKey.space);
      setState(() {
        if (spaceNow && _marqueeLastDocPt != null && _selectionRect != null) {
          // PHOTOSHOP SPACEBAR-HOLD: Move live Marquee selection anywhere before releasing mouse!
          final delta = docPt - _marqueeLastDocPt!;
          _marqueeAnchor = _marqueeAnchor! + delta;
          _selectionRect = _selectionRect!.shift(delta);
          _statusText =
              'Repositioning Marquee (Spacebar held) → X:${_selectionRect!.left.round()}, Y:${_selectionRect!.top.round()}';
        } else {
          Offset endPt = docPt;
          if (HardwareKeyboard.instance.isShiftPressed) {
            final dx = docPt.dx - _marqueeAnchor!.dx;
            final dy = docPt.dy - _marqueeAnchor!.dy;
            final side = math.max(dx.abs(), dy.abs());
            endPt = Offset(
              _marqueeAnchor!.dx + (dx >= 0 ? side : -side),
              _marqueeAnchor!.dy + (dy >= 0 ? side : -side),
            );
          }
          _selectionRect = Rect.fromPoints(_marqueeAnchor!, endPt);
        }
        _marqueeLastDocPt = docPt;
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.gradient && _gradCanvasDragKind != null) {
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'gradient' && !sel.locked) {
        _ensureGradientLayerStopsNormalized(sel);
        final p1 = Offset(
          sel.gradStartFrac.dx * _docWidth,
          sel.gradStartFrac.dy * _docHeight,
        );
        final p2 = Offset(
          sel.gradEndFrac.dx * _docWidth,
          sel.gradEndFrac.dy * _docHeight,
        );
        if (_gradCanvasDragKind == 'start') {
          final eff = HardwareKeyboard.instance.isShiftPressed
              ? _snapPointTo45Deg(p2, docPt)
              : docPt;
          sel.gradStartFrac = Offset(
            (eff.dx / _docWidth).clamp(-0.5, 1.5),
            (eff.dy / _docHeight).clamp(-0.5, 1.5),
          );
          _scheduleCanvasTick();
          return;
        }
        if (_gradCanvasDragKind == 'end') {
          final eff = HardwareKeyboard.instance.isShiftPressed
              ? _snapPointTo45Deg(p1, docPt)
              : docPt;
          sel.gradEndFrac = Offset(
            (eff.dx / _docWidth).clamp(-0.5, 1.5),
            (eff.dy / _docHeight).clamp(-0.5, 1.5),
          );
          _scheduleCanvasTick();
          return;
        }
        if (_gradCanvasDragKind == 'stop' &&
            _selectedGradStopIdx >= 0 &&
            _selectedGradStopIdx < sel.gradStops.length) {
          final seg = p2 - p1;
          final len2 = math.max(1.0, seg.dx * seg.dx + seg.dy * seg.dy);
          final visT =
              (((docPt.dx - p1.dx) * seg.dx + (docPt.dy - p1.dy) * seg.dy) /
                      len2)
                  .clamp(0.0, 1.0);
          final proj = Offset(p1.dx + seg.dx * visT, p1.dy + seg.dy * visT);
          final perpDistScreen = (docPt - proj).distance * _zoom;
          final shouldDelete =
              sel.gradColors.length > 2 && perpDistScreen > 30.0;
          final rawStop = (sel.gradReverse ? (1.0 - visT) : visT).clamp(0.0, 1.0);
          setState(() {
            sel.gradStops[_selectedGradStopIdx] = rawStop;
            _newGradStops = List<double>.from(sel.gradStops);
            _gradCanvasStopDeleteHover = shouldDelete;
            _statusText = shouldDelete
                ? 'Release mouse to delete Gradient Pin #${_selectedGradStopIdx + 1} (or move back onto line to keep)'
                : 'Gradient Pin #${_selectedGradStopIdx + 1}: ${(rawStop * 100).round()}% (Pull away from line to delete)';
          });
          _scheduleCanvasTick();
          return;
        }
      }
    }

    if (_activeTool == PsTool.gradient && _gradDragStart != null) {
      final effEnd = HardwareKeyboard.instance.isShiftPressed
          ? _snapPointTo45Deg(_gradDragStart!, docPt)
          : docPt;
      setState(() => _gradDragEnd = effEnd);
      _scheduleCanvasTick(invalidateArtwork: false);
      return;
    }

    if (_isDraggingShapeCreate &&
        _creatingShapeLayer != null &&
        _shapeDragOrigin != null) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final kind = _creatingShapeLayer!.shapeKind;
      if (kind == 'line' || kind == 'arrow') {
        // Draw directional Line / Arrow; Hold Shift to snap cleanly to 0° / 45° / 90° / 135° / 180°!
        final endPt = isShift
            ? _snapPointTo45Deg(_shapeDragOrigin!, docPt)
            : docPt;
        final delta = endPt - _shapeDragOrigin!;
        final dist = math.max(12.0, delta.distance);
        final angDeg = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
        setState(() {
          _creatingShapeLayer!
            ..x = (_shapeDragOrigin!.dx + endPt.dx) * 0.5
            ..y = (_shapeDragOrigin!.dy + endPt.dy) * 0.5
            ..width = dist
            ..height = math.max(24.0, _creatingShapeLayer!.strokeWidth * 3.5)
            ..rotationDeg = angDeg;
          _statusText = isShift
              ? '${kind.toUpperCase()} (Shift Snapped): ${dist.round()}px • ${angDeg.round()}°'
              : '${kind.toUpperCase()}: ${dist.round()}px • ${angDeg.round()}° (Hold Shift for 45°/90° snap)';
        });
      } else {
        // Hold Shift = Perfect 1:1 Equal Proportions (Square / Circle / Symmetrical Shape)!
        Offset endPt = docPt;
        if (isShift) {
          final dx = docPt.dx - _shapeDragOrigin!.dx;
          final dy = docPt.dy - _shapeDragOrigin!.dy;
          final side = math.max(dx.abs(), dy.abs());
          endPt = Offset(
            _shapeDragOrigin!.dx + (dx >= 0 ? side : -side),
            _shapeDragOrigin!.dy + (dy >= 0 ? side : -side),
          );
        }
        final r = Rect.fromPoints(_shapeDragOrigin!, endPt);
        setState(() {
          _creatingShapeLayer!
            ..x = r.center.dx
            ..y = r.center.dy
            ..width = math.max(12.0, r.width)
            ..height = math.max(12.0, r.height)
            ..rotationDeg = 0.0;
          if (isShift) {
            _statusText =
                'Shape 1:1 Ratio (Shift): ${r.width.round()}×${r.height.round()}px';
          }
        });
      }
      _scheduleCanvasTick();
      return;
    }

    if (_activeStroke != null) {
      setState(() {
        _activeStroke!.points.add(docPt);
      });
    }
  }

  void _onCanvasPanEnd(DragEndDetails d) {
    if (_isDirectBrushing || _isDraggingSplitDivider) return;
    if (_isHandDragging) setState(() => _isHandDragging = false);
    if (_smartSnapX.isNotEmpty || _smartSnapY.isNotEmpty) {
      _smartSnapX.clear();
      _smartSnapY.clear();
      _scheduleCanvasTick();
    }
    if (_activeTool == PsTool.removeTool && _retouchLivePoints.isNotEmpty) {
      final pts = List<Offset>.from(_retouchLivePoints);
      _retouchLivePoints.clear();
      final rDoc = _brushSize * 0.5;
      final isLoop = !_removeStrokeIsSubtract && _isRemoveStrokeClosedLoop(pts, rDoc);
      setState(() {
        _removeToolStrokes.add((
          points: pts,
          radiusDoc: rDoc,
          isClosedLoop: isLoop,
          isSubtract: _removeStrokeIsSubtract,
        ));
        _removeStrokeIsSubtract = false;
      });
      _scheduleCanvasTick();
      if (_removeAfterEachStroke) {
        _applyPendingRemoveToolStrokes();
      } else {
        _setStatus(
          isLoop
              ? 'Remove Tool: Auto-filled closed loop! Paint more areas or press Enter / ✓ Apply Remove!'
              : 'Remove Tool (${_removeToolStrokes.length} stroke(s)): Paint more, Alt+Paint to subtract, or press Enter / ✓ Apply Remove!',
        );
      }
      return;
    }
    if ((_activeTool == PsTool.cloneStamp ||
            _activeTool == PsTool.healingBrush ||
            _activeTool == PsTool.spotHealing) &&
        _retouchLivePoints.isNotEmpty) {
      _commitRetouchStroke(modeTool: _activeTool);
      return;
    }
    if (_activeTool == PsTool.patchTool || _activeTool == PsTool.contentAwareMove) {
      if (_isDraggingPatch) {
        final isMove = _activeTool == PsTool.contentAwareMove;
        setState(() => _isDraggingPatch = false);
        _commitPatchOrContentAwareMove(isMoveMode: isMove);
        return;
      }
      if (_patchPolyPoints.length >= 3 && !_patchPolyClosed) {
        final isMove = _activeTool == PsTool.contentAwareMove;
        setState(() {
          _patchPolyClosed = true;
          _statusText = isMove
              ? 'Content-Aware Move Loop ready! Drag INSIDE the loop to move object (or click Content-Aware Fill)!'
              : 'Patch Loop ready! Drag INSIDE the loop onto a clean area to patch (or click Content-Aware Fill)!';
        });
        _scheduleCanvasTick();
        return;
      }
    }
    if (_isExtraPixelBrushTool && _retouchLivePoints.isNotEmpty) {
      _commitExtraPixelBrushStroke();
      return;
    }
    if (_draggingExistingSelection) {
      _draggingExistingSelection = false;
      _selDragLastDocPt = null;
      _scheduleCanvasTick();
      return;
    }
    if (_activeTool == PsTool.marquee && _marqueeAnchor != null) {
      final r = _selectionRect;
      _marqueeAnchor = null;
      _marqueeLastDocPt = null;
      if (r != null && r.width.abs() > 3.0 && r.height.abs() > 3.0) {
        final newPath = Path();
        if (_marqueeIsEllipse) {
          newPath.addOval(r);
        } else {
          newPath.addRect(r);
        }
        _commitSelectionShapeToPath(newPath);
      } else if (_selectionPath == null) {
        setState(() => _selectionRect = null);
      } else {
        setState(() => _selectionRect = _selectionPath!.getBounds());
      }
      return;
    }
    if (_pathMoveLastDocPt != null) {
      _pathMoveLastDocPt = null;
      return;
    }
    if (_directSelMarqueeStart != null) {
      setState(() {
        _directSelMarqueeStart = null;
        _directSelMarqueeEnd = null;
      });
      _scheduleCanvasTick();
      return;
    }
    _directDragLastDocPt = null;
    if (_activeTool == PsTool.lasso && _lassoMode != 'polygonal' && _lassoPoints.length >= 2 && !_lassoClosed) {
      if (_lassoMode == 'brush') {
        // Selection Brush: expand painted stroke into a compound selection path!
        final r = (_brushSize * 0.5).clamp(6.0, 400.0);
        Path brushSel = Path();
        for (final pt in _lassoPoints) {
          brushSel.addOval(Rect.fromCircle(center: pt, radius: r));
        }
        _commitSelectionShapeToPath(brushSel);
      } else if (_lassoPoints.length >= 3) {
        final newPath = Path()..addPolygon(List<Offset>.from(_lassoPoints), true);
        _commitSelectionShapeToPath(newPath);
      }
      return;
    }
    if (_activeTransformHandle != null) {
      setState(() {
        _activeTransformHandle = null;
        if (_transformSessionActive) {
          _statusText =
              'Press Enter or click ✓ Done to commit & hide handles (Esc = Cancel • Shift+Drag = Free Stretch)';
        }
      });
    }
    if (_moveRubberBandStartScreen != null) {
      final count = _selectedLayerIds.length;
      setState(() {
        _moveRubberBandStartScreen = null;
        _moveRubberBandEndScreen = null;
        if (count == 0) {
          _selectedLayerId = null;
          _statusText = 'Deselected layers.';
        } else if (count == 1) {
          final only = _selectedLayer;
          if (only != null && only.type == 'text') _textEditCtrl.text = only.text;
          _statusText =
              'Selected "${only?.name ?? "Layer"}" — Drag or use Arrow keys (↑↓←→) to move!';
        } else {
          _statusText =
              'Selected $count layers — Drag any selected layer or press Arrow keys (↑↓←→) to move all together!';
        }
      });
      _scheduleCanvasTick();
    }
    if (_dragStartDoc != null) {
      for (final l in _layers) {
        if ((l.id == _selectedLayerId ||
                _multiDragOrigPositions.containsKey(l.id)) &&
            l.hasMask &&
            l.cachedMaskImage == null) {
          _bakeLayerMaskCache(l);
        }
      }
      if (mounted) setState(() {});
    }
    _multiDragOrigPositions.clear();
    _draggingMaskOnly = false;
    _handDragStartScreen = null;
    _dragStartDoc = null;

    if (_draggingGuide != null) {
      final g = _draggingGuide!;
      setState(() {
        if (g.isHorizontal && g.index < _hGuides.length) {
          final v = _hGuides[g.index];
          if (v < -15 || v > _docHeight + 15) {
            _hGuides.removeAt(g.index);
            _statusText = 'Removed Horizontal Guide.';
          }
        } else if (!g.isHorizontal && g.index < _vGuides.length) {
          final v = _vGuides[g.index];
          if (v < -15 || v > _docWidth + 15) {
            _vGuides.removeAt(g.index);
            _statusText = 'Removed Vertical Guide.';
          }
        }
        _draggingGuide = null;
      });
      return;
    }

    if (_penDraggingNodeIdx != null) {
      setState(() {
        _penDraggingNodeIdx = null;
        _penDraggingNewHandle = false;
      });
      return;
    }

    if (_activeTool == PsTool.gradient && _gradCanvasDragKind != null) {
      final sel = _selectedLayer;
      if (_gradCanvasDragKind == 'stop' &&
          _gradCanvasStopDeleteHover &&
          sel != null &&
          sel.type == 'gradient' &&
          sel.gradColors.length > 2 &&
          _selectedGradStopIdx >= 0 &&
          _selectedGradStopIdx < sel.gradColors.length) {
        final removedIdx = _selectedGradStopIdx + 1;
        setState(() {
          sel.gradColors.removeAt(_selectedGradStopIdx);
          sel.gradStops.removeAt(_selectedGradStopIdx);
          sel.gradColor1 = sel.gradColors.first;
          sel.gradColor2 = sel.gradColors.last;
          _newGradColors = List<Color>.from(sel.gradColors);
          _newGradStops = List<double>.from(sel.gradStops);
          _selectedGradStopIdx =
              (_selectedGradStopIdx - 1).clamp(0, sel.gradColors.length - 1);
          _gradCanvasDragKind = null;
          _gradCanvasStopDeleteHover = false;
          _statusText =
              'Deleted Gradient Pin #$removedIdx on canvas (${sel.gradColors.length} stops remaining)';
        });
        _scheduleCanvasTick();
      } else {
        setState(() {
          _gradCanvasDragKind = null;
          _gradCanvasStopDeleteHover = false;
        });
        _scheduleCanvasTick(invalidateArtwork: false);
      }
      return;
    }

    if (_activeTool == PsTool.gradient &&
        _gradDragStart != null &&
        _gradDragEnd != null) {
      final dist = (_gradDragEnd! - _gradDragStart!).distance;
      if (dist > 12) {
        final sf = Offset(
          (_gradDragStart!.dx / _docWidth).clamp(-0.5, 1.5),
          (_gradDragStart!.dy / _docHeight).clamp(-0.5, 1.5),
        );
        final ef = Offset(
          (_gradDragEnd!.dx / _docWidth).clamp(-0.5, 1.5),
          (_gradDragEnd!.dy / _docHeight).clamp(-0.5, 1.5),
        );
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'gradient' && !sel.locked) {
          _pushUndo();
          setState(() {
            sel.gradStartFrac = sf;
            sel.gradEndFrac = ef;
            sel.gradColor1 = _activeColor;
            sel.gradColor2 = _secondaryColor;
          });
        } else {
          _addGradientLayer(startFrac: sf, endFrac: ef);
        }
      }
      setState(() {
        _gradDragStart = null;
        _gradDragEnd = null;
      });
      return;
    }

    if (_isDraggingShapeCreate) {
      _isDraggingShapeCreate = false;
      _creatingShapeLayer = null;
      _shapeDragOrigin = null;
      return;
    }

    if (_activeStroke != null) {
      final sel = _selectedLayer;
      if (sel != null) {
        final isMaskStroke =
            _editingMask || (_activeTool == PsTool.eraser && sel.type != 'paint');
        setState(() {
          if (isMaskStroke) {
            sel.maskStrokes.add(_activeStroke!);
          } else {
            sel.paintStrokes.add(_activeStroke!);
            _bakeLayerPaintCheckpoint(sel);
          }
          _activeStroke = null;
        });
      } else {
        setState(() => _activeStroke = null);
      }
    }
  }

  /// Zooms smoothly by [factor] anchored around [localPos] on the canvas (Photoshop Style!)
  void _zoomByFactorAtPoint(double factor, Offset localPos, {String? hint}) {
    final oldZoom = _zoom;
    final newZoom = (oldZoom * factor).clamp(0.08, 12.0);
    if ((newZoom - oldZoom).abs() < 0.0001) return;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final rel = localPos - center - _panOffset;
    final scaleRatio = newZoom / oldZoom;
    final nextPan = _panOffset + rel * (1.0 - scaleRatio);
    setState(() {
      _zoom = newZoom;
      _panOffset = nextPan;
      _statusText = hint ??
          'Zoom: ${(_zoom * 100).round()}% (Ctrl+0 Fit • Ctrl+/− or Ctrl/Alt+Scroll)';
    });
    _scheduleCanvasTick(invalidateArtwork: false);
  }

  /// Zooms in or out smoothly anchored around a clicked screen position on the canvas
  void _zoomAtScreenPoint(Offset localPos, {required bool zoomOut}) {
    _zoomByFactorAtPoint(
      zoomOut ? (1.0 / 1.25) : 1.25,
      localPos,
      hint:
          'Zoom ${zoomOut ? "Out" : "In"}: ${((zoomOut ? _zoom / 1.25 : _zoom * 1.25).clamp(0.08, 12.0) * 100).round()}% (Ctrl+0 to Fit Screen)',
    );
  }

  /// Photoshop-style Foreground / Background Color Picker Dialog with 2D Spectrum Rectangle,
  /// Hue bar, Hex (#RRGGBB) input, RGB sliders, and Quick Swatches!
  Future<void> _showPsColorPickerDialog({
    required String title,
    required Color initialColor,
    required ValueChanged<Color> onPicked,
  }) async {
    HSVColor hsv = HSVColor.fromColor(initialColor);
    Color current = initialColor;
    final hexCtrl = TextEditingController(
      text: ColorUtils.toHex(initialColor).toUpperCase(),
    );
    final rCtrl = TextEditingController(text: '${initialColor.red}');
    final gCtrl = TextEditingController(text: '${initialColor.green}');
    final bCtrl = TextEditingController(text: '${initialColor.blue}');

    void syncFields(Color c) {
      hexCtrl.text = ColorUtils.toHex(c).toUpperCase();
      rCtrl.text = '${c.red}';
      gCtrl.text = '${c.green}';
      bCtrl.text = '${c.blue}';
    }

    const swatches = <Color>[
      Color(0xFF000000),
      Color(0xFFFFFFFF),
      Color(0xFFEF4444),
      Color(0xFFF97316),
      Color(0xFFFACC15),
      Color(0xFF22C55E),
      Color(0xFF06B6D4),
      Color(0xFF3B82F6),
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFF64748B),
      Color(0xFF1E293B),
    ];

    final chosen = await showDialog<Color?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          void updateFromHsv(HSVColor next) {
            setDlg(() {
              hsv = next;
              current = hsv.toColor();
              syncFields(current);
            });
          }

          void updateFromRgbFields() {
            final r = (int.tryParse(rCtrl.text.trim()) ?? current.red).clamp(0, 255);
            final g = (int.tryParse(gCtrl.text.trim()) ?? current.green).clamp(0, 255);
            final b = (int.tryParse(bCtrl.text.trim()) ?? current.blue).clamp(0, 255);
            final c = Color.fromARGB(255, r, g, b);
            setDlg(() {
              current = c;
              hsv = HSVColor.fromColor(c);
              hexCtrl.text = ColorUtils.toHex(c).toUpperCase();
            });
          }

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.palette_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Text('Color Picker — $title',
                    style: const TextStyle(fontSize: 13.5)),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 2D Saturation / Brightness Spectrum Rectangle
                  SizedBox(
                    height: 175,
                    child: LayoutBuilder(
                      builder: (_, box) {
                        void pickAt(Offset local) {
                          final sat = (local.dx / box.maxWidth).clamp(0.0, 1.0);
                          final val =
                              (1.0 - (local.dy / box.maxHeight)).clamp(0.0, 1.0);
                          updateFromHsv(
                              hsv.withSaturation(sat).withValue(val));
                        }

                        final handleX = hsv.saturation * box.maxWidth;
                        final handleY = (1.0 - hsv.value) * box.maxHeight;
                        return GestureDetector(
                          onPanStart: (d) => pickAt(d.localPosition),
                          onPanUpdate: (d) => pickAt(d.localPosition),
                          onTapDown: (d) => pickAt(d.localPosition),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Container(
                                    color: HSVColor.fromAHSV(1, hsv.hue, 1, 1)
                                        .toColor(),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          Colors.white,
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          Colors.black,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: handleX - 8,
                                  top: handleY - 8,
                                  child: Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: current,
                                      border: Border.all(
                                          color: Colors.white, width: 2.2),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Colors.black87,
                                          blurRadius: 3,
                                        ),
                                      ],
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
                  const SizedBox(height: 10),

                  // Hue Rainbow Bar
                  SizedBox(
                    height: 20,
                    child: LayoutBuilder(
                      builder: (_, box) {
                        void pickHue(double dx) {
                          final h = (dx / box.maxWidth).clamp(0.0, 1.0) * 360.0;
                          updateFromHsv(hsv.withHue(h == 360.0 ? 359.9 : h));
                        }

                        final hx = (hsv.hue / 360.0) * box.maxWidth;
                        return GestureDetector(
                          onPanStart: (d) => pickHue(d.localPosition.dx),
                          onPanUpdate: (d) => pickHue(d.localPosition.dx),
                          onTapDown: (d) => pickHue(d.localPosition.dx),
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              Container(
                                height: 14,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(7),
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFFF0000),
                                      Color(0xFFFFFF00),
                                      Color(0xFF00FF00),
                                      Color(0xFF00FFFF),
                                      Color(0xFF0000FF),
                                      Color(0xFFFF00FF),
                                      Color(0xFFFF0000),
                                    ],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: (hx - 6.0)
                                    .clamp(0.0,
                                        math.max<double>(0.0, box.maxWidth - 12.0))
                                    .toDouble(),
                                child: Container(
                                  width: 12,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: Colors.black, width: 1.5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Old vs New Preview + Hex Code Input + RGB Inputs
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Column(
                          children: [
                            Container(width: 44, height: 22, color: current),
                            Container(
                                width: 44, height: 18, color: initialColor),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: hexCtrl,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'Consolas',
                            color: Colors.white,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Hex Code',
                            hintText: '#000000',
                            isDense: true,
                          ),
                          onChanged: (raw) {
                            final clean = raw.replaceAll('#', '').trim();
                            if (clean.length == 6) {
                              final parsed = int.tryParse('FF$clean', radix: 16);
                              if (parsed != null) {
                                final c = Color(parsed);
                                setDlg(() {
                                  current = c;
                                  hsv = HSVColor.fromColor(c);
                                  rCtrl.text = '${c.red}';
                                  gCtrl.text = '${c.green}';
                                  bCtrl.text = '${c.blue}';
                                });
                              }
                            }
                          },
                          onSubmitted: (_) => Navigator.pop(ctx, current),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: rCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'R', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                          onSubmitted: (_) {
                            updateFromRgbFields();
                            Navigator.pop(ctx, current);
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: gCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'G', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                          onSubmitted: (_) {
                            updateFromRgbFields();
                            Navigator.pop(ctx, current);
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: bCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'B', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                          onSubmitted: (_) {
                            updateFromRgbFields();
                            Navigator.pop(ctx, current);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Quick Color Swatches
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sw in swatches)
                        InkWell(
                          onTap: () => updateFromHsv(HSVColor.fromColor(sw)),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: sw,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: current.value == sw.value
                                    ? const Color(0xFF22D3EE)
                                    : Colors.white38,
                                width: current.value == sw.value ? 2.0 : 1.0,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, current),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Apply Color',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );

    hexCtrl.dispose();
    rCtrl.dispose();
    gCtrl.dispose();
    bCtrl.dispose();
    if (chosen != null && mounted) {
      onPicked(chosen);
      _studioFocusNode.requestFocus();
    }
  }

  void _onCanvasTapUp(TapUpDetails d) {
    if (_layersPanelFocused) setState(() => _layersPanelFocused = false);
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.zoom) {
      _studioFocusNode.requestFocus();
      final isOut = HardwareKeyboard.instance.isShiftPressed ||
          HardwareKeyboard.instance.isAltPressed;
      _zoomAtScreenPoint(d.localPosition, zoomOut: isOut);
      return;
    }

    if (_activeTool == PsTool.eyedropper) {
      _studioFocusNode.requestFocus();
      _sampleEyedropperAt(docPt);
      return;
    }

    if (_activeTool == PsTool.magicWand) {
      _studioFocusNode.requestFocus();
      _runMagicWandAt(docPt);
      return;
    }

    if (_activeTool == PsTool.cloneStamp || _activeTool == PsTool.healingBrush) {
      final isHeal = _activeTool == PsTool.healingBrush;
      _studioFocusNode.requestFocus();
      if (HardwareKeyboard.instance.isAltPressed) {
        setState(() {
          _cloneSourceDocPt = docPt;
          _statusText = isHeal
              ? 'Healing Brush Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to copy texture with matched lighting!'
              : 'Clone Stamp Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to clone!';
        });
        _scheduleCanvasTick();
      } else if (_cloneSourceDocPt != null) {
        _cloneStrokeStartDocPt = docPt;
        _retouchLivePoints
          ..clear()
          ..add(docPt);
        _commitRetouchStroke(modeTool: _activeTool);
      } else {
        _setStatus(isHeal
            ? 'Hold Alt + Click on a clean area first to set Healing Brush source!'
            : 'Hold Alt + Click on canvas first to sample a Clone Stamp source point!');
      }
      return;
    }

    if (_activeTool == PsTool.gradient) {
      _studioFocusNode.requestFocus();
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'gradient' && !sel.locked && sel.visible) {
        final hit = _hitTestOnCanvasGradient(sel, docPt);
        if (hit != null && hit.kind == 'stop') {
          setState(() {
            _selectedGradStopIdx =
                hit.stopIdx.clamp(0, sel.gradColors.length - 1);
            _statusText =
                'Selected Gradient Pin #${_selectedGradStopIdx + 1} (Double-click pin to pick color • Drag off line to delete)';
          });
          _scheduleCanvasTick(invalidateArtwork: false);
          return;
        }
        if (hit != null && hit.kind == 'line') {
          _pushUndo('Add On-Canvas Gradient Pin');
          final sampled = _sampleGradientLayerAt(sel, hit.projT);
          setState(() {
            sel.gradColors.add(sampled);
            sel.gradStops.add(hit.projT);
            _selectedGradStopIdx = sel.gradColors.length - 1;
            _newGradColors = List<Color>.from(sel.gradColors);
            _newGradStops = List<double>.from(sel.gradStops);
            _statusText =
                'Added Gradient Pin #${sel.gradColors.length} on canvas (${(hit.projT * 100).round()}%) — Double-click to change color!';
          });
          _scheduleCanvasTick();
          return;
        }
      }
    }

    if (_activeTool == PsTool.removeTool) {
      _studioFocusNode.requestFocus();
      final isSub = HardwareKeyboard.instance.isAltPressed;
      setState(() {
        _removeToolStrokes.add((
          points: [docPt],
          radiusDoc: _brushSize * 0.5,
          isClosedLoop: false,
          isSubtract: isSub,
        ));
      });
      _scheduleCanvasTick();
      if (_removeAfterEachStroke) {
        _applyPendingRemoveToolStrokes();
      }
      return;
    }

    if (_activeTool == PsTool.spotHealing) {
      _studioFocusNode.requestFocus();
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _commitRetouchStroke(modeTool: _activeTool);
      return;
    }

    if (_activeTool == PsTool.paintBucket) {
      _studioFocusNode.requestFocus();
      _runPaintBucketAt(docPt);
      return;
    }

    if (_activeTool == PsTool.lasso && _lassoMode == 'polygonal') {
      _studioFocusNode.requestFocus();
      final closeR = (20.0 / _zoom).clamp(8.0, 40.0);
      if (_lassoPoints.length >= 3 && (_lassoPoints.first - docPt).distance <= closeR) {
        final poly = Path()..addPolygon(List<Offset>.from(_lassoPoints), true);
        _commitSelectionShapeToPath(poly);
      } else {
        final effPt = (HardwareKeyboard.instance.isShiftPressed &&
                _lassoPoints.isNotEmpty)
            ? _snapPointTo45Deg(_lassoPoints.last, docPt)
            : docPt;
        setState(() {
          _lassoPoints.add(effPt);
          _lassoClosed = false;
          _statusText =
              'Polygonal Lasso (${_lassoPoints.length} pts) — Hold Shift for 45°/90° straight edges • Click start to close!';
        });
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.directSelect || _activeTool == PsTool.pathSelect) {
      _studioFocusNode.requestFocus();
      final hitShp = _hitTestLayer(docPt);
      if (hitShp != null && hitShp.type == 'shape' && !hitShp.locked) {
        setState(() => _setSingleLayerSelection(hitShp.id));
        if (_activeTool == PsTool.directSelect) {
          _loadShapeLayerIntoCurvatureNodes(hitShp);
          _setStatus('Direct Selection: Drag any anchor point of "${hitShp.name}"!');
        } else {
          _setStatus('Path Selection: Drag "${hitShp.name}" to move entire shape path!');
        }
        _scheduleCanvasTick();
      }
      return;
    }

    if (_isExtraPixelBrushTool) {
      _studioFocusNode.requestFocus();
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _commitExtraPixelBrushStroke();
      return;
    }

    if (_activeTool == PsTool.text || _activeTool == PsTool.verticalText) {
      final outsideDoc = docPt.dx < 0 ||
          docPt.dx > _docWidth ||
          docPt.dy < 0 ||
          docPt.dy > _docHeight;
      if (outsideDoc) {
        if (_inlineEditingTextLayerId != null) {
          _commitInlineCanvasTextEditor();
        }
        _deselectActiveLayer();
        return;
      }
      final hit = _hitTestLayer(docPt);
      if (hit != null && hit.type == 'text') {
        _openInlineCanvasTextEditor(hit, selectAll: false);
        return;
      }
      if (_inlineEditingTextLayerId != null) {
        _commitInlineCanvasTextEditor();
        _deselectActiveLayer();
        return;
      }
      _addTextLayerAt(
        docPt,
        forceVertical: _activeTool == PsTool.verticalText,
        openInlineOnCanvas: true,
      );
      return;
    }

    if (_inlineEditingTextLayerId != null) {
      _commitInlineCanvasTextEditor();
    }

    _studioFocusNode.requestFocus();

    if (_showPenFlyout || _showTextFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
      });
    }

    if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) {
      final closeRadius = (22.0 / _zoom).clamp(10.0, 44.0);

      // 1. Clicking back on STARTING ANCHOR POINT closes the shape cleanly!
      if (_penNodes.length >= 3 &&
          !_penPathClosed &&
          (_penNodes.first.pos - docPt).distance <= closeRadius) {
        setState(() {
          _penPathClosed = true;
          _penHoverClosesPath = false;
          _penSelectedNodeIdx = 0;
          _statusText =
              'Shape Closed! Click "Create Shape" or "Mask Subject" — or drag points/edges to adjust!';
        });
        return;
      }

      // 2. Clicking an existing anchor selects it (re-click in Curvature toggles Smooth/Corner!)
      final hitR = (16.0 / _zoom).clamp(8.0, 36.0);
      for (int i = 0; i < _penNodes.length; i++) {
        if ((_penNodes[i].pos - docPt).distance <= hitR) {
          setState(() {
            if (_penSelectedNodeIdx == i && _activeTool == PsTool.curvature) {
              _penNodes[i].isSmooth = !_penNodes[i].isSmooth;
              _penNodes[i].handleIn = null;
              _penNodes[i].handleOut = null;
              _statusText = _penNodes[i].isSmooth
                  ? 'Anchor #${i + 1}: Smooth Curve Point'
                  : 'Anchor #${i + 1}: Sharp Corner Point';
            } else {
              _penSelectedNodeIdx = i;
              _statusText =
                  'Selected Anchor #${i + 1} (Drag to move • Click again in Curvature to toggle Smooth/Corner)';
            }
          });
          return;
        }
      }

      // 3. In Curvature mode, clicking on any segment inserts a smooth curve point right on the edge!
      if (_activeTool == PsTool.curvature && _penNodes.length >= 2) {
        final segHit = PsPenPathHelper.hitTestSegment(
          _penNodes,
          docPt,
          closed: _penPathClosed,
        );
        if (segHit != null && segHit.distance <= (16.0 / _zoom).clamp(8.0, 34.0)) {
          final ins = segHit.insertAfterIndex + 1;
          setState(() {
            _penNodes.insert(ins, PsPenNode(pos: docPt, isSmooth: true));
            _penSelectedNodeIdx = ins;
            _statusText =
                'Inserted Curve Point on Edge (${_penNodes.length} pts) — drag it to bend!';
          });
          return;
        }
      }

      // 4. If path is already closed, keep it closed (don't add stray points outside)
      if (_penPathClosed) {
        _setStatus('Path is closed — drag points/edges, click Create Shape / Mask, or New Path.');
        return;
      }

      // 5. Add new anchor point (Hold Shift for exact 0°/45°/90°/135°/180° straight line like Photoshop!)
      final isCurve = _activeTool == PsTool.curvature;
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final effPt = (isShift && _penNodes.isNotEmpty)
          ? _snapPointTo45Deg(_penNodes.last.pos, docPt)
          : docPt;
      setState(() {
        _penNodes.add(PsPenNode(pos: effPt, isSmooth: isCurve));
        _penSelectedNodeIdx = _penNodes.length - 1;
        _statusText = isShift
            ? '${isCurve ? "Curvature" : "Pen"} Tool (Shift 45°/90° Locked • ${_penNodes.length} pts) — click start to close!'
            : (isCurve
                ? 'Curvature Tool (${_penNodes.length} pts) — Hold Shift for straight alignment • click start to close!'
                : 'Pen Tool (${_penNodes.length} pts) — Hold Shift for 45°/90° straight lines • click start to close!');
      });
      return;
    }

    if (_activeTool == PsTool.move) {
      final hit = _hitTestLayer(docPt);
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      if (hit != null) {
        setState(() {
          if (isShift) {
            if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
              _selectedLayerIds.add(_selectedLayerId!);
            }
            if (_selectedLayerIds.contains(hit.id)) {
              _selectedLayerIds.remove(hit.id);
              if (_selectedLayerId == hit.id) {
                _selectedLayerId = _selectedLayerIds.isNotEmpty
                    ? _selectedLayerIds.last
                    : null;
              }
            } else {
              _selectedLayerIds.add(hit.id);
              _selectedLayerId = hit.id;
            }
            _statusText = _selectedLayerIds.length > 1
                ? 'Selected ${_selectedLayerIds.length} layers (Drag or use Arrow keys ↑↓←→ to move together!)'
                : 'Selected "${_selectedLayer?.name ?? hit.name}"';
          } else {
            _setSingleLayerSelection(hit.id);
          }
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });
        _scheduleCanvasTick();
      } else if (!isShift) {
        _deselectActiveLayer();
      }
    }
  }

  // ===========================================================================
  // STRICT SEPARATION: TEXT TYPING vs KEYBOARD SHORTCUTS
  // ===========================================================================
  bool _isTypingInTextField() {
    if (_textEditFocusNode.hasFocus ||
        _inlineCanvasTextFocusNode.hasFocus ||
        _layerRenameFocusNode.hasFocus ||
        _layerOpacityFocusNode.hasFocus ||
        _editingLayerOpacity ||
        _fontSizeFocusNode.hasFocus ||
        _renamingLayerId != null ||
        _customWFocusNode.hasFocus ||
        _customHFocusNode.hasFocus ||
        _wmStampFocusNode.hasFocus ||
        _batchWmFocusNode.hasFocus ||
        _brushSizeFocusNode.hasFocus ||
        _aiCmdFocusNode.hasFocus ||
        _genFillFocusNode.hasFocus ||
        _studioBgFocusNode.hasFocus ||
        _styleSearchFocusNode.hasFocus ||
        _layerSearchFocusNode.hasFocus) {
      return true;
    }
    final pf = FocusManager.instance.primaryFocus;
    if (pf == null) return false;
    // If any modal dialog (e.g. Color Picker) is open on top, never trigger canvas shortcuts!
    if (ModalRoute.of(context)?.isCurrent != true) return true;
    final ctx = pf.context;
    if (ctx != null) {
      if (ctx.widget is EditableText) return true;
      if (ctx.findAncestorWidgetOfExactType<EditableText>() != null) return true;
      if (ctx.findAncestorWidgetOfExactType<TextField>() != null) return true;
      if (ctx.findAncestorWidgetOfExactType<TextFormField>() != null) return true;
    }
    return false;
  }

  String _sc(String actionId) {
    final b = _shortcuts[actionId];
    if (b != null) return b.displayLabel;
    final spec = _PsShortcutStore.allSpecs
        .where((s) => s.id == actionId)
        .firstOrNull;
    return spec?.defaultBinding.displayLabel ?? '';
  }

  /// Photoshop-Exact Color Fill:
  /// - Alt+Backspace  -> Fill with Foreground Color (_activeColor)
  /// - Ctrl+Backspace -> Fill with Background Color (_secondaryColor)
  /// Works on Layer Masks, Active Selections (Marquee/Lasso/Pen), Paint/Empty Layers,
  /// Shapes, Text Layers, Solid Color Adjustments, and Empty Canvas!
  void _fillCanvasOrLayerWithColor({required bool useBackground}) {
    final Color fillColor = useBackground ? _secondaryColor : _activeColor;
    final String roleLabel = useBackground ? 'Background' : 'Foreground';
    final String hexLabel = ColorUtils.toHex(fillColor);
    final String shortcutHint =
        useBackground ? _sc('color_fill_background') : _sc('color_fill_foreground');

    final double w = _docWidth.toDouble();
    final double h = _docHeight.toDouble();

    // 1. Resolve active selection area (Marquee / Lasso / Closed Pen Path) OR full canvas!
    List<Offset> fillPts = [
      const Offset(0, 0),
      Offset(w, 0),
      Offset(w, h),
      Offset(0, h),
    ];
    bool isOval = false;
    bool hasSelection = false;

    Path? compoundFillPath;
    if (_selectionPath != null) {
      hasSelection = true;
      compoundFillPath = _selectionInverted
          ? Path.combine(
              PathOperation.difference,
              Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
              _selectionPath!,
            )
          : Path.from(_selectionPath!);
      final b = compoundFillPath.getBounds();
      fillPts = [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft];
    } else if (_selectionRect != null &&
        _selectionRect!.width.abs() > 2.0 &&
        _selectionRect!.height.abs() > 2.0) {
      final r = _selectionRect!;
      hasSelection = true;
      if (_marqueeIsEllipse) {
        fillPts = [r.topLeft, r.bottomRight];
        isOval = true;
      } else {
        fillPts = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
      }
    } else if (_lassoPoints.length >= 3) {
      hasSelection = true;
      fillPts = List<Offset>.from(_lassoPoints);
    } else if (_penNodes.length >= 3) {
      hasSelection = true;
      fillPts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    }

    final sel = _selectedLayer;

    // Case A: Editing a Layer Mask -> White reveals, Black hides (exact Photoshop behavior!)
    if (_editingMask && sel != null && sel.hasMask && !sel.locked) {
      final bool shouldReveal =
          useBackground ? !_maskBrushReveal : _maskBrushReveal;
      _pushUndo(shouldReveal
          ? 'Fill Mask White (Reveal)'
          : 'Fill Mask Black (Hide)');
      setState(() {
        if (!hasSelection) {
          sel.maskInverted = !shouldReveal;
          sel.maskStrokes.clear();
        } else {
          sel.maskStrokes.add(PsStroke(
            points: fillPts,
            color: shouldReveal ? Colors.white : Colors.black,
            opacity: 1.0,
            isReveal: shouldReveal,
            isFilledShape: true,
            isEllipse: isOval,
            customPath: compoundFillPath,
            feather: _brushFeather,
          ));
        }
        sel.invalidateMaskCache();
        _statusText =
            'Filled Mask of "${sel.name}" with ${shouldReveal ? "WHITE (Reveal)" : "BLACK (Hide)"} ($shortcutHint)';
      });
      _bakeLayerMaskCache(sel);
      _scheduleCanvasTick();
      return;
    }

    // Case B: Shape Layer selected (no active marquee/lasso/pen selection)
    if (sel != null && !sel.locked && sel.type == 'shape' && !hasSelection) {
      _pushUndo('Fill Shape ($roleLabel)');
      setState(() {
        sel.fillColor = fillColor;
        sel.hasFill = true;
        _statusText =
            'Filled "${sel.name}" with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case C: Text Layer selected (no active marquee/lasso/pen selection)
    if (sel != null && !sel.locked && sel.type == 'text' && !hasSelection) {
      _pushUndo('Fill Text ($roleLabel)');
      setState(() {
        sel.textColor = fillColor;
        sel.textHasGradient = false;
        _statusText =
            'Filled Text "${sel.name}" with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case D: Solid Color Adjustment Layer selected
    if (sel != null &&
        !sel.locked &&
        sel.type == 'adjustment' &&
        sel.adjKind == 'solid_color' &&
        !hasSelection) {
      _pushUndo('Fill Solid Color ($roleLabel)');
      setState(() {
        sel.adjColor = fillColor;
        _statusText =
            'Updated Solid Color Layer to $roleLabel $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case E: Paint / Empty Layer selected -> fill directly inside that layer!
    if (sel != null && !sel.locked && sel.type == 'paint') {
      _pushUndo('Fill Layer ($roleLabel)');
      setState(() {
        if (!hasSelection) {
          sel.paintStrokes.clear();
          sel.invalidatePaintCache();
        }
        sel.paintStrokes.add(PsStroke(
          points: fillPts,
          color: fillColor,
          opacity: 1.0,
          isFilledShape: true,
          isEllipse: isOval,
          customPath: compoundFillPath,
        ));
        _recomputePaintLayerTightBounds(sel);
        _statusText =
            'Filled "${sel.name}"${hasSelection ? " selection" : ""} with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case F: Empty Canvas, No Layer Selected, or Image/Group/Locked Layer ->
    // Create a clean non-destructive Fill Layer filled with Foreground / Background color!
    _pushUndo('Fill Canvas ($roleLabel)');
    final nextNum = _layers.where((l) => l.type == 'paint').length + 1;
    final fillLayer = PsLayer(
      id: 'fill_${DateTime.now().microsecondsSinceEpoch}',
      name: hasSelection
          ? 'Selection Fill $nextNum'
          : 'Color Fill $nextNum',
      type: 'paint',
      groupId: sel?.type == 'group' ? sel!.id : sel?.groupId,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: w,
      height: h,
      paintStrokes: [
        PsStroke(
          points: fillPts,
          color: fillColor,
          opacity: 1.0,
          isFilledShape: true,
          isEllipse: isOval,
          customPath: compoundFillPath,
        ),
      ],
    );
    _recomputePaintLayerTightBounds(fillLayer);

    setState(() {
      if (sel != null) {
        final idx = _layers.indexOf(sel);
        if (idx != -1 && sel.type != 'group') {
          _layers.insert((idx + 1).clamp(0, _layers.length), fillLayer);
        } else {
          _layers.add(fillLayer);
        }
      } else {
        _layers.add(fillLayer);
      }
      _setSingleLayerSelection(fillLayer.id);
      _editingMask = false;
      _statusText =
          'Filled ${hasSelection ? "Selection" : "Canvas"} with $roleLabel Color $hexLabel ($shortcutHint)';
    });
    _scheduleCanvasTick();
  }

  /// Photoshop Ctrl+J (Layer Via Copy):
  /// - If a Marquee / Lasso / Pen / Magic Wand selection is active -> extracts ONLY the selected region
  ///   from the active layer onto a brand-new layer directly above it (ready to move, mask, or style)!
  /// - If no selection is active -> duplicates the entire active layer directly above it!
  Future<void> _duplicateSelectedLayer() async {
    final sel = _selectedLayer ?? _targetImageLayer;
    if (sel == null || sel.type == 'group' || _isBusy) return;

    final double w = _docWidth.toDouble();
    final double h = _docHeight.toDouble();
    Path? selClipPath;
    if (_selectionPath != null) {
      selClipPath = _selectionInverted
          ? Path.combine(
              PathOperation.difference,
              Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
              _selectionPath!,
            )
          : Path.from(_selectionPath!);
    } else if (_selectionRect != null &&
        _selectionRect!.width.abs() > 2.0 &&
        _selectionRect!.height.abs() > 2.0) {
      final p0 = Path();
      if (_marqueeIsEllipse) {
        p0.addOval(_selectionRect!);
      } else {
        p0.addRect(_selectionRect!);
      }
      selClipPath = _selectionInverted
          ? Path.combine(
              PathOperation.difference,
              Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
              p0,
            )
          : p0;
    } else if (_lassoPoints.length >= 3) {
      final p0 = Path()..addPolygon(List<Offset>.from(_lassoPoints), true);
      selClipPath = _selectionInverted
          ? Path.combine(
              PathOperation.difference,
              Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
              p0,
            )
          : p0;
    } else if (_penNodes.length >= 3) {
      final pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
      if (pts.length >= 3) {
        final p0 = Path()..addPolygon(pts, true);
        selClipPath = _selectionInverted
            ? Path.combine(
                PathOperation.difference,
                Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
                p0,
              )
            : p0;
      }
    }

    final bool hasWandSel = _wandResult != null && selClipPath == null;
    if (selClipPath != null || hasWandSel) {
      try {
        final docRect = Rect.fromLTWH(0, 0, w, h);
        Rect rawBounds = hasWandSel
            ? _wandResult!.docBounds
            : selClipPath!.getBounds();
        final clampedBounds = rawBounds.intersect(docRect);
        if (clampedBounds.width < 2.0 || clampedBounds.height < 2.0) {
          _setStatus('Selection is outside the canvas bounds.');
          return;
        }

        final int cLeft = clampedBounds.left.floor().clamp(0, _docWidth - 1);
        final int cTop = clampedBounds.top.floor().clamp(0, _docHeight - 1);
        final int maxRemW = math.max(1, _docWidth - cLeft);
        final int maxRemH = math.max(1, _docHeight - cTop);
        final int cW = clampedBounds.width
            .ceil()
            .clamp(math.min<int>(2, maxRemW), maxRemW)
            .toInt();
        final int cH = clampedBounds.height
            .ceil()
            .clamp(math.min<int>(2, maxRemH), maxRemH)
            .toInt();

        final layerPng = await _renderDocumentToPngBytes(
          overrideLayers: [sel],
          overrideBgMode: 'transparent',
          includeGlobalColorGrade: false,
        );
        final codec = await ui.instantiateImageCodec(layerPng);
        final frame = await codec.getNextFrame();
        final fullLayerImg = frame.image;
        codec.dispose();

        final rec = ui.PictureRecorder();
        final cropCanvas = Canvas(
          rec,
          Rect.fromLTWH(0, 0, cW.toDouble(), cH.toDouble()),
        );
        cropCanvas.save();
        cropCanvas.translate(-cLeft.toDouble(), -cTop.toDouble());
        if (selClipPath != null) {
          cropCanvas.clipPath(selClipPath);
          cropCanvas.drawImage(fullLayerImg, Offset.zero, Paint());
        } else if (hasWandSel) {
          cropCanvas.saveLayer(docRect, Paint());
          cropCanvas.drawImage(fullLayerImg, Offset.zero, Paint());
          cropCanvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
          cropCanvas.drawImageRect(
            _wandResult!.maskImage,
            Rect.fromLTWH(
              0,
              0,
              _wandResult!.maskImage.width.toDouble(),
              _wandResult!.maskImage.height.toDouble(),
            ),
            docRect,
            Paint()..filterQuality = FilterQuality.medium,
          );
          cropCanvas.restore();
          cropCanvas.restore();
        }
        cropCanvas.restore();

        final pic = rec.endRecording();
        final croppedImg = await pic.toImage(cW, cH);
        pic.dispose();
        fullLayerImg.dispose();

        final bd = await croppedImg.toByteData(format: ui.ImageByteFormat.png);
        if (bd == null || !mounted) {
          croppedImg.dispose();
          return;
        }
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_layer_via_copy_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        if (!mounted) {
          croppedImg.dispose();
          return;
        }

        _pushUndo('Layer via Copy (Selection)');
        final newLayer = PsLayer(
          id: 'lvc_${DateTime.now().microsecondsSinceEpoch}',
          name: '${sel.name} (Selection)',
          type: 'image',
          groupId: sel.groupId,
          x: cLeft + cW * 0.5,
          y: cTop + cH * 0.5,
          width: cW.toDouble(),
          height: cH.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: croppedImg,
        );

        final selIdx = _layers.indexOf(sel);
        setState(() {
          if (selIdx != -1) {
            _layers.insert((selIdx + 1).clamp(0, _layers.length), newLayer);
          } else {
            _layers.add(newLayer);
          }
          _sanitizeClippingMasks();
          _setSingleLayerSelection(newLayer.id);
          _editingMask = false;
          _clearAllSelectionStates();
          _statusText =
              'Layer via Copy (Ctrl+J): Duplicated selected region (${cW}×${cH}px) onto new layer above!';
        });
        _scheduleCanvasTick();
        return;
      } catch (e) {
        _setStatus('Layer via Copy Error: $e');
        return;
      }
    }

    _pushUndo('Duplicate Layer');
    final copyLayer = sel.copy(
      newId: 'dup_${DateTime.now().microsecondsSinceEpoch}',
      newName: '${sel.name} Copy',
      dx: 0.0,
      dy: 0.0,
    );
    final selIdx = _layers.indexOf(sel);
    setState(() {
      if (selIdx != -1) {
        _layers.insert((selIdx + 1).clamp(0, _layers.length), copyLayer);
      } else {
        _layers.add(copyLayer);
      }
      _sanitizeClippingMasks();
      _setSingleLayerSelection(copyLayer.id);
      _statusText = 'Duplicated "${sel.name}" onto new layer above (Ctrl+J)';
    });
    _scheduleCanvasTick();
  }

  bool _executeShortcutAction(String id) {
    switch (id) {
      case 'tool_move':
        _selectTool(PsTool.move);
        return true;
      case 'tool_marquee':
        _selectTool(PsTool.marquee);
        return true;
      case 'marquee_toggle_shape':
        _selectTool(PsTool.marquee);
        setState(() {
          _marqueeIsEllipse = !_marqueeIsEllipse;
          _statusText = _marqueeIsEllipse
              ? 'Elliptical (Circle) Marquee Tool (${_sc('marquee_toggle_shape')})'
              : 'Rectangular Marquee Tool (${_sc('marquee_toggle_shape')})';
        });
        return true;
      case 'pen_make_selection':
        if (_penNodes.length >= 3) {
          _convertPenPathToSelection(inverse: false);
          return true;
        }
        return false;
      case 'select_deselect':
        _deselectAllSelections();
        return true;
      case 'select_inverse':
        if (_hasActiveSelection || _penNodes.length >= 3) {
          _invertActiveSelection();
          return true;
        }
        return false;
      case 'tool_brush':
        _selectTool(PsTool.brush);
        return true;
      case 'tool_eraser':
        _selectTool(PsTool.eraser);
        return true;
      case 'tool_pen':
        _selectTool(PsTool.pen);
        _setStatus(
            'Pen Tool (${_sc('tool_pen')}) — click for corners, drag for Bezier handles, click start to close!');
        return true;
      case 'tool_curvature':
        _selectTool(PsTool.curvature);
        _setStatus(
            'Curvature Pen Tool (${_sc('tool_curvature')}) — click points for smooth curves, drag edges to bend!');
        return true;
      case 'tool_path_select':
        _selectTool(PsTool.pathSelect);
        _setStatus(
            'Path Selection Tool (${_sc('tool_path_select')}) — Drag any Pen path or Vector Shape to move as a whole!');
        return true;
      case 'tool_direct_select':
        _selectTool(PsTool.directSelect);
        _setStatus(
            'Direct Selection Tool (${_sc('tool_direct_select')}) — Click any Shape/Path & drag individual anchor points!');
        return true;
      case 'tool_shape':
        _selectTool(PsTool.shape);
        return true;
      case 'tool_gradient':
        _selectTool(PsTool.gradient);
        return true;
      case 'tool_text':
        _selectTool(PsTool.text);
        _setStatus(
            'Horizontal Type Tool (${_sc('tool_text')}) — click or drag text on canvas to type & edit directly!');
        return true;
      case 'tool_vertical_text':
        _selectTool(PsTool.verticalText);
        _setStatus(
            'Vertical Type Tool (${_sc('tool_vertical_text')}) — click on canvas to type vertical text!');
        return true;
      case 'tool_crop':
        _selectTool(PsTool.crop);
        return true;
      case 'tool_hand':
        _selectTool(PsTool.hand);
        return true;
      case 'tool_zoom':
        _selectTool(PsTool.zoom);
        return true;
      case 'tool_magic_wand':
        _selectTool(PsTool.magicWand);
        _setStatus('Magic Wand (${_sc('tool_magic_wand')}) — Click any color region on canvas to select!');
        return true;
      case 'tool_clone_stamp':
        _selectTool(PsTool.cloneStamp);
        _setStatus('Clone Stamp (${_sc('tool_clone_stamp')}) — Hold Alt+Click to pick source, then paint to clone!');
        return true;
      case 'tool_spot_healing':
        _selectTool(_lastHealingSubTool);
        _setStatus('${_healingToolTitle(_lastHealingSubTool)} (${_sc('tool_spot_healing')}) — Press Shift+J to switch between Spot Healing, Healing Brush, Remove, Patch & Content-Aware Move!');
        return true;
      case 'tool_remove':
        _selectTool(PsTool.removeTool);
        _setStatus('Remove Tool (${_sc('tool_remove')}) — Paint or draw a circle around any object/watermark to remove!');
        return true;
      case 'tool_healing_cycle':
        const order = [
          PsTool.spotHealing,
          PsTool.healingBrush,
          PsTool.removeTool,
          PsTool.patchTool,
          PsTool.contentAwareMove,
        ];
        final curI = order.indexOf(_activeTool);
        final nextT = order[(curI + 1) % order.length];
        _selectTool(nextT);
        _setStatus('Switched to ${_healingToolTitle(nextT)} (Shift+J)');
        return true;
      case 'edit_content_aware_fill':
        _handleContentAwareFill();
        return true;
      case 'tool_lasso':
        _selectTool(PsTool.lasso);
        _setStatus('Lasso Tool (${_sc('tool_lasso')}) — Drag freehand around subject to select!');
        return true;
      case 'tool_paint_bucket':
        _selectTool(PsTool.paintBucket);
        _setStatus('Paint Bucket (${_sc('tool_paint_bucket')}) — Click any region on canvas to flood fill!');
        return true;
      case 'tool_blur_brush':
        _selectTool(PsTool.blurBrush);
        _setStatus('Blur / Sharpen Brush (${_sc('tool_blur_brush')}) — Paint on image to locally blur or sharpen!');
        return true;
      case 'tool_dodge':
        _selectTool(PsTool.dodge);
        _setStatus('Dodge Tool (${_sc('tool_dodge')}) — Paint on image to brighten highlights!');
        return true;
      case 'tool_burn':
        _selectTool(PsTool.burn);
        _setStatus('Burn Tool (${_sc('tool_burn')}) — Paint on image to deepen shadows!');
        return true;
      case 'tool_sponge':
        _selectTool(PsTool.sponge);
        _setStatus('Sponge Tool (${_sc('tool_sponge')}) — Paint to boost color or desaturate to B&W!');
        return true;
      case 'tool_smudge':
        _selectTool(PsTool.smudge);
        _setStatus('Smudge Tool (${_sc('tool_smudge')}) — Drag across colors to softly blend & smooth!');
        return true;
      case 'tool_liquify':
        _selectTool(PsTool.liquify);
        _setStatus('Liquify / Warp Brush (${_sc('tool_liquify')}) — Drag to Push, Pinch, Bloat or Twirl pixels!');
        return true;
      case 'tool_frame':
        _selectTool(PsTool.frame);
        _setStatus('Frame Tool (${_sc('tool_frame')}) — Drag on canvas to create a Clipping Photo Frame!');
        return true;
      case 'tool_measure':
        _selectTool(PsTool.measure);
        _setStatus('Measure / Ruler Tool (${_sc('tool_measure')}) — Drag between 2 points to measure distance & angle!');
        return true;
      case 'tool_eyedropper':
        _selectTool(PsTool.eyedropper);
        return true;

      case 'edit_undo':
        _undo();
        return true;
      case 'edit_redo':
        _redo();
        return true;
      case 'edit_delete':
        if ((_activeTool == PsTool.pen ||
                _activeTool == PsTool.curvature ||
                _activeTool == PsTool.directSelect) &&
            _penNodes.isNotEmpty) {
          _pushUndo('Delete Anchor Point(s)');
          setState(() {
            final toRemove = <int>{..._penSelectedNodeIndices};
            if (toRemove.isEmpty &&
                _penSelectedNodeIdx != null &&
                _penSelectedNodeIdx! < _penNodes.length) {
              toRemove.add(_penSelectedNodeIdx!);
            }
            if (toRemove.isNotEmpty) {
              final sortedDesc = toRemove.toList()..sort((a, b) => b.compareTo(a));
              for (final idx in sortedDesc) {
                if (idx >= 0 && idx < _penNodes.length) {
                  _penNodes.removeAt(idx);
                }
              }
              _penSelectedNodeIndices.clear();
              _penSelectedNodeIdx =
                  _penNodes.isNotEmpty ? _penNodes.length - 1 : null;
            } else {
              _penNodes.removeLast();
              _penSelectedNodeIdx =
                  _penNodes.isNotEmpty ? _penNodes.length - 1 : null;
            }
            if (_penNodes.length < 3) _penPathClosed = false;
            _syncPenNodesToEditingShapeLayer();
          });
          _scheduleCanvasTick();
          return true;
        }
        if (_editingMask && _selectedLayer != null && _selectedLayer!.hasMask) {
          _deleteLayerMaskOnly(_selectedLayer);
          return true;
        }
        if (_selectedLayerIds.isNotEmpty || _selectedLayerId != null) {
          _deleteSelectedLayers();
          return true;
        }
        return false;
      case 'edit_clear_cancel':
        if (_isBusy) {
          _cancelActiveAiTask();
          return true;
        }
        if (_removeToolStrokes.isNotEmpty) {
          setState(() {
            _removeToolStrokes.clear();
            _statusText = 'Cleared Remove Tool selection.';
          });
          _scheduleCanvasTick();
          return true;
        }
        if (_showMarqueeFlyout || _showHealingFlyout || _showPenFlyout || _showPathSelFlyout || _showTextFlyout || _showShapeFlyout) {
          setState(() {
            _showMarqueeFlyout = false;
            _showHealingFlyout = false;
            _showPenFlyout = false;
            _showPathSelFlyout = false;
            _showTextFlyout = false;
            _showShapeFlyout = false;
          });
          return true;
        }
        if (_lassoPoints.isNotEmpty || _measureStartDoc != null) {
          setState(() {
            _lassoPoints.clear();
            _lassoClosed = false;
            _measureStartDoc = null;
            _measureEndDoc = null;
          });
          _scheduleCanvasTick();
          return true;
        }
        if (_penNodes.isNotEmpty) {
          _clearPenPath();
          _setStatus('Cleared Pen Path.');
          return true;
        }
        if (_wandResult != null || _selectionPath != null || _selectionRect != null) {
          _deselectAllSelections();
          return true;
        }
        if (_transformSessionActive) {
          _cancelTransformSession();
          return true;
        }
        if (_perspectiveEditMode) {
          setState(() => _perspectiveEditMode = false);
          return true;
        }
        return false;
      case 'edit_open_image':
        _pickAndImportImage();
        return true;
      case 'edit_export':
        _openProExportDialogAndSave();
        return true;
      case 'proj_save':
        _saveEditableProject();
        return true;

      case 'layer_select_all':
        _selectAllLayers();
        return true;
      case 'layer_select_up':
        _selectAdjacentLayer(moveUp: true);
        return true;
      case 'layer_select_down':
        _selectAdjacentLayer(moveUp: false);
        return true;
      case 'layer_group':
        _addLayerGroup(wrapSelected: true);
        return true;
      case 'layer_new_empty':
        _addNewEmptyLayer();
        return true;
      case 'layer_duplicate':
        _duplicateSelectedLayer();
        return true;
      case 'layer_toggle_mask':
        _addOrToggleLayerMask();
        return true;
      case 'layer_clipping_mask':
        _toggleClippingMask();
        return true;
      case 'layer_merge_selected':
        _mergeOrStampLayers(stampAllVisible: false);
        return true;
      case 'layer_stamp_visible':
        _mergeOrStampLayers(stampAllVisible: true);
        return true;
      case 'layer_smart_object':
        _convertSelectedToSmartObject();
        return true;
      case 'layer_perspective':
        _togglePerspectiveMode();
        return true;

      case 'brush_decrease':
        _setBrushSize((_brushSize * 0.82).clamp(2.0, 3000.0));
        return true;
      case 'brush_increase':
        _setBrushSize((_brushSize * 1.25).clamp(2.0, 3000.0));
        return true;
      case 'color_default_bw':
        setState(() {
          _activeColor = const Color(0xFF000000);
          _secondaryColor = const Color(0xFFFFFFFF);
          _statusText =
              'Reset Foreground/Background to Default Black & White (${_sc('color_default_bw')})';
        });
        return true;
      case 'color_swap':
        setState(() {
          if (_editingMask) {
            _maskBrushReveal = !_maskBrushReveal;
            _statusText = _maskBrushReveal
                ? 'Mask Brush: WHITE (Reveal)'
                : 'Mask Brush: BLACK (Hide / Erase)';
          } else {
            final tmp = _activeColor;
            _activeColor = _secondaryColor;
            _secondaryColor = tmp;
            _statusText =
                'Swapped Foreground & Background Colors (${_sc('color_swap')})';
          }
        });
        return true;
      case 'color_fill_foreground':
        _fillCanvasOrLayerWithColor(useBackground: false);
        return true;
      case 'color_fill_background':
        _fillCanvasOrLayerWithColor(useBackground: true);
        return true;
      case 'mask_red_overlay':
        setState(() {
          _showMaskOverlay = !_showMaskOverlay;
          _statusText = _showMaskOverlay
              ? 'Red Mask Overlay ON (Press ${_sc('mask_red_overlay')} to hide)'
              : 'Red Mask Overlay OFF';
        });
        _scheduleCanvasTick();
        return true;

      case 'view_rulers':
        setState(() {
          _showRulers = !_showRulers;
          _statusText = _showRulers
              ? 'Rulers Shown (${_sc('view_rulers')})'
              : 'Rulers Hidden (${_sc('view_rulers')})';
        });
        return true;
      case 'view_guides':
        setState(() {
          _showGuides = !_showGuides;
          _statusText = _showGuides
              ? 'Guides Shown (${_sc('view_guides')})'
              : 'Guides Hidden (${_sc('view_guides')})';
        });
        return true;
      case 'view_fit_screen':
        _fitCanvasToViewport();
        _setStatus('Fit Canvas to Screen (${(_zoom * 100).round()}% • ${_sc('view_fit_screen')})');
        return true;
      case 'view_zoom_in':
        _zoomByFactorAtPoint(
          1.22,
          _hoverCanvasPos ?? Offset(_viewportSize.width / 2, _viewportSize.height / 2),
        );
        return true;
      case 'view_zoom_out':
        _zoomByFactorAtPoint(
          1.0 / 1.22,
          _hoverCanvasPos ?? Offset(_viewportSize.width / 2, _viewportSize.height / 2),
        );
        return true;
    }
    return false;
  }

  /// Keyboard Shortcuts inside Image Studio — 100% Customizable & Isolated from Text Typing!
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // Track live Shift modifier so Zoom cursor toggles cleanly between (+) and (-) without Alt conflict
    final nowShift = HardwareKeyboard.instance.isShiftPressed;
    if (nowShift != _shiftHeld) {
      setState(() => _shiftHeld = nowShift);
    }

    final bool isKeyDown = event is KeyDownEvent;
    final bool isKeyRepeat = event is KeyRepeatEvent;
    if (!isKeyDown && !isKeyRepeat) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // 1. STRICT TYPING ISOLATION: When typing inside ANY TextField, NEVER switch tools or steal Arrow keys!
    if (_isTypingInTextField()) {
      if (isKeyDown && key == LogicalKeyboardKey.escape) {
        if (_renamingLayerId != null) {
          _commitLayerRename(cancel: true);
        } else if (_inlineEditingTextLayerId != null) {
          _commitInlineCanvasTextEditor();
        } else {
          _studioFocusNode.requestFocus();
          _setStatus('Finished typing — tool shortcuts active again.');
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (PsShortcutBinding.isModifierKey(key)) return KeyEventResult.ignored;

    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    // 1B. GLOBAL LAYER NAVIGATION ANYTIME (Alt+↑ / Alt+↓ or Shift+Alt+↑/↓ — works even while editing on Canvas!)
    if (isAlt && !isCtrl) {
      if (key == LogicalKeyboardKey.arrowUp) {
        if (_selectAdjacentLayer(moveUp: true, extendSelection: isShift)) {
          return KeyEventResult.handled;
        }
      } else if (key == LogicalKeyboardKey.arrowDown) {
        if (_selectAdjacentLayer(moveUp: false, extendSelection: isShift)) {
          return KeyEventResult.handled;
        }
      }
    }

    // 1C. PHOTOSHOP ARROW KEYS: ALWAYS Move/Nudge the Selected Layer(s) on Canvas (1px, Shift+Arrow = 10px)!
    //     (Even after selecting a layer in the Layers Panel — never jumps to another layer! Use Alt+↑/↓ to switch layers.)
    if (!isCtrl && !isAlt) {
      final double step = isShift ? 10.0 : 1.0;
      if (key == LogicalKeyboardKey.arrowLeft) {
        if (_nudgeSelectedLayersByArrow(-step, 0)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowRight) {
        if (_nudgeSelectedLayersByArrow(step, 0)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowUp) {
        if (_nudgeSelectedLayersByArrow(0, -step)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowDown) {
        if (_nudgeSelectedLayersByArrow(0, step)) return KeyEventResult.handled;
      }
    }

    // Allow holding Ctrl++ / Ctrl+- (and [ / ] brush size) to repeat smoothly!
    if (!isKeyDown) {
      for (final repeatId in const ['view_zoom_in', 'view_zoom_out', 'brush_increase', 'brush_decrease']) {
        final spec = _PsShortcutStore.allSpecs.where((s) => s.id == repeatId).firstOrNull;
        if (spec != null) {
          final b = _shortcuts[spec.id] ?? spec.defaultBinding;
          if (b.matches(key, isCtrl: isCtrl, isShift: isShift, isAlt: isAlt)) {
            if (_executeShortcutAction(spec.id)) return KeyEventResult.handled;
          }
        }
      }
      return KeyEventResult.ignored;
    }

    // 2. Match against User-Customizable Shortcuts Map (exact modifier combo first!)
    for (final spec in _PsShortcutStore.allSpecs) {
      final binding = _shortcuts[spec.id] ?? spec.defaultBinding;
      if (binding.matches(
        key,
        isCtrl: isCtrl,
        isShift: isShift,
        isAlt: isAlt,
      )) {
        if (_executeShortcutAction(spec.id)) {
          return KeyEventResult.handled;
        }
      }
    }

    // 2B. Enter key commits pending Remove Tool pink strokes OR commits active Transform & hides handles (exact Photoshop UX!)
    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) &&
        !isCtrl &&
        !isAlt &&
        !isShift) {
      if (_removeToolStrokes.isNotEmpty) {
        _applyPendingRemoveToolStrokes();
        return KeyEventResult.handled;
      }
      if (_transformSessionActive) {
        _commitTransformSession(hideHandles: true);
        return KeyEventResult.handled;
      }
      if (_selectedLayer != null && _areTransformHandlesVisible) {
        _commitTransformSession(hideHandles: true);
        return KeyEventResult.handled;
      }
    }

    // 3. Secondary friendly Delete key fallbacks (Delete = Remove, Alt+Delete = Fill FG, Ctrl+Delete = Fill BG)
    if (key == LogicalKeyboardKey.delete) {
      if (!isCtrl && !isShift && !isAlt) {
        if (_executeShortcutAction('edit_delete')) {
          return KeyEventResult.handled;
        }
      } else if (isAlt && !isCtrl && !isShift) {
        if (_executeShortcutAction('color_fill_foreground')) {
          return KeyEventResult.handled;
        }
      } else if (isCtrl && !isAlt && !isShift) {
        if (_executeShortcutAction('color_fill_background')) {
          return KeyEventResult.handled;
        }
      }
    }

    // 4. F1..F12 Recorded Photoshop Action Hotkeys!
    if (!isCtrl && !isShift && !isAlt) {
      final fKeyMap = <LogicalKeyboardKey, String>{
        LogicalKeyboardKey.f1: 'F1',
        LogicalKeyboardKey.f2: 'F2',
        LogicalKeyboardKey.f3: 'F3',
        LogicalKeyboardKey.f4: 'F4',
        LogicalKeyboardKey.f5: 'F5',
        LogicalKeyboardKey.f6: 'F6',
        LogicalKeyboardKey.f7: 'F7',
        LogicalKeyboardKey.f8: 'F8',
        LogicalKeyboardKey.f9: 'F9',
        LogicalKeyboardKey.f10: 'F10',
        LogicalKeyboardKey.f11: 'F11',
        LogicalKeyboardKey.f12: 'F12',
      };
      if (fKeyMap.containsKey(key)) {
        final hk = fKeyMap[key]!;
        final match = _recordedActions.where((a) => a.hotkey == hk).firstOrNull;
        if (match != null) {
          _playRecordedAction(match);
          return KeyEventResult.handled;
        }
      }
    }

    return KeyEventResult.ignored;
  }

  // ===========================================================================
  // AI IMAGE STUDIO HANDLERS (OFFLINE + CLOUD GENERATIVE + SPLIT COMPARE)
  // ===========================================================================
  Future<void> _captureBeforeCompareSnapshot({bool uneditedOriginal = false}) async {
    try {
      final pngBytes = await _renderDocumentToPngBytes(
        includeGlobalColorGrade: !uneditedOriginal,
        forceBeforeOriginal: uneditedOriginal,
      );
      final codec = await ui.instantiateImageCodec(pngBytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (mounted) {
        final oldImg = _beforeCompareImage;
        setState(() {
          _beforeCompareImage = frame.image;
        });
        try { oldImg?.dispose(); } catch (_) {}
      } else {
        frame.image.dispose();
      }
    } catch (_) {}
  }

  /// Renders active Marquee/Lasso Selection, Closed Pen Path, OR Layer Mask into a binary White/Black PNG mask!
  Future<String?> _exportSelectionOrMaskToBinaryPng() async {
    final hasSelPath = _selectionPath != null;
    final hasLasso = _lassoPoints.length >= 3;
    final hasSelRect = _selectionRect != null &&
        _selectionRect!.width.abs() > 4 &&
        _selectionRect!.height.abs() > 4;
    final hasPen = _penNodes.length >= 3;
    final sel = _selectedLayer;
    final hasMaskStrokes =
        sel != null && sel.hasMask && !sel.maskDisabled && sel.maskStrokes.isNotEmpty;

    if (!hasSelPath && !hasLasso && !hasSelRect && !hasPen && !hasMaskStrokes) return null;

    final rec = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, _docWidth.toDouble(), _docHeight.toDouble());
    final c = Canvas(rec, rect);
    c.drawRect(rect, Paint()..color = const Color(0xFF000000));

    final whiteP = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.fill;

    Path applyInvert(Path p0) => _selectionInverted
        ? Path.combine(PathOperation.difference, Path()..addRect(rect), p0)
        : p0;

    if (hasPen) {
      final pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
      if (pts.length >= 3) {
        c.drawPath(applyInvert(Path()..addPolygon(pts, true)), whiteP);
      }
    } else if (hasSelPath) {
      c.drawPath(applyInvert(_selectionPath!), whiteP);
    } else if (hasLasso) {
      c.drawPath(applyInvert(Path()..addPolygon(_lassoPoints, true)), whiteP);
    } else if (hasSelRect) {
      final p0 = Path();
      if (_marqueeIsEllipse) {
        p0.addOval(_selectionRect!);
      } else {
        p0.addRect(_selectionRect!);
      }
      c.drawPath(applyInvert(p0), whiteP);
    } else if (hasMaskStrokes) {
      if (sel.maskInverted) {
        c.drawRect(rect, whiteP);
      }
      for (final st in sel.maskStrokes) {
        final col = st.isReveal ? Colors.black : Colors.white;
        _PsDocumentPainter.drawStrokeStatic(
          c,
          PsStroke(
            points: st.points,
            color: col,
            size: st.size,
            opacity: 1.0,
            hardness: 1.0,
            flow: 1.0,
            feather: math.max(st.feather, sel.maskFeather),
            isFilledShape: st.isFilledShape,
            isEllipse: st.isEllipse,
            customPath: st.customPath,
          ),
          isMaskMode: false,
        );
      }
    }

    final pic = rec.endRecording();
    final img = await pic.toImage(_docWidth, _docHeight);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    pic.dispose();
    if (bd == null) return null;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_ai_mask_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
    return outPath;
  }

  Future<String> _exportCurrentCanvasTempPng() async {
    final pngBytes = await _renderDocumentToPngBytes();
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_ai_canvas_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(pngBytes, flush: true);
    return outPath;
  }

  /// 1. AI Magic Eraser (Object / Blemish / Wire / Watermark Remove)
  Future<void> _handleAiMagicEraser() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null) {
      _setStatus('Open an image first, then select the unwanted object (Marquee M / Pen P / Mask Brush B).');
      return;
    }
    final maskPng = await _exportSelectionOrMaskToBinaryPng();
    if (maskPng == null) {
      _setStatus(
          'Select the object to erase first using Marquee (M), Pen (P), or Mask Brush (B)!');
      return;
    }

    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Magic Eraser: Removing selected object...';
    });

    try {
      // Render ONLY the target image layer without baking live Opacity/BlendMode/FX/SmartFilters twice!
      final cleanTarget = imgLayer.copy()
        ..opacity = 1.0
        ..blendModeId = 'normal'
        ..groupId = null
        ..clearAllFx()
        ..clearSmartFilters();
      final singleLayerBytes = await _renderDocumentToPngBytes(
        overrideLayers: [cleanTarget],
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      final layerTmpPng = p.join(
        Directory.systemTemp.path,
        'ps_ai_layer_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(layerTmpPng).writeAsBytes(singleLayerBytes, flush: true);
      final res = await AiImageService.magicEraseObject(
        layerTmpPng,
        maskPng,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(res.outputPath);
      if (!mounted) {
        newImg?.dispose();
        return;
      }
      if (newImg != null) {
        _pushUndo('AI Magic Eraser');
        setState(() {
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = newImg;
          imgLayer.x = _docWidth / 2.0;
          imgLayer.y = _docHeight / 2.0;
          imgLayer.width = _docWidth.toDouble();
          imgLayer.height = _docHeight.toDouble();
          imgLayer.scale = 1.0;
          imgLayer.rotationDeg = 0.0;
          imgLayer.flipH = false;
          imgLayer.flipV = false;
          imgLayer.anchorX = 0.0;
          imgLayer.anchorY = 0.0;
          imgLayer.perspectiveCorners = null;
          imgLayer.hasMask = false;
          imgLayer.maskInverted = false;
          imgLayer.baseMaskImage = null;
          imgLayer.baseMaskPath = null;
          imgLayer.maskStrokes.clear();
          imgLayer.invalidateMaskCache();
          _clearAllSelectionStates();
          _statusText = 'AI Magic Eraser Done (${res.engineLabel}) (Click "Split" in top bar anytime to compare Before/After)';
        });
        _recordActionStep('ai_magic_erase', 'AI Magic Eraser');
      }
    } catch (e) {
      _setStatus('AI Magic Eraser Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 2. 1-Click Smart Select Subject (Creates Instant Editable Cutout & Mask!)
  Future<void> _handleAiSmartSelect() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to run 1-Click Smart Select.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Smart Select: Extracting subject mask...';
    });
    try {
      final outPath = await AiImageService.smartSelectSubjectCutout(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (!mounted) {
        newImg?.dispose();
        return;
      }
      if (newImg != null) {
        _pushUndo('AI Smart Select');
        final subjectLayer = PsLayer(
          id: 'subj_${DateTime.now().microsecondsSinceEpoch}',
          name: '${imgLayer.name} (Smart Subject)',
          type: 'image',
          x: imgLayer.x,
          y: imgLayer.y,
          width: imgLayer.width,
          height: imgLayer.height,
          scale: imgLayer.scale,
          rotationDeg: imgLayer.rotationDeg,
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: newImg,
          hasMask: true,
        );
        setState(() {
          _layers.add(subjectLayer);
          _setSingleLayerSelection(subjectLayer.id);
          _editingMask = true;
          _activeTool = PsTool.brush;
          _statusText =
              'Smart Subject Layer Created! Move it, add Shadow, or refine Mask with Brush (B)!';
        });
        _recordActionStep('ai_smart_select', 'AI Smart Select Subject');
      }
    } catch (e) {
      _setStatus('Smart Select Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 3. Text Behind Subject + DSLR Depth Bokeh (Creates Background Bokeh -> Text -> Foreground Subject Stack!)
  Future<void> _handleAiTextBehindSubject() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first for Text Behind Subject & DSLR Depth Bokeh.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.12;
      _statusText = 'Building DSLR Depth Bokeh + Subject Layer Split...';
    });
    try {
      final split = await AiImageService.buildDepthBokehAndSubjectSplit(
        imgLayer.imagePath!,
        bokehSigma: _depthBokehSigma,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final bgImg = await _decodeFileToUiImage(split.blurredBgPath);
      final fgImg = await _decodeFileToUiImage(split.foregroundSubjectPath);
      if (!mounted || bgImg == null || fgImg == null) {
        bgImg?.dispose();
        fgImg?.dispose();
        return;
      }
      {
        _pushUndo('Text Behind Subject + Bokeh');
        final existingText =
            _layers.where((l) => l.type == 'text').lastOrNull;
        setState(() {
          imgLayer.imagePath = split.blurredBgPath;
          imgLayer.decodedImage = bgImg;
          imgLayer.name = '${imgLayer.name} (DSLR Bokeh BG)';

          final txtLayer = existingText ??
              PsLayer(
                id: 'txt_behind_${DateTime.now().microsecondsSinceEpoch}',
                name: 'BEHIND TEXT',
                type: 'text',
                x: _docWidth / 2.0,
                y: _docHeight * 0.34,
                width: _docWidth * 0.85,
                height: 220,
                text: 'STUDIO PRO',
                fontSize: (math.min(_docWidth, _docHeight) * 0.18).clamp(72.0, 260.0),
                fontFamily: _defaultFontFamily,
                fontDisplayName: _defaultFontDisplayName,
                fontPath: _defaultFontPath,
                fontWeightVal: 900,
                isBold: true,
                textCase: 'upper',
                textColor: const Color(0xFFFACC15),
                strokeColor: Colors.black,
                strokeWidth: 4.0,
                dropShadowEnabled: true,
                dropShadowBlur: 24,
              );
          if (existingText != null) {
            _layers.remove(existingText);
          }

          final fgLayer = PsLayer(
            id: 'fg_subj_${DateTime.now().microsecondsSinceEpoch}',
            name: 'Foreground Subject (Front)',
            type: 'image',
            x: imgLayer.x,
            y: imgLayer.y,
            width: imgLayer.width,
            height: imgLayer.height,
            scale: imgLayer.scale,
            rotationDeg: imgLayer.rotationDeg,
            imagePath: split.foregroundSubjectPath,
            originalImagePath: split.foregroundSubjectPath,
            decodedImage: fgImg,
            hasMask: true,
          );

          _layers.add(txtLayer);
          _layers.add(fgLayer);
          _setSingleLayerSelection(txtLayer.id);
          _textEditCtrl.text = txtLayer.text;
          _activeTool = PsTool.move;
          _statusText =
              'Text Behind Subject + DSLR Bokeh Ready! Drag or edit the text — it stays behind the subject!';
        });
        _recordActionStep('ai_depth_bokeh', 'Text Behind Subject + Depth Bokeh');
      }
    } catch (e) {
      _setStatus('Depth Bokeh Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 4. AI 2x / 4x Upscaler & Detail Sharpen
  Future<void> _handleAiUpscale(int scale) async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to run AI ${scale}x Upscale.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Upscaling ${scale}x (${imgLayer.name})...';
    });
    try {
      final res = await AiImageService.upscaleImage(
        imgLayer.imagePath!,
        scale: scale,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final upImg = await _decodeFileToUiImage(res.outputPath);
      if (!mounted) {
        upImg?.dispose();
        return;
      }
      if (upImg != null) {
        _pushUndo('AI Upscale ${scale}x');
        setState(() {
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = upImg;
          _statusText =
              '${res.usedNeuralModel ? "Real-ESRGAN" : "Pro Lanczos"} ${scale}x Upscale Done (${upImg.width}×${upImg.height})!';
        });
        _recordActionStep('ai_upscale', 'AI ${scale}x Upscale', {'scale': scale});
      }
    } catch (e) {
      _setStatus('Upscale Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 5. AI Low-Light & Studio Auto Relight
  Future<void> _handleAiLowLightRelight() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first for AI Low-Light Studio Relight.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = 'AI Low-Light Studio Relight running...';
    });
    try {
      final outPath = await AiImageService.aiLowLightRelight(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (!mounted) {
        newImg?.dispose();
        return;
      }
      if (newImg != null) {
        _pushUndo('AI Studio Relight');
        setState(() {
          imgLayer.imagePath = outPath;
          imgLayer.decodedImage = newImg;
          _statusText = 'AI Studio Relight Applied! Click "Split" in top bar anytime to compare Before/After.';
        });
        _recordActionStep('ai_relight', 'AI Low-Light Studio Relight');
      }
    } catch (e) {
      _setStatus('AI Relight Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 6. Cloud AI Generative Fill (Firefly Style)
  Future<void> _handleAiGenerativeFill({String? promptOverride}) async {
    if (_isBusy) return;
    final maskPng = await _exportSelectionOrMaskToBinaryPng();
    if (maskPng == null) {
      _setStatus(
          'Draw a Marquee Selection (M), Pen Path (P), or Mask Brush (B) over the area to Generative Fill!');
      return;
    }
    String prompt = (promptOverride ?? _genFillPromptCtrl.text).trim();
    if (prompt.isEmpty) {
      final ctrl = TextEditingController();
      final entered = await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Text('AI Generative Fill Prompt',
              style: TextStyle(fontSize: 13.5)),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'e.g. "add luxury dark marble table with warm rim light"',
              isDense: true,
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              child: const Text('Generate',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (!mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
      if (entered == null || entered.trim().isEmpty) return;
      prompt = entered.trim();
      _genFillPromptCtrl.text = prompt;
    }

    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.22;
      _statusText = 'AI Generative Fill: "$prompt"...';
    });
    try {
      final canvasPng = await _exportCurrentCanvasTempPng();
      final outPath = await AiImageService.generativeFill(
        canvasPng,
        maskPng,
        prompt: prompt,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (!mounted) {
        newImg?.dispose();
        return;
      }
      if (newImg != null) {
        _pushUndo('AI Generative Fill');
        final genLayer = PsLayer(
          id: 'genfill_${DateTime.now().microsecondsSinceEpoch}',
          name: 'Gen Fill: ${prompt.length > 16 ? "${prompt.substring(0, 15)}…" : prompt}',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: _docWidth.toDouble(),
          height: _docHeight.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: newImg,
        );
        setState(() {
          _layers.add(genLayer);
          _setSingleLayerSelection(genLayer.id);
          _clearAllSelectionStates();
          _statusText = 'AI Generative Fill Complete (Added on new non-destructive layer)!';
        });
      }
    } catch (e) {
      _setStatus('Generative Fill: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 7. AI Generative Expand / Outpainting (1:1 -> 16:9 / 9:16)
  Future<void> _handleAiGenerativeExpand(int tw, int th,
      {String customPrompt = ''}) async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to Generative Expand.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.16;
      _statusText = 'AI Generative Expand to ${tw}×$th...';
    });
    try {
      final res = await AiImageService.generativeExpand(
        imgLayer.imagePath!,
        targetWidth: tw,
        targetHeight: th,
        prompt: customPrompt,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final expImg = await _decodeFileToUiImage(res.outputPath);
      if (!mounted) {
        expImg?.dispose();
        return;
      }
      if (expImg != null) {
        _pushUndo('AI Expand ${tw}×$th');
        setState(() {
          _docWidth = tw;
          _docHeight = th;
          _docPresetId = 'custom';
          _customWCtrl.text = '$tw';
          _customHCtrl.text = '$th';
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = expImg;
          imgLayer.x = tw / 2.0;
          imgLayer.y = th / 2.0;
          imgLayer.width = tw.toDouble();
          imgLayer.height = th.toDouble();
          imgLayer.scale = 1.0;
          imgLayer.invalidateMaskCache();
          _autoFitPending = true;
          _statusText =
              'Expanded to ${tw}×$th (${res.usedCloudAi ? "Cloud AI Outpaint" : "Smart Studio Ambient Fill"})!';
        });
        _recordActionStep('ai_gen_expand', 'AI Expand ${tw}×$th',
            {'w': tw, 'h': th, 'prompt': customPrompt});
      }
    } catch (e) {
      _setStatus('Expand Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 8. AI Studio Background Generator (Places freshly generated studio backdrop behind subject!)
  Future<void> _handleAiStudioBackground({String? customPrompt}) async {
    if (_isBusy) return;
    final prompt = (customPrompt ?? _studioBgPromptCtrl.text).trim();
    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = 'Generating AI Studio Background...';
    });
    try {
      final res = await AiImageService.generateStudioBackground(
        prompt: prompt,
        width: _docWidth,
        height: _docHeight,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final bgImg = await _decodeFileToUiImage(res.outputPath);
      if (!mounted) {
        bgImg?.dispose();
        return;
      }
      if (bgImg != null) {
        _pushUndo('AI Studio Background');
        final bgLayer = PsLayer(
          id: 'stbg_${DateTime.now().microsecondsSinceEpoch}',
          name: 'AI Studio BG',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: _docWidth.toDouble(),
          height: _docHeight.toDouble(),
          imagePath: res.outputPath,
          originalImagePath: res.outputPath,
          decodedImage: bgImg,
        );
        setState(() {
          // Insert at bottom (index 0) behind subject cutouts!
          _layers.insert(0, bgLayer);
          final topSubj = _layers.where((l) => l.id != bgLayer.id && l.type == 'image').lastOrNull;
          if (topSubj != null) {
            topSubj.contactShadowEnabled = true;
          }
          _statusText =
              'AI Studio Background Added (${res.usedCloudAi ? "Cloud AI" : "Studio Lighting Engine"})!';
        });
        _recordActionStep('ai_studio_bg', 'AI Studio Background', {'prompt': prompt});
      }
    } catch (e) {
      _setStatus('Studio BG Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 9. AI Thumbnail & Layout Assistant (Suggests Urdu + EN Viral Titles & Palette)
  Future<void> _handleAiThumbnailAssistant() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'AI Thumbnail Assistant: Creating viral English & Urdu ideas...';
    });
    try {
      final canvasPng = await _exportCurrentCanvasTempPng();
      final sug = await AiImageService.analyzeThumbnailAssistant(
        canvasPng,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (mounted) {
        setState(() {
          _lastThumbSuggestion = sug;
          _rightPanelTab = 2; // Jump to AI Studio tab so clickable titles are visible immediately!
          _statusText = 'AI Thumbnail Titles Ready — Click any Urdu or English title to place on canvas!';
        });
      }
    } catch (e) {
      _setStatus('Thumbnail Assistant Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 10. AI Edit Text Inside Image (OCR Detect -> Erase Old -> Spawn Editable PsLayer Text!)
  Future<void> _handleAiEditTextInsideImage() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image containing text first.');
      return;
    }
    setState(() {
      _isBusy = true;
      _busyProgress = 0.20;
      _statusText = 'AI OCR: Detecting text inside image...';
    });
    try {
      final blocks = await AiImageService.detectTextRegionsForEdit(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (blocks.isEmpty) {
        _setStatus('No readable text detected inside this image.');
        return;
      }

      // Map OCR normalized coords directly through imgLayer's canvas transform so boxes align accurately!
      final effLayerW = (imgLayer.width * imgLayer.scale).abs();
      final effLayerH = (imgLayer.height * imgLayer.scale).abs();
      Offset mapOcrCenter(double xFrac, double yFrac) {
        final lx = (xFrac - 0.5) * effLayerW * (imgLayer.flipH ? -1.0 : 1.0);
        final ly = (yFrac - 0.5) * effLayerH * (imgLayer.flipV ? -1.0 : 1.0);
        return _layerLocalToDoc(imgLayer, Offset(lx, ly));
      }

      // Build binary mask strictly aligned to imgLayer's raw dimensions to erase baked text without flattening other layers!
      final rawW = imgLayer.decodedImage?.width ?? _docWidth;
      final rawH = imgLayer.decodedImage?.height ?? _docHeight;
      final rec = ui.PictureRecorder();
      final rawRect = Rect.fromLTWH(0, 0, rawW.toDouble(), rawH.toDouble());
      final c = Canvas(rec, rawRect);
      c.drawRect(rawRect, Paint()..color = const Color(0xFF000000));
      final wp = Paint()..color = const Color(0xFFFFFFFF);
      for (final b in blocks) {
        final r = Rect.fromCenter(
          center: Offset(b.xFrac * rawW, b.yFrac * rawH),
          width: (b.wFrac * rawW) + 18,
          height: (b.hFrac * rawH) + 14,
        );
        c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)), wp);
      }
      final pic = rec.endRecording();
      final mImg = await pic.toImage(rawW, rawH);
      final bd = await mImg.toByteData(format: ui.ImageByteFormat.png);
      mImg.dispose();
      pic.dispose();
      final maskPath = p.join(
        Directory.systemTemp.path,
        'ps_ocr_mask_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(maskPath).writeAsBytes(bd!.buffer.asUint8List(), flush: true);

      final erased = await AiImageService.magicEraseObject(
        imgLayer.imagePath!,
        maskPath,
        promptHint: 'Cleanly remove baked text while keeping background seamless',
      );
      final cleanedImg = await _decodeFileToUiImage(erased.outputPath);

      if (mounted) {
        _pushUndo('AI Edit Image Text (OCR)');
        setState(() {
          if (cleanedImg != null) {
            imgLayer.imagePath = erased.outputPath;
            imgLayer.decodedImage = cleanedImg;
          }
          PsLayer? lastTxt;
          for (final b in blocks) {
            final docPos = mapOcrCenter(b.xFrac, b.yFrac);
            final boxW = (b.wFrac * effLayerW * 1.15).clamp(120.0, _docWidth.toDouble());
            final boxH = (b.hFrac * effLayerH).clamp(40.0, 360.0);
            final l = PsLayer(
              id: 'ocr_${DateTime.now().microsecondsSinceEpoch}_${b.text.hashCode.abs()}',
              name: b.text.length > 18 ? '${b.text.substring(0, 17)}…' : b.text,
              type: 'text',
              x: docPos.dx,
              y: docPos.dy,
              width: boxW,
              height: boxH,
              rotationDeg: imgLayer.rotationDeg,
              text: b.text,
              fontSize: (boxH * 0.72).clamp(20.0, 180.0),
              fontFamily: _defaultFontFamily,
              fontDisplayName: _defaultFontDisplayName,
              fontPath: _defaultFontPath,
              isRtl: b.isRtl,
              textColor: Color(b.colorValue),
              isBold: true,
              fontWeightVal: 800,
            );
            _layers.add(l);
            lastTxt = l;
          }
          if (lastTxt != null) {
            _setSingleLayerSelection(lastTxt.id);
            _textEditCtrl.text = lastTxt.text;
            _activeTool = PsTool.text;
          }
          _statusText =
              'Converted ${blocks.length} detected text block(s) into Editable Text Layers!';
        });
      }
    } catch (e) {
      _setStatus('AI OCR Edit Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Unified Contextual Bar AI Prompt Runner (Free/Cloud Text-to-Image | Gemini Edit | Offline FX)
  Future<void> _runContextualAiPrompt([String? overridePrompt]) async {
    if (_isBusy) return;
    final raw = (overridePrompt ?? _aiCmdCtrl.text).trim();
    if (raw.isEmpty) {
      _setStatus('Type what you want to generate or edit (English or Urdu).');
      return;
    }
    _studioFocusNode.requestFocus();

    // 1. Offline FX mode -> run instant local sliders/cutout/upscale command bar
    if (_ctxAiMode == 'fx') {
      await _runAiCommandBar(raw);
      return;
    }

    final bool doGenerateNew = _ctxAiMode == 'generate' || _layers.isEmpty;
    final genSettings = AiImageService.freeGenSettings;
    final selectedProvider = genSettings.selectedProvider;

    // 2. Only require Gemini API Key for 'edit' mode OR when 'gemini' provider is explicitly selected!
    final bool needsGeminiKey = !doGenerateNew || selectedProvider == 'gemini';
    if (needsGeminiKey && AiToolsService.geminiApiKey.trim().isEmpty) {
      _setStatus(doGenerateNew
          ? 'Add your Gemini API Key or switch to a Free Provider (Pollinations / AI Horde).'
          : 'Add your Gemini API Key to edit existing canvas images with AI.');
      await _showAiProviderSettingsDialog();
      if (AiToolsService.geminiApiKey.trim().isEmpty &&
          (!doGenerateNew || AiImageService.freeGenSettings.selectedProvider == 'gemini')) {
        return;
      }
    }

    final activeProvider = AiImageService.freeGenSettings.selectedProvider;
    if (doGenerateNew &&
        activeProvider == 'local_sd_cpp' &&
        !AiImageService.isModelInstalled('local_sd_cpp')) {
      _setStatus('SD-Turbo Offline is not downloaded yet — click Download below to install it on your PC.');
      await _showOfflineModelsManagerDialog();
      if (!AiImageService.isModelInstalled('local_sd_cpp')) return;
    }
    final providerTitle = FreeImageGenSettings.labelFor(activeProvider);

    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.14;
      _statusText = doGenerateNew
          ? '$providerTitle: Generating "$raw"...'
          : 'Gemini AI: Editing canvas "$raw"...';
    });

    try {
      String outPath;
      String engineLabel;

      if (doGenerateNew) {
        final res = await AiImageService.generateFreeImage(
          prompt: raw,
          targetWidth: _docWidth,
          targetHeight: _docHeight,
          providerOverride: activeProvider,
          onProgress: (m, pr) {
            if (mounted) {
              setState(() {
                _statusText = m;
                _busyProgress = pr;
              });
            }
          },
        );
        outPath = res.outputPath;
        engineLabel = res.engineLabel;
      } else {
        final baseImgPath = await _exportCurrentCanvasTempPng();
        final maskPngPath = await _exportSelectionOrMaskToBinaryPng();
        outPath = await AiImageService.generateOrEditWithGemini(
          prompt: raw,
          baseImagePath: baseImgPath,
          maskPngPath: maskPngPath,
          targetWidth: _docWidth,
          targetHeight: _docHeight,
          onProgress: (m, pr) {
            if (mounted) {
              setState(() {
                _statusText = m;
                _busyProgress = pr;
              });
            }
          },
        );
        engineLabel = 'Gemini AI';
      }

      final uiImg = await _decodeFileToUiImage(outPath);
      if (!mounted) {
        uiImg?.dispose();
        return;
      }
      if (uiImg != null) {
        _pushUndo(doGenerateNew ? 'AI Generate ($engineLabel)' : 'Gemini AI Edit');
        final fitScale = math.min(
          _docWidth / math.max(1, uiImg.width),
          _docHeight / math.max(1, uiImg.height),
        );
        final minW = math.min(64.0, _docWidth.toDouble());
        final minH = math.min(64.0, _docHeight.toDouble());
        final lw = (uiImg.width * fitScale).clamp(minW, _docWidth.toDouble());
        final lh = (uiImg.height * fitScale).clamp(minH, _docHeight.toDouble());
        final shortName = raw.length > 18 ? '${raw.substring(0, 17)}…' : raw;
        final newLayer = PsLayer(
          id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
          name: doGenerateNew ? 'AI Gen: $shortName' : 'AI Edit: $shortName',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: doGenerateNew ? lw : _docWidth.toDouble(),
          height: doGenerateNew ? lh : _docHeight.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: uiImg,
        );
        setState(() {
          _layers.add(newLayer);
          _setSingleLayerSelection(newLayer.id);
          _clearAllSelectionStates();
          _aiCmdCtrl.clear();
          _statusText = doGenerateNew
              ? '$engineLabel generated image (${uiImg.width}×${uiImg.height}) — added as new layer!'
              : 'Gemini AI Edit Complete (Click "Split" in top bar anytime to compare Before/After)';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      final low = e.toString().toLowerCase();
      if (AiImageService.isCancelRequested || low.contains('cancelled')) {
        _setStatus('AI generation cancelled — switch provider or try again.');
      } else {
        _setStatus('AI Image Error: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Instantly cancels any active AI generation / download / processing task!
  void _cancelActiveAiTask() {
    if (!_isBusy) return;
    AiImageService.cancelActiveTask();
    setState(() {
      _statusText = 'Cancelling AI request...';
    });
  }

  /// 11. AI Prompt Command Bar Runner (Natural-Language Urdu & English Editing!)
  Future<void> _runAiCommandBar([String? overridePrompt]) async {
    if (_isBusy) return;
    final raw = (overridePrompt ?? _aiCmdCtrl.text).trim();
    if (raw.isEmpty) return;
    _studioFocusNode.requestFocus();

    await _captureBeforeCompareSnapshot();
    if (!mounted) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'AI Command: "$raw"...';
    });
    try {
      final plan = await AiImageService.interpretCommandBarPrompt(
        raw,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (!mounted) return;
      _pushUndo('AI Command: ${raw.length > 18 ? "${raw.substring(0, 17)}…" : raw}');

      setState(() {
        if (plan.brightness != null) _brightness = plan.brightness!;
        if (plan.contrast != null) _contrast = plan.contrast!;
        if (plan.saturation != null) _saturation = plan.saturation!;
        if (plan.warmth != null) _warmth = plan.warmth!;
        if (plan.highlights != null) _highlights = plan.highlights!;
        if (plan.shadows != null) _shadows = plan.shadows!;
        if (plan.vignette != null) _vignette = plan.vignette!;
        if (plan.sharpen != null) _sharpen = plan.sharpen!;
        if (plan.canvasBgMode != null) _canvasBgMode = plan.canvasBgMode!;
        if (plan.canvasBgBlur != null) _canvasBgBlur = plan.canvasBgBlur!;
        final sel = _selectedLayer ?? _targetImageLayer;
        if (sel != null) {
          if (plan.enableDropShadow) sel.dropShadowEnabled = true;
          if (plan.enableContactShadow) sel.contactShadowEnabled = true;
        }
        _isBusy = false;
      });

      if (plan.lutId != null) {
        final hit = FFmpegService.builtInLutPack
            .where((e) => e.id == plan.lutId)
            .firstOrNull;
        if (hit != null) await _selectBuiltInLut(hit.id, hit.name);
      }
      if (plan.runRemoveBg) await _handleRemoveBackgroundOnSelected();
      if (plan.runAutoEnhance) await _handleOneTapAutoEnhance();
      if (plan.runRelight) await _handleAiLowLightRelight();
      if (plan.runTextBehindSubject) await _handleAiTextBehindSubject();
      if (plan.upscaleFactor > 0) await _handleAiUpscale(plan.upscaleFactor);
      if (plan.studioBgPrompt != null && plan.studioBgPrompt!.isNotEmpty) {
        await _handleAiStudioBackground(customPrompt: plan.studioBgPrompt);
      }
      if (plan.addTextHeadline != null && plan.addTextHeadline!.isNotEmpty) {
        _addTextLayerAt(
          Offset(_docWidth / 2.0, _docHeight * 0.24),
          initialText: plan.addTextHeadline,
        );
      }
      if (mounted) {
        setState(() {
          _statusText = 'AI Command Applied: ${plan.summary}';
        });
      }
    } catch (e) {
      _setStatus('AI Command Error: $e');
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Downloads an On-Demand Offline AI Image Model from AI Studio Tab
  Future<void> _downloadOfflineAiModel(String modelId) async {
    if (_downloadingModelId != null) return;
    setState(() {
      _downloadingModelId = modelId;
      _modelDownloadProgress = 0.05;
    });
    try {
      await AiImageService.downloadModel(
        modelId,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusText = msg;
              _modelDownloadProgress = prog;
            });
          }
        },
      );
    } catch (e) {
      _setStatus('Model Download: $e');
    } finally {
      if (mounted) {
        setState(() {
          _downloadingModelId = null;
          _modelDownloadProgress = 0.0;
        });
      }
    }
  }

  /// Popup Manager to Download / Remove ANY Local Offline AI Model directly from Contextual Bar!
  Future<void> _showOfflineModelsManagerDialog() async {
    String? dlgError;
    String dlgLiveStatus = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.download_for_offline_rounded,
                  size: 18, color: Color(0xFF34D399)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Download Local Offline AI Models',
                  style: TextStyle(fontSize: 13.5, color: _proText),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 450,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Download models once to your PC for 100% offline, private, unlimited AI image generation & editing:',
                    style: TextStyle(
                        fontSize: 10.2, color: _proTextMuted, height: 1.35),
                  ),
                  const SizedBox(height: 10),
                  for (final m in AiImageService.allModels)
                    () {
                      final installed = AiImageService.isModelInstalled(m.id);
                      final isDl = _downloadingModelId == m.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: _proBgCard,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: installed
                                ? const Color(0xFF10B981).withAlpha(140)
                                : _proBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${m.name} (${m.sizeLabel})',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: _proText,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        m.subtitle,
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          color: _proTextMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (m.isBuiltIn)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: _proBgControl,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'Built-in',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF4ADE80),
                                      ),
                                    ),
                                  )
                                else if (installed)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.check_circle_rounded,
                                          size: 15, color: Color(0xFF4ADE80)),
                                      const SizedBox(width: 4),
                                      TextButton(
                                        onPressed: () {
                                          AiImageService.deleteModel(m.id);
                                          setState(() => _statusText =
                                              'Removed ${m.name} from disk.');
                                          setDlg(() {});
                                        },
                                        style: TextButton.styleFrom(
                                          foregroundColor: _proDanger,
                                          minimumSize: const Size(0, 24),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6),
                                        ),
                                        child: const Text('Remove',
                                            style: TextStyle(fontSize: 9.8)),
                                      ),
                                    ],
                                  )
                                else if (isDl)
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      AiImageService.cancelActiveTask();
                                      setDlg(() {});
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _proDanger,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    icon: const Icon(Icons.stop_rounded,
                                        size: 13),
                                    label: Text(
                                      'Cancel ${(_modelDownloadProgress * 100).round()}%',
                                      style: const TextStyle(fontSize: 9.8),
                                    ),
                                  )
                                else
                                  ElevatedButton.icon(
                                    onPressed: _downloadingModelId != null
                                        ? null
                                        : () async {
                                            setState(() {
                                              _downloadingModelId = m.id;
                                              _modelDownloadProgress = 0.04;
                                            });
                                            setDlg(() {});
                                            dlgError = null;
                                            dlgLiveStatus = 'Starting ${m.name} download...';
                                            try {
                                              await AiImageService.downloadModel(
                                                m.id,
                                                onProgress: (msg, prog) {
                                                  if (mounted) {
                                                    setState(() {
                                                      _statusText = msg;
                                                      _modelDownloadProgress =
                                                          prog;
                                                    });
                                                    try {
                                                      setDlg(() => dlgLiveStatus = msg);
                                                    } catch (_) {}
                                                  }
                                                },
                                              );
                                              dlgLiveStatus = '${m.name} installed & ready!';
                                            } catch (e) {
                                              dlgError = '$e';
                                              dlgLiveStatus = '';
                                              _setStatus('Download Error: $e');
                                            } finally {
                                              if (mounted) {
                                                setState(() {
                                                  _downloadingModelId = null;
                                                  _modelDownloadProgress = 0.0;
                                                });
                                                try {
                                                  setDlg(() {});
                                                } catch (_) {}
                                              }
                                            }
                                          },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _proAccent,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                    ),
                                    icon: const Icon(Icons.download_rounded,
                                        size: 13),
                                    label: const Text('Download',
                                        style: TextStyle(fontSize: 10)),
                                  ),
                              ],
                            ),
                            if (isDl) ...[
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: _modelDownloadProgress,
                                minHeight: 3,
                                color: const Color(0xFF34D399),
                                backgroundColor: _proBgControl,
                              ),
                              if (dlgLiveStatus.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  dlgLiveStatus,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 9.2,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      );
                    }(),
                  if (dlgError != null && dlgError!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _proDanger.withAlpha(32),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _proDanger.withAlpha(160)),
                      ),
                      child: SelectableText(
                        'Download Error: $dlgError',
                        style: const TextStyle(
                          fontSize: 9.8,
                          color: Color(0xFFFCA5A5),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close', style: TextStyle(color: _proTextMuted)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGeminiKeyDialog() async {
    final ctrl = TextEditingController(text: AiToolsService.geminiApiKey);
    final res = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.key_rounded, size: 17, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Text('Gemini Cloud AI Key', style: TextStyle(fontSize: 13.5)),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Powers Cloud Generative Fill, Generative Expand, AI Studio Backgrounds, Vision OCR & AI Thumbnail Assistant (zero laptop CPU load).',
                style: TextStyle(fontSize: 10.5, color: Colors.white60),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Gemini API Key (AIza...)',
                  isDense: true,
                ),
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
            ),
            child: const Text('Save Key',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && mounted) {
      AiToolsService.geminiApiKey = res;
      AiToolsService.saveGeminiSettings();
      setState(() {
        _statusText = res.isEmpty
            ? 'Cleared Gemini API Key (Offline mode active).'
            : 'Saved Gemini API Key — Cloud Generative AI unlocked!';
      });
    }
  }

  /// Settings Dialog for Free & Cloud Text-to-Image Providers (Pollinations, HF, AI Horde, Local sd.cpp, Local WebUI, Gemini)
  Future<void> _showAiProviderSettingsDialog() async {
    final cur = AiImageService.freeGenSettings;
    String selectedProv = cur.selectedProvider;
    final hfCtrl = TextEditingController(text: cur.hfToken);
    final localUrlCtrl = TextEditingController(text: cur.localServerUrl);
    final gemCtrl = TextEditingController(text: AiToolsService.geminiApiKey);
    final wCtrl = TextEditingController(text: '${cur.defaultWidth}');
    final hCtrl = TextEditingController(text: '${cur.defaultHeight}');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 17, color: _proAccentLight),
              SizedBox(width: 8),
              Text(
                'AI Text-to-Image Providers & Keys',
                style: TextStyle(fontSize: 13.2, color: _proText),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pollinations & AI Horde are 100% FREE with no billing or API key. Optional tokens/URLs below unlock Hugging Face, Local WebUI, or Gemini:',
                    style: TextStyle(fontSize: 10.2, color: _proTextMuted, height: 1.35),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedProv,
                    dropdownColor: _proBgCard,
                    style: const TextStyle(fontSize: 11.2, color: _proText),
                    decoration: const InputDecoration(
                      labelText: 'Active Text-to-Image Provider',
                      isDense: true,
                    ),
                    items: [
                      for (final pItem in FreeImageGenSettings.providers)
                        DropdownMenuItem<String>(
                          value: pItem.id,
                          child: Text(pItem.label, style: const TextStyle(fontSize: 11)),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlg(() => selectedProv = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: hfCtrl,
                    obscureText: true,
                    style: const TextStyle(fontSize: 11, color: _proText),
                    decoration: const InputDecoration(
                      labelText: 'Hugging Face Free Token (Optional • hf_...)',
                      hintText: 'Free read token from huggingface.co/settings/tokens',
                      isDense: true,
                    ),
                    onSubmitted: (_) => Navigator.pop(ctx, true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: localUrlCtrl,
                    style: const TextStyle(fontSize: 11, color: _proText),
                    decoration: const InputDecoration(
                      labelText: 'Local WebUI URL (Optional • Automatic1111 / Forge)',
                      hintText: 'http://127.0.0.1:7860',
                      isDense: true,
                    ),
                    onSubmitted: (_) => Navigator.pop(ctx, true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: gemCtrl,
                    obscureText: true,
                    style: const TextStyle(fontSize: 11, color: _proText),
                    decoration: const InputDecoration(
                      labelText: 'Gemini API Key (Optional • Edit / Fill / Gemini Gen)',
                      hintText: 'AIza...',
                      isDense: true,
                    ),
                    onSubmitted: (_) => Navigator.pop(ctx, true),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: wCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 11, color: _proText),
                          decoration: const InputDecoration(
                            labelText: 'Max Default Width',
                            isDense: true,
                          ),
                          onSubmitted: (_) => Navigator.pop(ctx, true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: hCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 11, color: _proText),
                          decoration: const InputDecoration(
                            labelText: 'Max Default Height',
                            isDense: true,
                          ),
                          onSubmitted: (_) => Navigator.pop(ctx, true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _proAccent,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save Settings'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      final dw = (int.tryParse(wCtrl.text.trim()) ?? cur.defaultWidth).clamp(256, 1536);
      final dh = (int.tryParse(hCtrl.text.trim()) ?? cur.defaultHeight).clamp(256, 1536);
      AiImageService.saveFreeGenSettings(
        FreeImageGenSettings(
          selectedProvider: selectedProv,
          hfToken: hfCtrl.text.trim(),
          localServerUrl: localUrlCtrl.text.trim(),
          defaultWidth: dw,
          defaultHeight: dh,
        ),
      );
      AiToolsService.geminiApiKey = gemCtrl.text.trim();
      AiToolsService.saveGeminiSettings();
      setState(() {
        _statusText =
            'Saved AI Image Settings — Active Generator: ${FreeImageGenSettings.labelFor(selectedProv)}';
      });
    }
    hfCtrl.dispose();
    localUrlCtrl.dispose();
    gemCtrl.dispose();
    wCtrl.dispose();
    hCtrl.dispose();
  }

  /// 100-Step Visual Photoshop History Browser Dialog (Jump to ANY step!)
  Future<void> _showHistoryPanelDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          final curIdx = _undoStack.length;
          final futureList = _redoStack.reversed.toList();
          final totalCount = curIdx + 1 + futureList.length;

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.history_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'History States (${_undoStack.length} / $_maxHistorySteps)',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                IconButton(
                  tooltip: 'Undo (Ctrl+Z)',
                  onPressed: _undoStack.isEmpty
                      ? null
                      : () {
                          _undo();
                          setDlg(() {});
                        },
                  icon: const Icon(Icons.undo_rounded, size: 17),
                ),
                IconButton(
                  tooltip: 'Redo (Ctrl+Y)',
                  onPressed: _redoStack.isEmpty
                      ? null
                      : () {
                          _redo();
                          setDlg(() {});
                        },
                  icon: const Icon(Icons.redo_rounded, size: 17),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              height: 410,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Click any recorded step below to jump directly backward or forward (up to $_maxHistorySteps steps kept).',
                    style: TextStyle(fontSize: 10.2, color: Colors.white60),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: totalCount,
                      itemBuilder: (_, idx) {
                        final isCurrent = idx == curIdx;
                        final isFuture = idx > curIdx;
                        String title;
                        String timeStr = '';
                        if (idx == 0) {
                          title = '0. Initial Canvas State';
                        } else if (idx <= curIdx) {
                          final snap = _undoStack[idx - 1];
                          title = '$idx. ${snap.label}';
                          timeStr =
                              '${snap.timestamp.hour.toString().padLeft(2, '0')}:${snap.timestamp.minute.toString().padLeft(2, '0')}:${snap.timestamp.second.toString().padLeft(2, '0')}';
                        } else {
                          final snap = futureList[idx - curIdx - 1];
                          title = '$idx. ${snap.label} (Redo)';
                        }
                        return InkWell(
                          onTap: () {
                            _jumpToHistoryIndex(idx);
                            setDlg(() {});
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 6.5),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? const Color(0xFF06B6D4).withAlpha(46)
                                  : th.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isCurrent
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isCurrent
                                      ? Icons.play_arrow_rounded
                                      : (isFuture
                                          ? Icons.redo_rounded
                                          : Icons.check_circle_outline_rounded),
                                  size: 13.5,
                                  color: isCurrent
                                      ? const Color(0xFF67E8F9)
                                      : (isFuture
                                          ? Colors.white30
                                          : const Color(0xFF4ADE80)),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isCurrent
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: isFuture
                                          ? Colors.white38
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                                if (timeStr.isNotEmpty)
                                  Text(
                                    timeStr,
                                    style: const TextStyle(
                                      fontSize: 9.2,
                                      fontFamily: 'Consolas',
                                      color: Colors.white38,
                                    ),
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Photoshop-Style Action Recorder & Hotkey (F1..F12) Manager Dialog
  Future<void> _showActionsStudioDialog() async {
    final nameCtrl = TextEditingController(
      text: _isRecordingAction
          ? _recordingActionName
          : 'My Action ${_recordedActions.length + 1}',
    );
    String? chosenHotkey = _isRecordingAction ? _recordingActionHotkey : 'F3';
    const hotkeys = <String?>[
      null,
      'F1',
      'F2',
      'F3',
      'F4',
      'F5',
      'F6',
      'F7',
      'F8',
      'F9',
      'F10',
      'F11',
      'F12',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                Icon(
                  _isRecordingAction
                      ? Icons.fiber_manual_record_rounded
                      : Icons.bolt_rounded,
                  size: 18,
                  color: _isRecordingAction
                      ? Colors.redAccent
                      : const Color(0xFFFACC15),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Actions Recorder & F1–F12 Automation',
                      style: TextStyle(fontSize: 13.5)),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              height: 450,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Recording Control Card
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _isRecordingAction
                            ? Colors.redAccent
                            : const Color(0xFF22D3EE).withAlpha(110),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isRecordingAction) ...[
                          Row(
                            children: [
                              const Icon(Icons.fiber_manual_record_rounded,
                                  size: 13, color: Colors.redAccent),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'RECORDING: "$_recordingActionName" (${_recordingSteps.length} steps)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFFCA5A5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          if (_recordingSteps.isNotEmpty)
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (int i = 0; i < _recordingSteps.length; i++)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                        '${i + 1}. ${_recordingSteps[i].label}',
                                        style: const TextStyle(fontSize: 9.2)),
                                  ),
                              ],
                            )
                          else
                            const Text(
                              'Close this window, perform your steps (Remove BG, Enhance, Upscale, Export...), then click Stop & Save!',
                              style: TextStyle(
                                  fontSize: 9.8, color: Colors.white60),
                            ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    _stopAndSaveRecordedAction();
                                    setDlg(() {});
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF10B981),
                                    foregroundColor: Colors.black,
                                  ),
                                  icon: const Icon(Icons.stop_rounded, size: 15),
                                  label: const Text('Stop & Save Action',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton(
                                onPressed: () {
                                  setState(() {
                                    _isRecordingAction = false;
                                    _recordingSteps.clear();
                                  });
                                  setDlg(() {});
                                },
                                child: const Text('Discard',
                                    style: TextStyle(
                                        fontSize: 10, color: Colors.redAccent)),
                              ),
                            ],
                          ),
                        ] else ...[
                          const Text(
                            'Record once (e.g. Select Image → Remove BG → Export PNG), bind to F1–F12, and replay in 1 keypress!',
                            style: TextStyle(fontSize: 10, color: Colors.white60),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: nameCtrl,
                                  style: const TextStyle(fontSize: 11),
                                  decoration: const InputDecoration(
                                    labelText: 'Action Name',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String?>(
                                  value: chosenHotkey,
                                  isDense: true,
                                  dropdownColor: th.bgPanel,
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.white),
                                  decoration: const InputDecoration(
                                      labelText: 'Hotkey', isDense: true),
                                  items: [
                                    for (final hk in hotkeys)
                                      DropdownMenuItem(
                                        value: hk,
                                        child: Text(hk ?? 'None'),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setDlg(() => chosenHotkey = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          ElevatedButton.icon(
                            onPressed: () {
                              _startRecordingNewAction(
                                  nameCtrl.text, chosenHotkey);
                              Navigator.pop(ctx);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.fiber_manual_record_rounded,
                                size: 14),
                            label: const Text('Start Recording Action',
                                style: TextStyle(
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'SAVED ACTIONS (Press F1–F12 Anytime to Run!)',
                    style: TextStyle(
                      fontSize: 9.8,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _recordedActions.length,
                      itemBuilder: (_, idx) {
                        final act = _recordedActions[idx];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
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
                                  Expanded(
                                    child: Text(
                                      act.name,
                                      style: const TextStyle(
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    height: 24,
                                    child: DropdownButton<String?>(
                                      value: act.hotkey,
                                      isDense: true,
                                      isExpanded: true,
                                      underline: const SizedBox.shrink(),
                                      dropdownColor: th.bgPanel,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontFamily: 'Consolas',
                                        color: Color(0xFFFACC15),
                                      ),
                                      items: [
                                        for (final hk in hotkeys)
                                          DropdownMenuItem(
                                            value: hk,
                                            child: Text(hk ?? 'No Key'),
                                          ),
                                      ],
                                      onChanged: (newHk) {
                                        setState(() {
                                          if (newHk != null) {
                                            for (final other in _recordedActions) {
                                              if (other.hotkey == newHk) {
                                                other.hotkey = null;
                                              }
                                            }
                                          }
                                          act.hotkey = newHk;
                                          PsActionStorage.saveActions(
                                              _recordedActions);
                                        });
                                        setDlg(() {});
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      _playRecordedAction(act);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF06B6D4),
                                      foregroundColor: Colors.black,
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded,
                                        size: 14),
                                    label: const Text('Play',
                                        style: TextStyle(
                                            fontSize: 9.8,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Action',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setState(() {
                                        _recordedActions.removeAt(idx);
                                        PsActionStorage.saveActions(
                                            _recordedActions);
                                      });
                                      setDlg(() {});
                                    },
                                    icon: const Icon(Icons.delete_outline_rounded,
                                        size: 15, color: Colors.redAccent),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                act.steps.map((s) => s.label).join('  →  '),
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Colors.white54,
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
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  /// Full Customizable Keyboard Shortcuts Panel (View, Search, Rebind Any Shortcut Live & Save!)
  Future<void> _showKeyboardShortcutsDialog() async {
    final searchCtrl = TextEditingController();
    final captureFocus = FocusNode(debugLabel: 'ShortcutCaptureFocus');
    String query = '';
    String selectedCat = 'All';
    String? capturingId;
    String? noticeMsg;
    bool noticeIsWarning = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = query.trim().toLowerCase();
          final customCount = _PsShortcutStore.allSpecs.where((s) {
            final cur = _shortcuts[s.id] ?? s.defaultBinding;
            return !cur.sameAs(s.defaultBinding);
          }).length;

          final filtered = _PsShortcutStore.allSpecs.where((s) {
            if (selectedCat != 'All' && s.category != selectedCat) return false;
            if (q.isEmpty) return true;
            final b = _shortcuts[s.id] ?? s.defaultBinding;
            return s.title.toLowerCase().contains(q) ||
                s.subtitle.toLowerCase().contains(q) ||
                s.category.toLowerCase().contains(q) ||
                b.displayLabel.toLowerCase().contains(q);
          }).toList();

          void applyCapturedBinding(String actionId, PsShortcutBinding next) {
            String? conflictTitle;
            final prevBinding = _shortcuts[actionId];
            // If another action already uses this exact combo, swap cleanly so no conflict remains!
            for (final other in _PsShortcutStore.allSpecs) {
              if (other.id == actionId) continue;
              final ob = _shortcuts[other.id] ?? other.defaultBinding;
              if (ob.sameAs(next)) {
                conflictTitle = other.title;
                if (prevBinding != null) {
                  _shortcuts[other.id] = prevBinding;
                }
                break;
              }
            }
            _shortcuts[actionId] = next;
            _PsShortcutStore.save(_shortcuts);
            setState(() {});
            setDlg(() {
              capturingId = null;
              if (conflictTitle != null) {
                noticeIsWarning = true;
                noticeMsg =
                    'Saved ${next.displayLabel} (swapped with "$conflictTitle" to prevent conflict)';
              } else {
                noticeIsWarning = false;
                final spec = _PsShortcutStore.allSpecs
                    .firstWhere((s) => s.id == actionId);
                noticeMsg =
                    'Updated "${spec.title}" → ${next.displayLabel} (Saved)';
              }
            });
          }

          return Focus(
            focusNode: captureFocus,
            onKeyEvent: (_, ev) {
              if (capturingId == null) return KeyEventResult.ignored;
              if (ev is! KeyDownEvent) return KeyEventResult.handled;
              final k = ev.logicalKey;
              if (PsShortcutBinding.isModifierKey(k)) {
                return KeyEventResult.handled;
              }
              if (k == LogicalKeyboardKey.escape) {
                setDlg(() {
                  capturingId = null;
                  noticeIsWarning = false;
                  noticeMsg = 'Shortcut edit cancelled.';
                });
                return KeyEventResult.handled;
              }
              final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              final isAlt = HardwareKeyboard.instance.isAltPressed;
              applyCapturedBinding(
                capturingId!,
                PsShortcutBinding(
                  keyId: k.keyId,
                  ctrl: isCtrl,
                  shift: isShift,
                  alt: isAlt,
                ),
              );
              return KeyEventResult.handled;
            },
            child: AlertDialog(
              backgroundColor: _proBgPanel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: _proBorder),
              ),
              titlePadding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              title: Row(
                children: [
                  const Icon(Icons.keyboard_rounded,
                      size: 18, color: _proAccentLight),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Keyboard Shortcuts',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: _proText,
                          ),
                        ),
                        Text(
                          '${_PsShortcutStore.allSpecs.length} shortcuts • ${customCount == 0 ? "All defaults" : "$customCount customized"} — Click any key badge to edit',
                          style: const TextStyle(
                            fontSize: 9.8,
                            fontWeight: FontWeight.normal,
                            color: _proTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (customCount > 0)
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _shortcuts = _PsShortcutStore.defaultsMap();
                          _PsShortcutStore.save(_shortcuts);
                        });
                        setDlg(() {
                          capturingId = null;
                          noticeIsWarning = false;
                          noticeMsg = 'All shortcuts restored to default keys.';
                        });
                      },
                      icon: const Icon(Icons.restart_alt_rounded,
                          size: 14, color: _proAccentLight),
                      label: const Text(
                        'Reset All',
                        style: TextStyle(fontSize: 10.5, color: _proAccentLight),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded,
                        size: 17, color: _proTextMuted),
                  ),
                ],
              ),
              content: SizedBox(
                width: 600,
                height: 490,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Search Box
                    TextField(
                      controller: searchCtrl,
                      style: const TextStyle(fontSize: 11.5, color: _proText),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _proBgCard,
                        hintText:
                            'Search shortcut by name or key (e.g. Brush, Undo, Mask, Ctrl+Z, Pen)...',
                        hintStyle:
                            const TextStyle(fontSize: 10.5, color: _proTextDim),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 16, color: _proTextMuted),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDlg(() => query = '');
                                },
                                icon: const Icon(Icons.close_rounded,
                                    size: 14, color: _proTextMuted),
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proAccent),
                        ),
                      ),
                      onChanged: (v) => setDlg(() => query = v),
                    ),
                    const SizedBox(height: 8),

                    // Category Filter Strip
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in _PsShortcutStore.categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: InkWell(
                                onTap: () => setDlg(() => selectedCat = cat),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 25,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 9),
                                  decoration: BoxDecoration(
                                    color: selectedCat == cat
                                        ? _proAccent
                                        : _proBgCard,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: selectedCat == cat
                                          ? _proAccent
                                          : _proBorder,
                                    ),
                                  ),
                                  child: Center(
                                    widthFactor: 1.0,
                                    child: Text(
                                      cat,
                                      style: TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: selectedCat == cat
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: selectedCat == cat
                                            ? Colors.white
                                            : _proTextMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Live Capture / Conflict / Saved Notice Banner
                    if (capturingId != null || noticeMsg != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: capturingId != null
                              ? _proAccent.withAlpha(38)
                              : (noticeIsWarning
                                  ? const Color(0xFFF59E0B).withAlpha(32)
                                  : const Color(0xFF10B981).withAlpha(30)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: capturingId != null
                                ? _proAccent
                                : (noticeIsWarning
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              capturingId != null
                                  ? Icons.radio_button_checked_rounded
                                  : (noticeIsWarning
                                      ? Icons.swap_horiz_rounded
                                      : Icons.check_circle_outline_rounded),
                              size: 14,
                              color: capturingId != null
                                  ? _proAccentLight
                                  : (noticeIsWarning
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFF4ADE80)),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                capturingId != null
                                    ? 'Listening... Press your new key or combo (e.g. Q, Ctrl+D, Shift+B) — Press Esc to cancel'
                                    : noticeMsg!,
                                style: const TextStyle(
                                    fontSize: 10.4, color: _proText),
                              ),
                            ),
                            if (capturingId != null)
                              InkWell(
                                onTap: () => setDlg(() => capturingId = null),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    'Cancel',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: _proTextMuted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),

                    // Shortcuts List
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No shortcuts match your search.',
                                style: TextStyle(
                                    fontSize: 11, color: _proTextDim),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, idx) {
                                final spec = filtered[idx];
                                final cur =
                                    _shortcuts[spec.id] ?? spec.defaultBinding;
                                final isModified =
                                    !cur.sameAs(spec.defaultBinding);
                                final isCap = capturingId == spec.id;
                                final showCatHeader = selectedCat == 'All' &&
                                    (idx == 0 ||
                                        filtered[idx - 1].category !=
                                            spec.category);

                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (showCatHeader)
                                      Padding(
                                        padding: EdgeInsets.only(
                                            top: idx == 0 ? 0 : 8, bottom: 4),
                                        child: Text(
                                          spec.category.toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.7,
                                            color: _proTextDim,
                                          ),
                                        ),
                                      ),
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6.5),
                                      decoration: BoxDecoration(
                                        color: isCap
                                            ? _proAccent.withAlpha(36)
                                            : _proBgCard,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isCap
                                              ? _proAccentLight
                                              : (isModified
                                                  ? _proAccent.withAlpha(115)
                                                  : _proBorderSubtle),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(spec.icon,
                                              size: 15, color: _proTextMuted),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  spec.title,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: _proText,
                                                  ),
                                                ),
                                                Text(
                                                  spec.subtitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 9.4,
                                                    color: _proTextDim,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),

                                          // Clickable Keycap Badge to Rebind Live
                                          Tooltip(
                                            message: isCap
                                                ? 'Press new key combo...'
                                                : 'Click to change shortcut',
                                            child: InkWell(
                                              onTap: () {
                                                setDlg(() {
                                                  capturingId =
                                                      isCap ? null : spec.id;
                                                  noticeMsg = null;
                                                });
                                                if (!isCap) {
                                                  captureFocus.requestFocus();
                                                }
                                              },
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              child: Container(
                                                height: 26,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 74),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10),
                                                decoration: BoxDecoration(
                                                  color: isCap
                                                      ? _proAccent
                                                      : (isModified
                                                          ? _proAccent
                                                              .withAlpha(45)
                                                          : _proBgHeader),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                  border: Border.all(
                                                    color: isCap
                                                        ? _proAccentLight
                                                        : (isModified
                                                            ? _proAccent
                                                            : _proBorder),
                                                  ),
                                                ),
                                                child: Center(
                                                  widthFactor: 1.0,
                                                  child: Text(
                                                    isCap
                                                        ? 'Press Key...'
                                                        : cur.displayLabel,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontFamily: 'Consolas',
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: isCap
                                                          ? Colors.white
                                                          : (isModified
                                                              ? _proAccentLight
                                                              : _proText),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),

                                          // Reset Individual Shortcut Button
                                          if (isModified) ...[
                                            const SizedBox(width: 4),
                                            Tooltip(
                                              message:
                                                  'Reset to default (${spec.defaultBinding.displayLabel})',
                                              child: InkWell(
                                                onTap: () {
                                                  setState(() {
                                                    _shortcuts[spec.id] =
                                                        spec.defaultBinding;
                                                    _PsShortcutStore.save(
                                                        _shortcuts);
                                                  });
                                                  setDlg(() {
                                                    if (capturingId ==
                                                        spec.id) {
                                                      capturingId = null;
                                                    }
                                                    noticeIsWarning = false;
                                                    noticeMsg =
                                                        'Reset "${spec.title}" to ${spec.defaultBinding.displayLabel}';
                                                  });
                                                },
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: const SizedBox(
                                                  width: 24,
                                                  height: 24,
                                                  child: Icon(
                                                      Icons.restart_alt_rounded,
                                                      size: 14,
                                                      color: _proTextMuted),
                                                ),
                                              ),
                                            ),
                                          ] else
                                            const SizedBox(width: 28),
                                        ],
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
              actions: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showActionsStudioDialog();
                  },
                  icon: const Icon(Icons.bolt_rounded,
                      size: 14, color: _proTextMuted),
                  label: const Text(
                    'F1–F12 Actions',
                    style: TextStyle(fontSize: 10.5, color: _proTextMuted),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _proAccent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: const Text('Done',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    captureFocus.dispose();
    if (mounted) _studioFocusNode.requestFocus();
  }

  // ===========================================================================
  // UI BUILDERS
  // ===========================================================================
  /// Always-Visible Photoshop-Style Top Bar: Quick Tools (Left) | ALIGNMENT (Exact Center!) | Pro Tools (Right)

  // UI Panels & Toolbars live in modular extensions:
  // - image_studio_top_bars.dart
  // - image_studio_layers_panel.dart
  // - image_studio_properties_panel.dart

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    return DropTarget(
      onDragEntered: (detail) {
        final overL = _isLocalDropOverLayersPanel(detail.localPosition);
        if (!_isOsFileDragging || _isOsDragOverLayers != overL) {
          setState(() {
            _isOsFileDragging = true;
            _isOsDragOverLayers = overL;
          });
        }
      },
      onDragUpdated: (detail) {
        final overL = _isLocalDropOverLayersPanel(detail.localPosition);
        if (!_isOsFileDragging || _isOsDragOverLayers != overL) {
          setState(() {
            _isOsFileDragging = true;
            _isOsDragOverLayers = overL;
          });
        }
      },
      onDragExited: (_) {
        if (_isOsFileDragging || _isOsDragOverLayers) {
          setState(() {
            _isOsFileDragging = false;
            _isOsDragOverLayers = false;
          });
        }
      },
      onDragDone: (detail) {
        final overL = _isLocalDropOverLayersPanel(detail.localPosition) ||
            _isOsDragOverLayers;
        final paths = detail.files
            .map((f) => f.path)
            .where((pStr) => pStr.isNotEmpty)
            .toList();
        setState(() {
          _isOsFileDragging = false;
          _isOsDragOverLayers = false;
        });
        if (paths.isNotEmpty) {
          _handleOsFilesDropped(paths, droppedOnLayers: overL);
        }
      },
      child: Container(
        key: _dropRootKey,
        child: Focus(
          focusNode: _studioFocusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Material(
            color: th.bgBase,
            child: Column(
          children: [
            RepaintBoundary(child: _buildTopBar(th)),
            RepaintBoundary(child: _buildTopAlignmentOptionsBar(th)),
            if (_isBusy)
              LinearProgressIndicator(
                minHeight: 2.5,
                value: _busyProgress > 0 ? _busyProgress : null,
                backgroundColor: th.bgSurface,
                color: const Color(0xFF22D3EE),
              ),
            Expanded(
              child: Stack(
                key: _workspaceStackKey,
                children: [
                  Row(
                    children: [
                      RepaintBoundary(child: _buildLeftPhotoshopToolbar(th)),
                      Expanded(
                        child: Column(
                          children: [
                            if (_pdfPages.isNotEmpty)
                              RepaintBoundary(
                                child: _buildPdfPageSwitcherBar(th),
                              ),
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildCenterCanvas(th),
                                  if (_isOsFileDragging && !_isOsDragOverLayers)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: _proAccent.withAlpha(34),
                                            border: Border.all(
                                        color: _proAccentLight,
                                        width: 2.2,
                                      ),
                                    ),
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 22, vertical: 16),
                                        decoration: BoxDecoration(
                                          color: _proBgHeader.withAlpha(242),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: _proAccentLight,
                                            width: 1.5,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black54,
                                              blurRadius: 18,
                                              offset: Offset(0, 6),
                                            ),
                                          ],
                                        ),
                                        child: const Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.add_photo_alternate_rounded,
                                              size: 34,
                                              color: _proAccentLight,
                                            ),
                                            SizedBox(height: 8),
                                            Text(
                                              'Drop Images onto Canvas to Place',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                            SizedBox(height: 4),
                                            Text(
                                              'Supports 1, 5, 10 or 100+ Images, Folders, PSD & .fspimg\nResize each with Transform Handles → Press Enter to Commit!',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 10.2,
                                                color: _proTextMuted,
                                                height: 1.35,
                                              ),
                                            ),
                                          ],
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
                  ),
                  RepaintBoundary(child: _buildRightSidebar(th)),
                    ],
                  ),

                  // Photoshop Flyout Sub-Menu for Healing, Remove, Patch, Content-Aware Move & Content-Aware Fill!
                  if (_showHealingFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: _flyoutTopY,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showHealingFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 262,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _proAccentLight.withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final item in <({PsTool tool, IconData icon, String title, String sub, String sc})>[
                                  (
                                    tool: PsTool.spotHealing,
                                    icon: Icons.healing_rounded,
                                    title: 'Spot Healing Brush',
                                    sub: 'Crisp texture-matched spot & blemish removal',
                                    sc: _sc('tool_spot_healing'),
                                  ),
                                  (
                                    tool: PsTool.healingBrush,
                                    icon: Icons.medical_services_outlined,
                                    title: 'Healing Brush Tool',
                                    sub: 'Alt+Click source → copy texture + blend lighting',
                                    sc: 'Shift+J',
                                  ),
                                  (
                                    tool: PsTool.removeTool,
                                    icon: Icons.auto_fix_high_rounded,
                                    title: 'Remove Tool (Watermark / Object)',
                                    sub: 'Brush over logos, watermarks & wires to erase',
                                    sc: 'Shift+J',
                                  ),
                                  (
                                    tool: PsTool.patchTool,
                                    icon: Icons.texture_rounded,
                                    title: 'Patch Tool',
                                    sub: 'Draw loop → drag onto clean area to patch',
                                    sc: 'Shift+J',
                                  ),
                                  (
                                    tool: PsTool.contentAwareMove,
                                    icon: Icons.control_camera_rounded,
                                    title: 'Content-Aware Move Tool',
                                    sub: 'Draw loop → move object & auto-fill old hole',
                                    sc: 'Shift+J',
                                  ),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: InkWell(
                                      onTap: () {
                                        _studioFocusNode.requestFocus();
                                        _selectTool(item.tool);
                                        setState(() {
                                          _statusText =
                                              '${item.title}: ${item.sub}';
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: _activeTool == item.tool
                                              ? _proAccent.withAlpha(46)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(item.icon,
                                                size: 16,
                                                color: _proAccentLight),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    item.title,
                                                    style: const TextStyle(
                                                      fontSize: 10.8,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: _proText,
                                                    ),
                                                  ),
                                                  Text(
                                                    item.sub,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 8.8,
                                                      color: _proTextMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              item.sc,
                                              style: const TextStyle(
                                                fontSize: 8.8,
                                                fontFamily: 'Consolas',
                                                color: _proTextDim,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                const Divider(height: 8, color: _proBorderSubtle),
                                InkWell(
                                  onTap: () {
                                    setState(() => _showHealingFlyout = false);
                                    _handleContentAwareFill();
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF059669).withAlpha(42),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: const Color(0xFF34D399)
                                              .withAlpha(110)),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.auto_fix_high_rounded,
                                            size: 15, color: Color(0xFF34D399)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Content-Aware Fill Selection',
                                            style: TextStyle(
                                              fontSize: 10.6,
                                              fontWeight: FontWeight.w700,
                                              color: _proText,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          'Shift+F5',
                                          style: TextStyle(
                                            fontSize: 8.8,
                                            fontFamily: 'Consolas',
                                            color: Color(0xFF34D399),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Photoshop Flyout Sub-Menu for Marquee Tool (Rectangle & Circle / Ellipse)
                  if (_showMarqueeFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: _flyoutTopY,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showMarqueeFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 225,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _proAccentLight.withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.marquee;
                                      _marqueeIsEllipse = false;
                                      _showMarqueeFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Rectangular Marquee Tool (${_sc('tool_marquee')}) — Drag to select • Shift=Add, Alt=Subtract';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: (_activeTool == PsTool.marquee &&
                                              !_marqueeIsEllipse)
                                          ? _proAccent.withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.select_all_rounded,
                                            size: 16, color: _proAccentLight),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Rectangular Marquee',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: _proText,
                                                ),
                                              ),
                                              Text(
                                                'Box / Square selection',
                                                style: TextStyle(
                                                  fontSize: 9.2,
                                                  color: _proTextMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          _sc('tool_marquee'),
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontFamily: 'Consolas',
                                            color: _proTextDim,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.marquee;
                                      _marqueeIsEllipse = true;
                                      _showMarqueeFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Elliptical (Circle) Marquee Tool (${_sc('marquee_toggle_shape')}) — Drag to select • Shift=Add, Alt=Subtract';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: (_activeTool == PsTool.marquee &&
                                              _marqueeIsEllipse)
                                          ? _proAccent.withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                            Icons.radio_button_unchecked_rounded,
                                            size: 16,
                                            color: _proAccentLight),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Elliptical / Circle Marquee',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: _proText,
                                                ),
                                              ),
                                              Text(
                                                'Round / Oval selection',
                                                style: TextStyle(
                                                  fontSize: 9.2,
                                                  color: _proTextMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          _sc('marquee_toggle_shape'),
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontFamily: 'Consolas',
                                            color: _proTextDim,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Photoshop Flyout Sub-Menu for Path Selection (A) & Direct Selection (Shift+A)
                  if (_showPathSelFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: _flyoutTopY,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showPathSelFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 228,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _proAccentLight.withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.pathSelect;
                                      _lastPathSelSubTool = PsTool.pathSelect;
                                      _showPathSelFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Path Selection Tool (${_sc('tool_path_select')}) — Move entire Pen path or Vector Shape!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.pathSelect
                                          ? _proAccent.withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.near_me_rounded,
                                            size: 16, color: _proAccentLight),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text('Path Selection Tool',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: _proText)),
                                              Text('Move entire shape / path',
                                                  style: TextStyle(
                                                      fontSize: 9.2,
                                                      color: _proTextMuted)),
                                            ],
                                          ),
                                        ),
                                        Text(_sc('tool_path_select'),
                                            style: const TextStyle(
                                                fontSize: 9.5,
                                                fontFamily: 'Consolas',
                                                color: _proTextDim)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.directSelect;
                                      _lastPathSelSubTool = PsTool.directSelect;
                                      _showPathSelFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Direct Selection Tool (${_sc('tool_direct_select')}) — Click any Shape/Path & move individual anchors!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.directSelect
                                          ? _proAccent.withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.near_me_outlined,
                                            size: 16, color: _proAccentLight),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text('Direct Selection Tool',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: _proText)),
                                              Text('Edit individual anchor points',
                                                  style: TextStyle(
                                                      fontSize: 9.2,
                                                      color: _proTextMuted)),
                                            ],
                                          ),
                                        ),
                                        Text(_sc('tool_direct_select'),
                                            style: const TextStyle(
                                                fontSize: 9.5,
                                                fontFamily: 'Consolas',
                                                color: _proTextDim)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Photoshop Flyout Sub-Menu for Pen Tool (P) + Curvature Tool (Shift+P)
                  if (_showPenFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: _flyoutTopY,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showPenFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 215,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.pen;
                                      _lastPenSubTool = PsTool.pen;
                                      _showPenFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Pen Tool (P) — click for corners, drag for curves, click start to close!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.pen
                                          ? const Color(0xFF06B6D4).withAlpha(42)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.edit_rounded,
                                            size: 15, color: Color(0xFF67E8F9)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Pen Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('P',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.curvature;
                                      _lastPenSubTool = PsTool.curvature;
                                      _showPenFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Curvature Pen Tool (Shift+P) — click for smooth curves & drag edges to bend!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.curvature
                                          ? const Color(0xFFA855F7).withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.gesture_rounded,
                                            size: 15, color: Color(0xFFD8B4FE)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Curvature Pen Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('Shift+P',
                                            style: TextStyle(
                                                fontSize: 9.8,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Photoshop Flyout Sub-Menu for Horizontal Type Tool (T) + Vertical Type Tool (Shift+T)
                  if (_showTextFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: _flyoutTopY,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showTextFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 225,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.text;
                                      _lastTextSubTool = PsTool.text;
                                      _showTextFlyout = false;
                                      _rightPanelTab = 0;
                                      _showPropsPanel = true;
                                      final sel = _selectedLayer;
                                      if (sel != null && sel.type == 'text') {
                                        sel.isVertical = false;
                                      }
                                      _statusText =
                                          'Horizontal Type Tool (T) — click or drag text on canvas to type & select!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.text
                                          ? const Color(0xFF06B6D4).withAlpha(42)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.title_rounded,
                                            size: 15, color: Color(0xFF67E8F9)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Horizontal Type Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('T',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.verticalText;
                                      _lastTextSubTool = PsTool.verticalText;
                                      _showTextFlyout = false;
                                      _rightPanelTab = 0;
                                      _showPropsPanel = true;
                                      final sel = _selectedLayer;
                                      if (sel != null && sel.type == 'text') {
                                        sel.isVertical = true;
                                      }
                                      _statusText =
                                          'Vertical Type Tool (Shift+T) — click on canvas to type vertical text!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.verticalText
                                          ? const Color(0xFFA855F7).withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.text_rotate_vertical_rounded,
                                            size: 15, color: Color(0xFFD8B4FE)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Vertical Type Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('Shift+T',
                                            style: TextStyle(
                                                fontSize: 9.8,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Photoshop Flyout Sub-Menu for Shape Tool (U): Rect, Rounded, Circle, Line, Arrow, Star & Custom Shapes!
                  if (_showShapeFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 74 : 44,
                      top: (_flyoutTopY - 80.0).clamp(8.0, 260.0),
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showShapeFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: _proBgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 245,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: _proBgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _proAccent.withAlpha(160)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final item in const [
                                  ('rect', 'Rectangle Tool', 'Sharp corners'),
                                  ('rounded', 'Rounded Rectangle', 'Smooth corners'),
                                  ('circle', 'Ellipse / Circle Tool', 'Oval & Circle'),
                                  ('triangle', 'Triangle / Polygon', 'Geometric'),
                                  ('line', 'Line Tool', 'Straight line'),
                                  ('arrow', 'Arrow Tool', 'Pointer arrow'),
                                  ('arrow_block', 'Block & Curved Arrows', 'Arrows pack'),
                                  ('star', 'Star & Starburst', 'Badges'),
                                  ('tree_pine', 'Nature & Trees Pack', 'Pine, Oak, Palm...'),
                                  ('animal_butterfly', 'Animals Pack', 'Bird, Cat, Paw...'),
                                ])
                                  InkWell(
                                    onTap: () {
                                      _studioFocusNode.requestFocus();
                                      setState(() {
                                        _activeTool = PsTool.shape;
                                        _newShapeKind = item.$1;
                                        if (item.$1 == 'tree_pine') {
                                          _shapeCategoryFilter = 'Nature & Trees';
                                        } else if (item.$1 == 'animal_butterfly') {
                                          _shapeCategoryFilter = 'Animals';
                                        } else if (item.$1 == 'arrow_block' || item.$1 == 'arrow') {
                                          _shapeCategoryFilter = 'Arrows';
                                        } else if (item.$1 == 'star') {
                                          _shapeCategoryFilter = 'Badges & Symbols';
                                        } else {
                                          _shapeCategoryFilter = 'All';
                                        }
                                        _showShapeFlyout = false;
                                        _rightPanelTab = 0;
                                        _showPropsPanel = true;
                                        final sel = _selectedLayer;
                                        if (sel != null && sel.type == 'shape') {
                                          _pushUndo('Change Shape');
                                          sel.shapeKind = item.$1;
                                        }
                                        _statusText =
                                            'Shape Tool: ${PsCustomShapesLibrary.displayName(item.$1)} — Drag on canvas to draw!';
                                      });
                                      _scheduleCanvasTick();
                                    },
                                    borderRadius: BorderRadius.circular(5),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 5.5),
                                      decoration: BoxDecoration(
                                        color: (_activeTool == PsTool.shape &&
                                                _newShapeKind == item.$1)
                                            ? _proAccent.withAlpha(46)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Row(
                                        children: [
                                          PsCustomShapeThumb(
                                            shapeKind: item.$1,
                                            size: 16,
                                            color: (_activeTool == PsTool.shape &&
                                                    _newShapeKind == item.$1)
                                                ? _proAccentLight
                                                : _proText,
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Text(
                                              item.$2,
                                              style: const TextStyle(
                                                fontSize: 10.8,
                                                fontWeight: FontWeight.w600,
                                                color: _proText,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            item.$3,
                                            style: const TextStyle(
                                              fontSize: 8.8,
                                              color: _proTextDim,
                                            ),
                                          ),
                                        ],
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
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }
}

