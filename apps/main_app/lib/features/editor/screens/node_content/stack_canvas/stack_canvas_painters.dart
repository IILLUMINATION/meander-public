import 'dart:math' as math;

import 'package:canvas_app/features/editor/logic/stack_canvas_ops.dart';
import 'package:canvas_app/shared/canvas/camera_state.dart';
import 'package:flutter/material.dart';

/// Углы бокса в координатах оверлея — те, что остались после масштаба и
/// поворота, то есть там, где картинка на канвасе.
class StackBoxAnchors {
  const StackBoxAnchors(this.tl, this.tr, this.br, this.bl);

  factory StackBoxAnchors.ofRect(Rect r) =>
      StackBoxAnchors(r.topLeft, r.topRight, r.bottomRight, r.bottomLeft);

  final Offset tl;
  final Offset tr;
  final Offset br;
  final Offset bl;

  Offset get leftMid => Offset.lerp(tl, bl, 0.5)!;
  Offset get rightMid => Offset.lerp(tr, br, 0.5)!;
  Offset get topMid => Offset.lerp(tl, tr, 0.5)!;
  Offset get bottomMid => Offset.lerp(bl, br, 0.5)!;
  Offset get center => (tl + tr + br + bl) / 4;

  /// «Наружу» от верхнего края — по этому вектору растёт ножка ручки поворота.
  Offset get up {
    final d = topMid - center;
    return d.distance > 1e-6 ? d / d.distance : const Offset(0, -1);
  }
}

/// Отрезок-ножка под ручкой поворота.
class StackStemPainter extends CustomPainter {
  const StackStemPainter({
    required this.from,
    required this.to,
    required this.color,
  });

  final Offset from;
  final Offset to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(StackStemPainter old) =>
      old.from != from || old.to != to || old.color != color;
}

/// Служебный слой канваса: прилипания, замеры зазоров, рамка выделения и hover.
class StackOverlayPainter extends CustomPainter {
  StackOverlayPainter({
    required this.guideX,
    required this.guideY,
    this.measures = const [],
    required this.marquee,
    this.hover,
    this.hoverRotation = 0,
    this.hoverScale = 1,
    this.marqueeSubtract = false,
    required this.accent,
    required this.zoom,
  });

  final List<double> guideX;
  final List<double> guideY;
  final List<StackMeasure> measures;
  final Rect? marquee;
  final Rect? hover;
  final double hoverRotation;
  final double hoverScale;
  final Color accent;
  final double zoom;
  final bool marqueeSubtract;

  double get _hairline => zoom > 0 && zoom.isFinite ? 1 / zoom : 1;

  double _px(double screenPx) => screenPx * _hairline;

