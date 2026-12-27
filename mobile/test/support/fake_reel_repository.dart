import 'dart:async';
import 'dart:io';

import 'package:reelvault/data/repositories/reel_repository.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
import 'package:reelvault/domain/models/download_job.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/domain/models/save_preferences.dart';
import 'package:reelvault/domain/models/saved_clip.dart';

const reelA = 'https://www.instagram.com/reel/AAA/';
const reelB = 'https://youtu.be/aqz-KE-bpKQ';

SavedClip savedClip(
  String id, {
  String title = 'Demo clip',
  String uploader = 'demo_user',
  ReelPlatform platform = ReelPlatform.instagram,
  bool isAudio = false,
  bool isLiked = false,
  String? collection,
  String sourceUrl = '',
  int durationSeconds = 30,
  int savedAt = 0,
}) {
  return SavedClip(
    id: id,
    title: title,
    uploader: uploader,
    platform: platform,
    qualityLabel: '1080p HD',
    isAudio: isAudio,
    mediaUri: 'content://media/$id',
    thumbnailUrl: null,
    downloadedAtMillis: savedAt,
    sourceUrl: sourceUrl,
    durationSeconds: durationSeconds,
    collection: collection,
    isLiked: isLiked,
  );
}

class FakeReelRepository implements ReelRepository {
  FakeReelRepository({
    this.failFetch = false,
    this.failDownload = false,
    this.holdDownloads = false,
    List<SavedClip> clips = const [],
  }) : storedClips = clips;

  bool failFetch;
  bool failDownload;

  /// When set, a preview does not arrive until this completes.
  Completer<void>? holdFetch;

  /// Keeps each download running until the test completes [heldDownloads].
  final bool holdDownloads;
  final List<Completer<void>> heldDownloads = [];
  final List<String> startedUrls = [];
  final List<DownloadOption> startedOptions = [];

  List<SavedClip> storedClips;
  List<SavedClip> waitingQuickSaves = [];
  final List<String> deletedIds = [];
  final Map<String, int> fileDurations = {};
  final Map<String, File> covers = {};

  SavePreferences storedPreferences = const SavePreferences();
  SavePreferences? syncedPreferences;

  String storedServerUrl = 'https://reelvault.example.com';
  String storedYoutubeServerUrl = '';
  String? pcOnWifi;
  bool isCloudReachable = true;

  @override
  Future<String> getServerUrl() async => storedServerUrl;

  @override
  Future<void> saveServerUrl(String url) async => storedServerUrl = url;

  @override
  Future<String> getYoutubeServerUrl() async => storedYoutubeServerUrl;

  @override
  Future<void> saveYoutubeServerUrl(String url) async =>
      storedYoutubeServerUrl = url;

  @override
  Future<String?> findYoutubeServer() async {
    if (pcOnWifi != null) storedYoutubeServerUrl = pcOnWifi!;
    return pcOnWifi;
  }

  @override
  Future<String?> locateYoutubeServer() => findYoutubeServer();

  @override
  Future<ServerHealth> testServerConnection(String baseUrl) async {
    if (!isCloudReachable) throw const SocketException('No route');
    return const ServerHealth(
      ok: true,
      ytDlpVersion: '2026.12.12',
      ffmpegAvailable: true,
    );
  }

  @override
  Future<ReelMetadata> fetchReelPreview(String url) async {
    await holdFetch?.future;
    if (failFetch) throw Exception('This video is unavailable.');
    return ReelMetadata(
      id: 'reel_1',
      platform: ReelPlatform.fromString(url),
      title: 'Demo clip',
      uploader: 'demo_user',
      durationSeconds: 30,
      thumbnailUrl: null,
      width: 1080,
      height: 1920,
      qualityLabel: '1080p Full HD',
      sourceUrl: url,
    );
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
    startedUrls.add(metadata.sourceUrl);
    startedOptions.add(option);
    onProgress(
      const DownloadProgressEvent(progress: 0.5, statusText: 'Downloading 50%'),
    );
    if (holdDownloads) {
      final held = Completer<void>();
      heldDownloads.add(held);
      await Future.any([held.future, cancelToken.whenCancelled]);
      cancelToken.throwIfCancelled();
    }
    if (failDownload) throw Exception('Download failed.');
    return savedClip(
      'new_${startedUrls.length}',
      title: metadata.title,
      platform: metadata.platform,
      isAudio: option.isAudio,
      collection: collection,
      sourceUrl: metadata.sourceUrl,
      savedAt: 1000 + startedUrls.length,
    );
  }

  @override
  Future<SavePreferences> loadSavePreferences() async => storedPreferences;

  @override
  Future<void> saveSavePreferences(SavePreferences preferences) async =>
      storedPreferences = preferences;

  @override
  Future<void> syncQuickSave(SavePreferences preferences) async =>
      syncedPreferences = preferences;

  @override
  Future<List<SavedClip>> loadQuickSaves() async => waitingQuickSaves;

  @override
  Future<void> removeQuickSaves(List<SavedClip> clips) async =>
      waitingQuickSaves = [];

  @override
  Future<List<SavedClip>> loadClips() async => storedClips;

  @override
  Future<void> saveClips(List<SavedClip> clips) async => storedClips = clips;

  @override
  Future<int?> readDuration(SavedClip clip) async => fileDurations[clip.id];

  @override
  Future<File?> loadCover(SavedClip clip) async => covers[clip.id];

  @override
  Future<void> openMedia(SavedClip clip) async {}

  @override
  Future<void> shareMedia(SavedClip clip) async {}

  @override
  Future<void> deleteMedia(SavedClip clip) async => deletedIds.add(clip.id);
}
