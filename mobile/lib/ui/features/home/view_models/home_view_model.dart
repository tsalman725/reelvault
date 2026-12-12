import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../../../data/repositories/reel_repository.dart';
import '../../../../data/services/reel_extractor_service.dart';
import '../../../../domain/models/download_history_item.dart';
import '../../../../domain/models/reel_metadata.dart';

enum HomeStatus {
  idle,
  fetchingPreview,
  previewReady,
  downloading,
  saved,
  error,
}

class HomeViewModel extends ChangeNotifier {
  HomeViewModel({required ReelRepository repository})
      : _repository = repository {
    _progressSubscription = _repository.progressStream.listen(
      _onProgressEvent,
      onError: (_) {},
    );
    _initialize();
  }

  final ReelRepository _repository;
  StreamSubscription<DownloadProgressEvent>? _progressSubscription;

  HomeStatus _status = HomeStatus.idle;
  HomeStatus get status => _status;

  String _inputUrl = '';
  String get inputUrl => _inputUrl;

  ReelMetadata? _preview;
  ReelMetadata? get preview => _preview;

  DownloadOption _selectedOption = DownloadOption.p1080;
  DownloadOption get selectedOption => _selectedOption;

  double? _downloadProgress;
  double? get downloadProgress => _downloadProgress;

  String _progressLabel = '';
  String get progressLabel => _progressLabel;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _successMessage;
  String? get successMessage => _successMessage;

  String _serverUrl = '';
  String get serverUrl => _serverUrl;

  bool _isTestingServer = false;
  bool get isTestingServer => _isTestingServer;

  bool _serverConnected = false;
  bool get serverConnected => _serverConnected;

  String? _serverStatusMessage;
  String? get serverStatusMessage => _serverStatusMessage;

  List<DownloadHistoryItem> _history = const [];
  List<DownloadHistoryItem> get history => _history;

  String? _detectedClipboardUrl;
  String? get detectedClipboardUrl => _detectedClipboardUrl;

  String? _dismissedClipboardUrl;
  bool _disposed = false;

  bool get isBusy =>
      _status == HomeStatus.fetchingPreview ||
      _status == HomeStatus.downloading;

  Future<void> _initialize() async {
    _serverUrl = await _repository.getServerUrl();
    if (_disposed) return;
    _history = await _repository.loadHistory();
    if (_disposed) return;
    notifyListeners();
  }

  void _onProgressEvent(DownloadProgressEvent event) {
    if (_status != HomeStatus.downloading) return;
    _downloadProgress = event.progress;
    _progressLabel = event.statusText;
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

  Future<bool> saveAndTestServerUrl(String url) async {
    _isTestingServer = true;
    _serverStatusMessage = 'Connecting to server...';
    _serverConnected = false;
    notifyListeners();

    try {
      await _repository.saveServerUrl(url);
      _serverUrl = await _repository.getServerUrl();
      final health = await _repository.testServerConnection(_serverUrl);
      _serverConnected = health.ok;
      _serverStatusMessage = health.ok
          ? 'Connected • yt-dlp ${health.ytDlpVersion}${health.ffmpegAvailable ? ' • FFmpeg ready' : ''}'
          : 'Server responded, but health check failed.';
      return health.ok;
    } catch (e) {
      _serverConnected = false;
      _serverStatusMessage = _cleanError(e);
      return false;
    } finally {
      _isTestingServer = false;
      notifyListeners();
    }
  }

  void updateInputUrl(String value) {
    _inputUrl = value;
    if (_status == HomeStatus.error || _status == HomeStatus.saved) {
      _errorMessage = null;
      _successMessage = null;
      _status = _preview != null ? HomeStatus.previewReady : HomeStatus.idle;
    }
    notifyListeners();
  }

  void clear() {
    _inputUrl = '';
    _preview = null;
    _downloadProgress = null;
    _progressLabel = '';
    _errorMessage = null;
    _successMessage = null;
    _status = HomeStatus.idle;
    notifyListeners();
  }

  Future<void> handleIncomingSharedText(String sharedText) async {
    final extracted = ReelMetadata.extractSupportedUrl(sharedText);
    if (extracted == null) {
      _errorMessage =
          'No supported Facebook, Instagram, or YouTube Shorts link found.';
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
          'Please paste a valid Facebook, Instagram Reel/Story, or YouTube Shorts link.';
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
    _status = HomeStatus.fetchingPreview;
    notifyListeners();

    try {
      final metadata = await _repository.fetchReelPreview(extractedUrl);
      _preview = metadata;
      _serverConnected = true;
      _status = HomeStatus.previewReady;
    } catch (e) {
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
  }

  Future<void> downloadSelected() async {
    final currentPreview = _preview;
    if (currentPreview == null) {
      _errorMessage = 'Fetch a preview before downloading.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    _errorMessage = null;
    _successMessage = null;
    _downloadProgress = null;
    _progressLabel = _selectedOption.isAudio
        ? 'Extracting MP3 audio...'
        : 'Preparing ${_selectedOption.label} video...';
    _status = HomeStatus.downloading;
    notifyListeners();

    try {
      final historyItem = await _repository.downloadMedia(
        metadata: currentPreview,
        option: _selectedOption,
      );
      _history = [historyItem, ..._history];
      await _repository.saveHistory(_history);

      _downloadProgress = 1.0;
      _progressLabel = 'Saved!';
      _successMessage = _selectedOption.isAudio
          ? 'Saved MP3 audio to Music/ReelVault'
          : 'Saved ${_selectedOption.label} video to Gallery (Movies/ReelVault)';
      _status = HomeStatus.saved;
    } catch (e) {
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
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
    final raw = error.toString();
    return raw.startsWith('Exception: ') ? raw.substring(11) : raw;
  }

  @override
  void dispose() {
    _disposed = true;
    _progressSubscription?.cancel();
    super.dispose();
  }
}
