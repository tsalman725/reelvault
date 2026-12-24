import 'package:flutter/services.dart';

/// Keeps downloads running while the app is in the background by showing an
/// Android foreground-service notification.
///
/// Downloads must still work if the notification cannot be shown, so platform
/// failures are ignored here.
class BackgroundDownloadService {
  BackgroundDownloadService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.reelvault/background');

  final MethodChannel _channel;

  /// Called when the user taps Cancel on the notification.
  void setCancelHandler(void Function() onCancel) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onCancelRequested') onCancel();
    });
  }

  Future<void> show({
    required String title,
    required String text,
    double? progress,
  }) {
    return _invoke('show', {
      'title': title,
      'text': text,
      'progress': progress == null ? -1 : (progress * 100).round(),
    });
  }

  Future<void> stop() => _invoke('stop');

  /// Hides the app without closing it, so running downloads survive.
  Future<void> moveAppToBackground() => _invoke('moveToBack');

  Future<void> _invoke(String method, [Map<String, Object?>? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
