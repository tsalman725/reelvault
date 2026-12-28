import 'package:flutter/material.dart';

import '../../../../domain/models/reel_metadata.dart';
import '../clip_player_controller.dart';

/// The moving picture, as large as fits without cropping.
class PlayerPicture extends StatelessWidget {
  const PlayerPicture({super.key, required this.player});

  final ClipPlayerController player;

  @override
  Widget build(BuildContext context) {
    final textureId = player.textureId;
    if (textureId == null) return const SizedBox.shrink();
    return Center(
      child: AspectRatio(
        aspectRatio: player.aspectRatio,
        child: Texture(textureId: textureId),
      ),
    );
  }
}

/// Plays or pauses with a tap anywhere, and shows a button while paused.
class PlayerTapArea extends StatelessWidget {
  const PlayerTapArea({super.key, required this.player});

  final ClipPlayerController player;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final isLoading = player.status == PlayerStatus.loading;
        return Semantics(
          button: true,
          label: player.isPlaying ? 'Pause' : 'Play',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isLoading ? null : player.toggle,
            child: AnimatedOpacity(
              opacity: player.isPlaying || isLoading ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: Center(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 46,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A button that stays visible on both bright and dark pictures.
class PlayerButton extends StatelessWidget {
  const PlayerButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  static const Color background = Color(0xA612202B);

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 28),
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: background,
      ),
      onPressed: onPressed,
    );
  }
}

/// Tells the user why a clip plays silently. Shows nothing for normal clips.
class SilentClipLabel extends StatelessWidget {
  const SilentClipLabel({super.key, required this.sound});

  final ClipSound sound;

  @override
  Widget build(BuildContext context) {
    final text = switch (sound) {
      ClipSound.available => null,
      ClipSound.missing => 'This clip has no sound',
      ClipSound.unsupported => 'Your phone can’t play this sound',
    };
    if (text == null) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: PlayerButton.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 13, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            const Icon(Icons.volume_off_rounded, color: Colors.white, size: 18),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlayerSlider extends StatelessWidget {
  const PlayerSlider({super.key, required this.player, required this.color});

  final ClipPlayerController player;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 6,
        activeTrackColor: color,
        thumbColor: color,
        inactiveTrackColor: color.withAlpha(60),
        disabledActiveTrackColor: color.withAlpha(60),
        disabledInactiveTrackColor: color.withAlpha(60),
        disabledThumbColor: Colors.transparent,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
        trackShape: const _FullWidthTrack(),
      ),
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final length = player.duration.inMilliseconds.toDouble();
          final canSeek = player.status == PlayerStatus.ready && length > 0;
          return Slider(
            max: canSeek ? length : 1,
            value: canSeek
                ? player.position.inMilliseconds.toDouble().clamp(0, length)
                : 0,
            semanticFormatterCallback: (value) =>
                formatDuration(value ~/ Duration.millisecondsPerSecond),
            onChanged: canSeek
                ? (value) => player.seek(Duration(milliseconds: value.round()))
                : null,
          );
        },
      ),
    );
  }
}

/// Lines the track up with the text above and below it.
class _FullWidthTrack extends RoundedRectSliderTrackShape {
  const _FullWidthTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight ?? 4;
    final top = offset.dy + (parentBox.size.height - height) / 2;
    return Rect.fromLTWH(offset.dx, top, parentBox.size.width, height);
  }
}
