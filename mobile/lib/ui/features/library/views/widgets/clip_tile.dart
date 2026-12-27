import 'package:flutter/material.dart';

import '../../../../../domain/models/download_job.dart';
import '../../../../../domain/models/reel_metadata.dart';
import '../../../../../domain/models/saved_clip.dart';
import '../../../../core/theme/app_theme.dart';
import '../../view_models/library_view_model.dart';
import 'clip_cover.dart';

const double _labelHeight = 24;
const double _titleGap = 6;
const double _titleSize = 13;
const double _titleLineHeight = 1.3;
const double _maxTextScale = 1.4;

/// A saved clip in the grid, like a tape with its label along the bottom.
class ClipTile extends StatelessWidget {
  const ClipTile({
    super.key,
    required this.viewModel,
    required this.clip,
    required this.onTap,
  });

  final LibraryViewModel viewModel;
  final SavedClip clip;
  final VoidCallback onTap;

  /// The height a tile needs when it is [width] wide.
  static double heightFor(BuildContext context, double width) {
    final scaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _maxTextScale);
    final titleHeight = scaler.scale(_titleSize) * _titleLineHeight * 2;
    return width * 1.25 + _labelHeight + _titleGap + titleHeight.ceil() + 1;
  }

  @override
  Widget build(BuildContext context) {
    final duration =
        clip.durationSeconds > 0 ? formatDuration(clip.durationSeconds) : '';
    final site = clip.isAudio ? 'MP3' : clip.platform.displayName;
    return _Tile(
      cover: ClipCover(viewModel: viewModel, clip: clip),
      title: clip.title,
      label: site,
      detail: duration,
      color: AppColors.forClip(platform: clip.platform, isAudio: clip.isAudio),
      semanticLabel: '${clip.title}, $site, $duration',
      onTap: onTap,
    );
  }
}

/// A clip that is still being saved, with its progress over the picture.
class JobTile extends StatelessWidget {
  const JobTile({super.key, required this.job, required this.onTap});

  final DownloadJob job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final failed = job.status == DownloadJobStatus.failed;
    final progress = job.progress;
    final status = switch (job.status) {
      DownloadJobStatus.queued => 'Waiting',
      DownloadJobStatus.failed => 'Failed',
      DownloadJobStatus.saving => 'Saving',
      DownloadJobStatus.downloading =>
        progress == null ? 'Preparing' : '${(progress * 100).floor()}%',
    };
    final thumbnail = job.metadata.thumbnailUrl;
    return _Tile(
      cover: Stack(
        fit: StackFit.expand,
        children: [
          if (thumbnail == null)
            const EmptyCover()
          else
            Image.network(
              thumbnail,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, stackTrace) => const EmptyCover(),
            ),
          const ColoredBox(color: Color(0xB812202B)),
          Center(
            child: Text(
              status,
              style: TextStyle(
                fontFamily: AppTheme.labelFont,
                color: Colors.white,
                fontSize: status.endsWith('%') ? 28 : 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (job.isActive)
            Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                color: Colors.white,
                backgroundColor: Colors.white24,
              ),
            ),
        ],
      ),
      title: job.metadata.title,
      label: failed ? 'Tap for details' : job.option.shortLabel,
      detail: '',
      color: failed
          ? AppColors.light.danger
          : AppColors.forClip(
              platform: job.metadata.platform,
              isAudio: job.option.isAudio,
            ),
      semanticLabel: '${job.metadata.title}, $status',
      onTap: onTap,
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.cover,
    required this.title,
    required this.label,
    required this.detail,
    required this.color,
    required this.semanticLabel,
    required this.onTap,
  });

  final Widget cover;
  final String title;
  final String label;
  final String detail;
  final Color color;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const labelStyle = TextStyle(
      fontFamily: AppTheme.labelFont,
      color: Colors.white,
      fontSize: 12.5,
      fontWeight: FontWeight.w800,
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cover),
                    Container(
                      height: _labelHeight,
                      color: color,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.15,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: labelStyle,
                              ),
                            ),
                            Text(detail, style: labelStyle),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: _titleGap),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: _maxTextScale,
              child: Text(
                // Two lines even for short titles, so that rows line up.
                '$title\n',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: _titleSize,
                  height: _titleLineHeight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
