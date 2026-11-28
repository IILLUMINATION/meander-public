import 'dart:math' as math;
import 'package:flutter/painting.dart';

import 'package:canvas_app/features/editor/screens/visual_script_editor/block_models.dart';

import 'scratch_block_view.dart';

/// Геометрия канваса блоков.
///
/// Значения — в мировых пикселях (до зума). Блоки стыкуются почти вплотную,
/// как в Scratch: стек читается как одна колонка, а не как список карточек.
class ScratchMetrics {
  ScratchMetrics._();

  static const double headHeight = 40;
  static const double headRadius = 8;

  /// Подъём «шляпы» события над обычной шапкой.
  static const double hatRise = 8;

  /// Скругление выреза C-формы: внутренние углы тела ветки.
  static const double bodyRadius = 6;

  /// Паз/шип стыковки блоков — как в Scratch, но чуть мельче: канвас
  /// показывает дерево плотнее одного стека.
  static const double notchWidth = 10;
  static const double notchDepth = 4;
  static const double notchInset = 14;

  static const double padH = 12;
  static const double indent = 20;
  static const double gap = 0;
  static const double branchArmHeight = 26;
  static const double tailHeight = 12;
  static const double emptyHeight = 24;
  static const double emptyWidth = 140;
  static const double rootGap = 34;
  static const double chipHeight = 22;
  static const double chipPadH = 8;
  static const double chipGap = 6;
  static const double chipRadius = 4;
  static const double minChipWidth = 28;
  static const double captionLineHeight = 16;
  static const double frameOutlineWidth = 1.5;

  /// Радиус прилипания к блоку/стеку, мировые пиксели (как SNAP_RADIUS в
  /// Blockly из scratch-blocks: 48 экранных, но у нас плотнее).
  static const double snapRadius = 34;

  static const TextStyle titleStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.15,
  );
  static const TextStyle valueStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.1,
  );
  static const TextStyle captionStyle = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.15,
  );
  static const TextStyle branchLabelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    height: 1.15,
  );

  /// Высота шапки блока: у события добавлен подъём шляпы.
  static double headHeightFor(VisualScriptBlock block) =>
      headHeight + (block is EventBlock ? hatRise : 0.0);
}

/// Измерение текста с кэшем.
///
/// Раскладка тысячи блоков измеряет тысячи строк, но подписи повторяются
/// («Ждать», «Перейти к ноде», «При запуске ноды»). Без кэша каждый пересчёт
/// дерева заново гонял бы TextPainter на каждую строку и на каждый чипс.
class ScratchTextMeter {
  final Map<String, double> _widths = {};
  final Map<String, int> _lines = {};

  double width(String text, TextStyle style, {required int styleKey}) {
    if (text.isEmpty) return 0;
    final key = '$styleKey\u0000$text';
    final cached = _widths[key];
    if (cached != null) return cached;
    if (_widths.length > 4000) _widths.clear();
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final w = painter.width;
    painter.dispose();
    _widths[key] = w;
    return w;
  }

  int lineCount(
    String text,
    TextStyle style,
    double maxWidth, {
    required int styleKey,
  }) {
    final key = '$styleKey\u0000${maxWidth.round()}\u0000$text';
    final cached = _lines[key];
    if (cached != null) return cached;
    if (_lines.length > 2000) _lines.clear();
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    final n = math.max(1, painter.computeLineMetrics().length);
    painter.dispose();
    _lines[key] = n;
    return n;
  }
}

enum ScratchRowKind { head }

/// Строка раскладки: шапка блока.
///
/// Пустые ветки и перемычки («Иначе») хранятся во фрейме и слотах контейнера,
/// а не лишними текстовыми строками.
class ScratchRow {
  const ScratchRow({
    required this.block,
    required this.kind,
    required this.rect,
    required this.depth,
    this.ownerList,
    this.index = 0,
    this.label,
    this.branchKey,
    this.chipRects = const [],
  });

  final VisualScriptBlock block;
  final ScratchRowKind kind;
  final Rect rect;
  final List<Rect> chipRects;

  int? chipIndexAt(Offset point) {
    for (var i = 0; i < chipRects.length; i++) {
      if (chipRects[i].contains(point)) return i;
    }
    return null;
  }

