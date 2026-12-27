import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/reel_repository.dart';
import '../../../../data/services/background_download_service.dart';
import '../../../../domain/models/download_job.dart';
import '../../../../domain/models/library_query.dart';
import '../../../../domain/models/reel_metadata.dart';
import '../../../../domain/models/save_preferences.dart';
import '../../../../domain/models/saved_clip.dart';

/// The steps of saving one link.
enum SaveStep { enterLink, fetching, ready, failed }

/// A server address and the result of its last connection test.
class ServerSettings {
  String url = '';
  bool isTesting = false;
  bool connected = false;
  String? message;
}

/// A short message for the user, shown once.
class LibraryNotice {
  const LibraryNotice(this.text, {this.undo});

  final String text;
  final VoidCallback? undo;
}

class LibraryViewModel extends ChangeNotifier {
  LibraryViewModel({
    required ReelRepository repository,
    BackgroundDownloadService? backgroundService,
    this.undoTime = const Duration(seconds: 4),
  })  : _repository = repository,
        _backgroundService = backgroundService {
    _backgroundService?.setCancelHandler(_cancelActiveJob);
    ready = _initialize();
  }

  static const Duration _serverCheckInterval = Duration(minutes: 2);

  final ReelRepository _repository;
  final BackgroundDownloadService? _backgroundService;

  /// How long a deleted clip can be brought back.
  final Duration undoTime;

  /// Completes once the library has been loaded.
  late final Future<void> ready;
  bool _disposed = false;

  // Library

  List<SavedClip> _clips = const [];
  final Map<String, Timer> _pendingDeletes = {};
  final Set<String> _unreadableClips = {};
  bool _isReadingDurations = false;

  LibraryQuery _query = const LibraryQuery();
  LibraryQuery get query => _query;

  /// Saved clips, newest first, without those waiting to be deleted.
  List<SavedClip> get clips => [
        for (final clip in _clips)
          if (!_pendingDeletes.containsKey(clip.id)) clip,
      ];
  List<SavedClip> get visibleClips => _query.apply(clips);
  List<ClipCollection> get collections => ClipCollection.group(clips);

  LibraryNotice? _notice;

  // Saving a link

  SaveStep _saveStep = SaveStep.enterLink;
  SaveStep get saveStep => _saveStep;

  String _link = '';
  String get link => _link;

  ReelMetadata? _preview;
  ReelMetadata? get preview => _preview;

  String? _saveError;
  String? get saveError => _saveError;

  int _previewRequestId = 0;

  SavePreferences _preferences = const SavePreferences();
  SavePreferences get preferences => _preferences;

  String? _copiedLink;

  /// A supported link on the clipboard that has not been used yet.
  String? get copiedLink => _copiedLink;
  String? _handledLink;

  // Downloads

  final List<DownloadJob> _jobs = [];
  List<DownloadJob> get jobs => List.unmodifiable(_jobs);
  bool get hasPendingDownloads => _jobs.any((job) => job.isPending);
  int _nextJobId = 1;
  bool _isProcessingQueue = false;

  // Servers

  final ServerSettings mainServer = ServerSettings();

  /// The server on the user's PC, used only for YouTube links.
  final ServerSettings youtubeServer = ServerSettings();
  DateTime? _lastServerCheck;

