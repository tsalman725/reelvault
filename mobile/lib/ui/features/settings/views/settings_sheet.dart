import 'package:flutter/material.dart';

import '../../home/view_models/home_view_model.dart';

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.viewModel,
    required this.currentThemeMode,
    required this.onThemeModeChanged,
  });

  final HomeViewModel viewModel;
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late ThemeMode _selectedMode;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.currentThemeMode;
    widget.viewModel.loadEngineVersion();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: ListenableBuilder(
          listenable: widget.viewModel,
          builder: (context, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.onSurfaceVariant.withAlpha(90),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Settings',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Appearance',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('Auto'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                    ],
                    selected: {_selectedMode},
                    onSelectionChanged: (selection) {
                      final next = selection.first;
                      setState(() => _selectedMode = next);
                      widget.onThemeModeChanged(next);
                    },
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Instagram Session (Fixes Rate Limits)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Instagram Account',
                              style: TextStyle(fontWeight: FontWeight.w500),
                            ),
                            Text(
                              widget.viewModel.isInstagramConnected
                                  ? 'Connected'
                                  : 'Not signed in',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: widget.viewModel.isInstagramConnected
                                    ? const Color(0xFF34D399)
                                    : colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Instagram blocks anonymous downloads on most networks. Sign in privately on your phone to save public Instagram Reels in 1080p.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (widget.viewModel.isInstagramConnected)
                          OutlinedButton.icon(
                            onPressed: widget.viewModel.signOutInstagram,
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Sign Out / Clear Session'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          )
                        else
                          FilledButton.icon(
                            onPressed: () async {
                              await widget.viewModel.signInInstagram();
                            },
                            icon: const Icon(Icons.login_rounded),
                            label: const Text('Sign in to Instagram'),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'On-Device Extractor Engine',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'yt-dlp version',
                              style: TextStyle(fontWeight: FontWeight.w500),
                            ),
                            Text(
                              widget.viewModel.engineVersion,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'If Facebook or Instagram changes their video format, tap below to update the built-in extractor without reinstalling the app.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: widget.viewModel.isUpdatingEngine
                              ? null
                              : widget.viewModel.updateExtractorEngine,
                          icon: widget.viewModel.isUpdatingEngine
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.system_update_alt_rounded),
                          label: Text(
                            widget.viewModel.isUpdatingEngine
                                ? 'Updating yt-dlp...'
                                : 'Update Extractor (yt-dlp)',
                          ),
                        ),
                        if (widget.viewModel.engineUpdateMessage != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            widget.viewModel.engineUpdateMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.secondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