  /// Уровень вложенности: по нему считаются отступ и цвет подписи ветки.
  final int depth;

  /// Список, в котором лежит блок, и его индекс — для вставки и drop.
  final List<VisualScriptBlock>? ownerList;
  final int index;

  /// Подпись (для совместимости/отладки).
  final String? label;

  /// Ключ ветки (`<id>:<номер>`) — по нему painter и drop находят одну ветку.
  final String? branchKey;
}

/// Разделительная цветная перемычка между ветками E-блока (например, «Иначе»).
class ScratchBranchArm {
  const ScratchBranchArm({required this.rect, this.label});

  final Rect rect;
  final String? label;
}

/// Контейнер (условие, цикл, кроссфейд): его C/E-форма и вырезы веток.
class ScratchContainerFrame {
  const ScratchContainerFrame({
    required this.block,
    required this.rect,
    required this.mouths,
    this.arms = const [],
    required this.depth,
  });

  final VisualScriptBlock block;

  /// Полный прямоугольник C/E-блока, включая перемычки и хвост.
  final Rect rect;

  /// Вырезы веток (сверху вниз). Правая граница — правый край фрейма.
  final List<Rect> mouths;

  /// Перемычки между ветками (например, «Иначе» у условия).
  final List<ScratchBranchArm> arms;

  /// Первый вырез ветки: сюда попадает верхнее тело (совместимость и C-блоки).
  Rect get body => mouths.first;

  final int depth;
}

/// Слот вставки: список-владелец и его область в мире.
class ScratchListSlot {
  ScratchListSlot({
    required this.key,
    required this.list,
    required this.rect,
    this.topSlop = 8.0,
    this.bottomSlop = 8.0,
  });

  final String key;
  final List<VisualScriptBlock> list;

  /// Пересчитывается после размещения: у корня границы известны только
  /// когда разложены все блоки.
  Rect rect;
  final double topSlop;
  final double bottomSlop;
  final List<ScratchRow> rows = [];
}

/// Готовая раскладка дерева: что рисовать и куда можно бросить блок.
class ScratchLayout {
  ScratchLayout({
    required this.rows,
    required this.frames,
    required this.slots,
    required this.size,
    required this.bounds,
  });

  final List<ScratchRow> rows;
  final List<ScratchContainerFrame> frames;
  final List<ScratchListSlot> slots;

  /// Полный размер дерева в мире (совпадает с [bounds].size).
  final Size size;

  /// Границы дерева в мире. У свободно расставленных корней верх может быть
  /// отрицательным, поэтому вписывать в экран нужно по bounds, а не по size.
  final Rect bounds;

  static final ScratchLayout empty = ScratchLayout(
    rows: const [],
    frames: const [],
    slots: const [],
    size: Size.zero,
    bounds: Rect.zero,
  );

