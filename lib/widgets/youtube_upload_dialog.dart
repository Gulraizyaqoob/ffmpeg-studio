import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../services/youtube_upload_service.dart';
import 'color_picker_dialog.dart';

/// Clean modal dialog for publishing an exported video to YouTube:
/// - OAuth 2.0 credentials + connect flow (stored locally)
/// - Title, Description, Tags, Privacy, optional scheduled publishAt
/// - Optional custom thumbnail upload
/// - Live upload progress % and final YouTube URL
class YouTubeUploadDialog extends StatefulWidget {
  /// Path of the exported `.mp4` to publish.
  final String videoPath;

  /// Optional pre-filled title (e.g. exported file basename).
  final String? initialTitle;

  const YouTubeUploadDialog({
    super.key,
    required this.videoPath,
    this.initialTitle,
  });

  static Future<void> show(
    BuildContext context, {
    required String videoPath,
    String? initialTitle,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => YouTubeUploadDialog(
        videoPath: videoPath,
        initialTitle: initialTitle,
      ),
    );
  }

  @override
  State<YouTubeUploadDialog> createState() => _YouTubeUploadDialogState();
}

class _YouTubeUploadDialogState extends State<YouTubeUploadDialog> {
  final _clientIdCtrl = TextEditingController();
  final _clientSecretCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _publishAtCtrl = TextEditingController();

  bool _authenticated = false;
  bool _authenticating = false;
  bool _uploading = false;
  double _progress = 0;
  String _status = '';
  String? _error;
  String _privacy = 'private';
  String? _thumbnailPath;
  YouTubeUploadResult? _result;

  @override
  void initState() {
    super.initState();
    _titleCtrl.text = widget.initialTitle ?? '';
    _loadState();
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _clientSecretCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _tagsCtrl.dispose();
    _publishAtCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    final creds = await YouTubeUploadService.loadCredentials();
    if (!mounted) return;
    setState(() {
      _authenticated = creds != null && creds.refreshToken.isNotEmpty;
      if (creds != null) {
        _clientIdCtrl.text = creds.clientId;
        _clientSecretCtrl.text = creds.clientSecret;
      }
    });
  }

  Future<void> _connect() async {
    final id = _clientIdCtrl.text.trim();
    final secret = _clientSecretCtrl.text.trim();
    if (id.isEmpty || secret.isEmpty) {
      setState(() => _error = 'Enter both Client ID and Client Secret.');
      return;
    }
    setState(() {
      _authenticating = true;
      _error = null;
      _status = '';
    });
    final ok = await YouTubeUploadService.authenticate(
      clientId: id,
      clientSecret: secret,
      onStatus: (s) {
        if (mounted) setState(() => _status = s);
      },
    );
    if (!mounted) return;
    setState(() {
      _authenticating = false;
      _authenticated = ok;
      if (!ok) _error = 'Could not connect to YouTube.';
    });
  }

