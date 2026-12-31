import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Service for uploading videos to YouTube via YouTube Data API v3.
/// Uses OAuth 2.0 desktop loopback flow and resumable video upload.
class YouTubeUploadService {
  static const String _tokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const String _authEndpoint =
      'https://accounts.google.com/o/oauth2/v2/auth';
  static const String _uploadEndpoint =
      'https://www.googleapis.com/upload/youtube/v3/videos';
  static const String _thumbnailEndpoint =
      'https://www.googleapis.com/upload/youtube/v3/thumbnails/set';
  static const List<String> _scopes = [
    'https://www.googleapis.com/auth/youtube.upload',
  ];

  /// Path of the local settings file (no paid backend required).
  static File get _settingsFile {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'youtube_upload_settings.json'));
  }

  /// Load stored credentials from the settings JSON file.
  static Future<YouTubeCredentials?> loadCredentials() async {
    try {
      if (!await _settingsFile.exists()) return null;
      final data =
          jsonDecode(await _settingsFile.readAsString()) as Map<String, dynamic>;
      return YouTubeCredentials.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  /// Save credentials to the settings JSON file.
  static Future<void> saveCredentials(YouTubeCredentials creds) async {
    await _settingsFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(creds.toJson()),
      flush: true,
    );
  }

  /// Clear stored credentials.
  static Future<void> clearCredentials() async {
    if (await _settingsFile.exists()) {
      await _settingsFile.delete();
    }
  }

  /// Whether a stored refresh token is available.
  static Future<bool> hasCredentials() async {
    final creds = await loadCredentials();
    return creds != null && creds.refreshToken.isNotEmpty;
  }

  /// Starts the OAuth 2.0 desktop loopback flow, opens the browser, and stores
  /// the resulting refresh token. Returns true on success.
  static Future<bool> authenticate({
    required String clientId,
    required String clientSecret,
    required void Function(String) onStatus,
  }) async {
    ServerSocket? server;
    try {
      onStatus('Starting OAuth flow...');
      final state = _generateRandomString(32);

      // Bind to an ephemeral free port on loopback (loopback IP flow).
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      final redirectUri = 'http://127.0.0.1:$port';

      final completer = Completer<String?>();

      server.listen((socket) {
        final buffer = StringBuffer();
        socket.listen((chunk) {
          buffer.write(String.fromCharCodes(chunk));
          final requestStr = buffer.toString();
          final match = RegExp(r'GET /\?[^\r\n]*code=([^&\s]+)')
              .firstMatch(requestStr);
          final code = match?.group(1);

          final response = code != null
              ? 'HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n\r\n'
                  '<html><body><h3>YouTube authorization successful!</h3>'
                  '<p>You can close this window and return to FFmpeg Studio.</p>'
                  '</body></html>'
              : 'HTTP/1.1 400 Bad Request\r\nContent-Type: text/html\r\n\r\n'
                  '<html><body><h3>Authorization failed</h3></body></html>';
          socket.write(response);
          socket.close();
          if (!completer.isCompleted) {
            completer.complete(code);
          }
        });
      });

      final authUrl = Uri.parse(_authEndpoint).replace(queryParameters: {
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': _scopes.join(' '),
        'access_type': 'offline',
        'prompt': 'consent',
        'state': state,
      }).toString();

      onStatus('Opening browser for Google authorization...');
      await _launchBrowser(authUrl);

      final code = await completer.future.timeout(const Duration(minutes: 2));
      await server.close();
      server = null;

      if (code == null || code.isEmpty) {
        onStatus('Authorization timed out or was cancelled.');
        return false;
      }

      onStatus('Exchanging authorization code for tokens...');
      final tokens = await _exchangeCodeForTokens(
        clientId: clientId,
        clientSecret: clientSecret,
        code: code,
        redirectUri: redirectUri,
      );

      if (tokens == null || tokens.refreshToken == null) {
        onStatus('Failed to obtain a refresh token from Google.');
        return false;
      }

      final creds = YouTubeCredentials(
        clientId: clientId,
        clientSecret: clientSecret,
        refreshToken: tokens.refreshToken!,
        accessToken: tokens.accessToken,
        tokenExpiry: DateTime.now()
            .add(Duration(seconds: tokens.expiresIn ?? 3600)),
      );

      await saveCredentials(creds);
      onStatus('Successfully authenticated with YouTube!');
      return true;
    } on TimeoutException {
      onStatus('Authorization timed out.');
      return false;
    } catch (e) {
      onStatus('Authentication error: $e');
      return false;
    } finally {
      await server?.close();
    }
  }

  /// Opens a URL in the default browser using platform-specific commands.
  static Future<void> _launchBrowser(String url) async {
    try {
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else {
        await Process.run('xdg-open', [url]);
      }
    } catch (_) {
      // Fallback: ignore - user can manually copy the URL.
    }
  }

  /// Exchange auth code for access + refresh token using HttpClient.
  static Future<_TokenResponse?> _exchangeCodeForTokens({
    required String clientId,
    required String clientSecret,
    required String code,
    required String redirectUri,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.postUrl(Uri.parse(_tokenEndpoint));
      request.headers.contentType =
          ContentType.parse('application/x-www-form-urlencoded');
      final body = {
        'code': code,
        'client_id': clientId,
        'client_secret': clientSecret,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
      };
      request.write(_encodeForm(body));
      final response = await request.close();
      final bodyStr = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) return null;
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;
      return _TokenResponse.fromJson(data);
    } finally {
      client.close();
    }
  }

  /// Refresh the access token using the refresh token.
  static Future<String?> _refreshAccessToken({
    required String clientId,
    required String clientSecret,
    required String refreshToken,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.postUrl(Uri.parse(_tokenEndpoint));
      request.headers.contentType =
          ContentType.parse('application/x-www-form-urlencoded');
      final body = {
        'client_id': clientId,
        'client_secret': clientSecret,
        'refresh_token': refreshToken,
        'grant_type': 'refresh_token',
      };
      request.write(_encodeForm(body));
      final response = await request.close();
      final bodyStr = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) return null;
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;
      return data['access_token'] as String?;
    } finally {
      client.close();
    }
  }

  /// Returns a valid access token, refreshing it if expired.
  static Future<String?> _getValidAccessToken(
    YouTubeCredentials creds, {
    String? overrideToken,
  }) async {
    if (overrideToken != null) return overrideToken;

    if (creds.accessToken != null &&
        creds.tokenExpiry != null &&
        DateTime.now().isBefore(
            creds.tokenExpiry!.subtract(const Duration(minutes: 5)))) {
      return creds.accessToken;
    }

    final newAccessToken = await _refreshAccessToken(
      clientId: creds.clientId,
      clientSecret: creds.clientSecret,
      refreshToken: creds.refreshToken,
    );
    if (newAccessToken != null) {
      creds.accessToken = newAccessToken;
      creds.tokenExpiry = DateTime.now().add(const Duration(hours: 1));
      await saveCredentials(creds);
    }
    return newAccessToken;
  }

  /// Upload a video with resumable upload, optionally setting a custom thumbnail.
  static Future<YouTubeUploadResult?> uploadVideo({
    required String videoPath,
    required String title,
    required String description,
    required List<String> tags,
    required String privacyStatus,
    String? publishAt,
    String? thumbnailPath,
    required void Function(double progress, String status) onProgress,
    required void Function(String error) onError,
  }) async {
    final creds = await loadCredentials();
    if (creds == null) {
      onError('Not authenticated. Please configure YouTube API credentials first.');
      return null;
    }

    final videoFile = File(videoPath);
    if (!await videoFile.exists()) {
      onError('Video file not found: $videoPath');
      return null;
    }

    final fileSize = await videoFile.length();
    if (fileSize == 0) {
      onError('Video file is empty.');
      return null;
    }

    final initialAccessToken = await _getValidAccessToken(creds);
    if (initialAccessToken == null) {
      onError('Failed to obtain valid access token.');
      return null;
    }
    // Non-nullable from here on (re-assignments inside the upload loop keep it String).
    var accessToken = initialAccessToken;

    try {
      // Step 1: Initiate resumable upload session.
      onProgress(0.0, 'Initializing upload...');

      final metadata = {
        'snippet': {
          'title': title,
          'description': description,
          'tags': tags,
          'categoryId': '22',
        },
        'status': {
          'privacyStatus': privacyStatus,
          if (publishAt != null) 'publishAt': publishAt,
          'selfDeclaredMadeForKids': false,
        },
      };

      final initUrl =
          '$_uploadEndpoint?uploadType=resumable&part=snippet,status';
      final initResponse = await _httpRequest(
        method: 'POST',
        url: initUrl,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json; charset=UTF-8',
          'X-Upload-Content-Type': 'video/mp4',
          'X-Upload-Content-Length': fileSize.toString(),
        },
        body: jsonEncode(metadata),
      );

      if (initResponse.statusCode != 200) {
        onError('Failed to initiate upload: ${initResponse.body}');
        return null;
      }

      final uploadLocations = initResponse.headers['location'];
      final uploadUrl = (uploadLocations == null || uploadLocations.isEmpty)
          ? null
          : uploadLocations.first;
      if (uploadUrl == null) {
        onError('No resumable upload URL received from YouTube.');
        return null;
      }

      // Step 2: Upload video in chunks.
      onProgress(0.05, 'Uploading video...');

      const chunkSize = 8 * 1024 * 1024; // 8 MB
      int bytesUploaded = 0;
      final totalChunks = (fileSize / chunkSize).ceil();

      for (int chunkIndex = 0; chunkIndex < totalChunks; chunkIndex++) {
        final start = chunkIndex * chunkSize;
        final end = min(start + chunkSize, fileSize);
        final chunkLength = end - start;
        final chunkData = await _readFileRange(videoFile, start, chunkLength);

        final chunkResponse = await _httpRequest(
          method: 'PUT',
          url: uploadUrl,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Range': 'bytes $start-${end - 1}/$fileSize',
            'Content-Length': chunkLength.toString(),
          },
          bodyBytes: chunkData,
        );

        bytesUploaded += chunkLength;
        final progress = 0.05 + (bytesUploaded / fileSize) * 0.9;
        onProgress(
          progress.clamp(0.0, 0.95),
          'Uploading... ${((bytesUploaded / fileSize) * 100).round()}%',
        );

        if (chunkResponse.statusCode == 308) {
          // Incomplete - server acknowledged partial upload.
          continue;
        }

        if (chunkResponse.statusCode == 200 ||
            chunkResponse.statusCode == 201) {
          onProgress(0.96, 'Video uploaded. Finalizing...');
          final responseData =
              jsonDecode(chunkResponse.body) as Map<String, dynamic>;
          final videoId = responseData['id'] as String?;
          if (videoId == null) {
            onError('Upload succeeded but no video ID was returned.');
            return null;
          }

          // Step 3: Upload custom thumbnail (optional).
          String? thumbnailUrl;
          final thumbPath = thumbnailPath;
          if (thumbPath != null &&
              thumbPath.isNotEmpty &&
              await File(thumbPath).exists()) {
            onProgress(0.97, 'Uploading thumbnail...');
            thumbnailUrl = await _uploadThumbnail(
              videoId: videoId,
              thumbnailPath: thumbPath,
              accessToken: accessToken,
            );
          }

          onProgress(1.0, 'Upload complete!');
          return YouTubeUploadResult(
            videoId: videoId,
            videoUrl: 'https://www.youtube.com/watch?v=$videoId',
            thumbnailUrl: thumbnailUrl,
          );
        }

        if (chunkResponse.statusCode == 401) {
          // Token expired - refresh and retry this chunk once.
          final refreshed = await _getValidAccessToken(creds);
          if (refreshed != null) {
            accessToken = refreshed;
            chunkIndex--;
            continue;
          }
        }

        onError(
            'Upload failed (${chunkResponse.statusCode}): ${chunkResponse.body}');
        return null;
      }

      return null;
    } catch (e) {
      onError('Upload error: $e');
      return null;
    }
  }

  /// Read a byte range from a file using a stream.
  static Future<List<int>> _readFileRange(File file, int start, int length) async {
    final stream = file.openRead(start, length);
    final result = <int>[];
    await for (final chunk in stream) {
      result.addAll(chunk);
    }
    return result;
  }

  /// Upload a custom thumbnail for the given video.
  static Future<String?> _uploadThumbnail({
    required String videoId,
    required String thumbnailPath,
    required String accessToken,
  }) async {
    try {
      final bytes = await File(thumbnailPath).readAsBytes();
      final boundary =
          '----YouTubeUploadBoundary${DateTime.now().millisecondsSinceEpoch}';

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 60);
      try {
        final request = await client.postUrl(
          Uri.parse('$_thumbnailEndpoint?videoId=$videoId'),
        );
        request.headers.set('Authorization', 'Bearer $accessToken');
        request.headers.contentType =
            ContentType.parse('multipart/form-data; boundary=$boundary');

        final preamble =
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="media"; filename="thumbnail.jpg"\r\n'
            'Content-Type: image/jpeg\r\n'
            '\r\n';
        final trailer = '\r\n--$boundary--\r\n';

        request.add(utf8.encode(preamble));
        request.add(bytes);
        request.add(utf8.encode(trailer));

        final response = await request.close();
        final bodyStr = await response.transform(utf8.decoder).join();

        if (response.statusCode == 200) {
          final data = jsonDecode(bodyStr) as Map<String, dynamic>;
          final items = data['items'] as List?;
          if (items != null && items.isNotEmpty) {
            final thumbnails =
                items.first['thumbnails'] as Map<String, dynamic>?;
            if (thumbnails != null) {
              for (final quality in [
                'maxres',
                'standard',
                'high',
                'medium',
                'default'
              ]) {
                final entry = thumbnails[quality];
                if (entry != null && entry is Map) {
                  final url = entry['url'];
                  if (url is String) {
                    return url;
                  }
                }
              }
            }
          }
        }
      } finally {
        client.close();
      }
    } catch (_) {
      // Thumbnail upload failures are non-fatal.
    }
    return null;
  }

  /// Generic HTTP request using HttpClient.
  static Future<_HttpResponse> _httpRequest({
    required String method,
    required String url,
    Map<String, String>? headers,
    String? body,
    List<int>? bodyBytes,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 120);
    try {
      final request = await client.openUrl(method, Uri.parse(url));
      if (headers != null) {
        headers.forEach((k, v) => request.headers.set(k, v));
      }
      if (body != null) {
        request.write(body);
      }
      if (bodyBytes != null) {
        request.add(bodyBytes);
      }
      final response = await request.close();
      final bodyStr = await response.transform(utf8.decoder).join();
      return _HttpResponse(
        statusCode: response.statusCode,
        headers: response.headers,
        body: bodyStr,
      );
    } finally {
      client.close();
    }
  }

  static String _encodeForm(Map<String, String> data) {
    return data.entries
        .map((e) =>
            '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
        .join('&');
  }

  static String _generateRandomString(int length) {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    return String.fromCharCodes(Iterable.generate(
      length,
      (_) => chars.codeUnitAt(random.nextInt(chars.length)),
    ));
  }
}

