import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelvault/ui/features/clip/clip_player_controller.dart';

import 'support/fake_reel_repository.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('com.reelvault/player');
  final calls = <MethodCall>[];
  var canPlay = true;
  var hasSound = true;

  setUp(() {
    calls.clear();
    canPlay = true;
    hasSound = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'open') {
        if (!canPlay) throw PlatformException(code: 'PLAY_FAILED');
        return {
          'textureId': 7,
          'width': 720,
          'height': 1280,
          'durationMs': 30000,
          'hasSound': hasSound,
        };
      }
      return call.method == 'position' ? 1500 : null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> sendEvent(String method) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method)),
        (_) {},
      );

  test('opens, plays and reports the position', () async {
    final player = ClipPlayerController();
    await player.open(savedClip('1'));
    expect(player.status, PlayerStatus.ready);
    expect(player.aspectRatio, 720 / 1280);
    expect(player.hasStarted, isFalse);

    await player.play();
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(player.isPlaying, isTrue);
    expect(player.position, const Duration(milliseconds: 1500));
    player.dispose();
  });

  test('starts again from the beginning after the end', () async {
    final player = ClipPlayerController();
    await player.open(savedClip('1'));
    await player.play();
    await sendEvent('onCompleted');
    expect(player.isPlaying, isFalse);
    expect(player.position, player.duration);

    await player.play();
    final seek = calls.lastWhere((call) => call.method == 'seek');
    expect(seek.arguments, {'positionMs': 0});
    player.dispose();
  });

  test('tells silent clips from sound the phone cannot play', () async {
    final normal = ClipPlayerController();
    await normal.open(savedClip('1'));
    expect(normal.sound, ClipSound.available);
    await sendEvent('onSoundFailed');
    expect(normal.sound, ClipSound.unsupported);
    normal.dispose();

    hasSound = false;
    final silent = ClipPlayerController();
    await silent.open(savedClip('2'));
    expect(silent.sound, ClipSound.missing);
    silent.dispose();
  });

  test('reports a clip that cannot be played', () async {
    canPlay = false;
    final player = ClipPlayerController();
    await player.open(savedClip('1'));
    expect(player.status, PlayerStatus.failed);
    player.dispose();
  });

  test('closing an old screen does not affect the new one', () async {
    final old = ClipPlayerController();
    await old.open(savedClip('1'));
    final next = ClipPlayerController();
    await next.open(savedClip('2'));
    await next.play();
    old.dispose();
    await pumpEventQueue();

    final sessions = [
      for (final call in calls)
        if (call.method == 'open' || call.method == 'close')
          (call.arguments as Map)['session'],
    ];
    expect(sessions[2], sessions[0]);
    expect(sessions[1], isNot(sessions[0]));

    await sendEvent('onPaused');
    expect(next.isPlaying, isFalse, reason: 'still hears events');
    next.dispose();
  });
}
