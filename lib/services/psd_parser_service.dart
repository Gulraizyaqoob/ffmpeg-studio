// Image Studio Pro — Pure-Dart Offline Adobe Photoshop (.PSD / .PSB) Parser
// Zero external Flutter packages (uses only dart:convert, dart:io, dart:isolate, dart:math, dart:typed_data).
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// Parsed Layer Effects (`lfx2`) extracted from a Photoshop PSD layer
class PsdLayerFx {
  final bool dropShadowEnabled;
  final int dropShadowColor;
  final double dropShadowOpacity;
  final double dropShadowBlur;
  final double dropShadowOffsetX;
  final double dropShadowOffsetY;

  final bool strokeEnabled;
  final int strokeColor;
  final double strokeWidth;

  final bool colorOverlayEnabled;
  final int colorOverlayColor;
  final double colorOverlayOpacity;

  final bool outerGlowEnabled;
  final int outerGlowColor;
  final double outerGlowBlur;
  final double outerGlowOpacity;

  const PsdLayerFx({
    this.dropShadowEnabled = false,
    this.dropShadowColor = 0xFF000000,
    this.dropShadowOpacity = 0.65,
    this.dropShadowBlur = 16.0,
    this.dropShadowOffsetX = 0.0,
    this.dropShadowOffsetY = 8.0,
    this.strokeEnabled = false,
    this.strokeColor = 0xFFFFFFFF,
    this.strokeWidth = 4.0,
    this.colorOverlayEnabled = false,
    this.colorOverlayColor = 0xFF3B82F6,
    this.colorOverlayOpacity = 0.75,
    this.outerGlowEnabled = false,
    this.outerGlowColor = 0xFF22D3EE,
    this.outerGlowBlur = 18.0,
    this.outerGlowOpacity = 0.75,
  });
}

/// Parsed Photoshop Text Layer (`TySh`) metadata
class PsdTextData {
  final String text;
  final String fontName;
  final double fontSize;
  final int colorValue;
  final int alignIndex; // 0 = left, 1 = right, 2 = center
  final bool isBold;
  final bool isItalic;
  final double letterSpacing;
  final double lineHeight;

  const PsdTextData({
    required this.text,
    this.fontName = 'Segoe UI',
    this.fontSize = 48.0,
    this.colorValue = 0xFFFFFFFF,
    this.alignIndex = 0,
    this.isBold = false,
    this.isItalic = false,
    this.letterSpacing = 0.0,
    this.lineHeight = 1.2,
  });
}

/// One decoded layer ready to be materialized into a [PsLayer] in ImageEditorStudio
class PsdParsedLayer {
  final String id;
  final String name;
  /// 'image' | 'text' | 'group' | 'solid_color'
  final String kind;
  final bool visible;
  final bool locked;
  final double opacity;
  final String blendModeId;
  final bool clippedToBelow;
  final String? groupId;
  final bool groupExpanded;

  // Document-space bounding box (top-left origin)
  final int left;
  final int top;
  final int width;
  final int height;

  // Raster RGBA8888 pixels (width * height * 4) for 'image' layers
  final Uint8List? rgbaPixels;

  // Solid color ARGB value for 'solid_color' fill layers
  final int? solidColorValue;

  // Editable text metadata for 'text' layers
  final PsdTextData? textData;

  // Parsed layer effects (Drop Shadow, Stroke, Color Overlay, Glow)
  final PsdLayerFx fx;

  const PsdParsedLayer({
    required this.id,
    required this.name,
    required this.kind,
    required this.visible,
    required this.locked,
    required this.opacity,
    required this.blendModeId,
    required this.clippedToBelow,
    this.groupId,
    this.groupExpanded = true,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.rgbaPixels,
    this.solidColorValue,
    this.textData,
    this.fx = const PsdLayerFx(),
  });
}

/// Full parsed Adobe Photoshop Document (.PSD / .PSB)
class PsdParsedDocument {
  final int width;
  final int height;
  final int depth;
  final int colorMode;
  final bool isPsb;
  final List<PsdParsedLayer> layers; // Ordered bottom-to-top (matching PsLayer stack!)
  final List<String> warnings;

  const PsdParsedDocument({
    required this.width,
    required this.height,
    required this.depth,
    required this.colorMode,
    required this.isPsb,
    required this.layers,
    this.warnings = const [],
  });
}