  /// Строки, пересекающие видимую область. Ряды отсортированы по `top`,
  /// поэтому начало находится бинарным поиском, а не полным проходом:
  /// на дереве в 1000 блоков это разница между 20 и 1000 вызовами painter'а.
  List<ScratchRow> visibleRows(Rect view) {
    if (rows.isEmpty) return const [];
    // Ряды отсортированы по `top`. Ищем первый, который может попасть в вид,
    // и отступаем назад: при свободной расстановке высокий ряд может начаться
    // выше и всё ещё пересекаться с видом, хотя его `top` меньше.
    var lo = 0;
    var hi = rows.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (rows[mid].rect.top < view.top) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo > 0) lo -= 1;
    final maxRowHeight = ScratchMetrics.headHeight + ScratchMetrics.hatRise;
    while (lo > 0 && rows[lo - 1].rect.top >= view.top - maxRowHeight) {
      lo -= 1;
    }
    final result = <ScratchRow>[];
    for (var i = lo; i < rows.length; i++) {
      final row = rows[i];
      if (row.rect.top > view.bottom) break;
      if (row.rect.overlaps(view)) result.add(row);
    }
    return result;
  }

  /// Блок под точкой (шапка, подпись ветки или пустая ветка).
  ScratchRow? rowAt(Offset point) {
    for (final row in rows) {
      if (row.rect.top > point.dy) break;
      if (row.rect.contains(point)) return row;
    }
    return null;
  }

  /// Слот под точкой: самый узкий из содержащих её — вложенная ветка
  /// приоритетнее события, внутри которого она лежит.
  ScratchListSlot? slotAt(Offset point) {
    ScratchListSlot? best;
    for (final slot in slots) {
      if (point.dx < slot.rect.left - 6 || point.dx > slot.rect.right + 6) {
        continue;
      }
      if (point.dy < slot.rect.top - slot.topSlop ||
          point.dy > slot.rect.bottom + slot.bottomSlop) {
        continue;
      }
      if (best == null || slot.rect.width < best.rect.width) best = slot;
    }
    return best;
  }

  /// Индекс вставки в слоте для координаты [y].
  int insertIndexIn(ScratchListSlot slot, double y) {
    for (final row in slot.rows) {
      if (y < row.rect.center.dy) return row.index;
    }
    return slot.list.length;
  }

  /// Блок, который можно взять и потащить: только шапка.
  ///
  /// В Scratch блок тянется за себя, а вырез C-формы — пустое место, за
  /// которое тянется канвас. Иначе контейнер «прилипал» бы к пальцу при
  /// попытке прокрутить пустоту внутри ветки.
  VisualScriptBlock? blockAt(Offset point) {
    final row = rowAt(point);
    if (row == null || row.kind != ScratchRowKind.head) return null;
    return row.block;
  }

  /// Верхний левый угол шапки блока (для «схватить за точку» при перетаскивании).
  Rect? headRectOf(String blockId) {
    for (final row in rows) {
      if (row.kind == ScratchRowKind.head && row.block.id == blockId) {
        return row.rect;
      }
    }
    return null;
  }

  /// Полный прямоугольник C-блока (включая тело и нижний хвост) или null.
  Rect? frameRectOf(String blockId) {
    for (final frame in frames) {
      if (frame.block.id == blockId) return frame.rect;
    }
    return null;
  }
}

/// Раскладывает дерево блоков в плоский список прямоугольников.
///
/// Два прохода: сначала меряем ширину/высоту поддеревьев, потом расставляем
/// позиции. Иначе не получить Scratch-поведение «блок растёт в ширину под
/// вложенность»: ширина контейнера зависит от детей, а дети должны встать
/// внутри уже известного frame.
double scratchHeadWidth(
  ScratchBlockView view, {
  required double Function(String) titleWidth,
  required double Function(String) valueWidth,
}) {
  var width = ScratchMetrics.padH * 2 + titleWidth(view.title);
  for (final value in view.values) {
    width +=
        ScratchMetrics.chipGap +
        math.max(
          ScratchMetrics.minChipWidth,
          valueWidth(value) + ScratchMetrics.chipPadH * 2,
        );
  }
  if (view.trailingTitle != null && view.trailingTitle!.isNotEmpty) {
    width += ScratchMetrics.chipGap + titleWidth(view.trailingTitle!);
  }
  return width;
}

List<Rect> scratchChipRects({
  required Rect head,
  required double centerY,
  required double titleWidth,
  required List<String> values,
  required double Function(String) valueWidth,
}) {
  var x = head.left + ScratchMetrics.padH + titleWidth;
  final rects = <Rect>[];
  for (final value in values) {
    x += ScratchMetrics.chipGap;
    final width = math.max(
      ScratchMetrics.minChipWidth,
      valueWidth(value) + ScratchMetrics.chipPadH * 2,
    );
    rects.add(
      Rect.fromLTWH(
        x,
        centerY - ScratchMetrics.chipHeight / 2,
        width,
        ScratchMetrics.chipHeight,
      ),
    );
    x += width;
  }
  return rects;
}

class ScratchLayoutEngine {
  ScratchLayoutEngine({ScratchTextMeter? meter})
    : _meter = meter ?? ScratchTextMeter();

  final ScratchTextMeter _meter;

  double _titleWidth(String text) =>
      _meter.width(text, ScratchMetrics.titleStyle, styleKey: 1);

  double _valueWidth(String text) =>
      _meter.width(text, ScratchMetrics.valueStyle, styleKey: 2);

