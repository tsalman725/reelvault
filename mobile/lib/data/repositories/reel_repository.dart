import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/reel_metadata.dart';
import '../services/gallery_saver_service.dart';
import '../services/reel_extractor_service.dart';
import '../services/settings_service.dart';

abstract class ReelRepository {
  Stream<DownloadProgressEvent> get progressStream;
  Future<String> getServerUrl();
  Future<void> saveServerUrl(String url);
  Future<ServerHealth> testServerConnection(String baseUrl);
  Future<ReelMetadata> fetchReelPreview(String url);
  Future<void> downloadAndSaveToGallery(String url, {int maxHeight = 1080});
  Future<void> downloadAudioToMusic(String url);
}

class DefaultReelRepository implements ReelRepository {
  DefaultReelRepository({
    required ReelExtractorService extractorService,
    required GallerySaverService gallerySaverService,
    required SettingsService settingsService,
  })  : _extractorService = extractorService,
        _gallerySaverService = gallerySaverService,
        _settingsService = settingsService;

  final ReelExtractorService _extractorService;
  final GallerySaverService _gallerySaverService;
  final SettingsService _settingsService;

  @override
  Stream<DownloadProgressEvent> get progressStream =>
      _extractorService.progressStream;

  @override
  Future<String> getServerUrl() => _settingsService.loadServerUrl();

  @override
  Future<void> saveServerUrl(String url) => _settingsService.saveServerUrl(url);

  @override
  Future<ServerHealth> testServerConnection(String baseUrl) {
    final normalized = SettingsService.normalizeBaseUrl(baseUrl);
    return _extractorService.checkHealth(normalized);
  }

  @override
  Future<ReelMetadata> fetchReelPreview(String url) async {
    final baseUrl = await _settingsService.loadServerUrl();
    return _extractorService.extractInfo(baseUrl: baseUrl, url: url);
  }

  @override
  Future<void> downloadAndSaveToGallery(
    String url, {
    int maxHeight = 1080,
  }) async {
    final baseUrl = await _settingsService.loadServerUrl();
    final workDir = await _prepareWorkDir();
    final filePath = await _extractorService.downloadReel(
      baseUrl: baseUrl,
      url: url,
      outputDir: workDir.path,
      maxHeight: maxHeight,
      audioOnly: false,
    );
    await _gallerySaverService.saveVideoToGallery(filePath);
  }

  @override
  Future<void> downloadAudioToMusic(String url) async {
    final baseUrl = await _settingsService.loadServerUrl();
    final workDir = await _prepareWorkDir();
    final filePath = await _extractorService.downloadReel(
      baseUrl: baseUrl,
      url: url,
      outputDir: workDir.path,
      audioOnly: true,
    );
    await _extractorService.saveAudioToMusicFolder(filePath);
  }

  Future<Directory> _prepareWorkDir() async {
    final tempDir = await getTemporaryDirectory();
    final workDir = Directory('${tempDir.path}/reelvault_downloads');
    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }
    return workDir;
  }
}
