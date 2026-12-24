import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/download_history_item.dart';
import '../../domain/models/download_job.dart';
import '../../domain/models/reel_metadata.dart';
import '../services/download_history_service.dart';
import '../services/pc_server_finder.dart';
import '../services/reel_extractor_service.dart';
import '../services/settings_service.dart';

abstract class ReelRepository {
  Future<String> getServerUrl();
  Future<void> saveServerUrl(String url);
  Future<String> getYoutubeServerUrl();
  Future<void> saveYoutubeServerUrl(String url);

  /// Looks for the PC on the Wi-Fi and saves its address. Null if not found.
  Future<String?> findYoutubeServer();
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
    PcServerFinder? pcServerFinder,
  })  : _extractorService = extractorService,
        _settingsService = settingsService,
        _historyService = historyService,
        _pcServerFinder = pcServerFinder ?? PcServerFinder();

  final ReelExtractorService _extractorService;
  final SettingsService _settingsService;
  final DownloadHistoryService _historyService;
  final PcServerFinder _pcServerFinder;

  @override
  Future<String> getServerUrl() => _settingsService.loadServerUrl();

  @override
  Future<void> saveServerUrl(String url) => _settingsService.saveServerUrl(url);

  @override
  Future<String> getYoutubeServerUrl() =>
      _settingsService.loadYoutubeServerUrl();

  @override
  Future<void> saveYoutubeServerUrl(String url) =>
      _settingsService.saveYoutubeServerUrl(url);

  @override
  Future<String?> findYoutubeServer() async {
    final found = await _pcServerFinder.find();
    if (found == null || !await _isReachable(found)) return null;
    await _settingsService.saveYoutubeServerUrl(found);
    return found;
  }

  @override
  Future<ServerHealth> testServerConnection(String baseUrl) {
    final normalized = SettingsService.normalizeBaseUrl(baseUrl);
    return _extractorService.checkHealth(normalized);
  }

  @override
  Future<ReelMetadata> fetchReelPreview(String url) async {
    final baseUrl = await _serverFor(url);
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
    final baseUrl = await _serverFor(metadata.sourceUrl);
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

  /// YouTube blocks most cloud servers, so its links go to the user's PC.
  Future<String> _serverFor(String url) async {
    final mainServer = await _settingsService.loadServerUrl();
    if (!ReelMetadata.isYoutubeUrl(url)) return mainServer;

    final savedPc = await _settingsService.loadYoutubeServerUrl();
    if (savedPc.isNotEmpty && await _isReachable(savedPc)) return savedPc;

    // The PC gets a new address when the Wi-Fi changes, so look for it again.
    final foundPc = await findYoutubeServer();
    if (foundPc != null) return foundPc;
    if (savedPc.isEmpty) return mainServer;
    throw Exception(
      'Could not find your PC for YouTube. Check that the YouTube server '
      'is running on it and your phone is on the same Wi-Fi.',
    );
  }

  /// Uses a short timeout, because a PC that is off never answers.
  Future<bool> _isReachable(String baseUrl) async {
    try {
      final health = await _extractorService.checkHealth(
        baseUrl,
        timeout: const Duration(seconds: 4),
      );
      return health.ok;
    } catch (_) {
      return false;
    }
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