  // Кэши живут один вызов [layout]: дерево между кадрами не меняется, а
  // пересчёт после правки обязан видеть новые значения полей.
  final Map<Object, _Measure> _listMeasures = Map<Object, _Measure>.identity();
  final Map<VisualScriptBlock, double> _blockWidths = Map.identity();
  final Map<VisualScriptBlock, double> _blockHeights = Map.identity();

  /// Разложить корневые блоки.
  ///
  /// [origins] — свободные позиции корней (`id → верхний левый угол`), как в
  /// Scratch: каждый стек живёт там, где его оставил автор. Корни без позиции
  /// (только что загруженный скрипт) встают колонкой вниз от нуля.
  ScratchLayout layout(
    List<VisualScriptBlock> blocks, {
    Map<String, Offset> origins = const {},
  }) {
    _listMeasures.clear();
    _blockWidths.clear();
    _blockHeights.clear();

    final rows = <ScratchRow>[];
    final frames = <ScratchContainerFrame>[];
    final slots = <ScratchListSlot>[];

    var autoY = 0.0;
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final height = blockHeight(block);
      final origin = origins[block.id];
      // Слот корня не нужен: у свободного канваса нет «корневого списка» с
      // геометрией. Стек ловится прилипанием, а пустое место — свободный
      // сброс (см. экран).
      _placeBlock(
        block: block,
        index: i,
        list: blocks,
        x: origin?.dx ?? 0,
        y: origin?.dy ?? autoY,
        depth: 0,
        rows: rows,
        frames: frames,
        slots: slots,
        slot: null,
      );
      if (origin == null) autoY += height + ScratchMetrics.rootGap;
    }

    Rect? bounds;
    for (final row in rows) {
      bounds = bounds == null ? row.rect : bounds.expandToInclude(row.rect);
    }
    for (final frame in frames) {
      bounds = bounds == null ? frame.rect : bounds.expandToInclude(frame.rect);
    }

    // Свободные позиции ломают порядок обхода, а painter и hit-test ищут
    // бинарным поиском по `top`. Сортируем один раз здесь.
    rows.sort((a, b) {
      final byTop = a.rect.top.compareTo(b.rect.top);
      return byTop != 0 ? byTop : a.rect.left.compareTo(b.rect.left);
    });

