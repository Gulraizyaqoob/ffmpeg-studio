import 'dart:typed_data';

class PsdRasterLayer {
  final String name;
  final Uint8List rgba;
  final int width;
  final int height;
  final int left;
  final int top;
  final bool visible;
  final double opacity;
  final String blendMode;

  const PsdRasterLayer({
    required this.name,
    required this.rgba,
    required this.width,
    required this.height,
    required this.left,
    required this.top,
    required this.visible,
    required this.opacity,
    this.blendMode = 'normal',
  });

  static PsdRasterLayer? cropCanvas({
    required String name,
    required Uint8List rgba,
    required int canvasWidth,
    required int canvasHeight,
    required bool visible,
    required double opacity,
    String blendMode = 'normal',
  }) {
    if (rgba.length != canvasWidth * canvasHeight * 4) {
      throw ArgumentError('RGBA buffer does not match canvas dimensions.');
    }
    var left = canvasWidth;
    var top = canvasHeight;
    var right = -1;
    var bottom = -1;
    for (var y = 0; y < canvasHeight; y++) {
      for (var x = 0; x < canvasWidth; x++) {
        if (rgba[(y * canvasWidth + x) * 4 + 3] == 0) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right < left || bottom < top) return null;
    final width = right - left + 1;
    final height = bottom - top + 1;
    final cropped = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      final sourceStart = ((top + y) * canvasWidth + left) * 4;
      final targetStart = y * width * 4;
      cropped.setRange(
        targetStart,
        targetStart + width * 4,
        rgba,
        sourceStart,
      );
    }
    return PsdRasterLayer(
      name: name,
      rgba: cropped,
      width: width,
      height: height,
      left: left,
      top: top,
      visible: visible,
      opacity: opacity,
      blendMode: blendMode,
    );
  }
}

class PsdExportService {
  static Uint8List encode({
    required int width,
    required int height,
    required List<PsdRasterLayer> layers,
    required Uint8List compositeRgba,
  }) {
    if (width <= 0 || height <= 0 || width > 30000 || height > 30000) {
      throw ArgumentError('PSD dimensions must be between 1 and 30000 pixels.');
    }
    if (compositeRgba.length != width * height * 4) {
      throw ArgumentError('Composite RGBA buffer does not match canvas size.');
    }
    if (layers.length > 32767) {
      throw ArgumentError('PSD supports at most 32767 layers.');
    }
    for (final layer in layers) {
      if (layer.width <= 0 ||
          layer.height <= 0 ||
          layer.rgba.length != layer.width * layer.height * 4) {
        throw ArgumentError('Layer "${layer.name}" has invalid RGBA data.');
      }
    }

    final layerAndMask = BytesBuilder(copy: false);
    if (layers.isNotEmpty) {
      final layerInfo = BytesBuilder(copy: false);
      _writeInt16(layerInfo, -layers.length);
      for (final layer in layers) {
        _writeLayerRecord(layerInfo, layer);
      }
      for (final layer in layers) {
        for (final channel in const [3, 0, 1, 2]) {
          final pixels = _channelBytes(layer.rgba, channel);
          _writeUint16(layerInfo, 0);
          layerInfo.add(pixels);
        }
      }
      if (layerInfo.length.isOdd) layerInfo.addByte(0);
      final layerInfoBytes = layerInfo.takeBytes();

      layerAndMask
        ..add(_uint32Bytes(layerInfoBytes.length))
        ..add(layerInfoBytes)
        ..add(_uint32Bytes(0)); // Global layer mask info
    }
    final layerAndMaskBytes = layerAndMask.takeBytes();

    final output = BytesBuilder(copy: false)
      ..add(const [0x38, 0x42, 0x50, 0x53]) // 8BPS
      ..add(_uint16Bytes(1))
      ..add(List<int>.filled(6, 0))
      ..add(_uint16Bytes(4))
      ..add(_uint32Bytes(height))
      ..add(_uint32Bytes(width))
      ..add(_uint16Bytes(8))
      ..add(_uint16Bytes(3))
      ..add(_uint32Bytes(0)) // Color mode data
      ..add(_uint32Bytes(0)) // Image resources
      ..add(_uint32Bytes(layerAndMaskBytes.length))
      ..add(layerAndMaskBytes)
      ..add(_uint16Bytes(0)); // Composite image data uses raw compression.
    for (final channel in const [0, 1, 2, 3]) {
      output.add(_channelBytes(compositeRgba, channel));
    }
    return output.takeBytes();
  }

