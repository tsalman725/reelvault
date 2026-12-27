import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/reel_metadata.dart';
import '../../../../domain/models/saved_clip.dart';
import '../../../core/theme/app_theme.dart';
import '../../library/view_models/library_view_model.dart';
import '../../library/views/widgets/clip_cover.dart';
import '../../library/views/widgets/collection_chooser.dart';
import '../clip_player_controller.dart';
import 'full_screen_view.dart';
import 'player_widgets.dart';

/// Plays one saved clip and offers what can be done with it.
class ClipView extends StatefulWidget {
  const ClipView({super.key, required this.viewModel, required this.clipId});

  final LibraryViewModel viewModel;
  final String clipId;

  @override
  State<ClipView> createState() => _ClipViewState();
}

class _ClipViewState extends State<ClipView> with WidgetsBindingObserver {
  final ClipPlayerController _player = ClipPlayerController();

  /// Kept so that the screen stays filled while it closes after a delete.
  late SavedClip? _clip = widget.viewModel.clipById(widget.clipId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final clip = _clip;
    if (clip != null) unawaited(_player.open(clip));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_player.pause());
  }

  void _openFullScreen() {
    Navigator.push(
      context,
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            FullScreenView(player: _player),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _move(SavedClip clip) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => MoveClipSheet(
        viewModel: widget.viewModel,
        selected: clip.collection,
        onChanged: (name) {
          Navigator.pop(sheetContext);
          widget.viewModel.moveToCollection(clip, name);
        },
      ),
    );
  }

  Future<void> _copyLink(SavedClip clip) async {
    await Clipboard.setData(ClipboardData(text: clip.sourceUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Link copied')));
  }

  void _delete(SavedClip clip) {
    unawaited(_player.pause());
    Navigator.pop(context);
    widget.viewModel.deleteClip(clip);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle(Theme.of(context).brightness).copyWith(
        systemNavigationBarIconBrightness:
            Theme.of(context).brightness == Brightness.light
                ? Brightness.dark
                : Brightness.light,
      ),
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.viewModel,
            builder: (context, _) {
              final clip =
                  widget.viewModel.clipById(widget.clipId) ?? _clip;
              _clip = clip;
              if (clip == null) return const SizedBox.shrink();
              return _buildClip(context, clip);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildClip(BuildContext context, SavedClip clip) {
    final colors = AppColors.of(context);
    final collection = clip.collection;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(clip),
          Expanded(
            child: ListenableBuilder(
              listenable: _player,
              builder: (context, _) => _buildPlayer(context, clip),
            ),
          ),
          PlayerSlider(player: _player, color: colors.accent),
          Text(
            clip.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            collection == null
                ? clip.uploader
                : '${clip.uploader}, in $collection',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, color: colors.mutedInk),
          ),
          const SizedBox(height: 16),
          _buildActions(context, clip),
        ],
      ),
    );
  }

  Widget _buildTopBar(SavedClip clip) {
    return Row(
      children: [
        Transform.translate(
          offset: const Offset(-12, 0),
          child: IconButton(
            tooltip: 'Back to library',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
        const Spacer(),
        Transform.translate(
          offset: const Offset(12, 0),
          child: IconButton(
            tooltip: clip.isLiked ? 'Unlike' : 'Like',
            isSelected: clip.isLiked,
            color: AppColors.forClip(platform: ReelPlatform.instagram),
            icon: Icon(
              clip.isLiked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
            ),
            onPressed: () => widget.viewModel.toggleLike(clip),
          ),
        ),
      ],
    );
  }

  Widget _buildPlayer(BuildContext context, SavedClip clip) {
    const labelStyle = TextStyle(
      fontFamily: AppTheme.labelFont,
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w800,
    );
    final length = _player.duration > Duration.zero
        ? _player.duration.inSeconds
        : clip.durationSeconds;
    final hasFailed = _player.status == PlayerStatus.failed;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF12202B)),
                if (!hasFailed) ...[
                  if (_player.textureId != null)
                    PlayerPicture(player: _player),
                  // The first frame is not drawn until the clip is played.
                  if (!_player.hasStarted || _player.textureId == null)
                    ClipCover(
                      viewModel: widget.viewModel,
                      clip: clip,
                      fit: BoxFit.contain,
                    ),
                  PlayerTapArea(player: _player),
                  if (_player.textureId != null)
                    Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        tooltip: 'Full screen',
                        color: Colors.white,
                        icon: const Icon(
                          Icons.fullscreen_rounded,
                          size: 30,
                          shadows: [Shadow(blurRadius: 8)],
                        ),
                        onPressed: _openFullScreen,
                      ),
                    ),
                ] else
                  _PlayFailed(
                    onOpenElsewhere: () =>
                        widget.viewModel.openInOtherApp(clip),
                  ),
              ],
            ),
          ),
          Container(
            color: AppColors.forClip(
              platform: clip.platform,
              isAudio: clip.isAudio,
            ),
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(clip.platform.displayName, style: labelStyle),
                ),
                Text(
                  '${formatDuration(_player.position.inSeconds)} / '
                  '${formatDuration(length)}',
                  style: labelStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context, SavedClip clip) {
    final colors = AppColors.of(context);
    return Row(
      spacing: 8,
      children: [
        _Action(
          label: 'Share',
          icon: Icons.ios_share_rounded,
          background: colors.accent,
          foreground: Colors.white,
          onPressed: () => widget.viewModel.shareClip(clip),
        ),
        _Action(
          label: 'Move',
          icon: Icons.drive_file_move_outline,
          onPressed: () => _move(clip),
        ),
        // Clips saved before version 3 do not remember their link.
        if (clip.sourceUrl.isNotEmpty)
          _Action(
            label: 'Copy link',
            icon: Icons.link_rounded,
            onPressed: () => _copyLink(clip),
          ),
        _Action(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          foreground: colors.danger,
          onPressed: () => _delete(clip),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.background,
    this.foreground,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = foreground ?? colors.ink;
    return Expanded(
      child: Material(
        color: background ?? colors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayFailed extends StatelessWidget {
  const _PlayFailed({required this.onOpenElsewhere});

  final VoidCallback onOpenElsewhere;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Text(
              'This clip can’t be played here',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'It may have been deleted from your Gallery, or your phone does '
              'not support its format.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 15),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: onOpenElsewhere,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.light.ink,
              ),
              child: const Text('Open in another app'),
            ),
          ],
        ),
      ),
    );
  }
}
