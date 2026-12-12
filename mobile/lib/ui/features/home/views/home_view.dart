import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/services/share_intent_service.dart';
import '../../../../domain/models/reel_metadata.dart';
import '../../settings/views/settings_sheet.dart';
import '../view_models/home_view_model.dart';

class HomeView extends StatefulWidget {
  const HomeView({
    super.key,
    required this.viewModel,
    required this.shareIntentService,
    required this.currentThemeMode,
    required this.onThemeModeChanged,
  });

  final HomeViewModel viewModel;
  final ShareIntentService shareIntentService;
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  final TextEditingController _urlController = TextEditingController();
  StreamSubscription<String>? _shareSubscription;

  @override
  void initState() {
    super.initState();
    _initShareIntent();
  }

  Future<void> _initShareIntent() async {
    widget.shareIntentService.initialize();
    _shareSubscription = widget.shareIntentService.sharedTextStream.listen(
      _onSharedTextReceived,
    );

    final initialShared =
        await widget.shareIntentService.getInitialSharedText();
    if (initialShared != null && mounted) {
      _onSharedTextReceived(initialShared);
    }
  }

  void _onSharedTextReceived(String sharedText) {
    final extracted = ReelMetadata.extractSupportedUrl(sharedText);
    _urlController.text = extracted ?? sharedText;
    widget.viewModel.handleIncomingSharedText(sharedText);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    final extracted = ReelMetadata.extractSupportedUrl(pasted);
    _urlController.text = extracted ?? pasted;
    widget.viewModel.updateInputUrl(_urlController.text);
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => SettingsSheet(
        viewModel: widget.viewModel,
        currentThemeMode: widget.currentThemeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
      ),
    );
  }

  @override
  void dispose() {
    _shareSubscription?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: colorScheme.primary.withAlpha(40),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: colorScheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'ReelVault',
              style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _openSettings,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) {
          final vm = widget.viewModel;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildLinkInputCard(theme, colorScheme, vm),
                  const SizedBox(height: 16),
                  if (vm.status == HomeStatus.fetchingPreview)
                    _buildLoadingCard(theme),
                  if (vm.errorMessage != null)
                    _buildAlertCard(
                      theme: theme,
                      icon: Icons.error_outline_rounded,
                      color: colorScheme.error,
                      message: vm.errorMessage!,
                    ),
                  if (vm.successMessage != null)
                    _buildAlertCard(
                      theme: theme,
                      icon: Icons.check_circle_outline_rounded,
                      color: const Color(0xFF34D399),
                      message: vm.successMessage!,
                    ),
                  if (vm.preview != null) ...[
                    const SizedBox(height: 4),
                    _buildPreviewCard(theme, colorScheme, vm, vm.preview!),
                  ] else if (vm.status == HomeStatus.idle) ...[
                    const SizedBox(height: 12),
                    _buildTipsCard(theme, colorScheme),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLinkInputCard(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Download Public Reels',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Paste a Facebook or Instagram Reel link, or share directly from the app.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _urlController,
              enabled: !vm.isBusy,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.search,
              onChanged: vm.updateInputUrl,
              onSubmitted: (_) => vm.fetchPreview(),
              decoration: InputDecoration(
                hintText: 'https://www.instagram.com/reel/...',
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: _urlController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: vm.isBusy
                            ? null
                            : () {
                                _urlController.clear();
                                vm.clear();
                              },
                      )
                    : IconButton(
                        tooltip: 'Paste',
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: vm.isBusy ? null : _pasteFromClipboard,
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: vm.isBusy ? null : _pasteFromClipboard,
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  label: const Text('Paste'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: vm.isBusy ? null : vm.fetchPreview,
                    icon: const Icon(Icons.search_rounded),
                    label: Text(
                      vm.status == HomeStatus.fetchingPreview
                          ? 'Fetching...'
                          : 'Fetch Reel',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'Analyzing Reel & checking 1080p stream...',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertCard({
    required ThemeData theme,
    required IconData icon,
    required Color color,
    required String message,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
    ReelMetadata preview,
  ) {
    final isDownloading = vm.status == HomeStatus.downloading;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (preview.thumbnailUrl != null)
                  Image.network(
                    preview.thumbnailUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        _thumbnailPlaceholder(),
                  )
                else
                  _thumbnailPlaceholder(),
                Positioned(
                  top: 12,
                  left: 12,
                  child: _badge(
                    label: preview.platform.displayName,
                    background: Colors.black.withAlpha(185),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: _badge(
                    label: preview.qualityLabel,
                    background: colorScheme.primary.withAlpha(230),
                  ),
                ),
                if (preview.durationSeconds > 0)
                  Positioned(
                    bottom: 10,
                    right: 12,
                    child: _badge(
                      label: preview.formattedDuration,
                      background: Colors.black.withAlpha(185),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preview.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.person_outline_rounded,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        preview.uploader,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (isDownloading) ...[
                  LinearProgressIndicator(
                    value: vm.downloadProgress,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    vm.progressLabel.isNotEmpty
                        ? vm.progressLabel
                        : 'Downloading...',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                FilledButton.icon(
                  onPressed: isDownloading ? null : vm.downloadCurrentReel,
                  icon: isDownloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded),
                  label: Text(
                    isDownloading
                        ? 'Downloading...'
                        : 'Save Video (${preview.qualityLabel})',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: isDownloading ? null : vm.downloadCurrentAudio,
                  icon: const Icon(Icons.music_note_rounded, size: 20),
                  label: const Text('Save Audio Only (MP3)'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbnailPlaceholder() {
    return Container(
      color: const Color(0xFF1E2030),
      child: const Center(
        child: Icon(Icons.movie_outlined, size: 48, color: Colors.white54),
      ),
    );
  }

  Widget _badge({required String label, required Color background}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTipsCard(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bolt_rounded, color: colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Quick Tip',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '1. Open any public Facebook or Instagram Reel.\n'
              '2. Tap Share -> More -> ReelVault (or Copy Link & Paste above).\n'
              '3. ReelVault downloads & merges up to 1080p MP4 directly on your phone and saves it to your Gallery.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
