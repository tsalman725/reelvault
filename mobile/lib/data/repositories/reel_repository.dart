import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/download_job.dart';
import '../../domain/models/reel_metadata.dart';
import '../../domain/models/save_preferences.dart';
import '../../domain/models/saved_clip.dart';
import '../services/download_history_service.dart';
import '../services/library_service.dart';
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

  /// Like [findYoutubeServer], but tries the saved address first.
  Future<String?> locateYoutubeServer();
  Future<ServerHealth> testServerConnection(String baseUrl);
  Future<ReelMetadata> fetchReelPreview(String url);
  Future<SavedClip> downloadMedia({
    required ReelMetadata metadata,
    required DownloadOption option,
    required String? collection,
    required DownloadCancelToken cancelToken,
    required void Function(DownloadProgressEvent event) onProgress,
    required void Function() onSaving,
  });
  Future<SavePreferences> loadSavePreferences();
  Future<void> saveSavePreferences(SavePreferences preferences);

  /// Tells the share card which server and choices to use.
  Future<void> syncQuickSave(SavePreferences preferences);

  /// Clips saved from the share card that are not in the library yet.
  Future<List<SavedClip>> loadQuickSaves();
  Future<void> removeQuickSaves(List<SavedClip> clips);

  Future<List<SavedClip>> loadClips();
  Future<void> saveClips(List<SavedClip> clips);
  Future<int?> readDuration(SavedClip clip);
  Future<File?> loadCover(SavedClip clip);
  Future<void> openMedia(SavedClip clip);
  Future<void> shareMedia(SavedClip clip);
  Future<void> deleteMedia(SavedClip clip);
}

class DefaultReelRepository implements ReelRepository {
  DefaultReelRepository({
    required ReelExtractorService extractorService,
    required SettingsService settingsService,
    required DownloadHistoryService historyService,
    LibraryService? libraryService,
    PcServerFinder? pcServerFinder,
  })  : _extractorService = extractorService,
        _settingsService = settingsService,
        _historyService = historyService,
        _libraryService = libraryService ?? LibraryService(),
        _pcServerFinder = pcServerFinder ?? PcServerFinder();

  final ReelExtractorService _extractorService;
  final SettingsService _settingsService;
  final DownloadHistoryService _historyService;
  final LibraryService _libraryService;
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
  Future<String?> locateYoutubeServer() async {
    final saved = await _settingsService.loadYoutubeServerUrl();
    if (saved.isNotEmpty && await _isReachable(saved)) return saved;
    // The PC gets a new address when the Wi-Fi changes, so look for it again.
    return findYoutubeServer();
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
  Future<SavedClip> downloadMedia({
    required ReelMetadata metadata,
    required DownloadOption option,
    required String? collection,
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

    return SavedClip(
      id: '${DateTime.now().millisecondsSinceEpoch}_${metadata.id}',
      title: metadata.title,
      uploader: metadata.uploader,
      platform: metadata.platform,
      qualityLabel: option.label,
      isAudio: option.isAudio,
      mediaUri: mediaUri,
      thumbnailUrl: metadata.thumbnailUrl,
      downloadedAtMillis: DateTime.now().millisecondsSinceEpoch,
      sourceUrl: metadata.sourceUrl,
      durationSeconds: metadata.durationSeconds,
      collection: collection,
    );
  }

  @override
  Future<SavePreferences> loadSavePreferences() =>
      _settingsService.loadSavePreferences();

  @override
  Future<void> saveSavePreferences(SavePreferences preferences) =>
      _settingsService.saveSavePreferences(preferences);

  @override
  Future<void> syncQuickSave(SavePreferences preferences) async {
    final option = preferences.option;
    await _libraryService.configureQuickSave({
      'enabled': preferences.savesSharedLinksDirectly,
      'serverUrl': await _settingsService.loadServerUrl(),
      'pcUrl': await _settingsService.loadYoutubeServerUrl(),
      'maxHeight': option.isAudio ? 1080 : option.maxHeight,
      'isAudio': option.isAudio,
      'qualityLabel': option.label,
      'collection': preferences.collection ?? '',
    });
  }

  @override
  Future<List<SavedClip>> loadQuickSaves() => _libraryService.quickSaves();

  @override
  Future<void> removeQuickSaves(List<SavedClip> clips) =>
      _libraryService.removeQuickSaves(clips);

  @override
  Future<List<SavedClip>> loadClips() => _historyService.loadHistory();

  @override
  Future<void> saveClips(List<SavedClip> clips) =>
      _historyService.saveHistory(clips);

  @override
  Future<int?> readDuration(SavedClip clip) =>
      _libraryService.readDuration(clip);

  @override
  Future<File?> loadCover(SavedClip clip) => _libraryService.cover(clip);

  @override
  Future<void> openMedia(SavedClip clip) =>
      _extractorService.openMedia(clip.mediaUri, clip.mimeType);

  @override
  Future<void> shareMedia(SavedClip clip) =>
      _extractorService.shareMedia(clip.mediaUri, clip.mimeType);

  @override
  Future<void> deleteMedia(SavedClip clip) async {
    await _extractorService.deleteMedia(clip.mediaUri);
    await _libraryService.deleteCover(clip);
  }

  /// YouTube blocks most cloud servers, so its links go to the user's PC.
  Future<String> _serverFor(String url) async {
    final mainServer = await _settingsService.loadServerUrl();
    if (!ReelMetadata.isYoutubeUrl(url)) return mainServer;

    final pcServer = await locateYoutubeServer();
    if (pcServer != null) return pcServer;
    final savedPc = await _settingsService.loadYoutubeServerUrl();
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
