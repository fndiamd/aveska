import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

/// Single line chart with a soft fill, three grid lines and start/end
/// labels. One line needs no chart library.
class MetricChart extends StatelessWidget {
  const MetricChart({
    super.key,
    required this.values,
    required this.startLabel,
    required this.endLabel,
    required this.semanticLabel,
    this.percent = true,
  });

  final List<double> values;
  final String startLabel;
  final String endLabel;
  final String semanticLabel;

  /// Fixes the scale at 0–100; otherwise it follows the data.
  final bool percent;

  static const height = AppSize.touch * 3.5;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _ChartPainter(
              values: values,
              percent: percent,
              line: c.brand,
              grid: c.line,
              labelStyle: context.text.bodyMedium!.copyWith(color: c.muted),
              startLabel: startLabel,
              endLabel: endLabel,
              textScaler: MediaQuery.textScalerOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.values,
    required this.percent,
    required this.line,
    required this.grid,
    required this.labelStyle,
    required this.startLabel,
    required this.endLabel,
    required this.textScaler,
  });

  final List<double> values;
  final bool percent;
  final Color line;
  final Color grid;
  final TextStyle labelStyle;
  final String startLabel;
  final String endLabel;
  final TextScaler textScaler;

  static const _fillAlpha = 0.1;
  static const _stroke = 2.5;

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(text: s, style: labelStyle),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final top = percent ? 100.0 : max(1.0, values.fold(0.0, max) * 1.2);
    final gridLabels = percent ? ['0', '50', '100'] : ['0', '', _short(top)];
    final labelWidth = [for (final l in gridLabels) _text(l).width].reduce(max);
    final bottomText = _text(startLabel);
    final chartW = size.width - labelWidth - AppSpace.s2;
    final chartTop = AppSpace.s3;
    final chartBottom = size.height - bottomText.height - AppSpace.s2;
    double y(double v) =>
        chartTop + (top - v.clamp(0, top)) / top * (chartBottom - chartTop);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final (i, frac) in [0.0, 0.5, 1.0].indexed) {
      final gy = y(top * frac);
      canvas.drawLine(Offset(0, gy), Offset(chartW, gy), gridPaint);
      final t = _text(gridLabels[i]);
      t.paint(canvas, Offset(size.width - t.width, gy - t.height / 2));
    }

    if (values.length >= 2) {
      double x(int i) => i / (values.length - 1) * chartW;
      final path = Path()..moveTo(0, y(values.first));
      for (var i = 1; i < values.length; i++) {
        path.lineTo(x(i), y(values[i]));
      }
      final area = Path.from(path)
        ..lineTo(chartW, y(0))
        ..lineTo(0, y(0))
        ..close();
      canvas.drawPath(
        area,
        Paint()..color = line.withValues(alpha: _fillAlpha),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    bottomText.paint(canvas, Offset(0, size.height - bottomText.height));
    final end = _text(endLabel);
    end.paint(canvas, Offset(chartW - end.width, size.height - end.height));
  }

  static String _short(double v) => v >= 1e6
      ? '${(v / 1e6).toStringAsFixed(1)}M'
      : v >= 1e3
      ? '${(v / 1e3).round()}k'
      : v.round().toString();

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.values != values ||
      old.line != line ||
      old.labelStyle != labelStyle ||
      old.startLabel != startLabel ||
      old.endLabel != endLabel;
}
