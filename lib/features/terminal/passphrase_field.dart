import 'package:material_ui/material_ui.dart';

import '../../theme/aveska_tokens.dart';

/// Asks for a key's passphrase. The text is dropped as soon as it is sent.
class PassphraseField extends StatefulWidget {
  const PassphraseField({super.key, required this.onSubmit});

  final ValueChanged<String> onSubmit;

  @override
  State<PassphraseField> createState() => _PassphraseFieldState();
}

class _PassphraseFieldState extends State<PassphraseField> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _text.text;
    if (value.isEmpty) return;
    _text.clear();
    widget.onSubmit(value);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _text,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Passphrase key'),
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: AppSpace.s3),
      FilledButton(onPressed: _submit, child: const Text('Buka key')),
    ],
  );
}
