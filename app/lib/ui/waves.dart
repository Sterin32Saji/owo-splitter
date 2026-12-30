// A sound as a picture one can press: where it plays, what comes, and the part that goes round.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/player.dart';
import 'look.dart';

class Waves extends StatefulWidget {
  const Waves({super.key, required this.player, required this.peaks, required this.color, this.gain = 1, this.height = 84, this.heard, this.live = true, required this.label});
  final Player player;
  final Peaks? peaks;
  final Color color;
  final double gain, height;

  /// 0..1: how far the models have listened; null when nothing is being worked on.
  final double? heard;

  /// Its song lies in the player.
  final bool live;
  final String label;
  @override
  State<Waves> createState() => _WavesState();
}

class _WavesState extends State<Waves> {
  double? _over;

  void _go(double x, double w) {
    if (widget.live && w > 0) widget.player.seek((x / w).clamp(0, 1) * widget.player.length);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth, p = widget.player;
        return ValueListenableBuilder(
          valueListenable: p.at,
          builder: (context, at, _) => Semantics(
            slider: true,
            label: widget.label,
            value: '${clock(at)} of ${clock(p.length)}',
            increasedValue: clock((at + 5).clamp(0, p.length)),
            decreasedValue: clock((at - 5).clamp(0, p.length)),
            onIncrease: () => p.seek(at + 5),
            onDecrease: () => p.seek(at - 5),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onHover: (e) => setState(() => _over = e.localPosition.dx),
              onExit: (_) => setState(() => _over = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onTapDown: (d) => _go(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => _go(d.localPosition.dx, w),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(w, widget.height),
                    painter: _Paint(widget.peaks, widget.color, widget.gain, widget.live && p.length > 0 ? at / p.length : 0, widget.heard, _over,
                        p.length > 0 && widget.live ? (p.loop == null ? (p.loopFrom == null ? null : (p.loopFrom! / p.length, null)) : (p.loop!.$1 / p.length, p.loop!.$2 / p.length)) : null, _over == null || p.length == 0 ? '' : clock(_over! / w * p.length)),
                  ),
                ),
              ),
            ),
          ),
        );
      });
}

class _Paint extends CustomPainter {
  _Paint(this.peaks, this.color, this.gain, this.at, this.heard, this.over, this.loop, this.say);
  final Peaks? peaks;
  final Color color;
  final double gain, at;
  final double? heard, over;
  final (double, double?)? loop;
  final String say;

  @override
  void paint(Canvas c, Size s) {
    final mid = s.height / 2, l = loop;
    if (l != null) {
      final a = l.$1 * s.width, b = (l.$2 ?? l.$1) * s.width;
      if (l.$2 != null) c.drawRRect(RRect.fromLTRBR(a, 0, b, s.height, const Radius.circular(6)), Paint()..color = C.lilac.withValues(alpha: 0.16));
      for (final x in [a, if (l.$2 != null) b]) {
        c.drawLine(Offset(x, 0), Offset(x, s.height), Paint()..color = C.lilac..strokeWidth = 2);
      }
    }
    final p = peaks?.all;
    if (p == null || p.isEmpty) {
      c.drawLine(Offset(0, mid), Offset(s.width, mid), Paint()..color = C.high..strokeWidth = 2);
    } else {
      const step = 4.0;
      final n = (s.width / step).floor(), done = Paint()..strokeWidth = 2.4..strokeCap = StrokeCap.round, rest = Paint()..strokeWidth = 2.4..strokeCap = StrokeCap.round;
      final faint = Color.lerp(C.high, color, 0.38)!;
      for (var i = 0; i < n; i++) {
        final from = p.length * i ~/ n, to = math.max(from + 1, p.length * (i + 1) ~/ n);
        var v = 0.0;
        for (var k = from; k < to && k < p.length; k++) {
          v = math.max(v, p[k]);
        }
        final h = math.max(1.0, math.pow(v, 0.8) * (mid - 3) * (0.12 + 0.88 * gain)), x = i * step + 2, part = (i + 0.5) / n;
        final lit = heard == null ? part <= at : part <= heard!;
        c.drawLine(Offset(x, mid - h), Offset(x, mid + h), lit ? (done..color = gain < 0.02 ? C.faint : color) : (rest..color = gain < 0.02 ? C.high : faint));
      }
    }
    if (over != null) {
      c.drawLine(Offset(over!, 0), Offset(over!, s.height), Paint()..color = C.faint);
      final t = TextPainter(text: TextSpan(text: say, style: body(11, color: C.text, w: 600)), textDirection: TextDirection.ltr)..layout();
      final x = (over! + 6).clamp(0.0, math.max(0.0, s.width - t.width - 8)).toDouble();
      c.drawRRect(RRect.fromLTRBR(x - 2, 0, x + t.width + 6, t.height + 4, const Radius.circular(5)), Paint()..color = C.raised);
      t.paint(c, Offset(x + 2, 2));
      t.dispose();
    }
    final x = at * s.width;
    c.drawLine(Offset(x, 0), Offset(x, s.height), Paint()..color = C.text..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Paint o) => o.peaks != peaks || o.at != at || o.gain != gain || o.heard != heard || o.over != over || o.loop != loop;
}