/// Offline Adobe Photoshop `.PSD` / `.PSB` Binary Parser
/// Runs entirely inside a background [Isolate.run] so even 100MB multi-layer PSDs never freeze the UI.
class PsdParserService {
  static Future<PsdParsedDocument> parseFile(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw Exception('PSD file does not exist: $filePath');
    }
    final bytes = await file.readAsBytes();
    return Isolate.run(() => _parseBytesSync(bytes));
  }

  static PsdParsedDocument parseBytesSync(Uint8List bytes) =>
      _parseBytesSync(bytes);

  static PsdParsedDocument _parseBytesSync(Uint8List bytes) {
    final r = _PsdReader(bytes);
    final warnings = <String>[];

    // -------------------------------------------------------------------------
    // 1. FILE HEADER (26 bytes)
    // -------------------------------------------------------------------------
    if (bytes.length < 26) {
      throw Exception('File is too small to be a valid Photoshop (.psd) file.');
    }
    final sig = r.readAscii(4);
    if (sig != '8BPS') {
      throw Exception('Not a valid Photoshop file (expected 8BPS signature, got "$sig").');
    }
    final version = r.readU16();
    if (version != 1 && version != 2) {
      throw Exception('Unsupported PSD version: $version');
    }
    final isPsb = version == 2;
    r.skip(6); // Reserved zero bytes
    final docChannels = r.readU16();
    final docHeight = r.readU32();
    final docWidth = r.readU32();
    final depth = r.readU16();
    final colorMode = r.readU16();

    if (docWidth <= 0 || docHeight <= 0 || docWidth > 30000 || docHeight > 30000) {
      throw Exception('Unsupported PSD canvas dimensions: ${docWidth}×$docHeight');
    }
    if (depth != 8 && depth != 16) {
      if (depth == 32) {
        warnings.add('32-bit HDR PSD approximated to 8-bit.');
      } else if (depth != 1) {
        throw Exception('Unsupported PSD bit depth: $depth-bit (supported: 8-bit & 16-bit).');
      }
    }
    if (colorMode == 4) {
      warnings.add('CMYK PSD converted to RGB (print hues may vary slightly).');
    } else if (colorMode != 3 && colorMode != 1 && colorMode != 2) {
      warnings.add('Color mode #$colorMode converted with best-effort RGB mapping.');
    }

    // -------------------------------------------------------------------------
    // 2. COLOR MODE DATA SECTION
    // -------------------------------------------------------------------------
    final colorModeLen = r.readU32();
    Uint8List? palette;
    if (colorModeLen > 0) {
      final palBytes = r.readBytes(colorModeLen);
      if (colorMode == 2 && palBytes.length >= 768) {
        palette = palBytes;
      }
    }

    // -------------------------------------------------------------------------
    // 3. IMAGE RESOURCES SECTION (Skip cleanly)
    // -------------------------------------------------------------------------
    final imgResLen = r.readU32();
    if (imgResLen > 0) {
      r.skip(imgResLen);
    }

    // -------------------------------------------------------------------------
    // 4. LAYER AND MASK INFORMATION SECTION
    // -------------------------------------------------------------------------
    final layerMaskSectionLen = isPsb ? r.readU64() : r.readU32();
    final layerMaskSectionEnd =
        (r.pos + layerMaskSectionLen).clamp(0, bytes.length);

    final rawRecords = <_RawPsdLayerRecord>[];

    if (layerMaskSectionLen > 0 && r.pos + (isPsb ? 8 : 4) <= layerMaskSectionEnd) {
      final layerInfoLen = isPsb ? r.readU64() : r.readU32();
      final layerInfoEnd =
          (r.pos + layerInfoLen).clamp(0, layerMaskSectionEnd);

      if (layerInfoLen > 0 && r.pos + 2 <= layerInfoEnd) {
        final rawCount = r.readI16();
        final layerCount = rawCount.abs();

        // 4A. Read Layer Records
        for (int i = 0; i < layerCount; i++) {
          if (r.pos + 18 > layerInfoEnd) break;
          final top = r.readI32();
          final left = r.readI32();
          final bottom = r.readI32();
          final right = r.readI32();
          final chCount = r.readU16();

          final channels = <_RawPsdChannelInfo>[];
          for (int c = 0; c < chCount; c++) {
            final chId = r.readI16();
            final chLen = isPsb ? r.readU64() : r.readU32();
            channels.add(_RawPsdChannelInfo(id: chId, dataLength: chLen));
          }

          final blendSig = r.readAscii(4);
          if (blendSig != '8BIM') {
            warnings.add('Layer #$i had unexpected blend signature "$blendSig".');
          }
          final blendKey = r.readAscii(4);
          final opacityByte = r.readU8();
          final clipping = r.readU8();
          final flags = r.readU8();
          r.skip(1); // filler byte

          final extraLen = r.readU32();
          final extraEnd = (r.pos + extraLen).clamp(0, layerInfoEnd);

          // 1) Layer Mask Data
          int maskTop = 0, maskLeft = 0, maskBottom = 0, maskRight = 0;
          int maskDefaultColor = 255;
          int maskFlags = 0;
          bool hasMask = false;
          if (r.pos + 4 <= extraEnd) {
            final maskDataLen = r.readU32();
            final maskEnd = (r.pos + maskDataLen).clamp(0, extraEnd);
            if (maskDataLen >= 20 && r.pos + 18 <= maskEnd) {
              maskTop = r.readI32();
              maskLeft = r.readI32();
              maskBottom = r.readI32();
              maskRight = r.readI32();
              maskDefaultColor = r.readU8();
              maskFlags = r.readU8();
              hasMask = true;
            }
            r.pos = maskEnd;
          }

          // 2) Layer Blending Ranges
          if (r.pos + 4 <= extraEnd) {
            final brLen = r.readU32();
            r.pos = (r.pos + brLen).clamp(0, extraEnd);
          }

          // 3) Pascal String Layer Name (padded to multiple of 4 bytes)
          String layerName = 'Layer ${i + 1}';
          if (r.pos < extraEnd) {
            final nameLen = r.readU8();
            final avail = math.min(nameLen, extraEnd - r.pos);
            if (avail > 0) {
              final nb = r.readBytes(avail);
              final decoded = latin1.decode(nb, allowInvalid: true).trim();
              if (decoded.isNotEmpty) layerName = decoded;
            }
            final pad = (4 - ((1 + nameLen) % 4)) % 4;
            r.pos = (r.pos + pad).clamp(0, extraEnd);
          }

          // 4) Additional Layer Information Tagged Blocks (luni, lsct, lsdk, TySh, SoCo, lfx2, iOpa...)
          int sectionDividerType = 0; // 1=open folder, 2=closed folder, 3=bounding end
          PsdTextData? textData;
          int? solidColorVal;
          PsdLayerFx fx = const PsdLayerFx();
          int fillOpacityByte = 255;

          while (r.pos + 12 <= extraEnd) {
            final tagSig = r.readAscii(4);
            if (tagSig != '8BIM' && tagSig != '8B64') {
              // Attempt clean 1..3 byte resync if previous block used odd/4-byte padding
              r.pos -= 3;
              bool synced = false;
              for (int step = 0; step < 3 && r.pos + 12 <= extraEnd; step++) {
                final probe = r.peekAscii(4);
                if (probe == '8BIM' || probe == '8B64') {
                  synced = true;
                  break;
                }
                r.pos++;
              }
              if (!synced) break;
              continue;
            }
            final key = r.readAscii(4);
            final use64Len = isPsb && _psbLongBlockKeys.contains(key);
            if (use64Len && r.pos + 8 > extraEnd) break;
            if (!use64Len && r.pos + 4 > extraEnd) break;
            final blockLen = use64Len ? r.readU64() : r.readU32();
            final blockStart = r.pos;
            final blockEnd = (blockStart + blockLen).clamp(0, extraEnd);

            try {
              if (key == 'luni' && blockLen >= 4) {
                final br = _PsdReader(bytes, blockStart);
                final uName = br.readUnicodeString(blockEnd);
                if (uName.trim().isNotEmpty) layerName = uName.trim();
              } else if ((key == 'lsct' || key == 'lsdk') && blockLen >= 4) {
                final br = _PsdReader(bytes, blockStart);
                sectionDividerType = br.readU32();
              } else if (key == 'iOpa' && blockLen >= 1) {
                fillOpacityByte = bytes[blockStart];
              } else if (key == 'SoCo' && blockLen >= 16) {
                final br = _PsdReader(bytes, blockStart);
                solidColorVal = _parseSolidColorDescriptor(br, blockEnd);
              } else if (key == 'TySh' && blockLen >= 60) {
                final br = _PsdReader(bytes, blockStart);
                textData = _parseTyShBlock(br, blockEnd);
              } else if (key == 'lfx2' && blockLen >= 16) {
                final br = _PsdReader(bytes, blockStart);
                fx = _parseLfx2Block(br, blockEnd);
              }
            } catch (_) {
              // Never let one exotic Photoshop block abort parsing the rest of the document
            }

            r.pos = blockEnd;
            if (blockLen.isOdd && r.pos < extraEnd) {
              r.pos++;
            }
          }

          r.pos = extraEnd;

          // Effective opacity combines Photoshop Opacity & Fill Opacity cleanly
          final effOpacity = ((opacityByte / 255.0) * (fillOpacityByte / 255.0))
              .clamp(0.0, 1.0);

          rawRecords.add(_RawPsdLayerRecord(
            index: i,
            name: layerName,
            top: top,
            left: left,
            bottom: bottom,
            right: right,
            channels: channels,
            blendModeId: _mapBlendMode(blendKey),
            opacity: effOpacity,
            clippedToBelow: clipping == 1,
            visible: (flags & 0x02) == 0, // Bit 1 set means HIDDEN in PSD!
            locked: (flags & 0x01) != 0,
            hasMask: hasMask,
            maskTop: maskTop,
            maskLeft: maskLeft,
            maskBottom: maskBottom,
            maskRight: maskRight,
            maskDefaultColor: maskDefaultColor,
            maskFlags: maskFlags,
            sectionDividerType: sectionDividerType,
            textData: textData,
            solidColorValue: solidColorVal,
            fx: fx,
          ));
        }

        // 4B. Read Channel Image Data for every layer in exact record order!
        for (final rec in rawRecords) {
          final w = math.max(0, rec.right - rec.left);
          final h = math.max(0, rec.bottom - rec.top);
          final maskW = math.max(0, rec.maskRight - rec.maskLeft);
          final maskH = math.max(0, rec.maskBottom - rec.maskTop);

          final decodedChannels = <int, Uint8List>{};
          for (final ch in rec.channels) {
            final chStart = r.pos;
            final chEnd = (chStart + ch.dataLength).clamp(0, layerInfoEnd);
            if (ch.dataLength >= 2 && chStart + 2 <= chEnd) {
              final targetW = ch.id == -2 ? maskW : w;
              final targetH = ch.id == -2 ? maskH : h;
              if (targetW > 0 && targetH > 0) {
                try {
                  final plane = _decodeChannelPlane(
                    bytes,
                    chStart,
                    chEnd,
                    targetW,
                    targetH,
                    depth,
                    isPsb: isPsb,
                  );
                  if (plane != null) {
                    decodedChannels[ch.id] = plane;
                  }
                } catch (_) {}
              }
            }
            r.pos = chEnd;
          }

          // Assemble RGBA8888 bitmap for raster layers (and masked Solid Color layers!)
          if (rec.sectionDividerType == 0) {
            if (w > 0 && h > 0 && decodedChannels.isNotEmpty) {
              final rgba = _assembleRgba(
                w: w,
                h: h,
                colorMode: colorMode,
                palette: palette,
                channels: decodedChannels,
              );
              if (rec.hasMask && (rec.maskFlags & 0x02) == 0) {
                final relMask = (rec.maskFlags & 0x01) != 0;
                _applyUserMaskToRgba(
                  rgba: rgba,
                  layerLeft: rec.left,
                  layerTop: rec.top,
                  layerW: w,
                  layerH: h,
                  maskPlane: decodedChannels[-2],
                  maskLeft: relMask ? (rec.left + rec.maskLeft) : rec.maskLeft,
                  maskTop: relMask ? (rec.top + rec.maskTop) : rec.maskTop,
                  maskW: maskW,
                  maskH: maskH,
                  maskDefaultColor: rec.maskDefaultColor,
                  maskInverted: (rec.maskFlags & 0x04) != 0,
                );
              }
              rec.rgbaPixels = rgba;
            } else if (rec.solidColorValue != null &&
                rec.hasMask &&
                (rec.maskFlags & 0x02) == 0 &&
                decodedChannels[-2] != null &&
                maskW > 0 &&
                maskH > 0) {
              // Masked Solid Color fill layer (super common in Freepik PSD templates!)
              final sc = rec.solidColorValue!;
              final sr = (sc >> 16) & 0xFF;
              final sg = (sc >> 8) & 0xFF;
              final sb = sc & 0xFF;
              final maskPlane = decodedChannels[-2]!;
              final inv = (rec.maskFlags & 0x04) != 0;
              final rgba = Uint8List(maskW * maskH * 4);
              for (int i = 0; i < maskW * maskH; i++) {
                final mv = inv ? (255 - maskPlane[i]) : maskPlane[i];
                final o = i * 4;
                rgba[o] = sr;
                rgba[o + 1] = sg;
                rgba[o + 2] = sb;
                rgba[o + 3] = mv;
              }
              final relMask = (rec.maskFlags & 0x01) != 0;
              rec.overrideLeft = relMask ? (rec.left + rec.maskLeft) : rec.maskLeft;
              rec.overrideTop = relMask ? (rec.top + rec.maskTop) : rec.maskTop;
              rec.overrideW = maskW;
              rec.overrideH = maskH;
              rec.rgbaPixels = rgba;
            }
          }
        }
      }
    }

    // -------------------------------------------------------------------------
    // 5. RECONSTRUCT HIERARCHY (GROUPS + LEAF LAYERS IN BOTTOM-TO-TOP ORDER)
    // -------------------------------------------------------------------------
    final outLayers = <PsdParsedLayer>[];
    if (rawRecords.isNotEmpty) {
      // Scan TOP-TO-BOTTOM (Photoshop display order) to track nested group stack accurately
      final groupStack = <_ActivePsdGroup>[];
      final topDownOutput = <PsdParsedLayer>[];
      int idCounter = 1;

      for (int idx = rawRecords.length - 1; idx >= 0; idx--) {
        final rec = rawRecords[idx];
        final div = rec.sectionDividerType;

        if (div == 1 || div == 2) {
          // Entering a Group Folder (top header in top-to-bottom scan)
          final parent = groupStack.isNotEmpty ? groupStack.last : null;
          final grpId = 'psd_grp_${idCounter++}';
          final fullName =
              parent != null ? '${parent.name} / ${rec.name}' : rec.name;
          final effVis = (parent == null ? true : parent.effectiveVisible) && rec.visible;
          final effOpac = (parent == null ? 1.0 : parent.effectiveOpacity) * rec.opacity;
          final grp = _ActivePsdGroup(
            id: grpId,
            name: fullName,
            effectiveVisible: effVis,
            effectiveOpacity: effOpac,
          );
          groupStack.add(grp);
          topDownOutput.add(PsdParsedLayer(
            id: grpId,
            name: fullName,
            kind: 'group',
            visible: effVis,
            locked: rec.locked,
            opacity: effOpac.clamp(0.0, 1.0),
            blendModeId: rec.blendModeId,
            clippedToBelow: false,
            groupId: null,
            groupExpanded: div == 1,
            left: 0,
            top: 0,
            width: docWidth,
            height: docHeight,
          ));
          continue;
        }

        if (div == 3) {
          // Exiting current Group Folder (`</Layer group>` sentinel)
          if (groupStack.isNotEmpty) groupStack.removeLast();
          continue;
        }

        final activeGrp = groupStack.isNotEmpty ? groupStack.last : null;
        final effLeft = rec.overrideLeft ?? rec.left;
        final effTop = rec.overrideTop ?? rec.top;
        final effW = rec.overrideW ?? math.max(0, rec.right - rec.left);
        final effH = rec.overrideH ?? math.max(0, rec.bottom - rec.top);

        // Editable Text Layer (`TySh`)
        if (rec.textData != null && rec.textData!.text.trim().isNotEmpty) {
          topDownOutput.add(PsdParsedLayer(
            id: 'psd_txt_${idCounter++}',
            name: rec.name,
            kind: 'text',
            visible: rec.visible,
            locked: rec.locked,
            opacity: rec.opacity,
            blendModeId: rec.blendModeId,
            clippedToBelow: rec.clippedToBelow,
            groupId: activeGrp?.id,
            left: effLeft,
            top: effTop,
            width: effW > 0 ? effW : (docWidth * 0.6).round(),
            height: effH > 0 ? effH : 120,
            textData: rec.textData,
            rgbaPixels: rec.rgbaPixels, // Keep fallback pixels just in case
            fx: rec.fx,
          ));
          continue;
        }

        // Rasterized Image Layer (or Masked Solid Color Layer)
        if (rec.rgbaPixels != null && effW > 0 && effH > 0) {
          topDownOutput.add(PsdParsedLayer(
            id: 'psd_img_${idCounter++}',
            name: rec.name,
            kind: 'image',
            visible: rec.visible,
            locked: rec.locked,
            opacity: rec.opacity,
            blendModeId: rec.blendModeId,
            clippedToBelow: rec.clippedToBelow,
            groupId: activeGrp?.id,
            left: effLeft,
            top: effTop,
            width: effW,
            height: effH,
            rgbaPixels: rec.rgbaPixels,
            fx: rec.fx,
          ));
          continue;
        }

        // Unmasked Full-Canvas Solid Color Fill Layer (`SoCo`)
        if (rec.solidColorValue != null) {
          topDownOutput.add(PsdParsedLayer(
            id: 'psd_col_${idCounter++}',
            name: rec.name,
            kind: 'solid_color',
            visible: rec.visible,
            locked: rec.locked,
            opacity: rec.opacity,
            blendModeId: rec.blendModeId,
            clippedToBelow: rec.clippedToBelow,
            groupId: activeGrp?.id,
            left: 0,
            top: 0,
            width: docWidth,
            height: docHeight,
            solidColorValue: rec.solidColorValue,
            fx: rec.fx,
          ));
        }
      }

      // Reverse top-down list into bottom-to-top order (so group headers sit above their children in _layers!)
      for (int k = topDownOutput.length - 1; k >= 0; k--) {
        outLayers.add(topDownOutput[k]);
      }
    }

    // -------------------------------------------------------------------------
    // 6. COMPOSITE MERGED IMAGE FALLBACK (for Flattened / 0-Layer PSDs!)
    // -------------------------------------------------------------------------
    final hasAnyDrawable = outLayers.any((l) => l.kind != 'group');
    if (!hasAnyDrawable) {
      r.pos = layerMaskSectionEnd;
      if (r.pos + 2 <= bytes.length) {
        final mergedRgba = _decodeMergedImageData(
          bytes,
          r.pos,
          docWidth,
          docHeight,
          docChannels,
          depth,
          colorMode,
          palette,
          isPsb: isPsb,
        );
        if (mergedRgba != null) {
          outLayers.add(PsdParsedLayer(
            id: 'psd_bg_merged',
            name: 'Background (Merged PSD)',
            kind: 'image',
            visible: true,
            locked: false,
            opacity: 1.0,
            blendModeId: 'normal',
            clippedToBelow: false,
            left: 0,
            top: 0,
            width: docWidth,
            height: docHeight,
            rgbaPixels: mergedRgba,
          ));
          warnings.add('PSD contained flattened image data only (imported as Background layer).');
        }
      }
    }

    return PsdParsedDocument(
      width: docWidth,
      height: docHeight,
      depth: depth,
      colorMode: colorMode,
      isPsb: isPsb,
      layers: outLayers,
      warnings: warnings,
    );
  }

  static const Set<String> _psbLongBlockKeys = {
    'LMsk',
    'Lr16',
    'Lr32',
    'Layr',
    'Mt16',
    'Mt32',
    'Mtrn',
    'Alph',
    'FMsk',
    'lnk2',
    'FEid',
    'FXid',
    'PxSD',
  };

  static String _mapBlendMode(String key) => switch (key) {
        'mul ' => 'multiply',
        'scrn' => 'screen',
        'over' => 'overlay',
        'dark' => 'darken',
        'lite' => 'lighten',
        'sLit' => 'softLight',
        'diff' => 'difference',
        'lddg' || 'lLit' => 'plus',
        _ => 'normal',
      };

  // ===========================================================================
  // CHANNEL DECOMPRESSION (Raw / RLE PackBits / ZIP / ZIP + Horizontal Predict)
  // ===========================================================================
  static Uint8List? _decodeChannelPlane(
    Uint8List bytes,
    int start,
    int end,
    int w,
    int h,
    int depth, {
    required bool isPsb,
  }) {
    if (start + 2 > end || w <= 0 || h <= 0) return null;
    final comp = (bytes[start] << 8) | bytes[start + 1];
    final bpp = depth == 16 ? 2 : (depth == 32 ? 4 : 1);
    final rowBytes = depth == 1 ? ((w + 7) >> 3) : w * bpp;
    final expectedLen = rowBytes * h;
    int pos = start + 2;

    Uint8List rawPlane;
    if (comp == 0) {
      // Raw Uncompressed
      final avail = math.min(expectedLen, math.max(0, end - pos));
      rawPlane = Uint8List(expectedLen);
      rawPlane.setRange(0, avail, bytes, pos);
    } else if (comp == 1) {
      // RLE PackBits
      final countEntrySize = isPsb ? 4 : 2;
      if (pos + h * countEntrySize > end) return null;
      final rowCounts = Int32List(h);
      for (int y = 0; y < h; y++) {
        if (isPsb) {
          rowCounts[y] = (bytes[pos] << 24) |
              (bytes[pos + 1] << 16) |
              (bytes[pos + 2] << 8) |
              bytes[pos + 3];
          pos += 4;
        } else {
          rowCounts[y] = (bytes[pos] << 8) | bytes[pos + 1];
          pos += 2;
        }
      }
      rawPlane = Uint8List(expectedLen);
      for (int y = 0; y < h; y++) {
        final rc = rowCounts[y];
        final rowEnd = (pos + rc).clamp(pos, end);
        _decodePackBitsRow(bytes, pos, rowEnd, rawPlane, y * rowBytes, rowBytes);
        pos = rowEnd;
      }
    } else if (comp == 2 || comp == 3) {
      // ZIP (2 = no prediction, 3 = horizontal difference prediction)
      if (pos >= end) return null;
      final compressed = Uint8List.sublistView(bytes, pos, end);
      List<int> decodedZip;
      try {
        decodedZip = ZLibDecoder().convert(compressed);
      } catch (_) {
        decodedZip = ZLibDecoder(raw: true).convert(compressed);
      }
      final inflated = Uint8List.fromList(decodedZip);
      if (inflated.length < expectedLen) {
        rawPlane = Uint8List(expectedLen);
        rawPlane.setRange(0, inflated.length, inflated);
      } else {
        rawPlane = inflated;
      }
      if (comp == 3) {
        if (depth == 8) {
          for (int y = 0; y < h; y++) {
            final rowOff = y * rowBytes;
            for (int x = 1; x < rowBytes; x++) {
              rawPlane[rowOff + x] =
                  (rawPlane[rowOff + x] + rawPlane[rowOff + x - 1]) & 0xFF;
            }
          }
        } else if (depth == 16) {
          for (int y = 0; y < h; y++) {
            final rowOff = y * rowBytes;
            for (int x = 2; x < rowBytes; x += 2) {
              final prev = (rawPlane[rowOff + x - 2] << 8) | rawPlane[rowOff + x - 1];
              final cur = (rawPlane[rowOff + x] << 8) | rawPlane[rowOff + x + 1];
              final sum = (prev + cur) & 0xFFFF;
              rawPlane[rowOff + x] = (sum >> 8) & 0xFF;
              rawPlane[rowOff + x + 1] = sum & 0xFF;
            }
          }
        }
      }
    } else {
      return null;
    }

    return _normalizePlaneTo8Bit(rawPlane, w, h, depth);
  }

  static Uint8List _normalizePlaneTo8Bit(
      Uint8List raw, int w, int h, int depth) {
    final total = w * h;
    if (depth == 8) {
      return raw.length == total ? raw : Uint8List.sublistView(raw, 0, math.min(total, raw.length));
    }
    final out = Uint8List(total);
    if (depth == 16) {
      for (int i = 0; i < total && i * 2 < raw.length; i++) {
        out[i] = raw[i * 2]; // Big-endian high byte = 8-bit equivalent
      }
    } else if (depth == 1) {
      final rowBytes = (w + 7) >> 3;
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final byteIdx = y * rowBytes + (x >> 3);
          if (byteIdx < raw.length) {
            final bit = (raw[byteIdx] >> (7 - (x & 7))) & 1;
            out[y * w + x] = bit == 0 ? 255 : 0;
          }
        }
      }
    } else if (depth == 32) {
      final bd = ByteData.sublistView(raw);
      for (int i = 0; i < total && i * 4 + 4 <= raw.length; i++) {
        final f = bd.getFloat32(i * 4, Endian.big);
        final v = f.isFinite ? (math.pow(f.clamp(0.0, 1.0), 1.0 / 2.2) * 255.0).round() : 0;
        out[i] = v.clamp(0, 255);
      }
    }
    return out;
  }

  static void _decodePackBitsRow(
    Uint8List src,
    int srcStart,
    int srcEnd,
    Uint8List dst,
    int dstOff,
    int dstLen,
  ) {
    int sp = srcStart;
    int dp = 0;
    while (sp < srcEnd && dp < dstLen) {
      int n = src[sp++];
      if (n >= 128) n -= 256; // signed int8
      if (n >= 0) {
        final count = n + 1;
        for (int k = 0; k < count && sp < srcEnd && dp < dstLen; k++) {
          dst[dstOff + dp++] = src[sp++];
        }
      } else if (n != -128) {
        final count = 1 - n;
        if (sp >= srcEnd) break;
        final val = src[sp++];
        for (int k = 0; k < count && dp < dstLen; k++) {
          dst[dstOff + dp++] = val;
        }
      }
    }
  }

  /// Combines per-channel 8-bit planes into packed RGBA8888 bytes
  static Uint8List _assembleRgba({
    required int w,
    required int h,
    required int colorMode,
    required Uint8List? palette,
    required Map<int, Uint8List> channels,
  }) {
    final total = w * h;
    final rgba = Uint8List(total * 4);
    final ch0 = channels[0];
    final ch1 = channels[1];
    final ch2 = channels[2];
    final ch3 = channels[3];
    final chA = channels[-1];

    if (colorMode == 4 && ch0 != null && ch1 != null && ch2 != null && ch3 != null) {
      // CMYK (Photoshop stores inverted 0=100% ink, 255=0% ink)
      for (int i = 0; i < total; i++) {
        final c = ch0[i];
        final m = ch1[i];
        final y = ch2[i];
        final k = ch3[i];
        final o = i * 4;
        rgba[o] = (c * k) ~/ 255;
        rgba[o + 1] = (m * k) ~/ 255;
        rgba[o + 2] = (y * k) ~/ 255;
        rgba[o + 3] = chA != null ? chA[i] : 255;
      }
    } else if (colorMode == 1 || (ch0 != null && ch1 == null && ch2 == null)) {
      // Grayscale
      for (int i = 0; i < total; i++) {
        final g = ch0 != null ? ch0[i] : 0;
        final o = i * 4;
        rgba[o] = g;
        rgba[o + 1] = g;
        rgba[o + 2] = g;
        rgba[o + 3] = chA != null ? chA[i] : 255;
      }
    } else if (colorMode == 2 && ch0 != null && palette != null && palette.length >= 768) {
      // Indexed Palette (256 R, 256 G, 256 B)
      for (int i = 0; i < total; i++) {
        final idx = ch0[i];
        final o = i * 4;
        rgba[o] = palette[idx];
        rgba[o + 1] = palette[256 + idx];
        rgba[o + 2] = palette[512 + idx];
        rgba[o + 3] = chA != null ? chA[i] : 255;
      }
    } else {
      // Standard RGB
      for (int i = 0; i < total; i++) {
        final o = i * 4;
        rgba[o] = ch0 != null ? ch0[i] : 0;
        rgba[o + 1] = ch1 != null ? ch1[i] : 0;
        rgba[o + 2] = ch2 != null ? ch2[i] : 0;
        rgba[o + 3] = chA != null ? chA[i] : 255;
      }
    }
    return rgba;
  }

  /// Multiplies a Photoshop user-supplied layer mask (`channelId == -2`) directly onto [rgba] alpha
  static void _applyUserMaskToRgba({
    required Uint8List rgba,
    required int layerLeft,
    required int layerTop,
    required int layerW,
    required int layerH,
    required Uint8List? maskPlane,
    required int maskLeft,
    required int maskTop,
    required int maskW,
    required int maskH,
    required int maskDefaultColor,
    required bool maskInverted,
  }) {
    final defVal = maskInverted ? (255 - maskDefaultColor) : maskDefaultColor;
    for (int ly = 0; ly < layerH; ly++) {
      final dy = layerTop + ly;
      final my = dy - maskTop;
      final inY = maskPlane != null && my >= 0 && my < maskH;
      final rowOff = ly * layerW;
      for (int lx = 0; lx < layerW; lx++) {
        int mv = defVal;
        if (inY) {
          final mx = (layerLeft + lx) - maskLeft;
          if (mx >= 0 && mx < maskW) {
            final rawM = maskPlane[my * maskW + mx];
            mv = maskInverted ? (255 - rawM) : rawM;
          }
        }
        final aIdx = (rowOff + lx) * 4 + 3;
        rgba[aIdx] = (rgba[aIdx] * mv) ~/ 255;
      }
    }
  }

  /// Decodes the final Merged Image Data section for flattened PSDs (0 layers)
  static Uint8List? _decodeMergedImageData(
    Uint8List bytes,
    int start,
    int w,
    int h,
    int channelCount,
    int depth,
    int colorMode,
    Uint8List? palette, {
    required bool isPsb,
  }) {
    if (start + 2 > bytes.length || w <= 0 || h <= 0 || channelCount <= 0) {
      return null;
    }
    final comp = (bytes[start] << 8) | bytes[start + 1];
    final bpp = depth == 16 ? 2 : (depth == 32 ? 4 : 1);
    final rowBytes = depth == 1 ? ((w + 7) >> 3) : w * bpp;
    final planeBytes = rowBytes * h;
    int pos = start + 2;

    final planes = <int, Uint8List>{};
    final useCh = math.min(channelCount, 5);

    if (comp == 0) {
      for (int c = 0; c < useCh; c++) {
        final avail = math.min(planeBytes, math.max(0, bytes.length - pos));
        final raw = Uint8List(planeBytes);
        raw.setRange(0, avail, bytes, pos);
        pos += planeBytes;
        planes[_mergedChannelId(c, colorMode)] =
            _normalizePlaneTo8Bit(raw, w, h, depth);
      }
    } else if (comp == 1) {
      final entrySize = isPsb ? 4 : 2;
      final totalRows = channelCount * h;
      if (pos + totalRows * entrySize > bytes.length) return null;
      final counts = Int32List(totalRows);
      for (int i = 0; i < totalRows; i++) {
        if (isPsb) {
          counts[i] = (bytes[pos] << 24) |
              (bytes[pos + 1] << 16) |
              (bytes[pos + 2] << 8) |
              bytes[pos + 3];
          pos += 4;
        } else {
          counts[i] = (bytes[pos] << 8) | bytes[pos + 1];
          pos += 2;
        }
      }
      for (int c = 0; c < channelCount; c++) {
        final raw = c < useCh ? Uint8List(planeBytes) : null;
        for (int y = 0; y < h; y++) {
          final rc = counts[c * h + y];
          final rowEnd = (pos + rc).clamp(pos, bytes.length);
          if (raw != null) {
            _decodePackBitsRow(bytes, pos, rowEnd, raw, y * rowBytes, rowBytes);
          }
          pos = rowEnd;
        }
        if (raw != null) {
          planes[_mergedChannelId(c, colorMode)] =
              _normalizePlaneTo8Bit(raw, w, h, depth);
        }
      }
    } else {
      return null;
    }

    return _assembleRgba(
      w: w,
      h: h,
      colorMode: colorMode,
      palette: palette,
      channels: planes,
    );
  }

  /// Converts straight-alpha RGBA8888 bytes to premultiplied RGBA8888 required by Flutter's `ui.ImageDescriptor.raw`.
  static Uint8List premultiplyRgba(Uint8List straightRgba) {
    final out = Uint8List(straightRgba.length);
    for (int i = 0; i + 3 < straightRgba.length; i += 4) {
      final a = straightRgba[i + 3];
      if (a == 255) {
        out[i] = straightRgba[i];
        out[i + 1] = straightRgba[i + 1];
        out[i + 2] = straightRgba[i + 2];
        out[i + 3] = 255;
      } else if (a == 0) {
        // Zero RGB on fully transparent pixels to prevent Skia additive halo artifacts
        out[i] = 0;
        out[i + 1] = 0;
        out[i + 2] = 0;
        out[i + 3] = 0;
      } else {
        out[i] = (straightRgba[i] * a + 127) ~/ 255;
        out[i + 1] = (straightRgba[i + 1] * a + 127) ~/ 255;
        out[i + 2] = (straightRgba[i + 2] * a + 127) ~/ 255;
        out[i + 3] = a;
      }
    }
    return out;
  }

  static int _mergedChannelId(int idx, int colorMode) {
    if (colorMode == 1 && idx == 1) return -1; // Grayscale + Alpha
    if (colorMode == 3 && idx == 3) return -1; // RGB + Alpha
    if (colorMode == 4 && idx == 4) return -1; // CMYK + Alpha
    return idx;
  }

  // ===========================================================================
  // PHOTOSHOP DESCRIPTOR PARSER (for `TySh`, `SoCo`, `lfx2`)
  // ===========================================================================
  static int? _parseSolidColorDescriptor(_PsdReader r, int end) {
    if (r.pos + 4 > end) return null;
    r.readU32(); // descriptor version (16)
    final desc = _readDescriptor(r, end);
    final clr = desc['Clr '];
    if (clr is Map<String, dynamic>) {
      return _colorFromDescriptorMap(clr);
    }
    return null;
  }

  static int _colorFromDescriptorMap(Map<String, dynamic> clr, [int fallback = 0xFFFFFFFF]) {
    if (clr.containsKey('Rd  ') || clr.containsKey('Grn ') || clr.containsKey('Bl  ')) {
      final red = ((clr['Rd  '] as num?)?.round() ?? 255).clamp(0, 255);
      final grn = ((clr['Grn '] as num?)?.round() ?? 255).clamp(0, 255);
      final blu = ((clr['Bl  '] as num?)?.round() ?? 255).clamp(0, 255);
      return (0xFF << 24) | (red << 16) | (grn << 8) | blu;
    }
    if (clr.containsKey('Cyn ') && clr.containsKey('Mgnt')) {
      final c = ((clr['Cyn '] as num?)?.toDouble() ?? 0) / 100.0;
      final m = ((clr['Mgnt'] as num?)?.toDouble() ?? 0) / 100.0;
      final y = ((clr['Ylw '] as num?)?.toDouble() ?? 0) / 100.0;
      final k = ((clr['Blck'] as num?)?.toDouble() ?? 0) / 100.0;
      final red = ((1.0 - c) * (1.0 - k) * 255.0).round().clamp(0, 255);
      final grn = ((1.0 - m) * (1.0 - k) * 255.0).round().clamp(0, 255);
      final blu = ((1.0 - y) * (1.0 - k) * 255.0).round().clamp(0, 255);
      return (0xFF << 24) | (red << 16) | (grn << 8) | blu;
    }
    if (clr.containsKey('Gry ')) {
      final g = ((100.0 - ((clr['Gry '] as num?)?.toDouble() ?? 0)) * 2.55)
          .round()
          .clamp(0, 255);
      return (0xFF << 24) | (g << 16) | (g << 8) | g;
    }
    return fallback;
  }

  static PsdTextData? _parseTyShBlock(_PsdReader r, int end) {
    if (r.pos + 56 > end) return null;
    final ver = r.readU16();
    if (ver != 1) return null;
    // 6x float64 transform matrix: xx, xy, yx, yy, tx, ty
    final xx = r.readF64();
    final xy = r.readF64();
    final yx = r.readF64();
    final yy = r.readF64();
    r.readF64(); // tx
    r.readF64(); // ty
    final scaleY = math.sqrt(yx * yx + yy * yy);
    final scaleX = math.sqrt(xx * xx + xy * xy);
    final effScale = (scaleY > 0.01 ? scaleY : (scaleX > 0.01 ? scaleX : 1.0))
        .clamp(0.05, 30.0);

    final textVer = r.readU16(); // usually 50
    if (textVer != 50 || r.pos + 4 > end) return null;
    r.readU32(); // descriptor version (16)
    final desc = _readDescriptor(r, end);

    String rawTxt = (desc['Txt '] ?? '').toString();
    rawTxt = rawTxt.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    while (rawTxt.endsWith('\n')) {
      rawTxt = rawTxt.substring(0, rawTxt.length - 1);
    }
    if (rawTxt.trim().isEmpty) return null;

    double fontSize = 48.0 * effScale;
    int colorVal = 0xFFFFFFFF;
    String fontName = 'Segoe UI';
    int alignIdx = 0;
    bool isBold = false;
    bool isItalic = false;
    double letterSpacing = 0.0;
    double lineHeight = 1.2;

    final eng = desc['EngineData'];
    if (eng is Uint8List && eng.isNotEmpty) {
      final engStr = latin1.decode(eng, allowInvalid: true);

      // Extract FontSize
      final fsMatch = RegExp(r'/FontSize\s+([0-9]+\.?[0-9]*)').firstMatch(engStr);
      if (fsMatch != null) {
        final rawFs = double.tryParse(fsMatch.group(1)!) ?? 48.0;
        fontSize = (rawFs * effScale).clamp(8.0, 900.0);
      }

      // Extract Leading (Line height)
      final autoLead = RegExp(r'/AutoLeading\s+false').hasMatch(engStr);
      if (autoLead) {
        final leadMatch = RegExp(r'/Leading\s+([0-9]+\.?[0-9]*)').firstMatch(engStr);
        if (leadMatch != null) {
          final rawLead = double.tryParse(leadMatch.group(1)!) ?? 0.0;
          if (rawLead > 1.0 && fontSize > 1.0) {
            lineHeight = ((rawLead * effScale) / fontSize).clamp(0.6, 3.0);
          }
        }
      }

      // Extract Tracking (Character spacing in 1/1000 em)
      final trkMatch = RegExp(r'/Tracking\s+(-?[0-9]+\.?[0-9]*)').firstMatch(engStr);
      if (trkMatch != null) {
        final rawTrk = double.tryParse(trkMatch.group(1)!) ?? 0.0;
        letterSpacing = ((rawTrk / 1000.0) * fontSize).clamp(-60.0, 120.0);
      }

      // Extract Justification (0=Left, 1=Right, 2=Center)
      final jMatch = RegExp(r'/Justification\s+([0-9]+)').firstMatch(engStr);
      if (jMatch != null) {
        final jv = int.tryParse(jMatch.group(1)!) ?? 0;
        if (jv == 1) {
          alignIdx = 1; // right
        } else if (jv == 2) {
          alignIdx = 2; // center
        } else {
          alignIdx = 0; // left
        }
      }

      // Extract FillColor (/FillColor << /Type 1 /Values [ a r g b ] >>)
      final fcMatch = RegExp(
        r'/FillColor[\s\S]{0,120}?/Values\s*\[\s*([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s*\]',
      ).firstMatch(engStr);
      if (fcMatch != null) {
        final a = ((double.tryParse(fcMatch.group(1)!) ?? 1.0) * 255).round().clamp(0, 255);
        final cr = ((double.tryParse(fcMatch.group(2)!) ?? 1.0) * 255).round().clamp(0, 255);
        final cg = ((double.tryParse(fcMatch.group(3)!) ?? 1.0) * 255).round().clamp(0, 255);
        final cb = ((double.tryParse(fcMatch.group(4)!) ?? 1.0) * 255).round().clamp(0, 255);
        colorVal = (a << 24) | (cr << 16) | (cg << 8) | cb;
      }

      // Extract Font Name from /FontSet ... /Name (UTF-16BE BOM or ASCII)
      final fontSetIdx = engStr.indexOf('/FontSet');
      if (fontSetIdx != -1) {
        final nameIdx = engStr.indexOf('/Name', fontSetIdx);
        if (nameIdx != -1) {
          final openParen = engStr.indexOf('(', nameIdx);
          if (openParen != -1 && openParen - nameIdx < 20) {
            final extracted = _extractPdfParenString(eng, openParen + 1);
            if (extracted.trim().isNotEmpty) {
              fontName = extracted.trim();
            }
          }
        }
      }

      final fnLow = fontName.toLowerCase();
      isBold = fnLow.contains('bold') ||
          fnLow.contains('black') ||
          fnLow.contains('heavy') ||
          fnLow.contains('extrabold') ||
          RegExp(r'/FauxBold\s+true').hasMatch(engStr);
      isItalic = fnLow.contains('italic') ||
          fnLow.contains('oblique') ||
          RegExp(r'/FauxItalic\s+true').hasMatch(engStr);
    }

    return PsdTextData(
      text: rawTxt,
      fontName: fontName,
      fontSize: fontSize,
      colorValue: colorVal,
      alignIndex: alignIdx,
      isBold: isBold,
      isItalic: isItalic,
      letterSpacing: letterSpacing,
      lineHeight: lineHeight,
    );
  }

  static String _extractPdfParenString(Uint8List bytes, int start) {
    final buf = <int>[];
    int p = start;
    while (p < bytes.length && buf.length < 256) {
      final b = bytes[p++];
      if (b == 0x5C && p < bytes.length) {
        // Escaped byte in PostScript string
        buf.add(bytes[p++]);
        continue;
      }
      if (b == 0x29) break; // ')'
      buf.add(b);
    }
    if (buf.length >= 2 && buf[0] == 0xFE && buf[1] == 0xFF) {
      final units = <int>[];
      for (int i = 2; i + 1 < buf.length; i += 2) {
        final u = (buf[i] << 8) | buf[i + 1];
        if (u != 0) units.add(u);
      }
      return String.fromCharCodes(units);
    }
    return latin1.decode(buf, allowInvalid: true);
  }

  static PsdLayerFx _parseLfx2Block(_PsdReader r, int end) {
    if (r.pos + 8 > end) return const PsdLayerFx();
    r.readU32(); // object effects version (0)
    r.readU32(); // descriptor version (16)
    final root = _readDescriptor(r, end);
    if (root['masterFXSwitch'] == false) return const PsdLayerFx();

    bool dsEn = false;
    int dsCol = 0xFF000000;
    double dsOpac = 0.65, dsBlur = 16.0, dsOx = 0.0, dsOy = 8.0;
    final drSh = root['DrSh'];
    if (drSh is Map<String, dynamic> && drSh['enab'] == true) {
      dsEn = true;
      if (drSh['Clr '] is Map<String, dynamic>) {
        dsCol = _colorFromDescriptorMap(drSh['Clr '] as Map<String, dynamic>, 0xFF000000);
      }
      dsOpac = (((drSh['Opct'] as num?)?.toDouble() ?? 65.0) / 100.0).clamp(0.05, 1.0);
      dsBlur = ((drSh['blur'] as num?)?.toDouble() ?? 16.0).clamp(0.0, 120.0);
      final dist = ((drSh['Dstn'] as num?)?.toDouble() ?? 8.0).clamp(0.0, 120.0);
      final angDeg = (drSh['lagl'] as num?)?.toDouble() ?? 120.0;
      final rad = angDeg * math.pi / 180.0;
      dsOx = -math.cos(rad) * dist;
      dsOy = math.sin(rad) * dist;
    }

    bool stEn = false;
    int stCol = 0xFFFFFFFF;
    double stW = 4.0;
    final frFx = root['FrFX'];
    if (frFx is Map<String, dynamic> && frFx['enab'] == true) {
      stEn = true;
      if (frFx['Clr '] is Map<String, dynamic>) {
        stCol = _colorFromDescriptorMap(frFx['Clr '] as Map<String, dynamic>, 0xFFFFFFFF);
      }
      stW = ((frFx['Sz  '] as num?)?.toDouble() ?? 4.0).clamp(1.0, 50.0);
    }

    bool coEn = false;
    int coCol = 0xFF3B82F6;
    double coOpac = 0.75;
    final soFi = root['SoFi'];
    if (soFi is Map<String, dynamic> && soFi['enab'] == true) {
      coEn = true;
      if (soFi['Clr '] is Map<String, dynamic>) {
        coCol = _colorFromDescriptorMap(soFi['Clr '] as Map<String, dynamic>, 0xFF3B82F6);
      }
      coOpac = (((soFi['Opct'] as num?)?.toDouble() ?? 100.0) / 100.0).clamp(0.05, 1.0);
    }

    bool glEn = false;
    int glCol = 0xFF22D3EE;
    double glBlur = 18.0, glOpac = 0.75;
    final orGl = root['OrGl'];
    if (orGl is Map<String, dynamic> && orGl['enab'] == true) {
      glEn = true;
      if (orGl['Clr '] is Map<String, dynamic>) {
        glCol = _colorFromDescriptorMap(orGl['Clr '] as Map<String, dynamic>, 0xFF22D3EE);
      }
      glBlur = ((orGl['blur'] as num?)?.toDouble() ?? 18.0).clamp(2.0, 80.0);
      glOpac = (((orGl['Opct'] as num?)?.toDouble() ?? 75.0) / 100.0).clamp(0.05, 1.0);
    }

    return PsdLayerFx(
      dropShadowEnabled: dsEn,
      dropShadowColor: dsCol,
      dropShadowOpacity: dsOpac,
      dropShadowBlur: dsBlur,
      dropShadowOffsetX: dsOx,
      dropShadowOffsetY: dsOy,
      strokeEnabled: stEn,
      strokeColor: stCol,
      strokeWidth: stW,
      colorOverlayEnabled: coEn,
      colorOverlayColor: coCol,
      colorOverlayOpacity: coOpac,
      outerGlowEnabled: glEn,
      outerGlowColor: glCol,
      outerGlowBlur: glBlur,
      outerGlowOpacity: glOpac,
    );
  }

  static String _readIdString(_PsdReader r, int end) {
    if (r.pos + 4 > end) return '';
    final len = r.readU32();
    final actual = len == 0 ? 4 : len;
    if (r.pos + actual > end) {
      r.pos = end;
      return '';
    }
    return r.readAscii(actual);
  }

  static Map<String, dynamic> _readDescriptor(_PsdReader r, int end) {
    final map = <String, dynamic>{};
    if (r.pos + 8 > end) return map;
    r.readUnicodeString(end); // class name
    _readIdString(r, end); // class ID
    if (r.pos + 4 > end) return map;
    final count = r.readU32();
    for (int i = 0; i < count && r.pos + 8 <= end; i++) {
      final key = _readIdString(r, end);
      if (r.pos + 4 > end) break;
      final osType = r.readAscii(4);
      final val = _readDescriptorValue(r, osType, end);
      if (key.isNotEmpty) map[key] = val;
    }
    return map;
  }

  static dynamic _readDescriptorValue(_PsdReader r, String type, int end) {
    if (r.pos > end) return null;
    switch (type) {
      case 'Objc':
      case 'GlbO':
        return _readDescriptor(r, end);
      case 'VlLs':
        if (r.pos + 4 > end) return const [];
        final cnt = r.readU32();
        final list = <dynamic>[];
        for (int i = 0; i < cnt && r.pos + 4 <= end; i++) {
          final itemType = r.readAscii(4);
          list.add(_readDescriptorValue(r, itemType, end));
        }
        return list;
      case 'doub':
        return r.pos + 8 <= end ? r.readF64() : 0.0;
      case 'UntF':
        if (r.pos + 12 > end) return 0.0;
        r.skip(4); // unit key (e.g. '#Pxl', '#Prc', '#Ang')
        return r.readF64();
      case 'TEXT':
        return r.readUnicodeString(end);
      case 'enum':
        _readIdString(r, end); // typeId
        return _readIdString(r, end); // enum value
      case 'long':
        return r.pos + 4 <= end ? r.readI32() : 0;
      case 'comp':
        return r.pos + 8 <= end ? r.readU64() : 0;
      case 'bool':
        return r.pos < end ? r.readU8() != 0 : false;
      case 'tdta':
        if (r.pos + 4 > end) return Uint8List(0);
        final len = r.readU32();
        final avail = math.min(len, math.max(0, end - r.pos));
        return r.readBytes(avail);
      case 'alis':
      case 'Pth ':
        if (r.pos + 4 > end) return null;
        final len = r.readU32();
        r.pos = (r.pos + len).clamp(0, end);
        return null;
      case 'type':
      case 'GlbC':
        r.readUnicodeString(end);
        return _readIdString(r, end);
      case 'obj ':
        if (r.pos + 4 > end) return null;
        final cnt = r.readU32();
        for (int i = 0; i < cnt && r.pos + 4 <= end; i++) {
          final sub = r.readAscii(4);
          if (sub == 'prop') {
            r.readUnicodeString(end);
            _readIdString(r, end);
            _readIdString(r, end);
          } else if (sub == 'Clss') {
            r.readUnicodeString(end);
            _readIdString(r, end);
          } else if (sub == 'Enmr') {
            r.readUnicodeString(end);
            _readIdString(r, end);
            _readIdString(r, end);
            _readIdString(r, end);
          } else if (sub == 'rele') {
            r.readUnicodeString(end);
            _readIdString(r, end);
            r.skip(4);
          } else if (sub == 'Idnt' || sub == 'indx') {
            r.skip(4);
          } else if (sub == 'name') {
            r.readUnicodeString(end);
          } else {
            r.pos = end;
            break;
          }
        }
        return null;
      default:
        // Unknown descriptor OS type — jump to end safely instead of corrupting offsets
        r.pos = end;
        return null;
    }
  }
}

