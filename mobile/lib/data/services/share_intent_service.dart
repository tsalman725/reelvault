import 'dart:async';
import 'package:flutter/services.dart';

class ShareIntentService {
  ShareIntentService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.reelvault/share');

  final MethodChannel _channel;
  final StreamController<String> _controller =
      StreamController<String>.broadcast();

  Stream<String> get sharedTextStream => _controller.stream;

  void initialize() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText') {
        final text = call.arguments as String?;
        if (text != null && text.trim().isNotEmpty) {
          _controller.add(text);
        }
      }
    });
  }

  Future<String?> getInitialSharedText() async {
    try {
      final text = await _channel.invokeMethod<String>('getInitialSharedText');
      if (text != null && text.trim().isNotEmpty) {
        return text;
      }
    } on PlatformException {
      return null;
    }
    return null;
  }

  void dispose() {
    _controller.close();
  }
}