    final box = bounds ?? Rect.zero;
    return ScratchLayout(
      rows: rows,
      frames: frames,
      slots: slots,
      size: box.size,
      bounds: box,
    );
  }

  /// Ширина шапки блока без учёта детей.
  double headWidth(VisualScriptBlock block) {
    final view = scratchViewOf(block);
    return scratchHeadWidth(
      view,
      titleWidth: _titleWidth,
      valueWidth: _valueWidth,
    );
  }

  /// Ширина блока: у контейнера — максимум из шапки и тела с отступом.
  /// Именно это даёт «рост в ширину» при вложенности.
  double blockWidth(VisualScriptBlock block) {
    final cached = _blockWidths[block];
    if (cached != null) return cached;
    final own = headWidth(block);
    final branches = scratchBranchesOf(block);
    var width = own;
    if (branches.isNotEmpty) {
      var childrenWidth = 0.0;
      for (final branch in branches) {
        childrenWidth = math.max(childrenWidth, _measure(branch.blocks).width);
      }
      // Событие — шляпа со стеком под ней: дети стоят в той же колонке и
      // своего отступа не получают (в Scratch это не C-форма).
      width = block is EventBlock
          ? math.max(own, childrenWidth)
          : math.max(
              own,
              ScratchMetrics.indent +
                  (childrenWidth > 0
                      ? childrenWidth + ScratchMetrics.padH
                      : 80.0),
            );
    }
    _blockWidths[block] = width;
    return width;
  }

  double blockHeight(VisualScriptBlock block) {
    final cached = _blockHeights[block];
    if (cached != null) return cached;
    final branches = scratchBranchesOf(block);
    var height = ScratchMetrics.headHeightFor(block);
    if (block is EventBlock) {
      // Дети приклеены прямо под шляпой, без зазоров и хвоста.
      if (branches.isNotEmpty) height += _measure(branches.first.blocks).height;
      _blockHeights[block] = height;
      return height;
    }
    if (branches.isNotEmpty) {
      for (var i = 0; i < branches.length; i++) {
        if (i > 0) height += ScratchMetrics.branchArmHeight;
        final m = _measure(branches[i].blocks);
        height += m.height == 0 ? ScratchMetrics.emptyHeight : m.height;
      }
      height += ScratchMetrics.tailHeight;
    }
    _blockHeights[block] = height;
    return height;
  }

  /// Ширина и высота списка как стека. Кэш по identity списка: модель хранит
  /// вложенные списки объектами, и один и тот же список меряется несколько
  /// раз (ширина контейнера + высота + раскладка).
  _Measure _measure(List<VisualScriptBlock> list) {
    if (list.isEmpty) return const _Measure(0, 0);
    final cached = _listMeasures[list];
    if (cached != null) return cached;
    var width = 0.0;
    var height = 0.0;
    for (var i = 0; i < list.length; i++) {
      final block = list[i];
      width = math.max(width, blockWidth(block));
      height += blockHeight(block);
      if (i != list.length - 1) height += ScratchMetrics.gap;
    }
    final measure = _Measure(width, height);
    _listMeasures[list] = measure;
    return measure;
  }

  void _placeBlock({
    required VisualScriptBlock block,
    required int index,
    required List<VisualScriptBlock> list,
    required double x,
    required double y,
    required int depth,
    required List<ScratchRow> rows,
    required List<ScratchContainerFrame> frames,
    required List<ScratchListSlot> slots,
    required ScratchListSlot? slot,
  }) {
    final width = blockWidth(block);
    final isHat = block is EventBlock;
    final headHeight = ScratchMetrics.headHeightFor(block);
    // Шляпа события не растягивается под ширину детей: в Scratch она своя и
    // стоит в колонке над стеком.
    final rowWidth = isHat ? headWidth(block) : width;
    final view = scratchViewOf(block);
    final row = ScratchRow(
      block: block,
      kind: ScratchRowKind.head,
      rect: Rect.fromLTWH(x, y, rowWidth, headHeight),
      depth: depth,
      ownerList: list,
      index: index,
      branchKey: slot?.key,
      chipRects: scratchChipRects(
        head: Rect.fromLTWH(x, y, rowWidth, headHeight),
        centerY: isHat
            ? y + ScratchMetrics.hatRise + ScratchMetrics.headHeight / 2
            : y + headHeight / 2,
        titleWidth: _titleWidth(view.title),
        values: view.values,
        valueWidth: _valueWidth,
      ),
    );
    rows.add(row);
    slot?.rows.add(row);

    final branches = scratchBranchesOf(block);
    if (branches.isEmpty) return;

    if (isHat) {
      final children = branches.first.blocks;
      final childSlot = ScratchListSlot(
        key: '${block.id}:0',
        list: children,
        rect: Rect.fromLTRB(
          x,
          y + headHeight,
          x + math.max(width, ScratchMetrics.emptyWidth),
          y + headHeight + ScratchMetrics.emptyHeight,
        ),
      );
      slots.add(childSlot);
      var childY = y + headHeight;
      for (var i = 0; i < children.length; i++) {
        final child = children[i];
        _placeBlock(
          block: child,
          index: i,
          list: children,
          x: x,
          y: childY,
          depth: depth + 1,
          rows: rows,
          frames: frames,
          slots: slots,
          slot: childSlot,
        );
        childY += blockHeight(child) + ScratchMetrics.gap;
      }
      // У пустого события строк нет, но зона броска под шляпой нужна: слот
      // остаётся, даже когда детей нет.
      childSlot.rect = Rect.fromLTRB(
        x,
        y + headHeight,
        x + math.max(width, ScratchMetrics.emptyWidth),
        math.max(childY, y + headHeight + ScratchMetrics.emptyHeight),
      );
      return;
    }

    final mouths = <Rect>[];
    final arms = <ScratchBranchArm>[];
    var branchY = y + headHeight;
    for (var b = 0; b < branches.length; b++) {
      final branch = branches[b];
      if (b > 0) {
        arms.add(
          ScratchBranchArm(
            rect: Rect.fromLTWH(
              x,
              branchY,
              width,
              ScratchMetrics.branchArmHeight,
            ),
            label: branch.label,
          ),
        );
        branchY += ScratchMetrics.branchArmHeight;
      }

      final key = '${block.id}:$b';
      final measure = _measure(branch.blocks);
      final mouthHeight = measure.height == 0
          ? ScratchMetrics.emptyHeight
          : measure.height;
      mouths.add(
        Rect.fromLTRB(
          x + ScratchMetrics.indent,
          branchY,
          x + width,
          branchY + mouthHeight,
        ),
      );
      final branchSlot = ScratchListSlot(
        key: key,
        list: branch.blocks,
        rect: Rect.fromLTRB(
          x + ScratchMetrics.indent,
          branchY,
          x + width - ScratchMetrics.padH / 2,
          branchY + mouthHeight,
        ),
        // Допуски разделены перемычкой между ветками (26 px), а снизу
        // ограничены 2 px, чтобы нижний хвост (12 px) не перехватывался
        // вложенной веткой — тогда бросок на хвост примагничивает снаружи.
        topSlop: b == 0 ? 8.0 : 4.0,
        bottomSlop: 2.0,
      );
      slots.add(branchSlot);

      var childY = branchY;
      for (var i = 0; i < branch.blocks.length; i++) {
        final child = branch.blocks[i];
        final childHeight = blockHeight(child);
        _placeBlock(
          block: child,
          index: i,
          list: branch.blocks,
          x: x + ScratchMetrics.indent,
          y: childY,
          depth: depth + 1,
          rows: rows,
          frames: frames,
          slots: slots,
          slot: branchSlot,
        );
        childY += childHeight + ScratchMetrics.gap;
      }
      branchY += mouthHeight;
    }

    final frame = Rect.fromLTRB(x, y, x + width, y + blockHeight(block));
    frames.add(
      ScratchContainerFrame(
        block: block,
        rect: frame,
        mouths: mouths,
        arms: arms,
        depth: depth,
      ),
    );
  }
}