class _RawPsdChannelInfo {
  final int id;
  final int dataLength;
  const _RawPsdChannelInfo({required this.id, required this.dataLength});
}

class _RawPsdLayerRecord {
  final int index;
  final String name;
  final int top;
  final int left;
  final int bottom;
  final int right;
  final List<_RawPsdChannelInfo> channels;
  final String blendModeId;
  final double opacity;
  final bool clippedToBelow;
  final bool visible;
  final bool locked;
  final bool hasMask;
  final int maskTop;
  final int maskLeft;
  final int maskBottom;
  final int maskRight;
  final int maskDefaultColor;
  final int maskFlags;
  final int sectionDividerType;
  final PsdTextData? textData;
  final int? solidColorValue;
  final PsdLayerFx fx;

  Uint8List? rgbaPixels;
  int? overrideLeft;
  int? overrideTop;
  int? overrideW;
  int? overrideH;

  _RawPsdLayerRecord({
    required this.index,
    required this.name,
    required this.top,
    required this.left,
    required this.bottom,
    required this.right,
    required this.channels,
    required this.blendModeId,
    required this.opacity,
    required this.clippedToBelow,
    required this.visible,
    required this.locked,
    required this.hasMask,
    required this.maskTop,
    required this.maskLeft,
    required this.maskBottom,
    required this.maskRight,
    required this.maskDefaultColor,
    required this.maskFlags,
    required this.sectionDividerType,
    this.textData,
    this.solidColorValue,
    required this.fx,
  });
}

