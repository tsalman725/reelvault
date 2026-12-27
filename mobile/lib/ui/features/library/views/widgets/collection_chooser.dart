import 'package:flutter/material.dart';

import '../../../../core/widgets/choice_button.dart';
import '../../view_models/library_view_model.dart';

/// Lets the user pick a collection, or name a new one.
class CollectionChooser extends StatelessWidget {
  const CollectionChooser({
    super.key,
    required this.viewModel,
    required this.selected,
    required this.onChanged,
  });

  final LibraryViewModel viewModel;
  final String? selected;
  final ValueChanged<String?> onChanged;

  Future<void> _createCollection(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NewCollectionDialog(),
    );
    if (name != null) onChanged(name);
  }

  @override
  Widget build(BuildContext context) {
    final names = [for (final c in viewModel.collections) c.name];
    final current = selected;
    // A new collection has no clips yet, so it is not in the library.
    if (current != null && !names.contains(current)) names.insert(0, current);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceButton(
          label: 'Not sorted',
          isSelected: current == null,
          onPressed: () => onChanged(null),
        ),
        for (final name in names)
          ChoiceButton(
            label: name,
            isSelected: name == current,
            onPressed: () => onChanged(name),
          ),
        ChoiceButton(
          label: '+ New',
          isSelected: false,
          onPressed: () => _createCollection(context),
        ),
      ],
    );
  }
}

class _NewCollectionDialog extends StatefulWidget {
  const _NewCollectionDialog();

  @override
  State<_NewCollectionDialog> createState() => _NewCollectionDialogState();
}

class _NewCollectionDialogState extends State<_NewCollectionDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New collection'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 30,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Name, such as Football',
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}

/// A sheet for moving one saved clip.
class MoveClipSheet extends StatelessWidget {
  const MoveClipSheet({
    super.key,
    required this.viewModel,
    required this.selected,
    required this.onChanged,
  });

  final LibraryViewModel viewModel;
  final String? selected;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Put it in',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            CollectionChooser(
              viewModel: viewModel,
              selected: selected,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}
