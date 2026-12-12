import 'reel_metadata.dart';

class DownloadHistoryItem {
  const DownloadHistoryItem({
    required this.id,
    required this.title,
    required this.uploader,
    required this.platform,
    required this.qualityLabel,
    required this.isAudio,
    required this.mediaUri,
    required this.thumbnailUrl,
    required this.downloadedAtMillis,
  });

  final String id;
  final String title;
  final String uploader;
  final ReelPlatform platform;
  final String qualityLabel;
  final bool isAudio;
  final String mediaUri;
  final String? thumbnailUrl;
  final int downloadedAtMillis;

  String get mimeType => isAudio ? 'audio/mpeg' : 'video/mp4';

  factory DownloadHistoryItem.fromJson(Map<String, dynamic> json) {
    return DownloadHistoryItem(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Saved Media',
      uploader: (json['uploader'] as String?) ?? 'Unknown Creator',
      platform: ReelPlatform.fromString(json['platform'] as String?),
      qualityLabel: (json['qualityLabel'] as String?) ?? '1080p HD',
      isAudio: (json['isAudio'] as bool?) ?? false,
      mediaUri: (json['mediaUri'] as String?) ?? '',
      thumbnailUrl: json['thumbnailUrl'] as String?,
      downloadedAtMillis: (json['downloadedAtMillis'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'uploader': uploader,
      'platform': platform.name,
      'qualityLabel': qualityLabel,
      'isAudio': isAudio,
      'mediaUri': mediaUri,
      'thumbnailUrl': thumbnailUrl,
      'downloadedAtMillis': downloadedAtMillis,
    };
  }
}
