import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/domain/models/library_query.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/domain/models/saved_clip.dart';

import 'support/fake_reel_repository.dart';

void main() {
  final clips = [
    savedClip('boat', title: 'Sunset on the Padma', uploader: 'nodi'),
    savedClip('goal', title: 'Last-minute winner', isLiked: true),
    savedClip('flute', title: 'Flute by the river', isAudio: true),
  ];

  List<String> find(LibraryQuery query) =>
      [for (final clip in query.apply(clips)) clip.id];

  test('searches titles and creators for every word', () {
    expect(find(const LibraryQuery(text: 'SUNSET')), ['boat']);
    expect(find(const LibraryQuery(text: ' nodi  padma ')), ['boat']);
    expect(find(const LibraryQuery(text: 'sunset river')), isEmpty);
  });

  test('filters liked clips and sounds', () {
    expect(find(const LibraryQuery(filter: LibraryFilter.liked)), ['goal']);
    expect(find(const LibraryQuery(filter: LibraryFilter.sound)), ['flute']);
  });

  test('only counts as showing everything without any limit', () {
    expect(const LibraryQuery(text: ' ').showsEverything, isTrue);
    expect(const LibraryQuery(collection: 'Food').showsEverything, isFalse);
  });

  test('a clip survives being stored', () {
    final clip = savedClip(
      '1',
      platform: ReelPlatform.x,
      collection: 'Food',
      isLiked: true,
      sourceUrl: reelA,
    );
    expect(SavedClip.fromJson(clip.toJson()).toJson(), clip.toJson());
  });

  test('reads clips from older versions and from the share card', () {
    final old = SavedClip.fromJson({'id': '1', 'platform': 'facebook'});
    expect(old.sourceUrl, isEmpty);
    expect(old.collection, isNull);

    final shared = SavedClip.fromJson({
      'id': '2',
      'platform': 'Twitter',
      'durationSeconds': 12,
      'collection': null,
    });
    expect(shared.platform, ReelPlatform.x);
    expect(shared.durationSeconds, 12);
  });

  test('formats lengths', () {
    expect(formatDuration(32), '0:32');
    expect(formatDuration(65), '1:05');
    expect(formatDuration(3729), '1:02:09');
  });
}
