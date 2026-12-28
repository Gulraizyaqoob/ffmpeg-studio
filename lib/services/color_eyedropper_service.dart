import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class ColorEyedropperService {
  static final GlobalKey repaintBoundaryKey =
      GlobalKey(debugLabel: 'ColorEyedropperRootBoundary');

  static ColorEyedropperSession start({
    required ValueChanged<Color> onPreview,
    required ValueChanged<Offset> onScreenPosition,
  }) {
    final session = ColorEyedropperSession._(
      onPreview: onPreview,
      onScreenPosition: onScreenPosition,
    );
    if (Platform.isWindows) session._startWindowsPolling();
    return session;
  }

  static Future<Color?> sampleAppAt(Offset globalPosition) async {
    final context = repaintBoundaryKey.currentContext;
    final renderObject = context?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary || !renderObject.hasSize) {
      return null;
    }

    ui.Image? image;
    try {
      final dpr = View.of(context!).devicePixelRatio;
      image = await renderObject.toImage(pixelRatio: dpr);
      final localPosition = renderObject.globalToLocal(globalPosition);
      final pixelX =
          (localPosition.dx * image.width / renderObject.size.width)
              .floor()
              .clamp(0, image.width - 1)
              .toInt();
      final pixelY =
          (localPosition.dy * image.height / renderObject.size.height)
              .floor()
              .clamp(0, image.height - 1)
              .toInt();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) {
        debugPrint('Color eyedropper could not read app pixels.');
        return null;
      }
      final offset = (pixelY * image.width + pixelX) * 4;
      return Color.fromARGB(
        255,
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
    } on FlutterError catch (error) {
      debugPrint('Color eyedropper app capture failed: $error');
      return null;
    } on StateError catch (error) {
      debugPrint('Color eyedropper app capture failed: $error');
      return null;
    } finally {
      image?.dispose();
    }
  }
}

class ColorEyedropperSession {
  ColorEyedropperSession._({
    required ValueChanged<Color> onPreview,
    required ValueChanged<Offset> onScreenPosition,
  })  : _onPreview = onPreview,
        _onScreenPosition = onScreenPosition;

  static const int _vkLeftButton = 0x01;
  static const int _vkRightButton = 0x02;
  static const int _vkEscape = 0x1B;
  static const int _keyDownMask = 0x8000;
  static const int _clrInvalid = 0xFFFFFFFF;

  final Completer<Color?> _result = Completer<Color?>();
  final ValueChanged<Color> _onPreview;
  final ValueChanged<Offset> _onScreenPosition;
  Timer? _timer;
  Pointer<_NativePoint>? _point;
  Pointer<Void>? _deviceContext;
  _ReleaseDc? _releaseDc;
  _GetPixel? _getPixel;
  _GetCursorPos? _getCursorPos;
  _GetAsyncKeyState? _getAsyncKeyState;
  Offset? _lastCursorPosition;
  Color? _lastScreenColor;
  Color? _fallbackColor;
  bool _awaitingInitialRelease = true;
  bool _nativePolling = false;
  bool _pixelCaptureFailed = false;

  Future<Color?> get result => _result.future;
  bool get usesNativePolling => _nativePolling && !_pixelCaptureFailed;

