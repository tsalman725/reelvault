import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../domain/models/saved_clip.dart';

enum PlayerStatus { loading, ready, failed }

enum ClipSound {
  available,

  /// The clip was made or shared without any sound.
  missing,

  /// There is sound, but this phone cannot play it.
  unsupported,
}

/// Plays one clip with Android's own player. See PlayerBridge.kt.
///
/// Android holds one player, so opening a clip replaces whatever was open before.
class ClipPlayerController extends ChangeNotifier {
  ClipPlayerController({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.reelvault/player') {
    _current = this;
    _channel.setMethodCallHandler(_handleEvent);
  }

  static ClipPlayerController? _current;
  static int _lastSession = 0;

  /// Lets a controller that closes late leave a newer one alone.
  final int _session = ++_lastSession;

  final MethodChannel _channel;
  Timer? _ticker;
  bool _disposed = false;

  PlayerStatus _status = PlayerStatus.loading;
  PlayerStatus get status => _status;

  /// Null for clips without a picture.
  int? get textureId => _textureId;
  int? _textureId;

  double get aspectRatio => _aspectRatio;
  double _aspectRatio = 9 / 16;

  ClipSound get sound => _sound;
  ClipSound _sound = ClipSound.available;

  Duration get duration => _duration;
  Duration _duration = Duration.zero;

  Duration get position => _position;
  Duration _position = Duration.zero;

  bool get isPlaying => _isPlaying;
  bool _isPlaying = false;

  /// Until the first play there is no picture to show, only the cover.
  bool get hasStarted => _hasStarted;
  bool _hasStarted = false;

  Future<void> open(SavedClip clip) async {
    try {
      final info = await _channel.invokeMapMethod<String, Object?>(
        'open',
        {'uri': clip.mediaUri, 'session': _session},
      );
      if (_disposed) return;
      final width = (info?['width'] as int?) ?? 0;
      final height = (info?['height'] as int?) ?? 0;
      _textureId = info?['textureId'] as int?;
      if (width > 0 && height > 0) _aspectRatio = width / height;
      _duration = Duration(milliseconds: (info?['durationMs'] as int?) ?? 0);
      if (info?['hasSound'] == false) _sound = ClipSound.missing;
      _status = PlayerStatus.ready;
    } on PlatformException {
      _status = PlayerStatus.failed;
    } on MissingPluginException {
      _status = PlayerStatus.failed;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggle() => _isPlaying ? pause() : play();

  Future<void> play() async {
    if (_status != PlayerStatus.ready) return;
    if (_position >= _duration) await seek(Duration.zero);
    await _channel.invokeMethod<void>('play');
    _isPlaying = true;
    _hasStarted = true;
    _ticker ??= Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _readPosition(),
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> pause() async {
    if (!_isPlaying) return;
    _stopTicking();
    await _channel.invokeMethod<void>('pause');
    if (!_disposed) notifyListeners();
  }

  Future<void> seek(Duration target) async {
    if (_status != PlayerStatus.ready) return;
    _position = target;
    notifyListeners();
    await _channel.invokeMethod<void>('seek', {
      'positionMs': target.inMilliseconds,
    });
  }

  Future<void> _readPosition() async {
    final milliseconds = await _channel.invokeMethod<int>('position');
    if (_disposed || !_isPlaying) return;
    _position = Duration(milliseconds: milliseconds ?? 0);
    notifyListeners();
  }

  Future<void> _handleEvent(MethodCall call) async {
    if (_disposed) return;
    switch (call.method) {
      case 'onCompleted':
        _stopTicking();
        _position = _duration;
      case 'onPaused':
        _stopTicking();
      case 'onSoundFailed':
        _sound = ClipSound.unsupported;
      case 'onError':
        _stopTicking();
        _status = PlayerStatus.failed;
    }
    notifyListeners();
  }

  void _stopTicking() {
    _isPlaying = false;
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTicking();
    if (_current == this) {
      _current = null;
      _channel.setMethodCallHandler(null);
    }
    unawaited(
      _channel.invokeMethod<void>('close', {'session': _session}).catchError(
        (Object _) {},
      ),
    );
    super.dispose();
  }
}
