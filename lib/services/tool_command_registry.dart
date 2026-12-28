import 'dart:async';

import 'package:flutter/material.dart';

class ToolCommand {
  final String id;
  final String title;
  final String description;
  final List<String> keywords;
  final int tabIndex;
  final IconData icon;
  final String? shortcut;
  final bool opensImageStudio;
  final FutureOr<void> Function()? action;

  const ToolCommand({
    required this.id,
    required this.title,
    required this.description,
    required this.keywords,
    required this.tabIndex,
    required this.icon,
    this.shortcut,
    this.opensImageStudio = false,
    this.action,
  });
}

class ToolCommandRegistry {
  ToolCommandRegistry._();

  static final ValueNotifier<String?> requestedFocusId =
      ValueNotifier<String?>(null);

  static String idFromTitle(String title) => title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');

  static final List<ToolCommand> commands = [
    _tool('Speed Ramping (Velocity Curves)', 'speed ramp velocity curve slow motion', 6, Icons.speed_rounded),
    _tool('60fps Optical Flow & Ultra Slow-Mo', 'optical flow frame interpolation slow motion', 6, Icons.blur_on_rounded),
    _tool('AI Upscaler & Low-Light Denoiser', 'upscale enhance denoise video', 6, Icons.hd_rounded),
    _tool('Split-Screen & Facecam PIP Studio', 'split screen picture in picture facecam', 6, Icons.picture_in_picture_alt_rounded),
    _tool('Motion Tracking (Attach Text / Sticker)', 'motion tracking follow attach text sticker', 6, Icons.track_changes_rounded),
    _tool('Face / Plate / Logo Blur & Mosaic', 'blur face license plate logo mosaic', 6, Icons.blur_circular_rounded),
    _tool('Audio Mastering Rack (10-Band EQ • LUFS)', 'audio mastering equalizer loudness', 6, Icons.equalizer_rounded),
    _tool('Auto Scene Detection & Smart Cut', 'scene detection smart cut', 6, Icons.movie_filter_rounded),
    _tool('YouTube Thumbnail & Cover Designer', 'thumbnail cover designer image studio', 6, Icons.image_rounded),
    _tool('Reverse, Boomerang & Seamless Loop', 'reverse boomerang loop', 6, Icons.replay_rounded),
    _tool('Proxy Media Workflow (Zero-Lag 4K)', 'proxy media 4k playback', 6, Icons.low_priority_rounded),
    _tool('Auto-Chapters & Multi-Ratio Batch Export', 'chapters batch export aspect ratio', 6, Icons.auto_awesome_motion_rounded),
    _tool('AI Video Background Removal (RVM • Offline)', 'cutout remove background segmentation', 7, Icons.person_remove_alt_1_rounded),
    _tool('AI Voiceover Studio (Urdu / Hindi & Kokoro English)', 'voiceover tts narration', 7, Icons.record_voice_over_rounded),
    _tool('AI Voice Noise Removal (Offline RNNoise)', 'noise removal denoise audio', 7, Icons.mic_off_rounded),
    _tool('Video Downloader (YouTube / Social URL)', 'youtube url download yt-dlp', 7, Icons.download_rounded),
    _tool('Auto Documentary from URL', 'documentary url captions script stock media', 7, Icons.auto_stories_rounded),
    _tool('Transcription & Captions', 'whisper transcription subtitles captions', 7, Icons.subtitles_rounded),
    _tool('Keyframe Graph Editor', 'keyframe graph easing bezier animation', 0, Icons.show_chart_rounded),
    _tool('Chroma Key', 'green screen blue screen chroma key', 0, Icons.filter_center_focus_rounded),
    _tool('Adjustment Layer Track', 'adjustment layer color grade brightness contrast', 3, Icons.layers_rounded),
    _tool('Auto Dynamic Edit', 'retention b-roll highlight zoom whoosh', 6, Icons.auto_awesome_rounded),
    _tool('Image Studio', 'image editor seal cutout templates', 5, Icons.palette_rounded, imageStudio: true),
    _tool('Seal / Stamp Tool', 'seal stamp badge image editor', 5, Icons.verified_rounded, imageStudio: true),
    _tool('Cutout / Background Removal', 'cutout remove background image editor', 5, Icons.content_cut_rounded, imageStudio: true),
    _tool('Templates', 'templates reels shorts thumbnail', 6, Icons.dashboard_customize_rounded),
  ];

  static ToolCommand _tool(
    String title,
    String keywords,
    int tabIndex,
    IconData icon, {
    bool imageStudio = false,
  }) =>
      ToolCommand(
        id: idFromTitle(title),
        title: title,
        description: keywords,
        keywords: keywords.split(' '),
        tabIndex: tabIndex,
        icon: icon,
        opensImageStudio: imageStudio,
      );

  static List<ToolCommand> search(String query, {Iterable<ToolCommand>? source}) {
    final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
    final items = source ?? commands;
    if (query.trim().isEmpty) return items.toList();
    return items.where((command) {
      final searchable =
          '${command.title} ${command.description} ${command.keywords.join(' ')}'
              .toLowerCase();
      return terms.every(searchable.contains);
    }).toList();
  }

  static void requestFocus(String id) {
    requestedFocusId.value = id;
  }

  static void clearFocus(String id) {
    if (requestedFocusId.value == id) requestedFocusId.value = null;
  }
}