  Future<void> _initialize() async {
    mainServer.url = await _repository.getServerUrl();
    youtubeServer.url = await _repository.getYoutubeServerUrl();
    _preferences = await _repository.loadSavePreferences();
    _clips = await _repository.loadClips();
    if (_disposed) return;
    _notify();
    await collectQuickSaves();
    unawaited(_syncQuickSave());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _show(String text, {VoidCallback? undo}) {
    _notice = LibraryNotice(text, undo: undo);
  }

  /// Returns the waiting message, if any, and clears it.
  LibraryNotice? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  // Library

  void search(String text) {
    _query = LibraryQuery(
      filter: _query.filter,
      collection: _query.collection,
      text: text,
    );
    _notify();
  }

  void showFilter(LibraryFilter filter) {
    _query = LibraryQuery(filter: filter, text: _query.text);
    _notify();
  }

  void showCollection(String? name) {
    _query = LibraryQuery(collection: name, text: _query.text);
    _notify();
  }

  SavedClip? clipById(String id) {
    for (final clip in clips) {
      if (clip.id == id) return clip;
    }
    return null;
  }

  Future<File?> loadCover(SavedClip clip) => _repository.loadCover(clip);

  Future<void> toggleLike(SavedClip clip) =>
      _replace(clip.id, (old) => old.copyWith(isLiked: !old.isLiked));

  Future<void> moveToCollection(SavedClip clip, String? name) async {
    await _replace(clip.id, (old) => old.copyWith(collection: () => name));
    _show(name == null ? 'Removed from its collection' : 'Moved to $name');
    _notify();
  }

  Future<void> _replace(
    String id,
    SavedClip Function(SavedClip old) change,
  ) async {
    _clips = [
      for (final clip in _clips) clip.id == id ? change(clip) : clip,
    ];
    _notify();
    await _repository.saveClips(_clips);
  }

  /// Hides the clip now, and deletes its file once undo is no longer offered.
  void deleteClip(SavedClip clip) {
    _pendingDeletes[clip.id] = Timer(undoTime, () => _finishDelete(clip));
    if (_query.collection != null && visibleClips.isEmpty) {
      _query = const LibraryQuery();
    }
    _show('Deleted from your phone', undo: () => _undoDelete(clip));
    _notify();
  }

  void _undoDelete(SavedClip clip) {
    _pendingDeletes.remove(clip.id)?.cancel();
    _notify();
  }

  Future<void> _finishDelete(SavedClip clip) async {
    await _repository.deleteMedia(clip);
    _clips = _clips.where((c) => c.id != clip.id).toList();
    _pendingDeletes.remove(clip.id);
    await _repository.saveClips(_clips);
  }

  Future<void> shareClip(SavedClip clip) =>
      _reportFailure(() => _repository.shareMedia(clip));

  Future<void> openInOtherApp(SavedClip clip) =>
      _reportFailure(() => _repository.openMedia(clip));

  Future<void> _reportFailure(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      _show(_cleanError(e));
      _notify();
    }
  }

  /// Adds clips that were saved from the share card while the app was closed.
  Future<void> collectQuickSaves() async {
    final found = await _repository.loadQuickSaves();
    if (found.isNotEmpty) {
      final known = {for (final clip in _clips) clip.id};
      _clips = [
        ...found.where((clip) => !known.contains(clip.id)),
        ..._clips,
      ]..sort((a, b) => b.downloadedAtMillis.compareTo(a.downloadedAtMillis));
      _notify();
      // Save first, so that nothing is lost if the app closes in between.
      await _repository.saveClips(_clips);
      await _repository.removeQuickSaves(found);
    }
    unawaited(_readMissingDurations());
  }

  /// Fills in lengths the site did not report, and those of older clips.
  Future<void> _readMissingDurations() async {
    if (_isReadingDurations) return;
    _isReadingDurations = true;
    var changed = false;
    for (final clip in _clips) {
      if (_disposed) break;
      if (clip.durationSeconds > 0 || _unreadableClips.contains(clip.id)) {
        continue;
      }
      final seconds = await _repository.readDuration(clip) ?? 0;
      if (seconds <= 0) {
        _unreadableClips.add(clip.id);
        continue;
      }
      changed = true;
      _clips = [
        for (final c in _clips)
          c.id == clip.id ? c.copyWith(durationSeconds: seconds) : c,
      ];
      _notify();
    }
    _isReadingDurations = false;
    if (changed && !_disposed) await _repository.saveClips(_clips);
  }

  // Saving a link

  void inspectClipboardText(String? text) {
    final found = text == null ? null : ReelMetadata.extractSupportedUrl(text);
    if (found == _copiedLink) return;
    _copiedLink = found == _handledLink ? null : found;
    _notify();
  }