class _Measure {
  const _Measure(this.width, this.height);
  final double width;
  final double height;
}

/// Находит свободную позицию `topLeft` рядом с [preferred], чтобы новый блок
/// не накладывался на существующие корневые стеки [occupied].
///
/// Если [preferred] уже свободен — возвращает его без сдвига. Иначе
/// проверяет позиции с отступом [gap] вокруг мешающих прямоугольников,
/// предпочитая ближайшие (с лёгким приоритетом «вниз / вправо»).
Offset findFreeScratchSpot({
  required Offset preferred,
  required Size size,
  required Iterable<Rect> occupied,
  double gap = ScratchMetrics.rootGap,
  int maxChecks = 64,
}) {
  final w = math.max(1.0, size.width);
  final h = math.max(1.0, size.height);
  final obstacles = occupied.toList(growable: false);
  if (obstacles.isEmpty) return preferred;

  Rect? firstHit(Offset pos) {
    final candidate = Rect.fromLTWH(pos.dx, pos.dy, w, h);
    for (final rect in obstacles) {
      if (rect.inflate(1).overlaps(candidate)) return rect;
    }
    return null;
  }

  if (firstHit(preferred) == null) return preferred;

  double score(Offset pos) {
    final dist = (pos - preferred).distance;
    // Небольшой штраф за уход вверх/влево, чтобы при равном расстоянии
    // свободные блоки появлялись ниже или правее уже стоящего стека.
    final penalty =
        (pos.dy < preferred.dy ? 24.0 : 0.0) +
        (pos.dx < preferred.dx ? 24.0 : 0.0);
    return dist + penalty;
  }

  String keyOf(Offset pos) => '${pos.dx.round()},${pos.dy.round()}';

  final queue = <Offset>[preferred];
  final seen = <String>{keyOf(preferred)};
  var checks = 0;

  while (queue.isNotEmpty && checks < maxChecks) {
    queue.sort((a, b) => score(a).compareTo(score(b)));
    final pos = queue.removeAt(0);
    checks++;

    final hit = firstHit(pos);
    if (hit == null) return pos;

    final next = <Offset>[
      Offset(pos.dx, hit.bottom + gap),
      Offset(hit.right + gap, pos.dy),
      Offset(pos.dx, hit.top - h - gap),
      Offset(hit.left - w - gap, pos.dy),
    ];
    for (final candidate in next) {
      if (seen.add(keyOf(candidate))) {
        queue.add(candidate);
      }
    }
  }

  return preferred + Offset(gap, gap);
}