class _ActivePsdGroup {
  final String id;
  final String name;
  final bool effectiveVisible;
  final double effectiveOpacity;
  const _ActivePsdGroup({
    required this.id,
    required this.name,
    required this.effectiveVisible,
    required this.effectiveOpacity,
  });
}

/// Safe Big-Endian Binary Reader for PSD / PSB files
class _PsdReader {
  final Uint8List data;
  final ByteData bd;
  int pos;

  _PsdReader(this.data, [this.pos = 0]) : bd = ByteData.sublistView(data);

  void skip(int count) {
    pos = (pos + count).clamp(0, data.length);
  }

  int readU8() {
    if (pos >= data.length) return 0;
    return data[pos++];
  }

  int readU16() {
    if (pos + 2 > data.length) {
      pos = data.length;
      return 0;
    }
    final v = bd.getUint16(pos, Endian.big);
    pos += 2;
    return v;
  }

  int readI16() {
    if (pos + 2 > data.length) {
      pos = data.length;
      return 0;
    }
    final v = bd.getInt16(pos, Endian.big);
    pos += 2;
    return v;
  }

  int readU32() {
    if (pos + 4 > data.length) {
      pos = data.length;
      return 0;
    }
    final v = bd.getUint32(pos, Endian.big);
    pos += 4;
    return v;
  }