  @override
  void paint(Canvas canvas, Size size) {
    final hovered = hover;
    if (hovered != null) {
      final paint = Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..strokeWidth = _hairline
        ..style = PaintingStyle.stroke;
      if (hoverRotation == 0 && hoverScale == 1) {
        canvas.drawRect(hovered, paint);
      } else {
        final s = hoverScale > 0 && hoverScale.isFinite ? hoverScale : 1.0;
        paint.strokeWidth = _hairline / s;
        canvas.save();
        canvas.translate(hovered.center.dx, hovered.center.dy);
        canvas.rotate(hoverRotation * math.pi / 180);
        canvas.scale(s);
        canvas.drawRect(
          Rect.fromLTWH(
            -hovered.width / 2,
            -hovered.height / 2,
            hovered.width,
            hovered.height,
          ),
          paint,
        );
        canvas.restore();
      }
    }
    if (marquee != null) {
      final subtract = marqueeSubtract;
      canvas.drawRect(
        marquee!,
        Paint()
          ..color = Color.alphaBlend(
            const Color(0xFFFFFFFF).withValues(alpha: subtract ? 0.35 : 0.0),
            accent.withValues(alpha: 0.12),
          )
          ..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        marquee!,
        Paint()
          ..color = subtract ? const Color(0xFFBDBDBD) : accent
          ..strokeWidth = _hairline
          ..style = PaintingStyle.stroke,
      );
    }
    final guidePaint = Paint()
      ..color = const Color(0xFFFF5252)
      ..strokeWidth = _hairline;
    for (final x in guideX) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), guidePaint);
    }
    for (final y in guideY) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guidePaint);
    }
    for (final m in measures) {
      _paintMeasure(canvas, m);
    }
  }

  void _paintMeasure(Canvas canvas, StackMeasure m) {
    const color = Color(0xFFFFAB40);
    final paint = Paint()
      ..color = color
      ..strokeWidth = _px(1);
    final cap = _px(4);
    if (m.horizontal) {
      canvas.drawLine(Offset(m.from, m.line), Offset(m.to, m.line), paint);
      for (final x in [m.from, m.to]) {
        canvas.drawLine(
          Offset(x, m.line - cap),
          Offset(x, m.line + cap),
          paint,
        );
      }
    } else {
      canvas.drawLine(Offset(m.line, m.from), Offset(m.line, m.to), paint);
      for (final y in [m.from, m.to]) {
        canvas.drawLine(
          Offset(m.line - cap, y),
          Offset(m.line + cap, y),
          paint,
        );
      }
    }
    final label = TextPainter(
      text: TextSpan(
        text: m.gap.round().toString(),
        style: TextStyle(
          color: const Color(0xFF1C1B1F),
          fontSize: _px(11),
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pad = _px(2.5);
    final center = m.horizontal
        ? Offset((m.from + m.to) / 2, m.line)
        : Offset(m.line, (m.from + m.to) / 2);
    final background = Rect.fromCenter(
      center: center,
      width: label.width + pad * 2,
      height: label.height + pad * 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(background, Radius.circular(_px(3))),
      Paint()..color = color,
    );
    label.paint(canvas, background.topLeft + Offset(pad, pad));
  }

  @override
  bool shouldRepaint(StackOverlayPainter oldDelegate) =>
      oldDelegate.guideX != guideX ||
      oldDelegate.guideY != guideY ||
      oldDelegate.measures != measures ||
      oldDelegate.marquee != marquee ||
      oldDelegate.hover != hover ||
      oldDelegate.zoom != zoom;
}

/// Фоновая сетка бесконечного канваса.
class StackBgGridPainter extends CustomPainter {
  StackBgGridPainter({
    required this.camera,
    required this.gridColor,
    required this.backgroundColor,
  });

  final CameraState camera;
  final Color gridColor;
  final Color backgroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = backgroundColor,
    );

    const baseGridSize = 50.0;
    int lodLevel = 1;
    double currentGridSize = baseGridSize * camera.scale;
    while (currentGridSize < 20 && lodLevel < 100) {
      lodLevel *= 5;
      currentGridSize = baseGridSize * lodLevel * camera.scale;
    }
    if (currentGridSize < 5) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    final offsetX = camera.offset.dx % currentGridSize;
    final offsetY = camera.offset.dy % currentGridSize;

    for (double x = offsetX; x < size.width; x += currentGridSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = offsetY; y < size.height; y += currentGridSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(StackBgGridPainter oldDelegate) =>
      oldDelegate.camera != camera;
}

/// Сетка внутри холста стека (шаг в стековых px).
class StackCanvasGridPainter extends CustomPainter {
  StackCanvasGridPainter({
    required this.step,
    required this.color,
    required this.zoom,
  });

  final double step;
  final Color color;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    if (step <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = zoom > 0 && zoom.isFinite ? 1 / zoom : 1;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(StackCanvasGridPainter oldDelegate) =>
      oldDelegate.step != step ||
      oldDelegate.color != color ||
      oldDelegate.zoom != zoom;
}

/// Спокойная рамка артборда (Figma-стиль) без диагональной жёлтой штриховки:
/// показывает границу холста, тонкий контур и пунктир для слоёв, вылезших за край.
class StackCutPainter extends CustomPainter {
  StackCutPainter({
    required this.canvasRect,
    required this.overhang,
    required this.borderColor,
    required this.overhangColor,
  });

  final Rect canvasRect;
  final List<Rect> overhang;
  final Color borderColor;
  final Color overhangColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (canvasRect.isEmpty) return;

    if (overhang.isNotEmpty) {
      final outside = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(canvasRect);
      canvas.save();
      canvas.clipPath(outside);
      final ghost = Paint()
        ..color = overhangColor.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      for (final rect in overhang) {
        _paintDashedRect(canvas, rect, ghost);
      }
      canvas.restore();
    }

    canvas.drawRect(
      canvasRect.inflate(1.0),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _paintDashedRect(Canvas canvas, Rect rect, Paint paint) {
    const dash = 6.0;
    const gap = 4.0;
    final corners = [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ];
    for (var i = 0; i < 4; i++) {
      final start = corners[i];
      final end = corners[(i + 1) % 4];
      final vector = end - start;
      final length = vector.distance;
      if (length == 0) continue;
      final unit = vector / length;
      for (var d = 0.0; d < length; d += dash + gap) {
        canvas.drawLine(
          start + unit * d,
          start + unit * math.min(d + dash, length),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(StackCutPainter oldDelegate) =>
      oldDelegate.canvasRect != canvasRect ||
      oldDelegate.overhang != overhang ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.overhangColor != overhangColor;
}

class StackDashedLinePainter extends CustomPainter {
  StackDashedLinePainter({required this.color, this.vertical = false});

  final Color color;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    if (vertical) {
      const dashH = 6.0;
      const gapH = 4.0;
      double y = 0;
      while (y < size.height) {
        final end = math.min(y + dashH, size.height);
        canvas.drawLine(Offset(0, y), Offset(0, end), paint);
        y += dashH + gapH;
      }
    } else {
      const dashW = 6.0;
      const gapW = 4.0;
      double x = 0;
      while (x < size.width) {
        final end = math.min(x + dashW, size.width);
        canvas.drawLine(Offset(x, 0), Offset(end, 0), paint);
        x += dashW + gapW;
      }
    }
  }

  @override
  bool shouldRepaint(StackDashedLinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.vertical != vertical;
}

/// Линейка по краю холста.
class StackRulerPainter extends CustomPainter {
  StackRulerPainter({
    required this.vertical,
    required this.canvasSize,
    required this.zoom,
    required this.tick,
    required this.label,
    required this.background,
    required this.border,
    required this.contentGaps,
  });

  final bool vertical;
  final double canvasSize;
  final double zoom;
  final Color tick;
  final Color label;
  final Color background;
  final Color border;
  final List<Rect> contentGaps;

  static const List<double> _steps = [10, 20, 50, 100, 200, 400];

  double get _unit {
    for (final step in _steps) {
      if (step * zoom >= 26) return step;
    }
    return _steps.last;
  }

  static const double _minorTick = 4;
  static const double _majorTick = 8;

  @override
  void paint(Canvas canvas, Size size) {
    _paintScrim(canvas, size);

    final tickPaint = Paint()
      ..color = tick
      ..strokeWidth = 1;
    final axis = vertical ? size.height : size.width;
    final unit = _unit;
    for (var v = 0.0; v <= canvasSize; v += unit) {
      final at = v * zoom;
      if (at > axis) break;
      final signed = (v / unit).round() % 5 == 0;
      _drawTick(canvas, size, at, signed ? _majorTick : _minorTick, tickPaint);
      if (signed) _drawLabel(canvas, size, v, at);
    }

    canvas.drawLine(
      vertical ? Offset(size.width, 0) : Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = border
        ..strokeWidth = 1,
    );
  }

  void _paintScrim(Canvas canvas, Size size) {
    final band = Offset.zero & size;
    if (contentGaps.isEmpty) {
      canvas.drawRect(band, Paint()..color = background);
      return;
    }
    var solid = Path()..addRect(band);
    final holes = Path();
    for (final gap in contentGaps) {
      holes.addRect(gap);
    }
    solid = Path.combine(PathOperation.difference, solid, holes);
    canvas.save();
    canvas.clipPath(solid);
    canvas.drawRect(band, Paint()..color = background);
    canvas.restore();
    final haze = Paint()
      ..color = background.withValues(alpha: background.a / 3);
    for (final gap in contentGaps) {
      canvas.drawRect(gap, haze);
    }
  }

  void _drawTick(
    Canvas canvas,
    Size size,
    double at,
    double length,
    Paint paint,
  ) {
    if (vertical) {
      canvas.drawLine(
        Offset(size.width - length, at),
        Offset(size.width, at),
        paint,
      );
    } else {
      canvas.drawLine(
        Offset(at, size.height - length),
        Offset(at, size.height),
        paint,
      );
    }
  }

  void _drawLabel(Canvas canvas, Size size, double value, double at) {
    final text = TextPainter(
      text: TextSpan(
        text: value.round().toString(),
        style: TextStyle(color: label, fontSize: 9, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (vertical) {
      canvas.save();
      canvas.translate(size.width - _majorTick - 1, at + 2);
      canvas.rotate(math.pi / 2);
      text.paint(canvas, Offset.zero);
      canvas.restore();
    } else {
      text.paint(canvas, Offset(at + 2, 1));
    }
    text.dispose();
  }

  @override
  bool shouldRepaint(StackRulerPainter oldDelegate) =>
      oldDelegate.vertical != vertical ||
      oldDelegate.canvasSize != canvasSize ||
      oldDelegate.zoom != zoom ||
      oldDelegate.tick != tick ||
      oldDelegate.label != label ||
      !_sameGaps(oldDelegate.contentGaps);

  bool _sameGaps(List<Rect> other) {
    if (other.length != contentGaps.length) return false;
    for (var i = 0; i < contentGaps.length; i++) {
      if (other[i] != contentGaps[i]) return false;
    }
    return true;
  }
}

class StackGuidePainter extends CustomPainter {
  StackGuidePainter({
    required this.vertical,
    required this.thickness,
    required this.color,
    this.label,
    this.labelColor = const Color(0xFFFFFFFF),
  });

  final bool vertical;
  final double thickness;
  final Color color;
  final String? label;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness;
    final at = vertical ? size.width / 2 : size.height / 2;
    canvas.drawLine(
      vertical ? Offset(at, 0) : Offset(0, at),
      vertical ? Offset(at, size.height) : Offset(size.width, at),
      paint,
    );

    final text = label;
    if (text == null) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: labelColor,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1,
          background: Paint()..color = color.withValues(alpha: 0.15),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      vertical
          ? Offset(at + 2, math.min(2, size.height - tp.height))
          : Offset(math.min(at + 4, size.width - tp.width), at - tp.height - 1),
    );
    tp.dispose();
  }

  @override
  bool shouldRepaint(StackGuidePainter oldDelegate) =>
      oldDelegate.vertical != vertical ||
      oldDelegate.thickness != thickness ||
      oldDelegate.color != color ||
      oldDelegate.label != label;
}

/// Толщина линейки в экранных пикселях для отсечки возврата направляющей.
const double kStackGuideRulerThickness = 18.0;

/// Незавершённый жест перетаскивания направляющей.
class StackGuideDrag {
  StackGuideDrag({
    required this.vertical,
    required this.startStack,
    required this.zoom,
    this.from,
  });

  final bool vertical;
  final double? from;
  final double startStack;
  final double zoom;

  double accum = 0;

  double get position => startStack + accum;

  bool get overRuler => position * zoom <= kStackGuideRulerThickness;
}

/// Векторная цветная стрелка гизмо (ось X/Y или свободное движение XY) с
/// тёмной окантовкой, чтобы оставаться читаемой поверх светлых и тёмных картинок.
class StackGizmoArrowPainter extends CustomPainter {
  const StackGizmoArrowPainter({
    required this.vector,
    required this.color,
    this.active = false,
  });

  final Offset vector;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final len = vector.distance;
    if (len < 1) return;
    final dir = vector / len;
    final perp = Offset(-dir.dy, dir.dx);
    final start = Offset(size.width / 2, size.height / 2) - vector / 2;
    final tip = start + vector;
    final headLen = math.min(11.0, len * 0.45);
    final headWidth = 5.5;
    final shaftEnd = tip - dir * (headLen * 0.65);

    final haloPaint = Paint()
      ..color = const Color(0xCC101318)
      ..strokeWidth = active ? 6.0 : 5.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final shaftPaint = Paint()
      ..color = color
      ..strokeWidth = active ? 3.4 : 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(start, shaftEnd, haloPaint);
    canvas.drawLine(start, shaftEnd, shaftPaint);

    final headPath = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        tip.dx - dir.dx * headLen + perp.dx * headWidth,
        tip.dy - dir.dy * headLen + perp.dy * headWidth,
      )
      ..lineTo(
        tip.dx - dir.dx * headLen - perp.dx * headWidth,
        tip.dy - dir.dy * headLen - perp.dy * headWidth,
      )
      ..close();

    canvas.drawPath(
      headPath,
      Paint()
        ..color = const Color(0xCC101318)
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(
      headPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(StackGizmoArrowPainter oldDelegate) =>
      oldDelegate.vector != vector ||
      oldDelegate.color != color ||
      oldDelegate.active != active;
}
