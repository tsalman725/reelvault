import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/download_history_item.dart';
import '../../domain/models/download_job.dart';
import '../../domain/models/reel_metadata.dart';
import '../services/download_history_service.dart';
import '../services/reel_extractor_service.dart';
import '../services/settings_service.dart';

abstract class ReelRepository {
  Future<String> getServerUrl();
  Future<void> saveServerUrl(String url);
  Future<ServerHealth> testServerConnection(String baseUrl);
  Future<ReelMetadata> fetchReelPreview(String url);
  Future<DownloadHistoryItem> downloadMedia({
    required ReelMetadata metadata,
    required DownloadOption option,
    required DownloadCancelToken cancelToken,
    required void Function(DownloadProgressEvent event) onProgress,
    required void Function() onSaving,
  });
  Future<List<DownloadHistoryItem>> loadHistory();
  Future<void> saveHistory(List<DownloadHistoryItem> items);
  Future<void> openMedia(DownloadHistoryItem item);
  Future<void> shareMedia(DownloadHistoryItem item);
  Future<void> deleteMedia(DownloadHistoryItem item);
}

class DefaultReelRepository implements ReelRepository {
  DefaultReelRepository({
    required ReelExtractorService extractorService,
    required SettingsService settingsService,
    required DownloadHistoryService historyService,
  })  : _extractorService = extractorService,
        _settingsService = settingsService,
        _historyService = historyService;

  final ReelExtractorService _extractorService;
  final SettingsService _settingsService;
  final DownloadHistoryService _historyService;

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
  Future<DownloadHistoryItem> downloadMedia({
    required ReelMetadata metadata,
    required DownloadOption option,
    required DownloadCancelToken cancelToken,
    required void Function(DownloadProgressEvent event) onProgress,
    required void Function() onSaving,
  }) async {
    final baseUrl = await _settingsService.loadServerUrl();
    final workDir = await _prepareWorkDir();
    final tempPath = await _extractorService.downloadReel(
      baseUrl: baseUrl,
      url: metadata.sourceUrl,
      outputDir: workDir.path,
      maxHeight: option.isAudio ? 1080 : option.maxHeight,
      audioOnly: option.isAudio,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    onSaving();

    final mediaUri = await _extractorService.saveMediaToDevice(
      tempFilePath: tempPath,
      isAudio: option.isAudio,
    );

    return DownloadHistoryItem(
      id: '${DateTime.now().millisecondsSinceEpoch}_${metadata.id}',
      title: metadata.title,
      uploader: metadata.uploader,
      platform: metadata.platform,
      qualityLabel: option.label,
      isAudio: option.isAudio,
      mediaUri: mediaUri,
      thumbnailUrl: metadata.thumbnailUrl,
      downloadedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<DownloadHistoryItem>> loadHistory() =>
      _historyService.loadHistory();

  @override
  Future<void> saveHistory(List<DownloadHistoryItem> items) =>
      _historyService.saveHistory(items);

  @override
  Future<void> openMedia(DownloadHistoryItem item) =>
      _extractorService.openMedia(item.mediaUri, item.mimeType);

  @override
  Future<void> shareMedia(DownloadHistoryItem item) =>
      _extractorService.shareMedia(item.mediaUri, item.mimeType);

  @override
  Future<void> deleteMedia(DownloadHistoryItem item) =>
      _extractorService.deleteMedia(item.mediaUri);

  Future<Directory> _prepareWorkDir() async {
    final tempDir = await getTemporaryDirectory();
    final workDir = Directory('${tempDir.path}/reelvault_downloads');
    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }
    return workDir;
  }
}