  int readI32() {
    if (pos + 4 > data.length) {
      pos = data.length;
      return 0;
    }
    final v = bd.getInt32(pos, Endian.big);
    pos += 4;
    return v;
  }

  int readU64() {
    if (pos + 8 > data.length) {
      pos = data.length;
      return 0;
    }
    final hi = bd.getUint32(pos, Endian.big);
    final lo = bd.getUint32(pos + 4, Endian.big);
    pos += 8;
    return (hi * 4294967296) + lo;
  }

  double readF64() {
    if (pos + 8 > data.length) {
      pos = data.length;
      return 0.0;
    }
    final v = bd.getFloat64(pos, Endian.big);
    pos += 8;
    return v;
  }

  String readAscii(int len) {
    if (len <= 0 || pos >= data.length) return '';
    final avail = math.min(len, data.length - pos);
    final s = latin1.decode(Uint8List.sublistView(data, pos, pos + avail));
    pos += avail;
    return s;
  }

  String peekAscii(int len) {
    if (len <= 0 || pos + len > data.length) return '';
    return latin1.decode(Uint8List.sublistView(data, pos, pos + len));
  }

  Uint8List readBytes(int len) {
    if (len <= 0 || pos >= data.length) return Uint8List(0);
    final avail = math.min(len, data.length - pos);
    final sub = Uint8List.fromList(Uint8List.sublistView(data, pos, pos + avail));
    pos += avail;
    return sub;
  }

  /// Reads Photoshop Unicode string: uint32 charCount followed by UTF-16BE code units
  String readUnicodeString(int limit) {
    if (pos + 4 > limit) return '';
    final count = readU32();
    if (count <= 0) return '';
    final maxChars = math.min(count, (limit - pos) ~/ 2);
    final units = <int>[];
    for (int i = 0; i < maxChars; i++) {
      final u = bd.getUint16(pos, Endian.big);
      pos += 2;
      if (u != 0) units.add(u);
    }
    return String.fromCharCodes(units);
  }
}
