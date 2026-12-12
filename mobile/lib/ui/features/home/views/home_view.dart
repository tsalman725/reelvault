import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/services/share_intent_service.dart';
import '../../../../domain/models/download_history_item.dart';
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

class _HomeViewState extends State<HomeView> with WidgetsBindingObserver {
  final TextEditingController _urlController = TextEditingController();
  StreamSubscription<String>? _shareSubscription;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initShareIntent();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClipboard());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      widget.viewModel.inspectClipboardText(data?.text);
    } catch (_) {}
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
    if (_selectedTab != 0) {
      setState(() => _selectedTab = 0);
    }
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
    WidgetsBinding.instance.removeObserver(this);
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
          if (_selectedTab == 1) {
            return _buildHistoryTab(theme, colorScheme, vm);
          }
          return _buildDownloadTab(theme, colorScheme, vm);
        },
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) {
          final count = widget.viewModel.history.length;
          return NavigationBar(
            selectedIndex: _selectedTab,
            onDestinationSelected: (idx) => setState(() => _selectedTab = idx),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.download_outlined),
                selectedIcon: Icon(Icons.download_rounded),
                label: 'Download',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: const Icon(Icons.history_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: const Icon(Icons.history_rounded),
                ),
                label: 'History',
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDownloadTab(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
  ) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (vm.detectedClipboardUrl != null)
              _buildClipboardBanner(theme, colorScheme, vm),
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
  }

  Widget _buildClipboardBanner(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
  ) {
    final url = vm.detectedClipboardUrl!;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.primary.withAlpha(32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.primary.withAlpha(110)),
      ),
      child: Row(
        children: [
          Icon(Icons.content_paste_go_rounded, color: colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Link copied to clipboard',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: vm.isBusy
                ? null
                : () {
                    _urlController.text = url;
                    vm.acceptClipboardUrl();
                  },
            child: const Text('Fetch'),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: vm.dismissClipboardBanner,
          ),
        ],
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
              'Download Reels, Stories & Shorts',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Supports Facebook Reels, Instagram Reels & Stories, and YouTube Shorts.',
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
                hintText: 'Paste Facebook, Instagram, or YouTube Shorts link',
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
                          : 'Fetch Media',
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
              'Analyzing link & available qualities...',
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
    final selected = vm.selectedOption;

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
                Text(
                  'Choose Format & Quality',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: DownloadOption.values.map((option) {
                    final isSelected = selected == option;
                    return ChoiceChip(
                      selected: isSelected,
                      label: Text(option.label),
                      avatar: Icon(
                        option.isAudio
                            ? Icons.music_note_rounded
                            : Icons.hd_outlined,
                        size: 16,
                      ),
                      onSelected: isDownloading
                          ? null
                          : (_) => vm.selectDownloadOption(option),
                    );
                  }).toList(),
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
                  onPressed: isDownloading ? null : vm.downloadSelected,
                  icon: isDownloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          selected.isAudio
                              ? Icons.music_note_rounded
                              : Icons.download_rounded,
                        ),
                  label: Text(
                    isDownloading
                        ? 'Downloading...'
                        : selected.isAudio
                            ? 'Save Audio Only (MP3)'
                            : 'Save Video (${selected.label})',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
  ) {
    if (vm.history.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.video_library_outlined,
                size: 56,
                color: colorScheme.onSurfaceVariant.withAlpha(140),
              ),
              const SizedBox(height: 12),
              Text(
                'No downloads yet',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Videos and MP3 audio you save will appear here for quick play, share, or delete.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      itemCount: vm.history.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = vm.history[index];
        return _buildHistoryCard(theme, colorScheme, vm, item);
      },
    );
  }

  Widget _buildHistoryCard(
    ThemeData theme,
    ColorScheme colorScheme,
    HomeViewModel vm,
    DownloadHistoryItem item,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => vm.openHistoryItem(item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (item.thumbnailUrl != null &&
                          item.thumbnailUrl!.isNotEmpty)
                        Image.network(
                          item.thumbnailUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _miniPlaceholder(item.isAudio),
                        )
                      else
                        _miniPlaceholder(item.isAudio),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(150),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            item.isAudio
                                ? Icons.music_note_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.platform.displayName} • ${item.qualityLabel}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.uploader,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Share',
                    icon: const Icon(Icons.share_outlined, size: 20),
                    onPressed: () => vm.shareHistoryItem(item),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: colorScheme.error,
                    ),
                    onPressed: () => vm.deleteHistoryItem(item),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniPlaceholder(bool isAudio) {
    return Container(
      color: const Color(0xFF1E2030),
      child: Icon(
        isAudio ? Icons.audiotrack_rounded : Icons.movie_outlined,
        color: Colors.white54,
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
              '1. Copy any Facebook Reel, Instagram Reel/Story, or YouTube Shorts link (or tap Share -> ReelVault).\n'
              '2. Pick 1080p, 720p, 480p MP4, or MP3 Audio.\n'
              '3. Play, share, or manage saved clips anytime from the History tab.',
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
