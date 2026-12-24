import 'package:material_ui/material_ui.dart';

import '../data/models/health.dart';
import '../theme/aveska_tokens.dart';

extension HealthStyle on Health {
  Color color(AppColors c) => switch (this) {
    Health.ok => c.ok,
    Health.warn => c.warn,
    Health.down => c.down,
  };

  Color art(AppColors c) => switch (this) {
    Health.ok => c.okArt,
    Health.warn => c.warnArt,
    Health.down => c.downArt,
  };

  IconData get icon => switch (this) {
    Health.ok => Icons.check_rounded,
    Health.warn => Icons.warning_amber_rounded,
    Health.down => Icons.highlight_off_rounded,
  };

  String get label => switch (this) {
    Health.ok => 'Normal',
    Health.warn => 'Dicek',
    Health.down => 'Mati',
  };
}
