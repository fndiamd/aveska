import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'device_settings.dart';

/// Display options under a chart, kept on this phone for every chart.
class ChartSwitches extends ConsumerWidget {
  const ChartSwitches({super.key, this.peak = false, this.autoScale = false});

  /// Offer the line with the highest reading of each bucket.
  final bool peak;

  /// Offer a scale that fits the data, for percent charts.
  final bool autoScale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceSettingsProvider);
    final notifier = ref.read(deviceSettingsProvider.notifier);
    return Column(
      children: [
        if (peak)
          SwitchListTile(
            title: const Text('Tampilkan puncak'),
            value: device.chartPeak,
            onChanged: (v) => notifier.update((s) => s.copyWith(chartPeak: v)),
          ),
        if (autoScale)
          SwitchListTile(
            title: const Text('Skala otomatis'),
            value: device.chartAutoScale,
            onChanged: (v) =>
                notifier.update((s) => s.copyWith(chartAutoScale: v)),
          ),
      ],
    );
  }
}
