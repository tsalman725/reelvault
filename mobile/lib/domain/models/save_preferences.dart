import 'reel_metadata.dart';

/// The choices used the next time something is saved.
class SavePreferences {
  const SavePreferences({
    this.option = DownloadOption.p1080,
    this.collection,
    this.savesSharedLinksDirectly = true,
  });

  final DownloadOption option;
  final String? collection;

  /// Whether links shared from other apps are saved without opening ReelVault.
  final bool savesSharedLinksDirectly;

  SavePreferences copyWith({
    DownloadOption? option,
    String? Function()? collection,
    bool? savesSharedLinksDirectly,
  }) {
    return SavePreferences(
      option: option ?? this.option,
      collection: collection == null ? this.collection : collection(),
      savesSharedLinksDirectly:
          savesSharedLinksDirectly ?? this.savesSharedLinksDirectly,
    );
  }
}
