import 'package:flutter/material.dart';

import '../../../../../domain/models/reel_metadata.dart';
import '../../../../../domain/models/saved_clip.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/choice_button.dart';
import '../../view_models/library_view_model.dart';
import 'clip_cover.dart';
import 'collection_chooser.dart';

/// Takes the user from a link to a saved clip.
class SaveSheet extends StatelessWidget {
  const SaveSheet({
    super.key,
    required this.viewModel,
    required this.onWatch,
  });

  final LibraryViewModel viewModel;

  /// Called when the user wants to watch a clip they already have.
  final ValueChanged<SavedClip> onWatch;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          22,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) => switch (viewModel.saveStep) {
            SaveStep.enterLink ||
            SaveStep.failed =>
              _LinkForm(viewModel: viewModel),
            SaveStep.fetching => _Fetching(viewModel: viewModel),
            SaveStep.ready => _Ready(
                viewModel: viewModel,
                preview: viewModel.preview!,
                onWatch: onWatch,
              ),
          },
        ),
      ),
    );
  }
}

class _LinkForm extends StatefulWidget {
  const _LinkForm({required this.viewModel});

  final LibraryViewModel viewModel;

  @override
  State<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends State<_LinkForm> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.viewModel.link);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => widget.viewModel.fetchPreview(_controller.text);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final error = widget.viewModel.saveError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          error == null ? 'Paste a video link' : 'That didn’t work',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          error ?? 'From Facebook, Instagram, X or YouTube.',
          style: TextStyle(
            fontSize: 15,
            color: error == null ? colors.mutedInk : colors.danger,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _controller,
          autofocus: error == null,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Video link'),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _submit,
          child: Text(error == null ? 'Continue' : 'Try again'),
        ),
      ],
    );
  }
}

class _Fetching extends StatelessWidget {
  const _Fetching({required this.viewModel});

  final LibraryViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isYoutube = ReelMetadata.isYoutubeUrl(viewModel.link);
    final isAwake = isYoutube || viewModel.mainServer.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Getting the video...',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          isAwake
              ? viewModel.link
              : 'The server is waking up. This can take a minute.',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, color: colors.mutedInk),
        ),
        const SizedBox(height: 20),
        LinearProgressIndicator(
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          color: colors.accent,
          backgroundColor: colors.soft,
        ),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready({
    required this.viewModel,
    required this.preview,
    required this.onWatch,
  });

  final LibraryViewModel viewModel;
  final ReelMetadata preview;
  final ValueChanged<SavedClip> onWatch;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final preferences = viewModel.preferences;
    final option = preferences.option;
    final saved = viewModel.alreadySaved;
    final thumbnail = preview.thumbnailUrl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 78,
                height: 104,
                child: thumbnail == null
                    ? const EmptyCover()
                    : Image.network(
                        thumbnail,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (context, error, stackTrace) =>
                            const EmptyCover(),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preview.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _source,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, color: colors.mutedInk),
                  ),
                  if (saved != null)
                    TextButton(
                      onPressed: () => onWatch(saved),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.good,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 44),
                      ),
                      child: const Text('You already have this. Watch it'),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            for (final (index, choice) in DownloadOption.values.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(
                child: ChoiceButton(
                  label: choice.shortLabel,
                  detail: choice.hint,
                  isSelected: choice == option,
                  onPressed: () => viewModel.chooseOption(choice),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Put it in',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        CollectionChooser(
          viewModel: viewModel,
          selected: preferences.collection,
          onChanged: viewModel.chooseCollection,
        ),
        const SizedBox(height: 8),
        SharedLinksSwitch(viewModel: viewModel),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            viewModel.save();
          },
          child: Text(
            option.isAudio ? 'Save the sound' : 'Save in ${option.shortLabel}',
          ),
        ),
      ],
    );
  }

  String get _source {
    final parts = [
      '${preview.uploader} on ${preview.platform.displayName}',
      if (preview.durationSeconds > 0) formatDuration(preview.durationSeconds),
    ];
    return parts.join(', ');
  }
}

/// Turns saving from the share card on or off.
class SharedLinksSwitch extends StatelessWidget {
  const SharedLinksSwitch({super.key, required this.viewModel});

  final LibraryViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      activeTrackColor: colors.good,
      title: const Text(
        'Save shared links straight away',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        'When you share to ReelVault, use these choices without opening it',
        style: TextStyle(fontSize: 13.5, color: colors.mutedInk),
      ),
      value: viewModel.preferences.savesSharedLinksDirectly,
      onChanged: viewModel.setSavesSharedLinksDirectly,
    );
  }
}
