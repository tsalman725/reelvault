import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../view_models/library_view_model.dart';

/// Shows at a glance whether the cloud server and the PC can be used.
class ServerStatusButton extends StatelessWidget {
  const ServerStatusButton({
    super.key,
    required this.viewModel,
    required this.onPressed,
  });

  final LibraryViewModel viewModel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cloud = viewModel.mainServer;
    final pc = viewModel.youtubeServer;
    return Semantics(
      button: true,
      label: 'Cloud ${_word(cloud)}, PC ${_word(pc)}',
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Light(name: 'Cloud', server: cloud),
              const SizedBox(width: 12),
              _Light(name: 'PC', server: pc),
            ],
          ),
        ),
      ),
    );
  }

  static String _word(ServerSettings server) {
    if (server.connected) return 'ready';
    return server.isTesting ? 'checking' : 'off';
  }
}

class _Light extends StatelessWidget {
  const _Light({required this.name, required this.server});

  final String name;
  final ServerSettings server;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ServerDot(server: server),
        const SizedBox(width: 5),
        Text(
          name,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: server.connected ? colors.ink : colors.mutedInk,
          ),
        ),
      ],
    );
  }
}

/// Filled when ready, a ring when off, and turning while it is being checked.
class ServerDot extends StatelessWidget {
  const ServerDot({super.key, required this.server, this.size = 10});

  final ServerSettings server;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (server.isTesting && !server.connected) {
      return SizedBox.square(
        dimension: size,
        child: CircularProgressIndicator(strokeWidth: 2, color: colors.mutedInk),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: server.connected ? colors.good : null,
        border: Border.all(
          color: server.connected ? colors.good : colors.mutedInk,
          width: 2,
        ),
      ),
    );
  }
}

/// Explains what each server is for and what to do when it is off.
class ServerStatusSheet extends StatelessWidget {
  const ServerStatusSheet({
    super.key,
    required this.viewModel,
    required this.onOpenSettings,
  });

  final LibraryViewModel viewModel;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            final cloud = viewModel.mainServer;
            final pc = viewModel.youtubeServer;
            final isChecking = cloud.isTesting || pc.isTesting;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _ServerRow(
                  server: cloud,
                  title: 'Cloud',
                  text: cloud.connected
                      ? 'Ready to save from Instagram, Facebook and X.'
                      : cloud.isTesting
                          ? 'Waking up. This can take a minute.'
                          : cloud.url.isEmpty
                              ? 'Add its address in Settings to start saving.'
                              : 'Can’t be reached. Check your internet '
                                  'connection.',
                ),
                const SizedBox(height: 18),
                _ServerRow(
                  server: pc,
                  title: 'PC',
                  text: pc.connected
                      ? 'Ready to save from YouTube.'
                      : pc.isTesting
                          ? 'Looking for your PC...'
                          : 'Off. To save from YouTube, start the YouTube '
                              'server on your PC and use the same Wi-Fi.',
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: isChecking
                      ? null
                      : () => viewModel.checkServers(force: true),
                  child: Text(isChecking ? 'Checking...' : 'Check again'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onOpenSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.of(context).ink,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Server settings'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ServerRow extends StatelessWidget {
  const _ServerRow({
    required this.server,
    required this.title,
    required this.text,
  });

  final ServerSettings server;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: ServerDot(server: server, size: 14),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              Text(
                text,
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.of(context).mutedInk,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
