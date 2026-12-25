import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../../../data/repositories/reel_repository.dart';
import '../../../../data/services/background_download_service.dart';
import '../../../../domain/models/download_history_item.dart';
import '../../../../domain/models/download_job.dart';
import '../../../../domain/models/reel_metadata.dart';

enum HomeStatus {
  idle,
  fetchingPreview,
  previewReady,
  error,
}

/// A server address and the result of its last connection test.
class ServerSettings {
  String url = '';
  bool isTesting = false;
  bool connected = false;
  String? message;
}

class HomeViewModel extends ChangeNotifier {
  HomeViewModel({
    required ReelRepository repository,
    BackgroundDownloadService? backgroundService,
  })  : _repository = repository,
        _backgroundService = backgroundService {
    _backgroundService?.setCancelHandler(_cancelActiveJob);
    _initialize();
  }

  final ReelRepository _repository;
  final BackgroundDownloadService? _backgroundService;

  HomeStatus _status = HomeStatus.idle;
  HomeStatus get status => _status;

  String _inputUrl = '';
  String get inputUrl => _inputUrl;

  ReelMetadata? _preview;
  ReelMetadata? get preview => _preview;

  DownloadOption _selectedOption = DownloadOption.p1080;
  DownloadOption get selectedOption => _selectedOption;

  final List<DownloadJob> _jobs = [];
  List<DownloadJob> get jobs => List.unmodifiable(_jobs);
  bool get hasPendingDownloads => _jobs.any((job) => job.isPending);

  int _nextJobId = 1;
  bool _isProcessingQueue = false;
  int _previewRequestId = 0;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _successMessage;
  String? get successMessage => _successMessage;

  final ServerSettings mainServer = ServerSettings();

  /// Optional server on the user's PC, used only for YouTube links.
  final ServerSettings youtubeServer = ServerSettings();

  List<DownloadHistoryItem> _history = const [];
  List<DownloadHistoryItem> get history => _history;

  String? _detectedClipboardUrl;
  String? get detectedClipboardUrl => _detectedClipboardUrl;

  String? _dismissedClipboardUrl;
  bool _disposed = false;

  bool get isBusy => _status == HomeStatus.fetchingPreview;

  Future<void> _initialize() async {
    mainServer.url = await _repository.getServerUrl();
    youtubeServer.url = await _repository.getYoutubeServerUrl();
    if (_disposed) return;
    _history = await _repository.loadHistory();
    if (_disposed) return;
    notifyListeners();
  }

  void selectDownloadOption(DownloadOption option) {
    _selectedOption = option;
    notifyListeners();
  }

  void inspectClipboardText(String? rawClipboard) {
    if (rawClipboard == null || rawClipboard.trim().isEmpty) return;
    final extracted = ReelMetadata.extractSupportedUrl(rawClipboard);
    if (extracted == null) return;
    if (extracted == _inputUrl || extracted == _dismissedClipboardUrl) return;
    _detectedClipboardUrl = extracted;
    notifyListeners();
  }

  void dismissClipboardBanner() {
    _dismissedClipboardUrl = _detectedClipboardUrl;
    _detectedClipboardUrl = null;
    notifyListeners();
  }

  Future<void> acceptClipboardUrl() async {
    final url = _detectedClipboardUrl;
    if (url == null) return;
    _dismissedClipboardUrl = url;
    _detectedClipboardUrl = null;
    _inputUrl = url;
    notifyListeners();
    await fetchPreview();
  }

  Future<void> saveAndTestMainServer(String url) async {
    await _repository.saveServerUrl(url);
    mainServer.url = await _repository.getServerUrl();
    await _testServer(mainServer);
  }

  Future<void> saveAndTestYoutubeServer(String url) async {
    await _repository.saveYoutubeServerUrl(url);
    youtubeServer.url = await _repository.getYoutubeServerUrl();
    if (youtubeServer.url.isEmpty) {
      youtubeServer
        ..connected = false
        ..message = 'ReelVault will look for your PC when you use a YouTube link.';
      notifyListeners();
      return;
    }
    await _testServer(
      youtubeServer,
      failureMessage: 'Could not reach your PC. Check that the YouTube server '
          'is running and your phone is on the same Wi-Fi.',
    );
  }

