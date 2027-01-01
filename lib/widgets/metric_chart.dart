import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

/// One bucket of a chart. A null [value] means the bucket has no reading,
/// which is not the same as zero.
@immutable
class ChartPoint {
  const ChartPoint(this.t, this.value, [this.peak]);

  final DateTime t;
  final double? value;

  /// Highest reading in the bucket; null when the source has none.
  final double? peak;
}

/// The time span a chart covers.
@immutable
class ChartWindow {
  const ChartWindow(this.start, this.end);

  /// The last [range] before [now]. An edge less than two steps away from the
  /// nearest point moves to that point: the running bucket starts before
  /// [now], and that is not missing data.
  factory ChartWindow.of(
    List<ChartPoint> points, {
    required Duration range,
    required Duration step,
    required DateTime now,
  }) {
    var end = now;
    if (points.isNotEmpty && now.difference(points.last.t) <= step * 2) {
      end = points.last.t;
    }
    var start = end.subtract(range);
    if (points.length > 1 &&
        points.first.t.difference(start).abs() <= step * 2) {
      start = points.first.t;
    }
    return ChartWindow(start, end);
  }

  final DateTime start;
  final DateTime end;
}

/// Single line chart placed by time, with three grid lines and start/end
/// labels. One line needs no chart library.
///
/// A horizontal drag, a long press or a mouse pointer shows the time and
/// value of the nearest point. Two fingers zoom in up to [maxZoom]; while
/// zoomed, a horizontal drag moves the view and a double tap resets it.
///
/// Zoom and selection live in the state, so give the chart a key that changes
/// with its metric and range.
class MetricChart extends StatefulWidget {
  const MetricChart({
    super.key,
    required this.points,
    required this.window,
    required this.step,
    required this.valueLabel,
    required this.formatValue,
    required this.formatTime,
    required this.startLabel,
    required this.endLabel,
    required this.semanticLabel,
    this.percent = true,
    this.autoScale = false,
    this.showPeak = false,
    this.onSelect,
  });

  /// Oldest first.
  final List<ChartPoint> points;
  final ChartWindow window;

  /// Bucket length; a gap longer than two steps breaks the line.
  final Duration step;

  /// What the value is, such as "CPU".
  final String valueLabel;
  final String Function(double) formatValue;
  final String Function(DateTime) formatTime;

  /// Edge labels while not zoomed; zoomed edges show their time.
  final String startLabel;
  final String endLabel;
  final String semanticLabel;

  /// Fixes the scale at 0–100; otherwise it starts at 0 and follows the data.
  final bool percent;

  /// Fits a [percent] scale around the data instead.
  final bool autoScale;

  /// Draws the peaks as a second, thinner line.
  final bool showPeak;

  /// The point being inspected, or null once it is released.
  final ValueChanged<ChartPoint?>? onSelect;

  static const height = AppSize.touch * 3.5;
  static const maxZoom = 4.0;

  @override
  State<MetricChart> createState() => _MetricChartState();
}

class _MetricChartState extends State<MetricChart> {
  DateTime? _selectedAt;

  double _zoom = 1;

  /// Left edge of the view as a fraction of the window.
  double _offset = 0;

  // Zoom and the fraction under the fingers when a pinch started.
  double _pinchZoom = 1;
  double _pinchAnchor = 0;

  /// Plot width of the last layout, for turning positions into points.
  double _plotWidth = 1;

  double get _windowMs => max(
    1,
    widget.window.end.difference(widget.window.start).inMilliseconds.toDouble(),
  );

  double _fraction(DateTime t) =>
      t.difference(widget.window.start).inMilliseconds / _windowMs;

  double _x(DateTime t) => (_fraction(t) - _offset) * _zoom * _plotWidth;

  DateTime _timeAt(double fraction) => widget.window.start.add(
    Duration(milliseconds: (fraction * _windowMs).round()),
  );

  List<ChartPoint> get _readable => [
    for (final p in widget.points)
      if (p.value != null) p,
  ];

  ChartPoint? get _selected {
    for (final p in widget.points) {
      if (p.t == _selectedAt && p.value != null) return p;
    }
    return null;
  }

  void _select(ChartPoint? p, {bool haptic = false}) {
    if (p?.t == _selectedAt) return;
    setState(() => _selectedAt = p?.t);
    if (haptic && p != null) HapticFeedback.selectionClick();
    widget.onSelect?.call(p);
  }

  void _clear() => _select(null);

