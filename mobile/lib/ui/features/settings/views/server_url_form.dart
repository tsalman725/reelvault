import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../library/view_models/library_view_model.dart';

class ServerUrlForm extends StatefulWidget {
  const ServerUrlForm({
    super.key,
    required this.server,
    required this.label,
    required this.hint,
    required this.icon,
    required this.onSave,
    this.onFind,
  });

  final ServerSettings server;
  final String label;
  final String hint;
  final IconData icon;
  final ValueChanged<String> onSave;

  /// Searches for the server and returns its address. Hidden when null.
  final Future<String?> Function()? onFind;

  @override
  State<ServerUrlForm> createState() => _ServerUrlFormState();
}

class _ServerUrlFormState extends State<ServerUrlForm> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.server.url);

  Future<void> _find() async {
    final found = await widget.onFind!();
    if (found != null && mounted) _controller.text = found;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final server = widget.server;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            fillColor: colors.surface,
            labelText: widget.label,
            hintText: widget.hint,
            prefixIcon: Icon(widget.icon),
          ),
        ),
        const SizedBox(height: 12),
        if (widget.onFind != null) ...[
          OutlinedButton.icon(
            onPressed: server.isTesting ? null : _find,
            icon: const Icon(Icons.wifi_find_rounded),
            label: const Text('Find My PC'),
          ),
          const SizedBox(height: 8),
        ],
        FilledButton.icon(
          onPressed:
              server.isTesting ? null : () => widget.onSave(_controller.text),
          icon: server.isTesting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_circle_outline_rounded),
          label: Text(
            server.isTesting ? 'Connecting...' : 'Save & Test Connection',
          ),
        ),
        if (server.message != null) ...[
          const SizedBox(height: 10),
          Text(
            server.message!,
            style: TextStyle(
              fontSize: 14,
              color: server.connected
                  ? colors.good
                  : server.isTesting
                      ? colors.mutedInk
                      : colors.danger,
            ),
          ),
        ],
      ],
    );
  }
}
