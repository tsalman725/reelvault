import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../../../data/repositories/reel_repository.dart';
import '../../../../data/services/reel_extractor_service.dart';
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
  }

  final ReelRepository _repository;
  StreamSubscription<DownloadProgressEvent>? _progressSubscription;

  HomeStatus _status = HomeStatus.idle;
  HomeStatus get status => _status;

  String _inputUrl = '';
  String get inputUrl => _inputUrl;

  ReelMetadata? _preview;
  ReelMetadata? get preview => _preview;

  double? _downloadProgress;
  double? get downloadProgress => _downloadProgress;

  String _progressLabel = '';
  String get progressLabel => _progressLabel;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _successMessage;
  String? get successMessage => _successMessage;

  String _engineVersion = 'Checking...';
  String get engineVersion => _engineVersion;

  bool _isUpdatingEngine = false;
  bool get isUpdatingEngine => _isUpdatingEngine;

  String? _engineUpdateMessage;
  String? get engineUpdateMessage => _engineUpdateMessage;

  bool _isInstagramConnected = false;
  bool get isInstagramConnected => _isInstagramConnected;

  bool get isBusy =>
      _status == HomeStatus.fetchingPreview ||
      _status == HomeStatus.downloading;

  void _onProgressEvent(DownloadProgressEvent event) {
    if (_status != HomeStatus.downloading) return;
    _downloadProgress = event.progress;
    _progressLabel = event.statusText;
    notifyListeners();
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
          'No public Facebook or Instagram Reel link found in shared text.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }
    _inputUrl = extracted;
    notifyListeners();
    await fetchPreview();
  }

  Future<void> fetchPreview() async {
    final extractedUrl = ReelMetadata.extractSupportedUrl(_inputUrl);
    if (extractedUrl == null) {
      _errorMessage =
          'Please paste a valid public Facebook or Instagram Reel link.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    _inputUrl = extractedUrl;
    _errorMessage = null;
    _successMessage = null;
    _preview = null;
    _status = HomeStatus.fetchingPreview;
    notifyListeners();

    try {
      final metadata = await _repository.fetchReelPreview(extractedUrl);
      _preview = metadata;
      _status = HomeStatus.previewReady;
    } catch (e) {
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
  }

  Future<void> downloadCurrentReel() async {
    final targetUrl =
        _preview?.sourceUrl ?? ReelMetadata.extractSupportedUrl(_inputUrl);
    if (targetUrl == null) {
      _errorMessage = 'Fetch a Reel preview before downloading.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    _errorMessage = null;
    _successMessage = null;
    _downloadProgress = null;
    _progressLabel = 'Preparing 1080p stream...';
    _status = HomeStatus.downloading;
    notifyListeners();

    try {
      await _repository.downloadAndSaveToGallery(targetUrl, maxHeight: 1080);
      _downloadProgress = 1.0;
      _progressLabel = 'Saved to Gallery!';
      _successMessage = 'Saved to Gallery (Movies/ReelVault)';
      _status = HomeStatus.saved;
    } catch (e) {
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
  }

  Future<void> downloadCurrentAudio() async {
    final targetUrl =
        _preview?.sourceUrl ?? ReelMetadata.extractSupportedUrl(_inputUrl);
    if (targetUrl == null) {
      _errorMessage = 'Fetch a Reel preview before downloading audio.';
      _status = HomeStatus.error;
      notifyListeners();
      return;
    }

    _errorMessage = null;
    _successMessage = null;
    _downloadProgress = null;
    _progressLabel = 'Extracting MP3 audio...';
    _status = HomeStatus.downloading;
    notifyListeners();

    try {
      await _repository.downloadAudioToMusic(targetUrl);
      _downloadProgress = 1.0;
      _progressLabel = 'Saved MP3 audio!';
      _successMessage = 'Saved MP3 audio to Music/ReelVault';
      _status = HomeStatus.saved;
    } catch (e) {
      _errorMessage = _cleanError(e);
      _status = HomeStatus.error;
    }
    notifyListeners();
  }

  Future<void> loadEngineVersion() async {
    _engineVersion = await _repository.getEngineVersion();
    _isInstagramConnected = await _repository.hasInstagramSession();
    notifyListeners();
  }

  Future<bool> signInInstagram() async {
    final connected = await _repository.signInInstagram();
    _isInstagramConnected = connected || await _repository.hasInstagramSession();
    notifyListeners();
    return _isInstagramConnected;
  }

  Future<void> signOutInstagram() async {
    await _repository.signOutInstagram();
    _isInstagramConnected = false;
    notifyListeners();
  }

  Future<void> updateExtractorEngine() async {
    if (_isUpdatingEngine) return;
    _isUpdatingEngine = true;
    _engineUpdateMessage = 'Checking for yt-dlp updates...';
    notifyListeners();

    try {
      final result = await _repository.updateExtractor();
      _engineUpdateMessage = result;
      _engineVersion = await _repository.getEngineVersion();
    } catch (e) {
      _engineUpdateMessage = _cleanError(e);
    } finally {
      _isUpdatingEngine = false;
      notifyListeners();
    }
  }

  String _cleanError(Object error) {
    final raw = error.toString();
    return raw.startsWith('Exception: ') ? raw.substring(11) : raw;
  }

  @override
  void dispose() {
    _progressSubscription?.cancel();
    super.dispose();
  }
}