  void _selectNear(double x, {bool haptic = true}) {
    ChartPoint? best;
    var bestDistance = double.infinity;
    for (final p in _readable) {
      final px = _x(p.t);
      // Half a pixel of slack for rounding at the edges.
      if (px < -0.5 || px > _plotWidth + 0.5) continue;
      final d = (px - x).abs();
      if (d < bestDistance) (best, bestDistance) = (p, d);
    }
    _select(best, haptic: haptic);
  }

  void _setView(double zoom, double offset) => setState(() {
    _zoom = zoom.clamp(1, MetricChart.maxZoom);
    _offset = offset.clamp(0, 1 - 1 / _zoom);
  });

  void _dragTo(double x, double dx) {
    if (_zoom > 1) {
      _setView(_zoom, _offset - dx / _plotWidth / _zoom);
    } else {
      _selectNear(x);
    }
  }

  void _pinchStart(ScaleStartDetails d) {
    _clear();
    _pinchZoom = _zoom;
    _pinchAnchor = _offset + d.localFocalPoint.dx / _plotWidth / _zoom;
  }

  void _pinchUpdate(ScaleUpdateDetails d) {
    final zoom = (_pinchZoom * d.scale).clamp(1.0, MetricChart.maxZoom);
    _setView(zoom, _pinchAnchor - d.localFocalPoint.dx / _plotWidth / zoom);
  }

  /// Moves to [p] from a screen reader, bringing it into a zoomed view.
  void _stepTo(ChartPoint p) {
    final f = _fraction(p.t);
    if (f < _offset || f > _offset + 1 / _zoom) {
      _setView(_zoom, f - 0.5 / _zoom);
    }
    _select(p);
  }

  String _describe(ChartPoint p) => [
    widget.formatTime(p.t),
    '${widget.valueLabel} ${widget.formatValue(p.value!)}',
    if (p.peak case final peak?) 'puncak ${widget.formatValue(peak)}',
  ].join(' · ');