  /// Returns the address found, so that the settings form can show it.
  Future<String?> findYoutubeServer() async {
    youtubeServer
      ..isTesting = true
      ..connected = false
      ..message = 'Looking for your PC...';
    notifyListeners();

    final found = await _repository.findYoutubeServer();
    youtubeServer
      ..isTesting = false
      ..connected = found != null
      ..message = found != null
          ? 'Found your PC at $found'
          : 'No PC found. Check that the YouTube server is running and your '
              'phone is on the same Wi-Fi, or enter the address it shows.';
    if (found != null) youtubeServer.url = found;
    if (!_disposed) notifyListeners();
    return found;
  }

  Future<void> _testServer(
    ServerSettings server, {
    String? failureMessage,
  }) async {
    server
      ..isTesting = true
      ..connected = false
      ..message = 'Connecting to server...';
    notifyListeners();

    try {
      final health = await _repository.testServerConnection(server.url);
      server
        ..connected = health.ok
        ..message = health.ok
            ? 'Connected • yt-dlp ${health.ytDlpVersion}${health.ffmpegAvailable ? ' • FFmpeg ready' : ''}'
            : 'Server responded, but health check failed.';
    } catch (e) {
      server.message = failureMessage ?? _cleanError(e);
    } finally {
      server.isTesting = false;
      if (!_disposed) notifyListeners();
    }
  }

  void updateInputUrl(String value) {
    _inputUrl = value;
    _successMessage = null;
    if (_status == HomeStatus.error) {
      _errorMessage = null;
      _status = _preview != null ? HomeStatus.previewReady : HomeStatus.idle;
    }
    notifyListeners();
  }

  void clear() {
    _inputUrl = '';
    _preview = null;
    _errorMessage = null;
    _successMessage = null;
    _status = HomeStatus.idle;
    notifyListeners();
  }

