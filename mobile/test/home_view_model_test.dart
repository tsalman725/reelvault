import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/data/repositories/reel_repository.dart';
import 'package:reelvault/data/services/reel_extractor_service.dart';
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

  String storedServerUrl = 'https://reelvault-api.onrender.com';
  String? lastFetchedUrl;
  String? lastDownloadedUrl;
  String? lastDownloadedAudioUrl;
  int? lastMaxHeight;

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
      platform: ReelPlatform.instagram,
      title: 'Demo Reel',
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
  Future<void> downloadAndSaveToGallery(
    String url, {
    int maxHeight = 1080,
  }) async {
    lastDownloadedUrl = url;
    lastMaxHeight = maxHeight;
    progressController.add(
      const DownloadProgressEvent(progress: 0.5, statusText: 'Downloading 50%'),
    );
    if (shouldFailDownload) {
      throw Exception('Permission denied.');
    }
  }

  @override
  Future<void> downloadAudioToMusic(String url) async {
    lastDownloadedAudioUrl = url;
    if (shouldFailDownload) {
      throw Exception('Audio extraction failed.');
    }
  }

  void dispose() {
    progressController.close();
  }
}

void main() {
  test('fetches preview and downloads 1080p reel successfully', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    vm.updateInputUrl('https://www.instagram.com/reel/XYZ123/');
    await vm.fetchPreview();

    expect(vm.status, HomeStatus.previewReady);
    expect(vm.preview?.title, 'Demo Reel');
    expect(repo.lastFetchedUrl, 'https://www.instagram.com/reel/XYZ123/');

    await vm.downloadCurrentReel();

    expect(vm.status, HomeStatus.saved);
    expect(repo.lastDownloadedUrl, 'https://www.instagram.com/reel/XYZ123/');
    expect(repo.lastMaxHeight, 1080);
    expect(vm.successMessage, contains('Gallery'));

    vm.dispose();
    repo.dispose();
  });

  test('downloads audio-only MP3 and tests server connection', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    final ok = await vm.saveAndTestServerUrl('https://reelvault-api.onrender.com');
    expect(ok, isTrue);
    expect(vm.serverConnected, isTrue);

    vm.updateInputUrl('https://www.facebook.com/reel/987654321');
    await vm.fetchPreview();
    await vm.downloadCurrentAudio();

    expect(vm.status, HomeStatus.saved);
    expect(
      repo.lastDownloadedAudioUrl,
      'https://www.facebook.com/reel/987654321',
    );
    expect(vm.successMessage, contains('MP3'));

    vm.dispose();
    repo.dispose();
  });

  test('rejects invalid URLs without calling repository', () async {
    final repo = FakeReelRepository();
    final vm = HomeViewModel(repository: repo);

    vm.updateInputUrl('https://example.com/not-a-reel');
    await vm.fetchPreview();

    expect(vm.status, HomeStatus.error);
    expect(repo.lastFetchedUrl, isNull);

    vm.dispose();
    repo.dispose();
  });
}
