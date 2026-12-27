import 'package:flutter/services.dart';

/// Something another screen asked the app to open.
class OpenRequest {
  const OpenRequest({this.link, this.clipId});

  /// Text shared from another app, which should contain a link.
  final String? link;

  /// A clip saved from the share card.
  final String? clipId;
}

class OpenRequestService {
  OpenRequestService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.reelvault/open');

  final MethodChannel _channel;

  /// Calls [onRequest] when a request arrives while the app is already open.
  void setRequestHandler(void Function() onRequest) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOpenRequest') onRequest();
    });
  }

  /// Returns the waiting request, if any, and clears it.
  Future<OpenRequest> take() async {
    try {
      final request =
          await _channel.invokeMapMethod<String, String?>('takeRequest');
      return OpenRequest(
        link: request?['link'],
        clipId: request?['clipId'],
      );
    } on PlatformException {
      return const OpenRequest();
    } on MissingPluginException {
      return const OpenRequest();
    }
  }
}