  void _startWindowsPolling() {
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final gdi32 = DynamicLibrary.open('gdi32.dll');
      final getDc = user32.lookupFunction<_GetDcNative, _GetDc>('GetDC');
      _releaseDc = user32.lookupFunction<_ReleaseDcNative, _ReleaseDc>(
        'ReleaseDC',
      );
      _getCursorPos =
          user32.lookupFunction<_GetCursorPosNative, _GetCursorPos>(
        'GetCursorPos',
      );
      _getAsyncKeyState =
          user32.lookupFunction<_GetAsyncKeyStateNative, _GetAsyncKeyState>(
        'GetAsyncKeyState',
      );
      _getPixel =
          gdi32.lookupFunction<_GetPixelNative, _GetPixel>('GetPixel');
      _point = calloc<_NativePoint>();
      _deviceContext = getDc(nullptr);
      if (_deviceContext!.address == 0) {
        _releaseNativeResources();
        return;
      }

      _nativePolling = true;
      _timer = Timer.periodic(
        const Duration(milliseconds: 20),
        (_) => _pollWindows(),
      );
    } on ArgumentError {
      _releaseNativeResources();
    } on UnsupportedError {
      _releaseNativeResources();
    }
  }

  void _pollWindows() {
    if (_result.isCompleted) return;
    final point = _point;
    final deviceContext = _deviceContext;
    final getCursorPos = _getCursorPos;
    final getPixel = _getPixel;
    final getAsyncKeyState = _getAsyncKeyState;
    if (point == null ||
        deviceContext == null ||
        getCursorPos == null ||
        getPixel == null ||
        getAsyncKeyState == null) {
      return;
    }

    if (getCursorPos(point) != 0) {
      final position = Offset(point.ref.x.toDouble(), point.ref.y.toDouble());
      if (position != _lastCursorPosition) {
        _lastCursorPosition = position;
        _onScreenPosition(position);
      }
      final colorRef = getPixel(deviceContext, point.ref.x, point.ref.y);
      if (colorRef != _clrInvalid) {
        _pixelCaptureFailed = false;
        final color = Color.fromARGB(
          255,
          colorRef & 0xFF,
          (colorRef >> 8) & 0xFF,
          (colorRef >> 16) & 0xFF,
        );
        final colorChanged = color != _lastScreenColor;
        _lastScreenColor = color;
        if (colorChanged) _onPreview(color);
      } else {
        _pixelCaptureFailed = true;
      }
    }

    final escapePressed =
        (getAsyncKeyState(_vkEscape) & _keyDownMask) != 0;
    final rightPressed =
        (getAsyncKeyState(_vkRightButton) & _keyDownMask) != 0;
    final leftPressed =
        (getAsyncKeyState(_vkLeftButton) & _keyDownMask) != 0;
    if (escapePressed || rightPressed) {
      cancel();
      return;
    }
    if (_awaitingInitialRelease) {
      if (!leftPressed) _awaitingInitialRelease = false;
      return;
    }
    if (leftPressed && !_pixelCaptureFailed) {
      complete(_lastScreenColor ?? _fallbackColor);
    }
  }

  void updateFallbackColor(Color color) {
    _fallbackColor = color;
    if (!_result.isCompleted) _onPreview(color);
  }

  void completeWithFallback() {
    if (!_nativePolling || _pixelCaptureFailed) complete(_fallbackColor);
  }

  void complete(Color? color) {
    if (_result.isCompleted) return;
    _finish();
    _result.complete(color);
  }

  void cancel() => complete(null);

  void _finish() {
    _timer?.cancel();
    _timer = null;
    _nativePolling = false;
    _releaseNativeResources();
  }

  void _releaseNativeResources() {
    final deviceContext = _deviceContext;
    final releaseDc = _releaseDc;
    if (deviceContext != null && deviceContext.address != 0) {
      releaseDc?.call(nullptr, deviceContext);
      _deviceContext = null;
    }
    final point = _point;
    if (point != null) {
      calloc.free(point);
      _point = null;
    }
  }
}

final class _NativePoint extends Struct {
  @Int32()
  external int x;

  @Int32()
  external int y;
}

typedef _GetDcNative = Pointer<Void> Function(Pointer<Void> window);
typedef _GetDc = Pointer<Void> Function(Pointer<Void> window);
typedef _ReleaseDcNative = Int32 Function(
  Pointer<Void> window,
  Pointer<Void> deviceContext,
);
typedef _ReleaseDc = int Function(
  Pointer<Void> window,
  Pointer<Void> deviceContext,
);
typedef _GetCursorPosNative = Int32 Function(Pointer<_NativePoint> point);
typedef _GetCursorPos = int Function(Pointer<_NativePoint> point);
typedef _GetPixelNative = Uint32 Function(
  Pointer<Void> deviceContext,
  Int32 x,
  Int32 y,
);
typedef _GetPixel = int Function(
  Pointer<Void> deviceContext,
  int x,
  int y,
);
typedef _GetAsyncKeyStateNative = Int16 Function(Int32 virtualKey);
typedef _GetAsyncKeyState = int Function(int virtualKey);