  Map<Type, GestureRecognizerFactory> get _gestures => {
    HorizontalDragGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
          HorizontalDragGestureRecognizer.new,
          (r) => r
            ..onStart = ((d) => _dragTo(d.localPosition.dx, 0))
            ..onUpdate = ((d) => _dragTo(d.localPosition.dx, d.delta.dx))
            ..onEnd = ((_) => _clear())
            ..onCancel = _clear,
        ),
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          LongPressGestureRecognizer.new,
          (r) => r
            ..onLongPressStart = ((d) => _selectNear(d.localPosition.dx))
            ..onLongPressMoveUpdate = ((d) => _selectNear(d.localPosition.dx))
            ..onLongPressEnd = ((_) => _clear())
            ..onLongPressCancel = _clear,
        ),
    _PinchGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<_PinchGestureRecognizer>(
          _PinchGestureRecognizer.new,
          (r) => r
            ..onStart = _pinchStart
            ..onUpdate = _pinchUpdate,
        ),
    DoubleTapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
          DoubleTapGestureRecognizer.new,
          (r) => r.onDoubleTap = () => _setView(1, 0),
        ),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final readable = _readable;
    final selected = _selected;
    // Screen readers start from the newest point.
    final at = selected == null
        ? readable.length - 1
        : readable.indexOf(selected);
    final older = at > 0 ? readable[at - 1] : null;
    final newer = at >= 0 && at < readable.length - 1 ? readable[at + 1] : null;

    return Semantics(
      container: true,
      label: widget.semanticLabel,
      value: at < 0 ? null : _describe(readable[at]),
      increasedValue: newer == null ? null : _describe(newer),
      decreasedValue: older == null ? null : _describe(older),
      onIncrease: newer == null ? null : () => _stepTo(newer),
      onDecrease: older == null ? null : () => _stepTo(older),
      onDidLoseAccessibilityFocus: _clear,
      child: ExcludeSemantics(
        child: SizedBox(
          height: MetricChart.height,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final style = context.text.bodyMedium!.copyWith(color: c.muted);
              final text = _ChartText(style, MediaQuery.textScalerOf(context));
              final scale = _ValueScale.of(widget);
              final axisWidth = [
                for (final l in scale.labels) text.layout(l).width,
              ].reduce(max);
              _plotWidth = max(
                1,
                constraints.maxWidth - axisWidth - AppSpace.s2,
              );
              final plot = Rect.fromLTRB(
                0,
                AppSpace.s3,
                _plotWidth,
                constraints.maxHeight -
                    text.layout(widget.startLabel).height -
                    AppSpace.s2,
              );
              Offset place(DateTime t, double v) =>
                  Offset(_x(t), scale.y(v, plot));
              final zoomed = _zoom > 1;
              final mark = selected == null
                  ? null
                  : place(selected.t, selected.value!);

              return MouseRegion(
                onHover: (e) => _selectNear(e.localPosition.dx, haptic: false),
                onExit: (_) => _clear(),
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  gestures: _gestures,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _ChartPainter(
                          lines: _segments((p) => p.value, place),
                          peaks: widget.showPeak
                              ? _segments((p) => p.peak, place)
                              : const [],
                          plot: plot,
                          scale: scale,
                          colors: c,
                          text: text,
                          zoomed: zoomed,
                          startLabel: zoomed
                              ? widget.formatTime(_timeAt(_offset))
                              : widget.startLabel,
                          endLabel: zoomed
                              ? widget.formatTime(_timeAt(_offset + 1 / _zoom))
                              : widget.endLabel,
                        ),
                        foregroundPainter: mark == null
                            ? null
                            : _MarkPainter(mark: mark, plot: plot, colors: c),
                      ),
                      if (mark != null)
                        IgnorePointer(
                          child: CustomSingleChildLayout(
                            delegate: _BesideMark(mark.dx),
                            child: _PointLabel(
                              time: widget.formatTime(selected!.t),
                              value:
                                  '${widget.valueLabel} '
                                  '${widget.formatValue(selected.value!)}',
                              peak: selected.peak == null
                                  ? null
                                  : 'puncak '
                                        '${widget.formatValue(selected.peak!)}',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Runs of points without a missing value or a gap in time.
  List<List<Offset>> _segments(
    double? Function(ChartPoint) read,
    Offset Function(DateTime, double) place,
  ) {
    final out = <List<Offset>>[];
    DateTime? last;
    for (final p in widget.points) {
      final v = read(p);
      if (v == null) {
        last = null;
        continue;
      }
      if (last == null || p.t.difference(last) > widget.step * 2) out.add([]);
      out.last.add(place(p.t, v));
      last = p.t;
    }
    return out;
  }
}

/// Claims the gesture as soon as a second finger lands. The stock recogniser
/// waits for movement, by which time the page may already be scrolling.
class _PinchGestureRecognizer extends ScaleGestureRecognizer {
  final _down = <int>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _down.add(event.pointer);
    if (_down.length == 2) resolve(GestureDisposition.accepted);
  }

  @override
  void rejectGesture(int pointer) {
    _down.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _down.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  String get debugDescription => 'chart pinch';
}

/// Value range of the chart and its three grid labels, bottom to top.
class _ValueScale {
  const _ValueScale(this.low, this.high, this.labels);

  factory _ValueScale.of(MetricChart chart) {
    final values = [
      for (final p in chart.points) ...[?p.value, if (chart.showPeak) ?p.peak],
    ];
    if (!chart.percent) {
      final high = max(1.0, values.fold(0.0, max) * 1.2);
      return _ValueScale(0, high, ['0', '', _short(high)]);
    }
    if (!chart.autoScale || values.isEmpty) return _full;

    // The smallest round step whose two intervals hold every value.
    final least = values.reduce(min).clamp(0.0, 100.0);
    final most = values.reduce(max).clamp(0.0, 100.0);
    for (final step in const [1, 2, 5, 10, 20, 25]) {
      final low = min((least / step).floor() * step, 100 - step * 2);
      if (low + step * 2 >= most) {
        return _ValueScale(low.toDouble(), low + step * 2.0, [
          for (var i = 0; i < 3; i++) '${low + step * i}',
        ]);
      }
    }
    return _full;
  }

  static const _full = _ValueScale(0, 100, ['0', '50', '100']);

  final double low;
  final double high;
  final List<String> labels;

  double y(double v, Rect plot) =>
      plot.bottom - (v.clamp(low, high) - low) / (high - low) * plot.height;

  static String _short(double v) => v >= 1e6
      ? '${(v / 1e6).toStringAsFixed(1)}M'
      : v >= 1e3
      ? '${(v / 1e3).round()}k'
      : v.round().toString();
}

class _ChartText {
  const _ChartText(this.style, this.scaler);

  final TextStyle style;
  final TextScaler scaler;

  TextPainter layout(String s, {double shrink = 1}) => TextPainter(
    text: TextSpan(
      text: s,
      style: style.copyWith(fontSize: style.fontSize! * shrink),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
}

const _lineWidth = 2.5;

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.lines,
    required this.peaks,
    required this.plot,
    required this.scale,
    required this.colors,
    required this.text,
    required this.startLabel,
    required this.endLabel,
    required this.zoomed,
  });

  final List<List<Offset>> lines;
  final List<List<Offset>> peaks;
  final Rect plot;
  final _ValueScale scale;
  final AppColors colors;
  final _ChartText text;
  final String startLabel;
  final String endLabel;
  final bool zoomed;

  static const _fillAlpha = 0.1;
  static const _peakWidth = 1.25;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = colors.line
      ..strokeWidth = 1;
    for (final (i, label) in scale.labels.indexed) {
      final y = plot.bottom - plot.height * i / 2;
      canvas.drawLine(Offset(0, y), Offset(plot.width, y), gridPaint);
      final t = text.layout(label);
      t.paint(canvas, Offset(size.width - t.width, y - t.height / 2));
    }

    canvas.save();
    // Lines run on past a zoomed view; otherwise the ends keep their caps.
    final overhang = zoomed ? 0.0 : _lineWidth;
    canvas.clipRect(
      Rect.fromLTRB(-overhang, 0, plot.width + overhang, size.height),
    );
    // A fill means "amount since zero", so a raised baseline gets none.
    if (scale.low == 0) {
      final fill = Paint()..color = colors.brand.withValues(alpha: _fillAlpha);
      for (final s in lines) {
        canvas.drawPath(
          Path()..addPolygon([
            Offset(s.first.dx, plot.bottom),
            ...s,
            Offset(s.last.dx, plot.bottom),
          ], true),
          fill,
        );
      }
    }
    _stroke(canvas, peaks, colors.muted, _peakWidth);
    _stroke(canvas, lines, colors.brand, _lineWidth);
    canvas.restore();

    // Large text may not fit both edge labels at full size.
    final startWidth = text.layout(startLabel).width;
    final endWidth = text.layout(endLabel).width;
    final shrink = min(
      1.0,
      (plot.width - AppSpace.s2) / (startWidth + endWidth),
    );
    final start = text.layout(startLabel, shrink: shrink);
    final end = text.layout(endLabel, shrink: shrink);
    start.paint(canvas, Offset(0, size.height - start.height));
    end.paint(canvas, Offset(plot.width - end.width, size.height - end.height));
  }

  void _stroke(
    Canvas canvas,
    List<List<Offset>> segments,
    Color color,
    double width,
  ) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final s in segments) {
      if (s.length == 1) {
        // A lone reading between gaps has no line to show it.
        canvas.drawCircle(s.single, width, Paint()..color = color);
      } else {
        canvas.drawPath(Path()..addPolygon(s, false), paint);
      }
    }
  }

  // Every build makes new segment lists, so there is nothing cheap to compare.
  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

/// Vertical guide and dot on the inspected point.
class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.mark,
    required this.plot,
    required this.colors,
  });

  final Offset mark;
  final Rect plot;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(mark.dx, 0),
      Offset(mark.dx, plot.bottom),
      Paint()
        ..color = colors.ink
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      mark,
      AppSpace.s1 + _lineWidth,
      Paint()..color = colors.bg,
    );
    canvas.drawCircle(mark, AppSpace.s1, Paint()..color = colors.brand);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.mark != mark || old.plot != plot || old.colors != colors;
}

/// Puts the label right of the guide, or left of it near the right edge. The
/// label gets at most the roomier side, so it never covers the guide or
/// leaves the chart; large text shrinks to fit.
class _BesideMark extends SingleChildLayoutDelegate {
  const _BesideMark(this.x);

  final double x;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: max(0, max(x, constraints.maxWidth - x) - AppSpace.s2),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = x + AppSpace.s2;
    final fitsRight = right + childSize.width <= size.width;
    return Offset(fitsRight ? right : x - AppSpace.s2 - childSize.width, 0);
  }

  @override
  bool shouldRelayout(_BesideMark old) => old.x != x;
}

class _PointLabel extends StatelessWidget {
  const _PointLabel({
    required this.time,
    required this.value,
    required this.peak,
  });

  final String time;
  final String value;
  final String? peak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.muted);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s3,
          vertical: AppSpace.s2,
        ),
        decoration: BoxDecoration(
          color: c.sheet,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(time, style: muted),
            Text(value, style: context.text.labelSmall),
            if (peak != null) Text(peak!, style: muted),
          ],
        ),
      ),
    );
  }
}