  /// Starts saving the link in [text], or asks for one if there is none.
  Future<void> startSaving(String? text) async {
    _resetSave();
    if (text == null || text.trim().isEmpty) {
      _notify();
      return;
    }
    await fetchPreview(text);
  }

  void cancelSaving() {
    _resetSave();
    _notify();
  }

  void _resetSave() {
    // Ignore the answer to a request that is still running.
    _previewRequestId++;
    _saveStep = SaveStep.enterLink;
    _link = '';
    _preview = null;
    _saveError = null;
  }

  Future<void> fetchPreview(String text) async {
    final requestId = ++_previewRequestId;
    final url = ReelMetadata.extractSupportedUrl(text);
    _preview = null;
    if (url == null) {
      _link = text.trim();
      _saveStep = SaveStep.failed;
      _saveError = 'That is not a Facebook, Instagram, X or YouTube link.';
      _notify();
      return;
    }

    _link = url;
    _handledLink = url;
    _copiedLink = null;
    _saveError = null;
    _saveStep = SaveStep.fetching;
    _notify();

    try {
      final metadata = await _repository.fetchReelPreview(url);
      // Fetching a YouTube link may have found the PC at a new address.
      youtubeServer.url = await _repository.getYoutubeServerUrl();
      if (requestId != _previewRequestId) return;
      _preview = metadata;
      _saveStep = SaveStep.ready;
    } catch (e) {
      if (requestId != _previewRequestId) return;
      _saveError = _cleanError(e);
      _saveStep = SaveStep.failed;
    }
    _notify();
  }

  /// The clip already saved from the previewed link in the chosen form.
  SavedClip? get alreadySaved {
    final sourceUrl = _preview?.sourceUrl ?? '';
    if (sourceUrl.isEmpty) return null;
    for (final clip in clips) {
      if (clip.sourceUrl == sourceUrl &&
          clip.isAudio == _preferences.option.isAudio) {
        return clip;
      }
    }
    return null;
  }

  void chooseOption(DownloadOption option) =>
      _updatePreferences(_preferences.copyWith(option: option));

  void chooseCollection(String? name) =>
      _updatePreferences(_preferences.copyWith(collection: () => name));

  void setSavesSharedLinksDirectly(bool value) => _updatePreferences(
        _preferences.copyWith(savesSharedLinksDirectly: value),
      );

  void _updatePreferences(SavePreferences preferences) {
    _preferences = preferences;
    _notify();
    unawaited(_storePreferences(preferences));
  }

  Future<void> _storePreferences(SavePreferences preferences) async {
    await _repository.saveSavePreferences(preferences);
    await _syncQuickSave();
  }

  Future<void> _syncQuickSave() => _repository.syncQuickSave(_preferences);

  /// Adds the previewed link to the download queue.
  void save() {
    final metadata = _preview;
    if (metadata == null) return;
    final option = _preferences.option;
    final alreadyQueued = _jobs.any(
      (job) =>
          job.isPending &&
          job.option == option &&
          job.metadata.sourceUrl == metadata.sourceUrl,
    );
    if (alreadyQueued) {
      _show('This is already being saved');
    } else {
      _jobs.add(
        DownloadJob(
          id: _nextJobId++,
          metadata: metadata,
          option: option,
          collection: _preferences.collection,
        ),
      );
      _query = const LibraryQuery();
    }
    _resetSave();
    _notify();
    unawaited(_processQueue());
  }

  // Downloads

  /// Stops a waiting or running download, or removes a failed one.
  void cancelJob(DownloadJob job) {
    if (!job.canCancel) return;
    job.cancelToken.cancel();
    // A running job is removed by _runJob once the transfer has stopped.
    if (!job.isActive) _jobs.remove(job);
    _notify();
  }