  Future<void> handleIncomingSharedText(String sharedText) async {
    final extracted = ReelMetadata.extractSupportedUrl(sharedText);
    if (extracted == null) {
      _errorMessage =
          'No supported Facebook, Instagram, X, or YouTube link found.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }
    _detectedClipboardUrl = null;
    _dismissedClipboardUrl = extracted;
    _inputUrl = extracted;
    notifyListeners();
    await fetchPreview();
  }

  Future<void> fetchPreview() async {
    final extractedUrl = ReelMetadata.extractSupportedUrl(_inputUrl);
    if (extractedUrl == null) {
      _errorMessage =
          'Please paste a valid Facebook, Instagram, X, or YouTube link.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    _inputUrl = extractedUrl;
    _dismissedClipboardUrl = extractedUrl;
    _detectedClipboardUrl = null;
    _errorMessage = null;
    _successMessage = null;
    _preview = null;
    // A newly shared link replaces one that is still loading.
    final requestId = ++_previewRequestId;
    _status = HomeStatus.fetchingPreview;
    notifyListeners();

    try {
      final metadata = await _repository.fetchReelPreview(extractedUrl);
      // Fetching a YouTube link may have found the PC at a new address.
      youtubeServer.url = await _repository.getYoutubeServerUrl();
      if (requestId != _previewRequestId) return;
      _errorMessage = null;
      _preview = metadata;
      _status = HomeStatus.previewReady;
    } catch (e) {
      if (requestId != _previewRequestId) return;
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
  }

  /// Adds the previewed clip to the queue, leaving the form free for another link.
  void downloadSelected() {
    final currentPreview = _preview;
    if (currentPreview == null) {
      _errorMessage = 'Fetch a preview before downloading.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    final alreadyQueued = _jobs.any(
      (job) =>
          job.isPending &&
          job.option == _selectedOption &&
          job.metadata.sourceUrl == currentPreview.sourceUrl,
    );
    clear();
    if (alreadyQueued) {
      _successMessage = 'This download is already in the queue.';
    } else {
      _jobs.add(
        DownloadJob(
          id: _nextJobId++,
          metadata: currentPreview,
          option: _selectedOption,
        ),
      );
    }
    notifyListeners();
    unawaited(_processQueue());
  }

  /// Stops a waiting or running download, or removes a failed one.
  void cancelJob(DownloadJob job) {
    if (!job.canCancel) return;
    job.cancelToken.cancel();
    // A running job is removed by _runJob once the transfer has stopped.
    if (!job.isActive) _jobs.remove(job);
    notifyListeners();
  }

  void retryJob(DownloadJob job) {
    if (job.status != DownloadJobStatus.failed) return;
    job.resetForRetry();
    notifyListeners();
    unawaited(_processQueue());
  }

  void _cancelActiveJob() {
    for (final job in _jobs) {
      if (job.isActive) {
        cancelJob(job);
        return;
      }
    }
  }

  Future<void> moveAppToBackground() async {
    await _backgroundService?.moveAppToBackground();
  }

  /// Downloads one clip at a time, which avoids triggering platform rate limits.
  Future<void> _processQueue() async {
    if (_isProcessingQueue) return;
    _isProcessingQueue = true;
    while (!_disposed) {
      final next =
          _jobs.where((job) => job.status == DownloadJobStatus.queued);
      if (next.isEmpty) break;
      await _runJob(next.first);
    }
    _isProcessingQueue = false;
    unawaited(_backgroundService?.stop());
  }

  Future<void> _runJob(DownloadJob job) async {
    void update(DownloadJobStatus status, String text, double? progress) {
      if (_disposed) return;
      job.status = status;
      job.statusText = text;
      job.progress = progress;
      notifyListeners();
      unawaited(
        _backgroundService?.show(
          title: job.metadata.title,
          text: text,
          progress: progress,
        ),
      );
    }

    update(DownloadJobStatus.downloading, 'Starting...', null);
    try {
      final historyItem = await _repository.downloadMedia(
        metadata: job.metadata,
        option: job.option,
        cancelToken: job.cancelToken,
        onProgress: (event) => update(
          DownloadJobStatus.downloading,
          event.statusText,
          event.progress,
        ),
        onSaving: () => update(DownloadJobStatus.saving, 'Saving...', null),
      );
      _jobs.remove(job);
      _history = [historyItem, ..._history];
      await _repository.saveHistory(_history);
      _successMessage = job.option.isAudio
          ? 'Saved MP3 audio to Music/ReelVault'
          : 'Saved ${job.option.label} video to Gallery (Movies/ReelVault)';
    } on DownloadCancelledException {
      _jobs.remove(job);
    } catch (e) {
      job.status = DownloadJobStatus.failed;
      job.statusText = _cleanError(e);
      job.progress = null;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> openHistoryItem(DownloadHistoryItem item) async {
    try {
      await _repository.openMedia(item);
    } catch (e) {
      _errorMessage = _cleanError(e);
      notifyListeners();
    }
  }

  Future<void> shareHistoryItem(DownloadHistoryItem item) async {
    try {
      await _repository.shareMedia(item);
    } catch (e) {
      _errorMessage = _cleanError(e);
      notifyListeners();
    }
  }

  Future<void> deleteHistoryItem(DownloadHistoryItem item) async {
    await _repository.deleteMedia(item);
    _history = _history.where((e) => e.id != item.id).toList();
    await _repository.saveHistory(_history);
    notifyListeners();
  }

  String _cleanError(Object error) {
    if (error is TimeoutException) {
      return 'The server took too long to respond. Please try again.';
    }
    final raw = error.toString();
    return raw.startsWith('Exception: ') ? raw.substring(11) : raw;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final job in _jobs) {
      job.cancelToken.cancel();
    }
    super.dispose();
  }
}
