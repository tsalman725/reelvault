import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../../domain/models/saved_clip.dart';
import '../../view_models/library_view_model.dart';

/// The picture for a saved clip, or a drawing while there is none.
class ClipCover extends StatelessWidget {
  const ClipCover({
    super.key,
    required this.viewModel,
    required this.clip,
    this.fit = BoxFit.cover,
  });

  final LibraryViewModel viewModel;
  final SavedClip clip;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (clip.isAudio) return const SoundCover();
    return FutureBuilder<File?>(
      future: viewModel.loadCover(clip),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return const EmptyCover();
        return Image.file(
          file,
          fit: fit,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (context, error, stackTrace) => const EmptyCover(),
        );
      },
    );
  }
}

class EmptyCover extends StatelessWidget {
  const EmptyCover({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF263845),
      child: Center(
        child: Icon(Icons.movie_outlined, color: Color(0xFF9FB2BE), size: 30),
      ),
    );
  }
}

/// A waveform, for clips that are only sound.
class SoundCover extends StatelessWidget {
  const SoundCover({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF0B4F45),
      child: CustomPaint(painter: _WaveformPainter()),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter();

  static const List<double> _heights = [.13, .32, .58, .24, .46, .27, .11];

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.shortestSide / (_heights.length + 1);
    final paint = Paint()
      ..color = const Color(0xFF8FE0CB)
      ..strokeWidth = step * .42
      ..strokeCap = StrokeCap.round;
    final left = size.width / 2 - step * (_heights.length - 1) / 2;
    for (final (index, height) in _heights.indexed) {
      final x = left + index * step;
      final half = size.shortestSide * height / 2;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) => false;
}
