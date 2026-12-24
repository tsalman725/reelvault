import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/download_job.dart';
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
    http.Client Function()? downloadClientFactory,
    MethodChannel? mediaChannel,
  })  : _httpClient = httpClient ?? http.Client(),
        _downloadClientFactory = downloadClientFactory ?? http.Client.new,
        _mediaChannel =
            mediaChannel ?? const MethodChannel('com.reelvault/media');

  final http.Client _httpClient;
  final http.Client Function() _downloadClientFactory;
  final MethodChannel _mediaChannel;

  Future<ServerHealth> checkHealth(
    String baseUrl, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final uri = _buildUri(baseUrl, '/health');
    final response = await _httpClient
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(timeout);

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

  /// Downloads to a temporary file and returns its path.
  ///
  /// Throws [DownloadCancelledException] if [cancelToken] is cancelled.
  Future<String> downloadReel({
    required String baseUrl,
    required String url,
    required String outputDir,
    required DownloadCancelToken cancelToken,
    required void Function(DownloadProgressEvent event) onProgress,
    int maxHeight = 1080,
    bool audioOnly = false,
  }) async {
    final uri = _buildUri(baseUrl, '/api/v1/download');
    cancelToken.throwIfCancelled();
    onProgress(
      const DownloadProgressEvent(
        progress: null,
        statusText: 'Preparing on server...',
      ),
    );

    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'url': url,
        'max_height': audioOnly ? 1080 : maxHeight,
        'audio_only': audioOnly,
      });

    final ext = audioOnly ? 'mp3' : 'mp4';
    final file = File(
      '$outputDir/reelvault_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    // Each download has its own client, because closing it aborts the transfer.
    final client = _downloadClientFactory();
    unawaited(cancelToken.whenCancelled.then((_) => client.close()));

    var completed = false;
    try {
      final response = await Future.any([
        client.send(request).timeout(const Duration(minutes: 5)),
        cancelToken.whenCancelled.then<http.StreamedResponse>(
          (_) => throw const DownloadCancelledException(),
        ),
      ]);
      if (response.statusCode != 200) {
        final errorBody = await response.stream.bytesToString();
        throw Exception(_extractErrorDetail(errorBody, response.statusCode));
      }
      await _writeToFile(response, file, cancelToken, onProgress);
      cancelToken.throwIfCancelled();
      completed = true;
      return file.path;
    } catch (_) {
      // Closing the client surfaces as a network error, so report the real cause.
      cancelToken.throwIfCancelled();
      rethrow;
    } finally {
      client.close();
      if (!completed && await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<void> _writeToFile(
    http.StreamedResponse response,
    File file,
    DownloadCancelToken cancelToken,
    void Function(DownloadProgressEvent event) onProgress,
  ) async {
    final totalBytes = response.contentLength ?? 0;
    var receivedBytes = 0;
    var lastPercent = -1;
    final sink = file.openWrite();

    try {
      final chunks = response.stream.timeout(const Duration(seconds: 60));
      await for (final chunk in chunks) {
        cancelToken.throwIfCancelled();
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes <= 0) continue;
        final ratio = (receivedBytes / totalBytes).clamp(0.0, 1.0);
        final percent = (ratio * 100).floor();
        // Report whole percentages only, so the UI is not redrawn per chunk.
        if (percent == lastPercent) continue;
        lastPercent = percent;
        onProgress(
          DownloadProgressEvent(
            progress: ratio,
            statusText: 'Downloading $percent%',
          ),
        );
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (receivedBytes < 1024 ||
        (totalBytes > 0 && receivedBytes < totalBytes)) {
      throw Exception('Downloaded file was empty or incomplete.');
    }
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
    _httpClient.close();
  }
}