  Future<void> _pickThumbnail() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select thumbnail image',
      type: FileType.image,
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path != null && mounted) {
      setState(() => _thumbnailPath = path);
    }
  }

  Future<void> _publish() async {
    if (_titleCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    setState(() {
      _uploading = true;
      _progress = 0;
      _status = 'Starting upload...';
      _error = null;
      _result = null;
    });

    final tags = _tagsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    try {
      final res = await YouTubeUploadService.uploadVideo(
        videoPath: widget.videoPath,
        title: _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        tags: tags,
        privacyStatus: _privacy,
        publishAt: _publishAtCtrl.text.trim().isEmpty
            ? null
            : _publishAtCtrl.text.trim(),
        thumbnailPath: _thumbnailPath,
        onProgress: (progress, status) {
          if (mounted) {
            setState(() {
              _progress = progress;
              _status = status;
            });
          }
        },
        onError: (err) {
          if (mounted) {
            setState(() {
              _error = err;
              _uploading = false;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _result = res;
        if (res == null && _error == null) {
          _error = 'Upload failed.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _error = 'Upload failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    return AlertDialog(
      backgroundColor: th.bgPanel,
      title: const Row(
        children: [
          Icon(Icons.smart_display_rounded, size: 18, color: Color(0xFFFF0033)),
          SizedBox(width: 8),
          Text('Publish to YouTube', style: TextStyle(fontSize: 14)),
        ],
      ),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Video: ${widget.videoPath.split(RegExp(r"[\\/]")).last}',
                style: TextStyle(fontSize: 11, color: th.textMuted),
              ),
              const SizedBox(height: 10),
              if (!_authenticated) ...[
                const Text(
                  'YouTube API credentials (stored locally)',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                _field('Client ID', _clientIdCtrl),
                const SizedBox(height: 8),
                _field('Client Secret', _clientSecretCtrl, obscure: true),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: _authenticating ? null : _connect,
                  icon: const Icon(Icons.login_rounded, size: 16),
                  label: Text(_authenticating ? 'Connecting...' : 'Connect to YouTube'),
                ),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 6),
              ] else ...[
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 14, color: Colors.greenAccent),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text('Connected to YouTube',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                    TextButton(
                      onPressed: () async {
                        await YouTubeUploadService.clearCredentials();
                        if (mounted) {
                          setState(() {
                            _authenticated = false;
                            _error = null;
                            _status = '';
                          });
                        }
                      },
                      child: const Text('Disconnect', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              _field('Title', _titleCtrl),
              const SizedBox(height: 8),
              _field('Description', _descCtrl, maxLines: 3),
              const SizedBox(height: 8),
              _field('Tags (comma-separated)', _tagsCtrl),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _privacy,
                isDense: true,
                dropdownColor: th.bgPanel,
                decoration: const InputDecoration(
                  labelText: 'Privacy',
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  isDense: true,
                ),
                style: const TextStyle(fontSize: 12, color: Colors.white),
                items: const [
                  DropdownMenuItem(value: 'public', child: Text('Public')),
                  DropdownMenuItem(value: 'unlisted', child: Text('Unlisted')),
                  DropdownMenuItem(value: 'private', child: Text('Private')),
                ],
                onChanged: _uploading
                    ? null
                    : (v) => setState(() => _privacy = v ?? 'private'),
              ),
              const SizedBox(height: 8),
              _field('Scheduled publishAt (optional ISO timestamp)', _publishAtCtrl),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _uploading ? null : _pickThumbnail,
                    icon: const Icon(Icons.image_outlined, size: 15),
                    label: const Text('Thumbnail', style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _thumbnailPath == null
                          ? '(optional custom thumbnail)'
                          : _thumbnailPath!.split(RegExp(r"[\\/]")).last,
                      style: TextStyle(fontSize: 11, color: th.textMuted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: const TextStyle(fontSize: 11.5, color: Colors.redAccent)),
              ],
              if (_uploading || _progress > 0) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: th.bgSurface,
                    color: th.accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(_progress * 100).round()}%  $_status',
                  style: TextStyle(fontSize: 11, color: th.textMuted),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 10),
                const Text('Upload complete!',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.greenAccent)),
                const SizedBox(height: 4),
                InkWell(
                  onTap: () => launchUrlString(_result!.videoUrl),
                  child: Text(
                    _result!.videoUrl,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: th.accentSoft,
                      decoration: TextDecoration.underline,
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
          onPressed: _uploading ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (_authenticated)
          ElevatedButton.icon(
            onPressed: _uploading ? null : _publish,
            icon: const Icon(Icons.cloud_upload_rounded, size: 16),
            label: Text(_uploading ? 'Uploading...' : 'Publish to YouTube'),
          ),
      ],
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      enabled: !_uploading,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        isDense: true,
      ),
      style: const TextStyle(fontSize: 12),
    );
  }
}