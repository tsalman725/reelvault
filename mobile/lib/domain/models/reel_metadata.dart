enum ReelPlatform {
  facebook,
  instagram,
  youtube,
  x,
  unknown;

  String get displayName => switch (this) {
        ReelPlatform.facebook => 'Facebook',
        ReelPlatform.instagram => 'Instagram',
        ReelPlatform.youtube => 'YouTube',
        ReelPlatform.x => 'X',
        ReelPlatform.unknown => 'Reel',
      };

  static ReelPlatform fromString(String? value) {
    final normalized = (value ?? '').toLowerCase();
    if (normalized.contains('facebook') || normalized.contains('fb')) {
      return ReelPlatform.facebook;
    }
    if (normalized.contains('instagram') || normalized.contains('instagr')) {
      return ReelPlatform.instagram;
    }
    if (normalized.contains('youtu')) {
      return ReelPlatform.youtube;
    }
    // The server still calls it Twitter. History entries store the enum name.
    if (normalized.contains('twitter') ||
        normalized.contains('//x.com') ||
        normalized == 'x') {
      return ReelPlatform.x;
    }
    return ReelPlatform.unknown;
  }
}

enum DownloadOption {
  p1080(
    label: '1080p HD',
    shortLabel: '1080p',
    hint: 'Best',
    maxHeight: 1080,
    isAudio: false,
  ),
  p720(
    label: '720p HD',
    shortLabel: '720p',
    hint: 'Good',
    maxHeight: 720,
    isAudio: false,
  ),
  p480(
    label: '480p SD',
    shortLabel: '480p',
    hint: 'Small',
    maxHeight: 480,
    isAudio: false,
  ),
  mp3(
    label: 'MP3 Audio',
    shortLabel: 'MP3',
    hint: 'Sound only',
    maxHeight: 0,
    isAudio: true,
  );

  const DownloadOption({
    required this.label,
    required this.shortLabel,
    required this.hint,
    required this.maxHeight,
    required this.isAudio,
  });

  final String label;
  final String shortLabel;
  final String hint;
  final int maxHeight;
  final bool isAudio;
}

class ReelMetadata {
  const ReelMetadata({
    required this.id,
    required this.platform,
    required this.title,
    required this.uploader,
    required this.durationSeconds,
    required this.thumbnailUrl,
    required this.width,
    required this.height,
    required this.qualityLabel,
    required this.sourceUrl,
  });

  final String id;
  final ReelPlatform platform;
  final String title;
  final String uploader;
  final int durationSeconds;
  final String? thumbnailUrl;
  final int width;
  final int height;
  final String qualityLabel;
  final String sourceUrl;

  factory ReelMetadata.fromJson(Map<String, dynamic> json) {
    final sourceUrl = (json['sourceUrl'] as String?) ?? '';
    final rawPlatform = (json['platform'] as String?) ?? sourceUrl;
    final height = _parseInt(json['height']);
    final width = _parseInt(json['width']);
    final providedLabel = (json['qualityLabel'] as String?)?.trim() ?? '';

    return ReelMetadata(
      id: (json['id'] as String?) ?? 'reel',
      platform: ReelPlatform.fromString(rawPlatform),
      title: ((json['title'] as String?)?.trim().isNotEmpty ?? false)
          ? (json['title'] as String).trim()
          : 'Untitled Clip',
      uploader: ((json['uploader'] as String?)?.trim().isNotEmpty ?? false)
          ? (json['uploader'] as String).trim()
          : 'Unknown Creator',
      durationSeconds: _parseInt(json['durationSeconds']),
      thumbnailUrl: (json['thumbnailUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['thumbnailUrl'] as String).trim()
          : null,
      width: width,
      height: height,
      qualityLabel:
          providedLabel.isNotEmpty ? providedLabel : formatQualityLabel(height),
      sourceUrl: sourceUrl,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'platform': platform.name,
      'title': title,
      'uploader': uploader,
      'durationSeconds': durationSeconds,
      'thumbnailUrl': thumbnailUrl,
      'width': width,
      'height': height,
      'qualityLabel': qualityLabel,
      'sourceUrl': sourceUrl,
    };
  }

  static int _parseInt(Object? value) {
    if (value is int) return value;
    if (value is double) return value.round();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static String formatQualityLabel(int height) {
    if (height >= 1080) return '1080p Full HD';
    if (height >= 720) return '720p HD';
    if (height >= 480) return '${height}p SD';
    if (height > 0) return '${height}p';
    return 'Best up to 1080p';
  }

  static String? extractSupportedUrl(String rawText) {
    final urlPattern = RegExp(r'https?://[^\s]+', caseSensitive: false);
    final matches = urlPattern.allMatches(rawText);

    for (final match in matches) {
      final candidate = _cleanTrailingPunctuation(match.group(0) ?? '');
      final uri = Uri.tryParse(candidate);
      if (uri == null || uri.host.isEmpty) continue;
      if (isSupportedHost(uri.host)) {
        return candidate;
      }
    }
    return null;
  }

  static bool isYoutubeUrl(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'youtu.be' ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com');
  }

  static bool isSupportedHost(String host) {
    final normalized = host.toLowerCase();
    const allowedDomains = [
      'facebook.com',
      'fb.watch',
      'fb.com',
      'instagram.com',
      'instagr.am',
      'youtube.com',
      'youtu.be',
      'x.com',
      'twitter.com',
    ];
    for (final domain in allowedDomains) {
      if (normalized == domain || normalized.endsWith('.$domain')) {
        return true;
      }
    }
    return false;
  }

  static String _cleanTrailingPunctuation(String url) {
    return url.replaceFirst(RegExp(r'[),.;!?]+$'), '');
  }
}

/// Formats a length as 0:32 or 1:02:09.
String formatDuration(int totalSeconds) {
  final hours = totalSeconds ~/ 3600;
  final minutes = totalSeconds ~/ 60 % 60;
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  if (hours == 0) return '$minutes:$seconds';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
}
