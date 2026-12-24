import 'dart:async';

import 'reel_metadata.dart';

enum DownloadJobStatus { queued, downloading, saving, failed }

class DownloadCancelledException implements Exception {
  const DownloadCancelledException();
}

/// Lets the UI stop a download that is waiting on the network.
class DownloadCancelToken {
  final Completer<void> _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const DownloadCancelledException();
  }
}

class DownloadJob {
  DownloadJob({
    required this.id,
    required this.metadata,
    required this.option,
  });

  final int id;
  final ReelMetadata metadata;
  final DownloadOption option;

  DownloadJobStatus status = DownloadJobStatus.queued;
  double? progress;
  String statusText = 'Waiting...';
  DownloadCancelToken cancelToken = DownloadCancelToken();

  bool get isActive =>
      status == DownloadJobStatus.downloading ||
      status == DownloadJobStatus.saving;

  bool get isPending => isActive || status == DownloadJobStatus.queued;

  /// Once the file is being written to the Gallery it is too late to stop.
  bool get canCancel => status != DownloadJobStatus.saving;

  void resetForRetry() {
    status = DownloadJobStatus.queued;
    progress = null;
    statusText = 'Waiting...';
    cancelToken = DownloadCancelToken();
  }
}
