import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../clip_player_controller.dart';
import 'player_widgets.dart';

/// Shows the clip that is already open on the whole screen.
class FullScreenView extends StatefulWidget {
  const FullScreenView({super.key, required this.player});

  final ClipPlayerController player;

  @override
  State<FullScreenView> createState() => _FullScreenViewState();
}

class _FullScreenViewState extends State<FullScreenView> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PlayerPicture(player: widget.player),
          PlayerTapArea(player: widget.player),
          SafeArea(
            minimum: const EdgeInsets.all(12),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: 'Leave full screen',
                    color: Colors.white,
                    icon: const Icon(
                      Icons.fullscreen_exit_rounded,
                      size: 32,
                      shadows: [Shadow(blurRadius: 8)],
                    ),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ),
                const Spacer(),
                PlayerSlider(player: widget.player, color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