  static void _writeLayerRecord(BytesBuilder output, PsdRasterLayer layer) {
    _writeInt32(output, layer.top);
    _writeInt32(output, layer.left);
    _writeInt32(output, layer.top + layer.height);
    _writeInt32(output, layer.left + layer.width);
    _writeInt16(output, 4);
    for (final channel in const [-1, 0, 1, 2]) {
      _writeInt16(output, channel);
      _writeUint32(output, layer.width * layer.height + 2);
    }
    output
      ..add(const [0x38, 0x42, 0x49, 0x4D])
      ..add(_blendModeBytes(layer.blendMode))
      ..addByte((layer.opacity.clamp(0.0, 1.0) * 255).round())
      ..addByte(0) // Clipping
      ..addByte(layer.visible ? 0 : 0x02)
      ..addByte(0); // Filler

    final extra = BytesBuilder(copy: false)
      ..add(_uint32Bytes(0)) // Layer mask data
      ..add(_uint32Bytes(0)); // Blending ranges
    final pascalName = _asciiLayerName(layer.name);
    extra
      ..addByte(pascalName.length)
      ..add(pascalName);
    while (extra.length % 4 != 0) {
      extra.addByte(0);
    }
    final unicodeName = _utf16BigEndian(layer.name);
    final unicodePadding = unicodeName.length % 4 == 0 ? 0 : 2;
    final unicodeBlock = BytesBuilder(copy: false)
      ..add(const [0x38, 0x42, 0x49, 0x4D]) // 8BIM
      ..add(const [0x6C, 0x75, 0x6E, 0x69]) // luni
      ..add(_uint32Bytes(unicodeName.length + 4 + unicodePadding))
      ..add(_uint32Bytes(layer.name.codeUnits.length))
      ..add(unicodeName);
    if (unicodePadding > 0) {
      unicodeBlock.add(const [0, 0]);
    }
    extra.add(unicodeBlock.takeBytes());
    final extraBytes = extra.takeBytes();
    _writeUint32(output, extraBytes.length);
    output.add(extraBytes);
  }

  static List<int> _asciiLayerName(String name) {
    final bytes = name.codeUnits
        .map((unit) => unit >= 32 && unit <= 126 ? unit : 0x3F);
    return bytes.take(255).toList(growable: false);
  }

  static Uint8List _utf16BigEndian(String value) {
    final bytes = Uint8List(value.codeUnits.length * 2);
    for (var i = 0; i < value.codeUnits.length; i++) {
      final unit = value.codeUnits[i];
      bytes[i * 2] = unit >> 8;
      bytes[i * 2 + 1] = unit & 0xFF;
    }
    return bytes;
  }

  static List<int> _blendModeBytes(String blendMode) {
    final key = switch (blendMode) {
      'multiply' => 'mul ',
      'screen' => 'scrn',
      'overlay' => 'over',
      'darken' => 'dark',
      'lighten' => 'lite',
      'softLight' => 'sLit',
      'difference' => 'diff',
      'plus' => 'lddg',
      'color_dodge' => 'div ',
      'color_burn' => 'idiv',
      _ => 'norm',
    };
    return key.codeUnits;
  }

  static Uint8List _channelBytes(Uint8List rgba, int channel) {
    final pixels = Uint8List(rgba.length ~/ 4);
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = rgba[i * 4 + channel];
    }
    return pixels;
  }

  static void _writeInt16(BytesBuilder output, int value) =>
      output.add(_int16Bytes(value));

  static void _writeUint16(BytesBuilder output, int value) =>
      output.add(_uint16Bytes(value));

  static void _writeInt32(BytesBuilder output, int value) =>
      output.add(_int32Bytes(value));

  static void _writeUint32(BytesBuilder output, int value) =>
      output.add(_uint32Bytes(value));

  static List<int> _int16Bytes(int value) {
    final data = ByteData(2)..setInt16(0, value, Endian.big);
    return data.buffer.asUint8List();
  }

  static List<int> _uint16Bytes(int value) {
    final data = ByteData(2)..setUint16(0, value, Endian.big);
    return data.buffer.asUint8List();
  }

  static List<int> _int32Bytes(int value) {
    final data = ByteData(4)..setInt32(0, value, Endian.big);
    return data.buffer.asUint8List();
  }

  static List<int> _uint32Bytes(int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.big);
    return data.buffer.asUint8List();
  }
}
