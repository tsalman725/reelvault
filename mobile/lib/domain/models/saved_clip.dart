import 'reel_metadata.dart';

/// A video or sound the user has saved to their phone.
///
/// Clips shared from other apps are written by QuickSaveService.kt in the same
/// JSON shape as [toJson].
class SavedClip {
  const SavedClip({
    required this.id,
    required this.title,
    required this.uploader,
    required this.platform,
    required this.qualityLabel,
    required this.isAudio,
    required this.mediaUri,
    required this.thumbnailUrl,
    required this.downloadedAtMillis,
    this.sourceUrl = '',
    this.durationSeconds = 0,
    this.collection,
    this.isLiked = false,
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

  /// Empty for clips saved before version 3.
  final String sourceUrl;

  /// Zero until the length has been read from the file.
  final int durationSeconds;

  /// Null for clips the user has not sorted.
  final String? collection;
  final bool isLiked;

  String get mimeType => isAudio ? 'audio/mpeg' : 'video/mp4';

  factory SavedClip.fromJson(Map<String, dynamic> json) {
    final collection = (json['collection'] as String?)?.trim() ?? '';
    return SavedClip(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Saved clip',
      uploader: (json['uploader'] as String?) ?? 'Unknown Creator',
      platform: ReelPlatform.fromString(json['platform'] as String?),
      qualityLabel: (json['qualityLabel'] as String?) ?? '1080p HD',
      isAudio: (json['isAudio'] as bool?) ?? false,
      mediaUri: (json['mediaUri'] as String?) ?? '',
      thumbnailUrl: json['thumbnailUrl'] as String?,
      downloadedAtMillis: (json['downloadedAtMillis'] as int?) ?? 0,
      sourceUrl: (json['sourceUrl'] as String?) ?? '',
      durationSeconds: (json['durationSeconds'] as int?) ?? 0,
      collection: collection.isEmpty ? null : collection,
      isLiked: (json['isLiked'] as bool?) ?? false,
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
      'sourceUrl': sourceUrl,
      'durationSeconds': durationSeconds,
      'collection': collection,
      'isLiked': isLiked,
    };
  }

  SavedClip copyWith({
    int? durationSeconds,
    bool? isLiked,
    String? Function()? collection,
  }) {
    return SavedClip(
      id: id,
      title: title,
      uploader: uploader,
      platform: platform,
      qualityLabel: qualityLabel,
      isAudio: isAudio,
      mediaUri: mediaUri,
      thumbnailUrl: thumbnailUrl,
      downloadedAtMillis: downloadedAtMillis,
      sourceUrl: sourceUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      collection: collection == null ? this.collection : collection(),
      isLiked: isLiked ?? this.isLiked,
    );
  }
}
