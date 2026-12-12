import 'package:flutter/services.dart';

import '../../domain/models/reel_metadata.dart';

class DownloadProgressEvent {
  const DownloadProgressEvent({
    required this.progress,
    required this.statusText,
  });

  /// Normalized progress between 0.0 and 1.0, or null if indeterminate.
  final double? progress;
  final String statusText;
}

class ReelExtractorService {
  ReelExtractorService({
    MethodChannel? methodChannel,
    EventChannel? progressChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel('com.reelvault/extractor'),
        _progressChannel = progressChannel ??
            const EventChannel('com.reelvault/download_progress');

  final MethodChannel _methodChannel;
  final EventChannel _progressChannel;

  Stream<DownloadProgressEvent> get progressStream {
    return _progressChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        final rawProgress = event['progress'];
        double? normalized;
        if (rawProgress is num && rawProgress >= 0) {
          normalized = (rawProgress.toDouble() / 100.0).clamp(0.0, 1.0);
        }
        final status = (event['status'] as String?) ?? 'Downloading...';
        return DownloadProgressEvent(progress: normalized, statusText: status);
      }
      return const DownloadProgressEvent(
        progress: null,
        statusText: 'Downloading...',
      );
    });
  }

  Future<ReelMetadata> extractInfo(String url) async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, dynamic>(
        'extractInfo',
        {'url': url},
      );
      if (result == null) {
        throw Exception('No metadata returned for this Reel.');
      }
      return ReelMetadata.fromJson(result);
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Failed to fetch Reel info.');
    }
  }

  Future<String> downloadReel({
    required String url,
    required String outputDir,
    int maxHeight = 1080,
    bool audioOnly = false,
  }) async {
    try {
      final filePath = await _methodChannel.invokeMethod<String>(
        'downloadReel',
        {
          'url': url,
          'outputDir': outputDir,
          'maxHeight': maxHeight,
          'audioOnly': audioOnly,
        },
      );
      if (filePath == null || filePath.isEmpty) {
        throw Exception(
          audioOnly
              ? 'Download finished without producing an MP3 file.'
              : 'Download finished without producing a video file.',
        );
      }
      return filePath;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Failed to download Reel.');
    }
  }

  Future<String> getEngineVersion() async {
    try {
      final version =
          await _methodChannel.invokeMethod<String>('getEngineVersion');
      return version ?? 'Unknown';
    } on PlatformException {
      return 'Initializing...';
    }
  }

  Future<String> updateYtDlp() async {
    try {
      final status = await _methodChannel.invokeMethod<String>('updateYtDlp');
      return status ?? 'Update check finished.';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Failed to update yt-dlp.');
    }
  }

  Future<bool> hasInstagramSession() async {
    try {
      final connected =
          await _methodChannel.invokeMethod<bool>('hasInstagramSession');
      return connected ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> signInInstagram() async {
    try {
      final signedIn =
          await _methodChannel.invokeMethod<bool>('signInInstagram');
      return signedIn ?? false;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Instagram sign-in failed.');
    }
  }

  Future<void> signOutInstagram() async {
    await _methodChannel.invokeMethod<bool>('signOutInstagram');
  }
}
