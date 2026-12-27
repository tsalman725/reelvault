import 'reel_metadata.dart';
import 'saved_clip.dart';

enum LibraryFilter {
  all('All'),
  liked('Liked'),
  instagram('Instagram'),
  facebook('Facebook'),
  x('X'),
  youtube('YouTube'),
  sound('MP3');

  const LibraryFilter(this.label);

  final String label;

  bool matches(SavedClip clip) => switch (this) {
        LibraryFilter.all => true,
        LibraryFilter.liked => clip.isLiked,
        LibraryFilter.instagram => clip.platform == ReelPlatform.instagram,
        LibraryFilter.facebook => clip.platform == ReelPlatform.facebook,
        LibraryFilter.x => clip.platform == ReelPlatform.x,
        LibraryFilter.youtube => clip.platform == ReelPlatform.youtube,
        LibraryFilter.sound => clip.isAudio,
      };
}

/// What the library is currently showing.
class LibraryQuery {
  const LibraryQuery({
    this.filter = LibraryFilter.all,
    this.collection,
    this.text = '',
  });

  final LibraryFilter filter;
  final String? collection;
  final String text;

  bool get showsEverything =>
      filter == LibraryFilter.all && collection == null && text.trim().isEmpty;

  List<SavedClip> apply(Iterable<SavedClip> clips) {
    final words = text.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    return clips.where((clip) {
      if (!filter.matches(clip)) return false;
      if (collection != null && clip.collection != collection) return false;
      final searchable = '${clip.title} ${clip.uploader}'.toLowerCase();
      return words.every(searchable.contains);
    }).toList();
  }
}

/// A named group of clips, newest first.
class ClipCollection {
  const ClipCollection(this.name, this.clips);

  final String name;
  final List<SavedClip> clips;

  /// Groups [clips] by collection, with the most recently used one first.
  static List<ClipCollection> group(Iterable<SavedClip> clips) {
    final groups = <String, List<SavedClip>>{};
    for (final clip in clips) {
      final name = clip.collection;
      if (name != null) groups.putIfAbsent(name, () => []).add(clip);
    }
    return [
      for (final MapEntry(:key, :value) in groups.entries)
        ClipCollection(key, value),
    ];
  }
}
