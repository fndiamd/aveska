import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';

/// Small helpers shared by the add and edit sheets.

/// Big question with a muted line under it, at the top of a sheet step.
class SheetQuestion extends StatelessWidget {
  const SheetQuestion({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: context.text.titleLarge),
          ),
          const SizedBox(height: AppSpace.s2),
          Text(
            text,
            style: context.text.bodyLarge?.copyWith(
              color: context.colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Text field with the label inside, as in the prototype's grouped inputs.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.validator,
    this.keyboardType,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s3),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label, hintText: hint),
        validator: validator,
        keyboardType: keyboardType,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.none,
        onChanged: onChanged,
      ),
    );
  }
}

class LabeledDropdown<T> extends StatelessWidget {
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s3),
      child: DropdownButtonFormField<T>(
        // A new key resets the field when the item list changes.
        key: ValueKey((value, items.length)),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final (v, text) in items)
            DropdownMenuItem(value: v, child: Text(text)),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

String? requiredText(String? v, String message) =>
    (v == null || v.trim().isEmpty) ? message : null;

String? validPort(String? v) {
  final p = int.tryParse(v?.trim() ?? '');
  return p == null || p < 1 || p > 65535
      ? 'Port harus antara 1 dan 65535.'
      : null;
}

String? validHttpUrl(String? v, String message) {
  final u = Uri.tryParse(v?.trim() ?? '');
  return u == null ||
          !(u.scheme == 'http' || u.scheme == 'https') ||
          u.host.isEmpty
      ? message
      : null;
}

/// Footer with a back link on the left and the main action on the right.
class SheetFooter extends StatelessWidget {
  const SheetFooter({
    super.key,
    this.backLabel,
    this.onBack,
    required this.actionLabel,
    required this.onAction,
    this.dark = true,
  });

  final String? backLabel;
  final VoidCallback? onBack;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final action = FilledButton(
      onPressed: onAction,
      style: dark
          ? FilledButton.styleFrom(
              backgroundColor: c.ink,
              foregroundColor: c.bg,
            )
          : null,
      child: Text(actionLabel),
    );
    if (backLabel == null) {
      return SizedBox(width: double.infinity, child: action);
    }
    // Side by side when they fit, stacked with the action on top when not.
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      overflowDirection: VerticalDirection.up,
      overflowSpacing: AppSpace.s2,
      children: [
        TextButton(onPressed: onBack, child: Text(backLabel!)),
        action,
      ],
    );
  }
}
