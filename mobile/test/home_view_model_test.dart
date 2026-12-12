import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/repositories/reel_repository.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
import 'package:reelvault/domain/models/download_history_item.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/ui/features/home/view_models/home_view_model.dart';

class FakeReelRepository implements ReelRepository {
  FakeReelRepository({
    this.shouldFailFetch = false,
    this.shouldFailDownload = false,
  });

  final bool shouldFailFetch;
  final bool shouldFailDownload;
  final StreamController<DownloadProgressEvent> progressController =
      StreamController<DownloadProgressEvent>.broadcast();

  String storedServerUrl = 'https://reelvault-api.hf.space';
  String? lastFetchedUrl;
  DownloadOption? lastDownloadedOption;
  List<DownloadHistoryItem> storedHistory = [];
  int deletedCount = 0;

  @override
  Stream<DownloadProgressEvent> get progressStream =>
      progressController.stream;

  @override
  Future<String> getServerUrl() async => storedServerUrl;

  @override
  Future<void> saveServerUrl(String url) async {
    storedServerUrl = url;
  }

  @override
  Future<ServerHealth> testServerConnection(String baseUrl) async {
    return const ServerHealth(
      ok: true,
      ytDlpVersion: '2026.04.01',
      ffmpegAvailable: true,
    );
  }

  @override
  Future<ReelMetadata> fetchReelPreview(String url) async {
    lastFetchedUrl = url;
    if (shouldFailFetch) {
      throw Exception('Private reel cannot be accessed.');
    }
    return ReelMetadata(
      id: 'reel_1',
      platform: ReelPlatform.fromString(url),
      title: 'Demo Clip',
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
  Future<DownloadHistoryItem> downloadMedia({
    required ReelMetadata metadata,
    required DownloadOption option,
  }) async {
    lastDownloadedOption = option;
    if (shouldFailDownload) {
      throw Exception('Download failed.');
    }
    return DownloadHistoryItem(
      id: 'hist_1',
      title: metadata.title,
      uploader: metadata.uploader,
      platform: metadata.platform,
      qualityLabel: option.label,
      isAudio: option.isAudio,
      mediaUri: 'content://media/external/video/media/1',
      thumbnailUrl: metadata.thumbnailUrl,
      downloadedAtMillis: 1700000000000,
    );
  }

  @override
  Future<List<DownloadHistoryItem>> loadHistory() async => storedHistory;

  @override
  Future<void> saveHistory(List<DownloadHistoryItem> items) async {
    storedHistory = items;
  }

  @override
  Future<void> openMedia(DownloadHistoryItem item) async {}

  @override
  Future<void> shareMedia(DownloadHistoryItem item) async {}

  @override
  Future<void> deleteMedia(DownloadHistoryItem item) async {
    deletedCount++;
  }

  void dispose() {
    progressController.close();
  }
}

void main() {
  test('fetches Facebook Reel, downloads 720p, and adds to history', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    vm.updateInputUrl('https://www.facebook.com/reel/1234567890');
    await vm.fetchPreview();

    expect(vm.status, HomeStatus.previewReady);
    expect(vm.preview?.platform, ReelPlatform.facebook);

    vm.selectDownloadOption(DownloadOption.p720);
    await vm.downloadSelected();

    expect(vm.status, HomeStatus.saved);
    expect(repo.lastDownloadedOption, DownloadOption.p720);
    expect(vm.history.length, 1);

    await vm.deleteHistoryItem(vm.history.first);
    expect(vm.history, isEmpty);
    expect(repo.deletedCount, 1);

    vm.dispose();
    repo.dispose();
  });

  test('auto-detects copied Instagram Story URL from clipboard', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    vm.inspectClipboardText(
      'https://www.instagram.com/stories/creator/9876543210/',
    );
    expect(
      vm.detectedClipboardUrl,
      'https://www.instagram.com/stories/creator/9876543210/',
    );

    await vm.acceptClipboardUrl();
    expect(vm.status, HomeStatus.previewReady);
    expect(vm.detectedClipboardUrl, isNull);

    vm.dispose();
    repo.dispose();
  });
}