  void retryJob(DownloadJob job) {
    if (job.status != DownloadJobStatus.failed) return;
    job.resetForRetry();
    _notify();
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
      _notify();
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
      final clip = await _repository.downloadMedia(
        metadata: job.metadata,
        option: job.option,
        collection: job.collection,
        cancelToken: job.cancelToken,
        onProgress: (event) => update(
          DownloadJobStatus.downloading,
          event.statusText,
          event.progress,
        ),
        onSaving: () => update(DownloadJobStatus.saving, 'Saving...', null),
      );
      _jobs.remove(job);
      _clips = [clip, ..._clips];
      await _repository.saveClips(_clips);
      _show(job.collection == null ? 'Saved' : 'Saved to ${job.collection}');
      unawaited(_readMissingDurations());
    } on DownloadCancelledException {
      _jobs.remove(job);
    } catch (e) {
      job.status = DownloadJobStatus.failed;
      job.statusText = _cleanError(e);
      job.progress = null;
    }
    _notify();
  }

  // Servers

  /// Checks both servers, unless that was done a moment ago.
  ///
  /// This also wakes up the cloud server, so it is ready when a link is pasted.
  Future<void> checkServers({bool force = false}) async {
    final last = _lastServerCheck;
    final isRecent = last != null &&
        DateTime.now().difference(last) < _serverCheckInterval;
    if (isRecent && !force) return;
    _lastServerCheck = DateTime.now();
    await ready;
    await Future.wait([_testServer(mainServer), _checkYoutubeServer()]);
  }

  Future<void> _checkYoutubeServer() async {
    if (youtubeServer.isTesting) return;
    youtubeServer.isTesting = true;
    _notify();
    final address = await _repository.locateYoutubeServer();
    youtubeServer
      ..isTesting = false
      ..connected = address != null
      ..url = address ?? youtubeServer.url;
    _notify();
    if (address != null) unawaited(_syncQuickSave());
  }

  Future<void> saveAndTestMainServer(String url) async {
    await _repository.saveServerUrl(url);
    mainServer.url = await _repository.getServerUrl();
    unawaited(_syncQuickSave());
    await _testServer(mainServer);
  }

  Future<void> saveAndTestYoutubeServer(String url) async {
    await _repository.saveYoutubeServerUrl(url);
    youtubeServer.url = await _repository.getYoutubeServerUrl();
    unawaited(_syncQuickSave());
    if (youtubeServer.url.isEmpty) {
      youtubeServer
        ..connected = false
        ..message = 'ReelVault will look for your PC when you use a '
            'YouTube link.';
      _notify();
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
    _notify();

    final found = await _repository.findYoutubeServer();
    youtubeServer
      ..isTesting = false
      ..connected = found != null
      ..message = found != null
          ? 'Found your PC at $found'
          : 'No PC found. Check that the YouTube server is running and your '
              'phone is on the same Wi-Fi, or enter the address it shows.';
    if (found != null) {
      youtubeServer.url = found;
      unawaited(_syncQuickSave());
    }
    _notify();
    return found;
  }

  Future<void> _testServer(
    ServerSettings server, {
    String? failureMessage,
  }) async {
    if (server.url.isEmpty) {
      server
        ..connected = false
        ..message = 'No server address yet. Enter one to start saving.';
      _notify();
      return;
    }
    server
      ..isTesting = true
      ..message = 'Connecting to server...';
    _notify();

    try {
      final health = await _repository.testServerConnection(server.url);
      server
        ..connected = health.ok
        ..message = health.ok
            ? 'Connected • yt-dlp ${health.ytDlpVersion}'
                '${health.ffmpegAvailable ? ' • FFmpeg ready' : ''}'
            : 'Server responded, but health check failed.';
    } catch (e) {
      server
        ..connected = false
        ..message = failureMessage ?? _cleanError(e);
    } finally {
      server.isTesting = false;
      _notify();
    }
  }

  String _cleanError(Object error) {
    if (error is TimeoutException) {
      return 'The server took too long to respond. Please try again.';
    }
    if (error is SocketException) {
      return 'Could not reach the server. Check your internet connection.';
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
    // Clips waiting to be deleted stay in the library, so nothing is lost.
    for (final timer in _pendingDeletes.values) {
      timer.cancel();
    }
    super.dispose();
  }
}
