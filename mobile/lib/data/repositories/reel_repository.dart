import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/reel_metadata.dart';
import '../services/gallery_saver_service.dart';
import '../services/reel_extractor_service.dart';

abstract class ReelRepository {
  Stream<DownloadProgressEvent> get progressStream;
  Future<ReelMetadata> fetchReelPreview(String url);
  Future<void> downloadAndSaveToGallery(String url, {int maxHeight = 1080});
  Future<String> downloadAudioToMusic(String url);
  Future<String> getEngineVersion();
  Future<String> updateExtractor();
  Future<bool> hasInstagramSession();
  Future<bool> signInInstagram();
  Future<void> signOutInstagram();
}

class DefaultReelRepository implements ReelRepository {
  DefaultReelRepository({
    required ReelExtractorService extractorService,
    required GallerySaverService gallerySaverService,
  })  : _extractorService = extractorService,
        _gallerySaverService = gallerySaverService;

  final ReelExtractorService _extractorService;
  final GallerySaverService _gallerySaverService;

  @override
  Stream<DownloadProgressEvent> get progressStream =>
      _extractorService.progressStream;

  @override
  Future<ReelMetadata> fetchReelPreview(String url) {
    return _extractorService.extractInfo(url);
  }

  @override
  Future<void> downloadAndSaveToGallery(
    String url, {
    int maxHeight = 1080,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final workDir = Directory('${tempDir.path}/reelvault_downloads');
    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }

    final filePath = await _extractorService.downloadReel(
      url: url,
      outputDir: workDir.path,
      maxHeight: maxHeight,
    );

    await _gallerySaverService.saveVideoToGallery(filePath);
  }

  @override
  Future<String> downloadAudioToMusic(String url) async {
    final tempDir = await getTemporaryDirectory();
    final workDir = Directory('${tempDir.path}/reelvault_downloads');
    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }

    return _extractorService.downloadReel(
      url: url,
      outputDir: workDir.path,
      audioOnly: true,
    );
  }

  @override
  Future<String> getEngineVersion() => _extractorService.getEngineVersion();

  @override
  Future<String> updateExtractor() => _extractorService.updateYtDlp();

  @override
  Future<bool> hasInstagramSession() => _extractorService.hasInstagramSession();

  @override
  Future<bool> signInInstagram() => _extractorService.signInInstagram();

  @override
  Future<void> signOutInstagram() => _extractorService.signOutInstagram();
}
