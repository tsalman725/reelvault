import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/reel_metadata.dart';

class DownloadProgressEvent {
  const DownloadProgressEvent({
    required this.progress,
    required this.statusText,
  });

  final double? progress;
  final String statusText;
}

class ServerHealth {
  const ServerHealth({
    required this.ok,
    required this.ytDlpVersion,
    required this.ffmpegAvailable,
  });

  final bool ok;
  final String ytDlpVersion;
  final bool ffmpegAvailable;
}

class ReelExtractorService {
  ReelExtractorService({
    http.Client? httpClient,
    MethodChannel? mediaChannel,
  })  : _httpClient = httpClient ?? http.Client(),
        _mediaChannel =
            mediaChannel ?? const MethodChannel('com.reelvault/media');

  final http.Client _httpClient;
  final MethodChannel _mediaChannel;
  final StreamController<DownloadProgressEvent> _progressController =
      StreamController<DownloadProgressEvent>.broadcast();

  Stream<DownloadProgressEvent> get progressStream =>
      _progressController.stream;

  Future<ServerHealth> checkHealth(String baseUrl) async {
    final uri = _buildUri(baseUrl, '/health');
    final response = await _httpClient
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 45));

    if (response.statusCode != 200) {
      throw Exception('Server returned HTTP ${response.statusCode}.');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return ServerHealth(
      ok: json['status'] == 'ok',
      ytDlpVersion: (json['yt_dlp_version'] as String?) ?? 'unknown',
      ffmpegAvailable: (json['ffmpeg_available'] as bool?) ?? false,
    );
  }

  Future<ReelMetadata> extractInfo({
    required String baseUrl,
    required String url,
  }) async {
    final uri = _buildUri(baseUrl, '/api/v1/extract');
    final response = await _httpClient
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'url': url}),
        )
        .timeout(const Duration(seconds: 60));

    if (response.statusCode != 200) {
      throw Exception(_extractErrorDetail(response.body, response.statusCode));
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return ReelMetadata.fromJson(json);
  }

  Future<String> downloadReel({
    required String baseUrl,
    required String url,
    required String outputDir,
    int maxHeight = 1080,
    bool audioOnly = false,
  }) async {
    final uri = _buildUri(baseUrl, '/api/v1/download');
    _progressController.add(
      DownloadProgressEvent(
        progress: null,
        statusText: audioOnly
            ? 'Preparing MP3 audio on server...'
            : 'Preparing ${maxHeight}p video on server...',
      ),
    );

    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'url': url,
        'max_height': audioOnly ? 1080 : maxHeight,
        'audio_only': audioOnly,
      });

    final streamedResponse = await _httpClient
        .send(request)
        .timeout(const Duration(minutes: 3));

    if (streamedResponse.statusCode != 200) {
      final errorBody = await streamedResponse.stream.bytesToString();
      throw Exception(
        _extractErrorDetail(errorBody, streamedResponse.statusCode),
      );
    }

    final ext = audioOnly ? 'mp3' : 'mp4';
    final filePath =
        '$outputDir/reelvault_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final file = File(filePath);
    final sink = file.openWrite();

    final totalBytes = streamedResponse.contentLength ?? 0;
    var receivedBytes = 0;

    try {
      await for (final chunk in streamedResponse.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          final ratio = (receivedBytes / totalBytes).clamp(0.0, 1.0);
          _progressController.add(
            DownloadProgressEvent(
              progress: ratio,
              statusText: 'Downloading ${(ratio * 100).round()}%',
            ),
          );
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (!await file.exists() || await file.length() < 1024) {
      throw Exception('Downloaded file was empty or incomplete.');
    }

    _progressController.add(
      DownloadProgressEvent(
        progress: 1.0,
        statusText: audioOnly
            ? 'Saving to Music/ReelVault...'
            : 'Saving to Gallery (Movies/ReelVault)...',
      ),
    );
    return filePath;
  }

  Future<String> saveMediaToDevice({
    required String tempFilePath,
    required bool isAudio,
  }) async {
    final ext = isAudio ? 'mp3' : 'mp4';
    final displayName =
        'ReelVault_${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      final uri = await _mediaChannel.invokeMethod<String>(
        'saveMedia',
        {
          'sourcePath': tempFilePath,
          'displayName': displayName,
          'isAudio': isAudio,
        },
      );
      if (uri == null || uri.isEmpty) {
        throw Exception('Could not save media to device.');
      }
      return uri;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not save file to device.');
    } finally {
      final f = File(tempFilePath);
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  Future<void> openMedia(String uri, String mimeType) async {
    try {
      await _mediaChannel.invokeMethod<bool>(
        'openMedia',
        {'uri': uri, 'mimeType': mimeType},
      );
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not open file.');
    }
  }

  Future<void> shareMedia(String uri, String mimeType) async {
    try {
      await _mediaChannel.invokeMethod<bool>(
        'shareMedia',
        {'uri': uri, 'mimeType': mimeType},
      );
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not share file.');
    }
  }

  Future<void> deleteMedia(String uri) async {
    await _mediaChannel.invokeMethod<bool>('deleteMedia', {'uri': uri});
  }

  Uri _buildUri(String baseUrl, String path) {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) {
      throw Exception(
        'Server URL not configured. Open Settings -> Advanced to set your backend URL.',
      );
    }
    return Uri.parse('$trimmed$path');
  }

  String _extractErrorDetail(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['detail'] is String) {
        return decoded['detail'] as String;
      }
    } catch (_) {}
    return 'Server error (HTTP $statusCode).';
  }

  void dispose() {
    _progressController.close();
    _httpClient.close();
  }
}
