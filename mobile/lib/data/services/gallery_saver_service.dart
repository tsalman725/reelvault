import 'dart:io';
import 'package:gal/gal.dart';

class GallerySaverService {
  static const String albumName = 'ReelVault';

  Future<void> saveVideoToGallery(String filePath) async {
    final hasAccess = await Gal.hasAccess(toAlbum: true);
    if (!hasAccess) {
      final granted = await Gal.requestAccess(toAlbum: true);
      if (!granted) {
        throw Exception(
          'Storage/Gallery permission is required to save Reels to your Gallery.',
        );
      }
    }

    await Gal.putVideo(filePath, album: albumName);

    // Clean up temporary cache file after MediaStore import succeeds.
    final tempFile = File(filePath);
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
  }
}
