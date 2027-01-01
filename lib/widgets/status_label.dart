import 'package:material_ui/material_ui.dart';

import '../data/models/health.dart';
import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';
import 'health_style.dart';

/// Status as icon plus text, never colour alone.
class StatusLabel extends StatelessWidget {
  const StatusLabel(this.health, {super.key, this.label});

  final Health health;

  /// Overrides the default word for [health].
  final String? label;

  @override
  Widget build(BuildContext context) {
    final color = health.color(context.colors);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(health.icon, size: AppSpace.s4 + AppSpace.s1, color: color),
        const SizedBox(width: AppSpace.s1),
        Flexible(
          child: Text(
            label ?? health.label,
            style: context.text.labelSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
