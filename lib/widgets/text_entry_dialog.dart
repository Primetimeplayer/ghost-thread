import 'package:material_ui/material_ui.dart';

Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String label,
  int limit = 64,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _TextEntry(title: title, label: label, limit: limit, initial: initial),
);

class _TextEntry extends StatefulWidget {
  const _TextEntry({
    required this.title,
    required this.label,
    required this.limit,
    required this.initial,
  });
  final String title;
  final String label;
  final int limit;
  final String initial;

  @override
  State<_TextEntry> createState() => _TextEntryState();
}

class _TextEntryState extends State<_TextEntry> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: widget.limit,
      decoration: InputDecoration(labelText: widget.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Save'),
      ),
    ],
  );
}
