import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/repositories/reel_repository.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
import 'package:reelvault/domain/models/download_history_item.dart';
import 'package:reelvault/domain/models/download_job.dart';
import 'package:reelvault/domain/models/reel_metadata.dart';
import 'package:reelvault/ui/features/home/view_models/home_view_model.dart';

class FakeReelRepository implements ReelRepository {
  FakeReelRepository({
    this.shouldFailFetch = false,
    this.shouldFailDownload = false,
    this.holdDownloads = false,
  });

  final bool shouldFailFetch;
  bool shouldFailDownload;

  /// Keeps each download running until the test completes [heldDownloads].
  final bool holdDownloads;
  final List<Completer<void>> heldDownloads = [];
  final List<String> startedUrls = [];

  String storedServerUrl = 'https://reelvault-api.hf.space';
  String? lastFetchedUrl;
  DownloadOption? lastDownloadedOption;
  List<DownloadHistoryItem> storedHistory = [];
  int deletedCount = 0;

  @override
  Future<String> getServerUrl() async => storedServerUrl;

  @override
  Future<void> saveServerUrl(String url) async {
    storedServerUrl = url;
  }

  String storedYoutubeServerUrl = '';

  @override
  Future<String> getYoutubeServerUrl() async => storedYoutubeServerUrl;

  @override
  Future<void> saveYoutubeServerUrl(String url) async {
    storedYoutubeServerUrl = url;
  }

  String? pcOnWifi;

  @override
  Future<String?> findYoutubeServer() async {
    if (pcOnWifi != null) storedYoutubeServerUrl = pcOnWifi!;
    return pcOnWifi;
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
    required DownloadCancelToken cancelToken,
    required void Function(DownloadProgressEvent event) onProgress,
    required void Function() onSaving,
  }) async {
    lastDownloadedOption = option;
    startedUrls.add(metadata.sourceUrl);
    onProgress(
      const DownloadProgressEvent(progress: 0.5, statusText: 'Downloading 50%'),
    );
    if (holdDownloads) {
      final held = Completer<void>();
      heldDownloads.add(held);
      await Future.any([held.future, cancelToken.whenCancelled]);
      cancelToken.throwIfCancelled();
    }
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
}

Future<void> queueLink(HomeViewModel vm, String url) async {
  vm.updateInputUrl(url);
  await vm.fetchPreview();
  vm.downloadSelected();
  await pumpEventQueue();
}

const reelA = 'https://www.instagram.com/reel/AAA/';
const reelB = 'https://youtu.be/aqz-KE-bpKQ';

void main() {
  test('fetches Facebook Reel, downloads 720p, and adds to history', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    vm.updateInputUrl('https://www.facebook.com/reel/1234567890');
    await vm.fetchPreview();

    expect(vm.status, HomeStatus.previewReady);
    expect(vm.preview?.platform, ReelPlatform.facebook);

    vm.selectDownloadOption(DownloadOption.p720);
    vm.downloadSelected();
    await pumpEventQueue();

    expect(vm.status, HomeStatus.idle);
    expect(vm.jobs, isEmpty);
    expect(vm.successMessage, contains('720p HD'));
    expect(repo.lastDownloadedOption, DownloadOption.p720);
    expect(vm.history.length, 1);

    await vm.deleteHistoryItem(vm.history.first);
    expect(vm.history, isEmpty);
    expect(repo.deletedCount, 1);

    vm.dispose();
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
  });

  test('downloads queued links one at a time', () async {
    final repo = FakeReelRepository(holdDownloads: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    await queueLink(vm, reelB);

    expect(repo.startedUrls, [reelA]);
    expect(vm.jobs.map((job) => job.status), [
      DownloadJobStatus.downloading,
      DownloadJobStatus.queued,
    ]);
    expect(vm.jobs.first.progress, 0.5);

    repo.heldDownloads.first.complete();
    await pumpEventQueue();
    expect(repo.startedUrls, [reelA, reelB]);

    repo.heldDownloads.last.complete();
    await pumpEventQueue();
    expect(vm.jobs, isEmpty);
    expect(vm.hasPendingDownloads, isFalse);
    expect(vm.history.length, 2);
    vm.dispose();
  });

  test('sharing a link does not disturb a running download', () async {
    final repo = FakeReelRepository(holdDownloads: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    await vm.handleIncomingSharedText('Look: $reelB');

    expect(vm.status, HomeStatus.previewReady);
    expect(vm.preview?.platform, ReelPlatform.youtube);
    expect(vm.jobs.single.status, DownloadJobStatus.downloading);
    vm.dispose();
  });

  test('cancelling a download starts the next one', () async {
    final repo = FakeReelRepository(holdDownloads: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    await queueLink(vm, reelB);
    vm.cancelJob(vm.jobs.first);
    await pumpEventQueue();

    expect(repo.startedUrls, [reelA, reelB]);
    expect(vm.jobs.single.metadata.sourceUrl, reelB);
    expect(vm.history, isEmpty);
    expect(vm.errorMessage, isNull);
    vm.dispose();
  });

  test('cancelling a waiting download removes it', () async {
    final repo = FakeReelRepository(holdDownloads: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    await queueLink(vm, reelB);
    vm.cancelJob(vm.jobs.last);
    repo.heldDownloads.first.complete();
    await pumpEventQueue();

    expect(repo.startedUrls, [reelA]);
    expect(vm.jobs, isEmpty);
    vm.dispose();
  });

  test('ignores a link that is already in the queue', () async {
    final repo = FakeReelRepository(holdDownloads: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    await queueLink(vm, reelA);

    expect(vm.jobs.length, 1);
    expect(vm.successMessage, contains('already in the queue'));
    vm.dispose();
  });

  test('a failed download can be retried', () async {
    final repo = FakeReelRepository(shouldFailDownload: true);
    final vm = HomeViewModel(repository: repo);

    await queueLink(vm, reelA);
    expect(vm.jobs.single.status, DownloadJobStatus.failed);
    expect(vm.jobs.single.statusText, 'Download failed.');
    expect(vm.hasPendingDownloads, isFalse);

    repo.shouldFailDownload = false;
    vm.retryJob(vm.jobs.single);
    await pumpEventQueue();
    expect(vm.jobs, isEmpty);
    expect(vm.history.length, 1);
    vm.dispose();
  });

  test('the YouTube server is saved separately and can be cleared',
      () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);
    final mainUrl = repo.storedServerUrl;

    await vm.saveAndTestYoutubeServer('http://192.168.0.10:8000');
    expect(vm.youtubeServer.connected, isTrue);
    expect(vm.mainServer.url, mainUrl);

    await vm.saveAndTestYoutubeServer('');
    expect(vm.youtubeServer.connected, isFalse);
    expect(vm.youtubeServer.message, contains('look for your PC'));
    expect(repo.storedServerUrl, mainUrl);
    vm.dispose();
  });

  test('finding the PC fills in its address', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    expect(await vm.findYoutubeServer(), isNull);
    expect(vm.youtubeServer.connected, isFalse);
    expect(vm.youtubeServer.message, contains('No PC found'));

    repo.pcOnWifi = 'http://192.168.0.10:18765';
    await vm.findYoutubeServer();
    expect(vm.youtubeServer.connected, isTrue);
    expect(vm.youtubeServer.url, 'http://192.168.0.10:18765');
    expect(vm.youtubeServer.isTesting, isFalse);
    vm.dispose();
  });
}
