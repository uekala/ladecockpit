// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables
// Ladekurve einer Ladung: Leistung in kW über die Minuten, gestrichelt der Akkustand.
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'l10n.dart';
import 'theme/app_theme.dart';

class ChargeCurve extends StatelessWidget {
  const ChargeCurve({super.key, required this.curve});

  /// Antwort von `/api/session/<id>/curve`: points (min, kw, soc), peak_kw, avg_kw, start_soc, end_soc.
  final Map<String, dynamic>? curve;

  static List<({double min, double kw, double? soc})> pointsOf(Map<String, dynamic>? curve) {
    final raw = curve?['points'];
    if (raw is! List) return [];
    return [
      for (final p in raw.whereType<Map>())
        if (p['min'] is num && p['kw'] is num)
          (min: (p['min'] as num).toDouble(), kw: (p['kw'] as num).toDouble(),
           soc: p['soc'] is num ? (p['soc'] as num).toDouble() : null),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final points = pointsOf(curve);
    if (points.length < 3) return SizedBox.shrink();
    final peak = curve?['peak_kw'], avg = curve?['avg_kw'];
    final from = curve?['start_soc'], to = curve?['end_soc'];
    final caption = [
      if (peak is num) trf('Spitze {0} kW', [formatNumber(peak, 0)]),
      if (avg is num) trf('Ø {0} kW', [formatNumber(avg, 0)]),
      if (from is num && to is num) '${formatNumber(from, 0)}–${formatNumber(to, 0)} %',
    ].join(' · ');
    final hasSoc = points.any((p) => p.soc != null);
    final small = TextStyle(fontSize: 11, color: AppTheme.textSecondary);
    return Card(
      key: ValueKey('charge-curve'),
      margin: EdgeInsets.only(top: 14),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('LADEKURVE'), style: TextStyle(fontSize: 11, letterSpacing: 1.1,
              fontWeight: FontWeight.w800, color: AppTheme.accentGreen)),
            SizedBox(height: 3),
            Text(caption, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            SizedBox(height: 10),
            Semantics(
              label: '${tr('Ladekurve')}: $caption',
              child: SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(painter: _CurvePainter(points)),
              ),
            ),
            SizedBox(height: 4),
            Row(children: [
              Text('0 min', style: small),
              Spacer(),
              if (hasSoc) Text(tr('- - Akku'), style: small),
              Spacer(),
              Text('${formatNumber(points.last.min, 0)} min', style: small),
            ]),
            SizedBox(height: 6),
            Text(tr('Wo die Linie früh abfällt oder flach bleibt, war der Akku kalt oder die Säule geteilt oder gedrosselt. Ab etwa 50–60 % sinkt die Leistung immer.'),
              style: small),
          ],
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.points);
  final List<({double min, double kw, double? soc})> points;

  @override
  void paint(Canvas canvas, Size size) {
    final first = points.first.min < 0 ? points.first.min : 0.0;
    final span = (points.last.min - first).abs() < 0.01 ? 1.0 : points.last.min - first;
    final maxKw = points.map((p) => p.kw).reduce((a, b) => a > b ? a : b) * 1.08;
    double x(double m) => (m - first) / span * size.width;
    double y(double v, double max) => size.height - (max <= 0 ? 0 : v / max) * (size.height - 4);

    final line = Path()..moveTo(x(points.first.min), y(points.first.kw, maxKw));
    for (final p in points.skip(1)) {
      line.lineTo(x(p.min), y(p.kw, maxKw));
    }
    final area = Path.from(line)
      ..lineTo(x(points.last.min), size.height)
      ..lineTo(x(points.first.min), size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = AppTheme.accentGreen.withValues(alpha: 0.14));

    final soc = points.where((p) => p.soc != null).toList();
    if (soc.length > 1) {
      final dash = Paint()
        ..color = AppTheme.textSecondary
        ..strokeWidth = 1.3;
      for (var i = 1; i < soc.length; i++) {
        if (i.isOdd) {
          canvas.drawLine(Offset(x(soc[i - 1].min), y(soc[i - 1].soc!, 100)),
            Offset(x(soc[i].min), y(soc[i].soc!, 100)), dash);
        }
      }
    }
    canvas.drawPath(line, Paint()
      ..color = AppTheme.accentGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.points != points;
}
