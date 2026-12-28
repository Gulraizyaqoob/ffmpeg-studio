import 'dart:io';

class ProjectTemplate {
  final String id;
  final String name;
  final Map<String, dynamic>? introClip;
  final Map<String, dynamic>? outroClip;
  final Map<String, dynamic>? watermarkLayer;
  final Map<String, dynamic>? watermarkStyle;
  final Map<String, dynamic>? lowerThirdLayer;
  final Map<String, dynamic>? lowerThirdStyle;

  const ProjectTemplate({
    required this.id,
    required this.name,
    this.introClip,
    this.outroClip,
    this.watermarkLayer,
    this.watermarkStyle,
    this.lowerThirdLayer,
    this.lowerThirdStyle,
  });

  List<String> get referencedPaths {
    final paths = <String>[];
    final introPath = introClip?['path'];
    final outroPath = outroClip?['path'];
    final watermarkPath = watermarkLayer?['content'];
    if (introPath is String && introPath.isNotEmpty) paths.add(introPath);
    if (outroPath is String && outroPath.isNotEmpty) paths.add(outroPath);
    if (watermarkLayer?['type'] == 'image' &&
        watermarkPath is String &&
        watermarkPath.isNotEmpty) {
      paths.add(watermarkPath);
    }
    return paths.toSet().toList();
  }

  List<String> get missingFiles =>
      referencedPaths.where((path) => !File(path).existsSync()).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'introClip': introClip,
        'outroClip': outroClip,
        'watermarkLayer': watermarkLayer,
        'watermarkStyle': watermarkStyle,
        'lowerThirdLayer': lowerThirdLayer,
        'lowerThirdStyle': lowerThirdStyle,
      };

  factory ProjectTemplate.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? mapValue(String key) {
      final value = json[key];
      return value is Map ? Map<String, dynamic>.from(value) : null;
    }

    return ProjectTemplate(
      id: '${json['id'] ?? DateTime.now().microsecondsSinceEpoch}',
      name: '${json['name'] ?? 'Template'}',
      introClip: mapValue('introClip'),
      outroClip: mapValue('outroClip'),
      watermarkLayer: mapValue('watermarkLayer'),
      watermarkStyle: mapValue('watermarkStyle'),
      lowerThirdLayer: mapValue('lowerThirdLayer'),
      lowerThirdStyle: mapValue('lowerThirdStyle'),
    );
  }

  ProjectTemplate copyWith({String? name}) => ProjectTemplate(
        id: id,
        name: name ?? this.name,
        introClip: introClip,
        outroClip: outroClip,
        watermarkLayer: watermarkLayer,
        watermarkStyle: watermarkStyle,
        lowerThirdLayer: lowerThirdLayer,
        lowerThirdStyle: lowerThirdStyle,
      );
}
