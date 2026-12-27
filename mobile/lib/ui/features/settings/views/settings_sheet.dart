import 'package:flutter/material.dart';

import '../../../../domain/models/reel_metadata.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/choice_button.dart';
import '../../library/view_models/library_view_model.dart';
import '../../library/views/widgets/save_sheet.dart';
import 'server_url_form.dart';

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({
    super.key,
    required this.viewModel,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final LibraryViewModel viewModel;
  final ValueNotifier<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          22,
          16,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListenableBuilder(
          listenable: Listenable.merge([viewModel, themeMode]),
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Settings',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 20),
              const _Heading('Appearance'),
              _buildChoices(
                values: const {
                  ThemeMode.light: 'Light',
                  ThemeMode.dark: 'Dark',
                  ThemeMode.system: 'Same as phone',
                },
                selected: themeMode.value,
                onChanged: onThemeModeChanged,
              ),
              const SizedBox(height: 22),
              const _Heading('Saving'),
              _buildChoices(
                values: {
                  for (final option in DownloadOption.values)
                    option: option.shortLabel,
                },
                selected: viewModel.preferences.option,
                onChanged: viewModel.chooseOption,
              ),
              const SizedBox(height: 6),
              SharedLinksSwitch(viewModel: viewModel),
              const SizedBox(height: 16),
              const _Heading('Servers'),
              _ServerCard(
                icon: Icons.cloud_outlined,
                title: 'Cloud',
                subtitle: 'For Instagram, Facebook and X',
                isInitiallyOpen: viewModel.mainServer.url.isEmpty,
                children: [
                  ServerUrlForm(
                    server: viewModel.mainServer,
                    label: 'Server address',
                    hint: 'https://your-service.onrender.com',
                    icon: Icons.cloud_outlined,
                    onSave: viewModel.saveAndTestMainServer,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _ServerCard(
                icon: Icons.computer_rounded,
                title: 'PC',
                subtitle: 'For YouTube',
                children: [
                  Text(
                    'Start the YouTube server on your PC and connect your '
                    'phone to the same Wi-Fi. ReelVault then finds your PC '
                    'by itself, even if its address changes.',
                    style: TextStyle(color: AppColors.of(context).mutedInk),
                  ),
                  const SizedBox(height: 14),
                  ServerUrlForm(
                    server: viewModel.youtubeServer,
                    label: 'PC address',
                    hint: '192.168.0.10:18765',
                    icon: Icons.computer_rounded,
                    onSave: viewModel.saveAndTestYoutubeServer,
                    onFind: viewModel.findYoutubeServer,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChoices<T>({
    required Map<T, String> values,
    required T selected,
    required ValueChanged<T> onChanged,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: value, value: label) in values.entries)
          ChoiceButton(
            label: label,
            isSelected: value == selected,
            onPressed: () => onChanged(value),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.isInitiallyOpen = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final bool isInitiallyOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: isInitiallyOpen,
        iconColor: colors.ink,
        collapsedIconColor: colors.ink,
        textColor: colors.ink,
        leading: Icon(icon, color: colors.ink),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(subtitle, style: TextStyle(color: colors.mutedInk)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: children,
      ),
    );
  }
}