/// Stored YouTube API credentials (client ID/secret + refresh token).
class YouTubeCredentials {
  final String clientId;
  final String clientSecret;
  final String refreshToken;
  String? accessToken;
  DateTime? tokenExpiry;

  YouTubeCredentials({
    required this.clientId,
    required this.clientSecret,
    required this.refreshToken,
    this.accessToken,
    this.tokenExpiry,
  });

  factory YouTubeCredentials.fromJson(Map<String, dynamic> json) {
    return YouTubeCredentials(
      clientId: json['clientId'] as String? ?? '',
      clientSecret: json['clientSecret'] as String? ?? '',
      refreshToken: json['refreshToken'] as String? ?? '',
      accessToken: json['accessToken'] as String?,
      tokenExpiry: json['tokenExpiry'] != null
          ? DateTime.tryParse(json['tokenExpiry'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'clientSecret': clientSecret,
        'refreshToken': refreshToken,
        'accessToken': accessToken,
        'tokenExpiry': tokenExpiry?.toIso8601String(),
      };
}

/// Public-facing upload configuration.
class YouTubeUploadConfig {
  final String title;
  final String description;
  final List<String> tags;
  final String privacyStatus;
  final String? publishAt;
  final String? thumbnailPath;

  YouTubeUploadConfig({
    required this.title,
    required this.description,
    required this.tags,
    required this.privacyStatus,
    this.publishAt,
    this.thumbnailPath,
  });
}

/// Public-facing upload result.
class YouTubeUploadResult {
  final String videoId;
  final String videoUrl;
  final String? thumbnailUrl;

  YouTubeUploadResult({
    required this.videoId,
    required this.videoUrl,
    this.thumbnailUrl,
  });
}

/// Internal token response from OAuth exchange.
class _TokenResponse {
  final String accessToken;
  final int? expiresIn;
  final String? refreshToken;

  _TokenResponse({
    required this.accessToken,
    this.expiresIn,
    this.refreshToken,
  });

  factory _TokenResponse.fromJson(Map<String, dynamic> json) {
    return _TokenResponse(
      accessToken: json['access_token'] as String,
      expiresIn: (json['expires_in'] as num?)?.toInt(),
      refreshToken: json['refresh_token'] as String?,
    );
  }
}

/// Internal HTTP response wrapper.
class _HttpResponse {
  final int statusCode;
  final HttpHeaders headers;
  final String body;

  _HttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });
}