import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';

void main() {
  group('ReelMetadata.extractSupportedUrl', () {
    test('extracts Instagram reel URL from shared text with caption', () {
      const shared =
          'Check out this awesome reel! https://www.instagram.com/reel/C8xYz123AbC/?igsh=abcd1234.';
      expect(
        ReelMetadata.extractSupportedUrl(shared),
        'https://www.instagram.com/reel/C8xYz123AbC/?igsh=abcd1234',
      );
    });

    test('extracts Facebook reel and fb.watch URLs', () {
      expect(
        ReelMetadata.extractSupportedUrl(
          'https://www.facebook.com/reel/123456789012345',
        ),
        'https://www.facebook.com/reel/123456789012345',
      );
      expect(
        ReelMetadata.extractSupportedUrl('Watch this https://fb.watch/abc123XYZ/'),
        'https://fb.watch/abc123XYZ/',
      );
    });

    test('extracts YouTube Shorts and short links', () {
      for (final url in [
        'https://youtube.com/shorts/aqz-KE-bpKQ?feature=share',
        'https://youtu.be/aqz-KE-bpKQ?si=abc',
      ]) {
        expect(ReelMetadata.extractSupportedUrl('Watch $url'), url);
        expect(ReelPlatform.fromString(url), ReelPlatform.youtube);
      }
    });

    test('extracts X links from current and old addresses', () {
      for (final url in [
        'https://x.com/user/status/123?s=20',
        'https://twitter.com/user/status/123',
      ]) {
        expect(ReelMetadata.extractSupportedUrl('Look $url'), url);
        expect(ReelPlatform.fromString(url), ReelPlatform.x);
      }
      expect(
        ReelMetadata.extractSupportedUrl('https://netflix.com/user/status/1'),
        isNull,
      );
    });

    test('recognises X from the server and from saved history', () {
      expect(ReelPlatform.fromString('Twitter'), ReelPlatform.x);
      expect(ReelPlatform.fromString(ReelPlatform.x.name), ReelPlatform.x);
    });

    test('returns null for unsupported domains or non-URLs', () {
      expect(
        ReelMetadata.extractSupportedUrl('https://example.com/video/123'),
        isNull,
      );
      expect(ReelMetadata.extractSupportedUrl('not a link at all'), isNull);
    });
  });

  group('ReelMetadata JSON serialization', () {
    test('parses JSON and formats 1080p quality label and duration', () {
      final metadata = ReelMetadata.fromJson({
        'id': 'abc123',
        'platform': 'Instagram',
        'title': 'Sunset Timelapse',
        'uploader': 'creator_one',
        'durationSeconds': 65,
        'thumbnailUrl': 'https://cdn.example.com/thumb.jpg',
        'width': 1080,
        'height': 1920,
        'sourceUrl': 'https://www.instagram.com/reel/abc123/',
      });

      expect(metadata.platform, ReelPlatform.instagram);
      expect(metadata.qualityLabel, '1080p Full HD');
      expect(metadata.formattedDuration, '1:05');

      final serialized = metadata.toJson();
      expect(serialized['id'], 'abc123');
      expect(serialized['platform'], 'instagram');
      expect(serialized['height'], 1920);
    });
  });
}
