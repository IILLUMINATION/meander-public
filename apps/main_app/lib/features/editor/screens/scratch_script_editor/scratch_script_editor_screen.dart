import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:canvas_app/core/l10n/l10n.dart';
import 'package:canvas_app/core/utils/error_text.dart';
import 'package:canvas_app/features/editor/providers/visual_script_clipboard_provider.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/action_picker_screen.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/block_models.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/parser.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/script_block_shell.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/script_signature.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/script_validator.dart';
import 'package:canvas_app/features/editor/workspace/editor_back_handler.dart';
import 'package:canvas_app/features/editor/workspace/editor_document_lifecycle.dart';
import 'package:canvas_app/features/editor/workspace/editor_workspace_controller.dart';
import 'package:canvas_app/features/editor/workspace/editor_workspace_scope.dart';
import 'package:canvas_app/features/editor/workspace/script_document_store.dart';
import 'package:canvas_app/core/services/session_recorder.dart';
import 'package:canvas_app/shared/dialogs/show_app_dialog.dart';

import '../visual_script_editor/block_creation.dart';
import 'scratch_block_view.dart';
import 'scratch_camera.dart';
import 'scratch_field_editor.dart';
import 'scratch_layout.dart';
import 'scratch_move.dart';
import 'scratch_script_painter.dart';

/// Редактор визуальных скриптов на бесконечном канвасе.
///
/// Правит те же файлы, что и классический [VisualScriptEditorScreen]: формат
/// JSON, поиск пути и `metadata.json` общие ([ScriptDocumentStore]). Выбор
/// редактора — настройка устройства ([ScriptEditorModeStore]).
///
/// Дерево блоков рисуется одним painter'ом, а не виджетами: на 1000 блоков
/// Flutter не тянет тысячу карточек с тенями и текст-стилями, а canvas с
/// отсечением по видимой области тянет.
class ScratchScriptEditorScreen extends ConsumerStatefulWidget {
  const ScratchScriptEditorScreen({
    super.key,
    required this.questId,
    required this.scriptId,
    this.paletteEntries,
  });

  final String questId;
  final String scriptId;

  /// Тестам не нужен Rust FFI: null — загрузить реестр из ядра.
  final List<BlockPaletteEntry>? paletteEntries;

  @override
  ConsumerState<ScratchScriptEditorScreen> createState() =>
      _ScratchScriptEditorScreenState();
}

class _ScratchScriptEditorScreenState
    extends ConsumerState<ScratchScriptEditorScreen>
    with WidgetsBindingObserver {
  late final ScriptDocumentStore _document = ScriptDocumentStore(
    questId: widget.questId,
    scriptId: widget.scriptId,
  );

  final ScratchCameraController _camera = ScratchCameraController();
  final ScratchLayoutEngine _engine = ScratchLayoutEngine();
  final ScratchPaintCache _paintCache = ScratchPaintCache();

  List<VisualScriptBlock> _blocks = [];
  ScratchLayout _layout = ScratchLayout.empty;
  Size _viewport = Size.zero;

  String _scriptName = '';
  bool _isLoading = true;

  /// Текущая форма корней: единственный `ConditionBlock` скрывает кнопку
  /// добавления события, пока автор не создаст второй независимый стек.
  bool get _isConditionalScript =>
      _blocks.length == 1 && _blocks.first is ConditionBlock;

  /// Контент прочитан (или это заведомо новый скрипт). Пока false — любое
  /// сохранение запрещено: иначе недогруженный редактор затёр бы файл.
  bool _canSave = false;
  String _lastSavedSignature = '';

  /// Очередь записей: автосейв, «Выйти», закрытие вкладки и вытеснение из
  /// кэша поверхностей могут прийти одновременно. Раньше второй вызов
  /// молча отбрасывался флагом `_isSaving` — правка, сделанная во время
  /// записи, до диска не доезжала вовсе.
  Future<void> _saveQueue = Future<void>.value();
  Timer? _autoSaveTimer;
  EditorDocumentHandle? _handle;

  String? _selectedId;

  /// Свободные позиции корневых блоков (как в Scratch): каждый стек стоит
  /// там, куда его положили. Хранится в файле скрипта ключом `layout`.
  final Map<String, Offset> _origins = {};

  // Перетаскивание блока по канвасу.
  VisualScriptBlock? _dragBlock;
  bool _dragging = false;
  Offset _gestureStart = Offset.zero;

  /// Точка касания до того, как распознаватель прошёл slop: `onScaleStart`
  /// приходит уже сдвинутым на slop, и брать оттуда точку захвата — значит
  /// терять первые ~20 px пути (блок уезжал бы не туда).
  Offset? _pressLocal;
  Offset _grab = Offset.zero;
  ScratchListSlot? _dropSlot;
  int _dropIndex = 0;
  Rect? _dropLine;

  /// Куда встанет блок, если бросить его мимо стека (свободная расстановка).
  Offset _ghostTopLeft = Offset.zero;
  Set<String> _hiddenIds = const {};

  // Пинч/панорама.
  double _gestureStartScale = 1.0;
  bool _panning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _handle ??= EditorDocumentLifecycle.capture(context);
    final active = EditorDocumentContext.maybeOf(context)?.isActive ?? true;
    final wasActive = _lastActiveState;
    _lastActiveState = active;
    // Вкладку убрали с экрана — сбрасываем буфер, иначе пересоздание
    // вкладки покажет устаревшее содержимое.
    if (wasActive == true && !active && _canSave) {
      unawaited(_saveScript());
    }
    _handle?.registerRuntime(
      EditorDocumentRuntime(
        onSave: () async {
          await _saveScript();
          return true;
        },
        onBeforeClose: () async {
          await _saveScript();
          return true;
        },
      ),
    );
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    // Размонтирование (закрытие вкладки, вытеснение из LRU-кэша, уход
    // маршрута) не проходит ни `onBeforeClose`, ни lifecycle: флешим буфер
    // здесь. Запись стартует СИНХРОННО — её регистрацию в хранилище должен
    // увидеть экземпляр, который сейчас читает этот же файл.
    if (_canSave) unawaited(_saveScript());
    _handle?.unregisterRuntime();
    WidgetsBinding.instance.removeObserver(this);
    _camera.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _saveScript();
    }
  }

  // ── Загрузка и сохранение ────────────────────────────────────────

  Future<void> _load() async {
    try {
      final doc = await _document.load();
      if (!mounted) return;
      setState(() {
        _blocks = doc.blocks;
        _scriptName = doc.name.trim().isEmpty ? tr('Скрипт') : doc.name;
        _origins
          ..clear()
          ..addAll(doc.layout);
        _isLoading = false;
        _canSave = true;
        _lastSavedSignature = _signature();
        _relayout();
      });
      SessionRecorder.instance.record('script', {
        'action': 'load',
        'scriptId': widget.scriptId,
        'blocks': _blocks.length,
        'ok': true,
        'editor': 'canvas',
      });
      // Первый кадр ещё не знает размера вьюпорта — вписываем после него.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    } catch (e) {
      SessionRecorder.instance.record('script', {
        'action': 'load',
        'scriptId': widget.scriptId,
        'ok': false,
        'editor': 'canvas',
        'error': friendlyError(e),
      });
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(
        trf('Не удалось загрузить скрипт: {p0}', {'p0': friendlyError(e)}),
        error: true,
      );
    }
  }

  void _relayout() {
    _layout = _engine.layout(_blocks, origins: _origins);
  }

  /// Позиции только для блоков, которые реально лежат в корне: иначе карта
  /// копит мусор от удалённых и вложенных блоков и уезжает в файл.
  Map<String, Offset> _rootLayout() {
    final ids = _blocks.map((block) => block.id).toSet();
    return {
      for (final entry in _origins.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
  }

  String _signature() {
    final base = scriptSignatureOf(name: _scriptName, blocks: _blocks);
    final layout = _rootLayout();
    final keys = layout.keys.toList()..sort();
    final positions = [
      for (final key in keys)
        '$key:${layout[key]!.dx.round()},${layout[key]!.dy.round()}',
    ].join(';');
    return '$base|$positions';
  }

  void _markDirty() {
    _handle?.markDirty(true);
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(seconds: 1), _saveScript);
  }

  /// Держим последнее известное `isActive`: по переходу true→false буфер
  /// сбрасывается на диск (как в классическом редакторе).
  bool? _lastActiveState;

  /// Публичная точка записи: строго последовательно, без потери вызовов.
  Future<void> _saveScript() {
    final task = _saveQueue.then((_) => _saveNow());
    _saveQueue = task.then((_) {}, onError: (Object _) {});
    return task;
  }

  Future<void> _saveNow() async {
    if (!_canSave) return;
    final signature = _signature();
    if (signature == _lastSavedSignature) {
      _handle?.markDirty(false);
      return;
    }
    final savedLayout = _rootLayout();
    try {
      await _document.save(
        name: _scriptName,
        blocks: _blocks,
        layout: savedLayout,
      );
      _lastSavedSignature = signature;
      _handle?.markDirty(false);
      SessionRecorder.instance.record('script', {
        'action': 'save',
        'scriptId': widget.scriptId,
        'blocks': _blocks.length,
        'ok': true,
        'editor': 'canvas',
      });
    } catch (e) {
      SessionRecorder.instance.record('script', {
        'action': 'save',
        'scriptId': widget.scriptId,
        'blocks': _blocks.length,
        'ok': false,
        'editor': 'canvas',
        'error': friendlyError(e),
      });
      if (mounted) {
        _showSnack(trf('Ошибка: {p0}', {'p0': friendlyError(e)}), error: true);
      }
    }
  }

  Future<void> _closeDocument() async {
    if (!await _confirmLeaveWithIssues()) return;
    await _saveScript();
    if (!mounted) return;
    final document = EditorDocumentContext.maybeOf(context);
    final workspace = EditorWorkspaceScope.maybeOf(context);
    if (document != null && workspace != null) {
      await workspace.closeDocument(document.id);
    } else {
      Navigator.of(context).pop(true);
    }
  }

  Future<bool> _confirmLeaveWithIssues() async {
    final issues = validateScriptBlocks(
      _blocks,
      tables: await _document.tableNames(),
    );
    if (issues.isEmpty || !mounted) return true;

    const shown = 6;
    final leave = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('В скрипте есть проблемы')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final issue in issues.take(shown))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• ${issue.message}'),
                ),
              if (issues.length > shown)
                Text(trf('…и ещё {p0}', {'p0': issues.length - shown})),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Исправить')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Выйти как есть')),
          ),
        ],
      ),
    );
    return leave == true;
  }

  // ── Камера ───────────────────────────────────────────────────────

  void _fit() {
    if (_viewport.isEmpty) return;
    _camera.fit(_layout.bounds.inflate(40), _viewport);
  }

  void _zoomBy(double factor) {
    if (_viewport.isEmpty) return;
    _camera.zoomAtCenter(factor, _viewport);
  }

  // ── Жесты ────────────────────────────────────────────────────────

  void _onScaleStart(ScaleStartDetails details) {
    final start = _pressLocal ?? details.localFocalPoint;
    _gestureStart = start;
    _gestureStartScale = _camera.scale;
    _dragBlock = null;
    _dragging = false;
    _hiddenIds = const {};
    _dropSlot = null;
    _dropLine = null;

    final world = _camera.screenToWorld(start);
    final block = _layout.blockAt(world);
    if (block != null && details.pointerCount == 1) {
      _dragBlock = block;
      _grab = world - (_layout.headRectOf(block.id)?.topLeft ?? world);
      _ghostTopLeft = world - _grab;
      _panning = false;
    } else {
      _panning = details.pointerCount == 1;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount >= 2) {
      // Пинч: зум вокруг фокуса, панорама — из смещения фокуса.
      _camera.panBy(details.focalPointDelta);
      _camera.zoomAt(
        _gestureStartScale * details.scale,
        details.localFocalPoint,
      );
      setState(() {
        _dragBlock = null;
        _dragging = false;
        _dropSlot = null;
        _dropLine = null;
      });
      return;
    }

    final block = _dragBlock;
    if (block == null) {
      if (_panning) _camera.panBy(details.focalPointDelta);
      return;
    }

    final world = _camera.screenToWorld(details.localFocalPoint);
    if (!_dragging && (details.localFocalPoint - _gestureStart).distance > 6) {
      _dragging = true;
      _selectedId = block.id;
      _hiddenIds = _subtreeIds(block);
    }
    if (!_dragging) return;

    _ghostTopLeft = world - _grab;

    // 1. Ветка контейнера — вставка по вертикали внутри тела.
    final branch = _layout.slotAt(world);
    if (branch != null && !blockOwnsList(block, branch.list)) {
      final index = _layout.insertIndexIn(branch, world.dy);
      setState(() {
        _dropSlot = branch;
        _dropIndex = index;
        _dropLine = _dropLineFor(branch, index);
      });
      return;
    }

    // 2. Прилипание к блоку/стеку — как SNAP_RADIUS в Blockly: бросок рядом
    // с низом стека или C-блока прикрепляет блок к нему, а не оставляет висеть.
    final snap = _snapBlockAt(world, block);
    if (snap != null) {
      final list = snap.row.ownerList!;
      final index = snap.row.index + 1;
      setState(() {
        _dropSlot = ScratchListSlot(
          key: 'snap:${snap.row.block.id}',
          list: list,
          rect: _snapTargetRect(snap.row),
        )..rows.add(snap.row);
        _dropIndex = index;
        _dropLine = _dropLineFor(_dropSlot!, index);
      });
      return;
    }

    // 3. Свободный сброс: блок останется там, где его отпустили.
    setState(() {
      _dropSlot = null;
      _dropLine = null;
    });
  }

  /// Жест отменили (система забрала указатель): возвращаем блок на место,
  /// не записывая позицию.
  void _abortDrag() {
    _pressLocal = null;
    setState(() {
      _dragBlock = null;
      _dragging = false;
      _panning = false;
      _dropSlot = null;
      _dropLine = null;
      _hiddenIds = const {};
    });
  }

  void _onScaleEnd(ScaleEndDetails details) {
    final block = _dragBlock;
    final slot = _dropSlot;
    final wasDragging = _dragging;
    final ghost = _ghostTopLeft;
    _pressLocal = null;
    setState(() {
      _dragBlock = null;
      _dragging = false;
      _panning = false;
      _dropSlot = null;
      _dropLine = null;
      _hiddenIds = const {};
    });
    if (!wasDragging || block == null) return;
    if (slot != null) {
      _moveBlock(block, slot, _dropIndex, ghost);
    } else {
      _dropFree(block, ghost);
    }
  }

  /// Все id блока вместе с вложенными: оригинал целиком прячется, пока
  /// «летит» призрак.
  Set<String> _subtreeIds(VisualScriptBlock block) {
    final ids = <String>{block.id};
    void walk(VisualScriptBlock node) {
      for (final nested in node.nestedBlockLists) {
        for (final child in nested) {
          ids.add(child.id);
          walk(child);
        }
      }
    }

    walk(block);
    return ids;
  }

  Rect _snapTargetRect(ScratchRow row) =>
      _layout.frameRectOf(row.block.id) ?? row.rect;

  /// Ближайший блок в радиусе прилипания (любая строка, не только корень).
  _SnapRow? _snapBlockAt(Offset world, VisualScriptBlock dragged) {
    _SnapRow? best;
    // Радиус задан в экранных пикселях: при сильном зуме прилипание не должно
    // растягиваться на пол-канваса.
    var bestDistance =
        ScratchMetrics.snapRadius / math.max(_camera.scale, 0.05);
    final notchPoint = Offset(
      _ghostTopLeft.dx + ScratchMetrics.notchInset,
      _ghostTopLeft.dy,
    );
    for (final row in _layout.rows) {
      if (row.kind != ScratchRowKind.head) continue;
      if (row.ownerList == null) continue;
      // Свой собственный блок не притягивает, а внутрь себя бросать нельзя.
      if (row.block.id == dragged.id) continue;
      if (blockOwnsList(dragged, row.ownerList!)) continue;
      final targetRect = _snapTargetRect(row);
      var distance = _distanceToRect(targetRect, world);
      if (notchPoint.dy >= targetRect.bottom - ScratchMetrics.tailHeight) {
        distance = math.min(distance, _distanceToRect(targetRect, notchPoint));
      }
      if (distance < bestDistance) {
        bestDistance = distance;
        best = _SnapRow(row);
      }
    }
    return best;
  }

  double _distanceToRect(Rect rect, Offset point) {
    final dx = point.dx < rect.left
        ? rect.left - point.dx
        : point.dx > rect.right
        ? point.dx - rect.right
        : 0.0;
    final dy = point.dy < rect.top
        ? rect.top - point.dy
        : point.dy > rect.bottom
        ? point.dy - rect.bottom
        : 0.0;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Свободный сброс: блок становится отдельным стеком в точке [topLeft].
  void _dropFree(VisualScriptBlock block, Offset topLeft) {
    final loc = locateBlockInTree(block.id, _blocks);
    if (loc == null) return;
    setState(() {
      if (!identical(loc.list, _blocks)) {
        loc.list.removeAt(loc.index);
        _blocks.add(block);
      }
      _origins[block.id] = topLeft;
      _relayout();
    });
    _markDirty();
  }

  Rect _dropLineFor(ScratchListSlot slot, int index) {
    const width = 200.0;
    final left = slot.rect.left;
    final double y;
    if (slot.rows.isEmpty) {
      y = slot.rect.height > ScratchMetrics.emptyHeight
          ? slot.rect.bottom - ScratchMetrics.emptyHeight + 2
          : slot.rect.top + 2;
    } else if (index <= 0) {
      y = slot.rows.first.rect.top - 2;
    } else if (index >= slot.rows.length) {
      y = _snapTargetRect(slot.rows.last).bottom + 2;
    } else {
      y =
          (_snapTargetRect(slot.rows[index - 1]).bottom +
              slot.rows[index].rect.top) /
          2;
    }
    return Rect.fromLTWH(left, y - 2, width, 4);
  }

  void _moveBlock(
    VisualScriptBlock block,
    ScratchListSlot slot,
    int index,
    Offset ghostTopLeft,
  ) {
    final moved = moveBlockToSlot(
      block: block,
      roots: _blocks,
      slot: slot,
      index: index,
    );
    if (!moved) return;
    setState(() {
      if (identical(slot.list, _blocks)) {
        // Корень не «прилипает» геометрией: у каждого стека своя позиция.
        // Поэтому прилипание к корню — это позиция сразу под целевым стеком,
        // а не точка под пальцем (иначе блок вставал бы поверх соседа).
        final at = _blocks.indexOf(block);
        final above = at > 0 ? _blockRect(_blocks[at - 1]) : null;
        _origins[block.id] = above == null
            ? ghostTopLeft
            : Offset(above.left, above.bottom + ScratchMetrics.rootGap);
      } else {
        _origins.remove(block.id);
      }
      _relayout();
    });
    _markDirty();
  }

  Future<void> _handleTap(TapUpDetails details) async {
    final world = _camera.screenToWorld(details.localPosition);
    final row = _layout.rowAt(world);
    final id = row?.kind == ScratchRowKind.head ? row!.block.id : null;
    if (id != _selectedId) setState(() => _selectedId = id);
    if (row == null || row.kind != ScratchRowKind.head) return;
    final chip = row.chipIndexAt(world);
    if (chip == null) return;
    final kind = scratchViewOf(row.block).fieldKindAt(chip);
    if (kind == null) return;
    final changed = await editScratchField(
      context: context,
      questId: widget.questId,
      block: row.block,
      kind: kind,
    );
    if (changed && mounted) {
      setState(_relayout);
      _markDirty();
    }
  }

  void _handleSecondaryTap(TapUpDetails details) {
    final row = _layout.rowAt(_camera.screenToWorld(details.localPosition));
    if (row == null || row.kind != ScratchRowKind.head) return;
    setState(() => _selectedId = row.block.id);
    _showBlockMenu(row.block, details.globalPosition);
  }

  // ── Операции над блоками ─────────────────────────────────────────

  VisualScriptBlock? get _selectedBlock {
    final id = _selectedId;
    if (id == null) return null;
    return _findBlock(id);
  }

  VisualScriptBlock? _findBlock(String id) {
    VisualScriptBlock? walk(List<VisualScriptBlock> list) {
      for (final block in list) {
        if (block.id == id) return block;
        for (final nested in block.nestedBlockLists) {
          final hit = walk(nested);
          if (hit != null) return hit;
        }
      }
      return null;
    }

    return walk(_blocks);
  }

  /// Полный прямоугольник блока вместе с детьми: шапка плюс измеренная
  /// высота дерева. У события фрейма нет (это шляпа со стеком), поэтому
  /// искать только по кадрам нельзя.
  Rect? _blockRect(VisualScriptBlock block) {
    final head = _layout.headRectOf(block.id);
    if (head == null) return null;
    return Rect.fromLTWH(
      head.left,
      head.top,
      _engine.blockWidth(block),
      _engine.blockHeight(block),
    );
  }

  List<Rect> _rootRects() => [
    for (final root in _blocks) ?_blockRect(root),
  ];

  Offset _freeSpot([VisualScriptBlock? block]) {
    if (_viewport.isEmpty) return Offset.zero;
    final center = _camera.screenToWorld(_viewport.center(Offset.zero));
    final size = block == null
        ? const Size(200, 120)
        : Size(_engine.blockWidth(block), _engine.blockHeight(block));
    final preferred = center - Offset(size.width / 2, size.height / 2);
    return findFreeScratchSpot(
      preferred: preferred,
      size: size,
      occupied: _rootRects(),
    );
  }

  Future<void> _addBlock() async {
    final entry = await showBlockPicker(
      context,
      entries: widget.paletteEntries,
    );
    if (entry == null || !mounted) return;
    final block = createBlockOfType(entry.name);
    setState(() {
      _blocks.add(block);
      _origins[block.id] = _freeSpot(block);
      _selectedId = block.id;
      _relayout();
    });
    _markDirty();
  }

  void _addEvent() {
    final block = EventBlock(eventType: EventType.onNodeEnter);
    setState(() {
      _blocks.add(block);
      _origins[block.id] = _freeSpot(block);
      _selectedId = block.id;
      _relayout();
    });
    _markDirty();
  }

  void _handleMenuAction(
    ScriptBlockMenuAction action,
    VisualScriptBlock block,
  ) {
    final loc = locateBlockInTree(block.id, _blocks);
    switch (action) {
      case ScriptBlockMenuAction.copy:
        ref
            .read(visualScriptClipboardProvider.notifier)
            .state = VisualScriptClipboardItem(
          blocks: [block.clone()],
          operation: 'copy',
        );
        _showSnack(blockOperationToast(action, block), success: true);
      case ScriptBlockMenuAction.cut:
        ref
            .read(visualScriptClipboardProvider.notifier)
            .state = VisualScriptClipboardItem(
          blocks: [block.clone()],
          operation: 'cut',
        );
        if (loc != null) {
          setState(() {
            loc.list.removeAt(loc.index);
            _origins.remove(block.id);
            _relayout();
          });
          _markDirty();
        }
        _showSnack(blockOperationToast(action, block), warning: true);
      case ScriptBlockMenuAction.duplicate:
        if (loc != null) {
          final copy = block.clone();
          final rootRects = identical(loc.list, _blocks)
              ? _rootRects()
              : const <Rect>[];
          setState(() {
            loc.list.insert(loc.index + 1, copy);
            if (identical(loc.list, _blocks)) {
              final rect = _blockRect(block);
              final preferred = rect == null
                  ? _freeSpot(copy)
                  : Offset(rect.left, rect.bottom + ScratchMetrics.rootGap);
              _origins[copy.id] = findFreeScratchSpot(
                preferred: preferred,
                size: Size(_engine.blockWidth(copy), _engine.blockHeight(copy)),
                occupied: rootRects,
              );
            }
            _relayout();
          });
          _markDirty();
        }
      case ScriptBlockMenuAction.paste:
        _pasteAfter(block);
      case ScriptBlockMenuAction.delete:
        if (loc != null) {
          setState(() {
            loc.list.removeAt(loc.index);
            _origins.remove(block.id);
            if (_selectedId == block.id) _selectedId = null;
            _relayout();
          });
          _markDirty();
        }
    }
  }

  void _pasteAfter(VisualScriptBlock block) {
    final item = ref.read(visualScriptClipboardProvider);
    if (item == null) {
      _showSnack(tr('Буфер обмена пуст'), error: true);
      return;
    }
    final cloned = cloneBlocks(item.blocks);
    final pasteIntoEvent =
        block is EventBlock && cloned.every((b) => b is! EventBlock);
    final loc = pasteIntoEvent ? null : locateBlockInTree(block.id, _blocks);
    setState(() {
      if (pasteIntoEvent) {
        block.collapsed = false;
        block.children.insertAll(0, cloned);
      } else if (loc != null) {
        loc.list.insertAll(loc.index + 1, cloned);
      } else {
        _blocks.addAll(cloned);
      }
      // Вставленные в корень блоки не должны валиться друг на друга в (0,0)
      // и на уже существующие стеки.
      if (!pasteIntoEvent && (loc == null || identical(loc.list, _blocks))) {
        final occupied = _rootRects();
        final rect = _blockRect(block);
        var top = rect == null
            ? _freeSpot().dy
            : rect.bottom + ScratchMetrics.rootGap;
        final left = rect == null ? _freeSpot().dx : rect.left;
        for (final copy in cloned) {
          final copySize = Size(
            _engine.blockWidth(copy),
            _engine.blockHeight(copy),
          );
          final spot = findFreeScratchSpot(
            preferred: Offset(left, top),
            size: copySize,
            occupied: occupied,
          );
          _origins[copy.id] = spot;
          occupied.add(spot & copySize);
          top = spot.dy + copySize.height + ScratchMetrics.rootGap;
        }
      }
      _relayout();
    });
    if (item.operation == 'cut') {
      ref.read(visualScriptClipboardProvider.notifier).state = null;
    }
    _markDirty();
  }

  void _toggleCollapsed(VisualScriptBlock block) {
    setState(() {
      scratchToggleCollapsed(block);
      _relayout();
    });
    _markDirty();
  }

  Future<void> _showBlockMenu(
    VisualScriptBlock block,
    Offset globalPosition,
  ) async {
    final action = await _showMenuAt(block, globalPosition);
    if (action != null) _handleMenuAction(action, block);
  }

  Future<ScriptBlockMenuAction?> _showMenuAt(
    VisualScriptBlock block,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return null;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(globalPosition, globalPosition),
      Offset.zero & overlay.size,
    );
    return showMenu<ScriptBlockMenuAction>(
      context: context,
      position: position,
      items: [
        PopupMenuItem(
          value: ScriptBlockMenuAction.copy,
          child: Text(tr('Копировать')),
        ),
        PopupMenuItem(
          value: ScriptBlockMenuAction.cut,
          child: Text(tr('Вырезать')),
        ),
        PopupMenuItem(
          value: ScriptBlockMenuAction.duplicate,
          child: Text(tr('Дублировать')),
        ),
        PopupMenuItem(
          value: ScriptBlockMenuAction.paste,
          child: Text(tr('Вставить после')),
        ),
        PopupMenuItem(
          value: ScriptBlockMenuAction.delete,
          child: Text(tr('Удалить')),
        ),
      ],
    );
  }

  Future<void> _renameScript() async {
    final controller = TextEditingController(text: _scriptName);
    final newName = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Переименовать скрипт')),
        content: TextField(
          controller: controller,
          autofocus: true,
          enableInteractiveSelection: true,
          decoration: InputDecoration(
            labelText: tr('Название'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Отмена')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(tr('Сохранить')),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || !mounted) return;
    setState(() => _scriptName = newName);
    _markDirty();
  }

  Future<void> _copyScriptAsTextToClipboard() async {
    final layout = _rootLayout();
    final payload = {
      'id': widget.scriptId,
      'name': _scriptName,
      'blocks': _blocks.map((block) => block.toJson()).toList(),
      if (layout.isNotEmpty)
        'layout': {
          for (final entry in layout.entries)
            entry.key: {'x': entry.value.dx, 'y': entry.value.dy},
        },
    };
    final prettyJson = const JsonEncoder.withIndent('  ').convert(payload);
    try {
      await Clipboard.setData(ClipboardData(text: prettyJson));
    } catch (e) {
      if (mounted) {
        _showSnack(trf('Ошибка: {p0}', {'p0': friendlyError(e)}), error: true);
      }
      return;
    }
    if (mounted) {
      _showSnack(tr('Скрипт скопирован в буфер как текст'), success: true);
    }
  }

  Future<void> _importScriptFromClipboardText() async {
    ClipboardData? data;
    try {
      data = await Clipboard.getData('text/plain');
    } catch (e) {
      if (mounted) {
        _showSnack(trf('Ошибка: {p0}', {'p0': friendlyError(e)}), error: true);
      }
      return;
    }
    final raw = data?.text?.trim();
    if (raw == null || raw.isEmpty) {
      if (mounted) _showSnack(tr('Буфер обмена пуст'), error: true);
      return;
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      if (mounted) _showSnack(tr('В буфере невалидный JSON'), error: true);
      return;
    }

    List<dynamic>? blocksJson;
    String? importedName;
    Map<String, Offset> importedLayout = const {};
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      final blocks = map['blocks'];
      if (blocks is List) {
        blocksJson = blocks;
      }
      final name = map['name']?.toString().trim();
      if (name != null && name.isNotEmpty) {
        importedName = name;
      }
      importedLayout = ScriptDocumentStore.parseLayout(map['layout']);
    } else if (decoded is List) {
      blocksJson = decoded;
    }

    if (blocksJson == null) {
      if (mounted) {
        _showSnack(
          tr('JSON должен содержать поле "blocks" или быть списком блоков'),
          error: true,
        );
      }
      return;
    }

    List<VisualScriptBlock> parsedBlocks;
    try {
      parsedBlocks = ScriptParser.parseBlocks(blocksJson);
    } catch (e) {
      if (mounted) {
        _showSnack(
          trf('Не удалось импортировать блоки: {p0}', {'p0': friendlyError(e)}),
          error: true,
        );
      }
      return;
    }
    if (!mounted) return;

    final rootIds = parsedBlocks.map((block) => block.id).toSet();
    final importedOrigins = <String, Offset>{
      for (final entry in importedLayout.entries)
        if (rootIds.contains(entry.key)) entry.key: entry.value,
    };

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(tr('Импорт из буфера')),
          content: Text(tr('Заменить текущий скрипт содержимым из буфера?')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Отмена')),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: scheme.tertiaryContainer,
                foregroundColor: scheme.onTertiaryContainer,
              ),
              child: Text(tr('Заменить')),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _blocks = parsedBlocks;
      if (importedName != null) {
        _scriptName = importedName;
      }
      _selectedId = null;
      _origins
        ..clear()
        ..addAll(importedOrigins);
      _relayout();
    });
    _markDirty();
    await _saveScript();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fit();
    });
  }

  void _showSnack(
    String text, {
    bool success = false,
    bool error = false,
    bool warning = false,
    bool info = false,
  }) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    Color? bg;
    Color? fg;
    if (success) {
      bg = scheme.primary;
      fg = scheme.onPrimary;
    } else if (error) {
      bg = scheme.error;
      fg = scheme.onError;
    } else if (warning) {
      bg = scheme.tertiaryContainer;
      fg = scheme.onTertiaryContainer;
    } else if (info) {
      bg = scheme.secondaryContainer;
      fg = scheme.onSecondaryContainer;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: bg,
        behavior: SnackBarBehavior.floating,
        showCloseIcon: true,
        closeIconColor: fg,
      ),
    );
  }

  // ── Сборка ───────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 520;
    final hasSelection = _selectedBlock != null;
    return EditorDocumentBackScope(
      onBackPressed: () async {
        await _closeDocument();
        return true;
      },
      child: Scaffold(
        backgroundColor: scheme.surfaceDim,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          centerTitle: true,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _scriptName.isEmpty ? tr('Скрипт') : _scriptName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.edit_rounded, size: 18),
                tooltip: tr('Переименовать'),
                onPressed: _isLoading ? null : _renameScript,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: tr('Вписать в экран'),
              onPressed: _isLoading ? null : _fit,
              icon: const Icon(Icons.fit_screen_rounded),
            ),
            IconButton(
              tooltip: tr('Сохранить'),
              onPressed: _isLoading
                  ? null
                  : () async {
                      await _saveScript();
                      _showSnack(tr('Сохранено'), success: true);
                    },
              icon: const Icon(Icons.save_rounded),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: tr('Ещё'),
              onSelected: (value) {
                if (value == 'copy_script_text') {
                  _copyScriptAsTextToClipboard();
                } else if (value == 'paste_script_text') {
                  _importScriptFromClipboardText();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'copy_script_text',
                  child: Row(
                    children: [
                      Icon(Icons.copy_all_rounded, size: 18),
                      SizedBox(width: 12),
                      Expanded(child: Text(tr('Скопировать скрипт как JSON'))),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'paste_script_text',
                  child: Row(
                    children: [
                      Icon(Icons.content_paste_rounded, size: 18),
                      SizedBox(width: 12),
                      Expanded(child: Text(tr('Импортировать JSON из буфера'))),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                children: [
                  Positioned.fill(child: _buildCanvas()),
                  Positioned.fill(
                    child: SafeArea(
                      top: false,
                      child: Stack(
                        children: [
                          if (_blocks.isEmpty) _buildEmptyState(),
                          Positioned(
                            right: 12,
                            top: 12,
                            child: _buildZoomControls(),
                          ),
                          if (hasSelection)
                            Positioned(
                              left: compact ? 12 : 16,
                              bottom: compact ? 12 : 16,
                              right: compact ? 12 : 180,
                              child: Align(
                                alignment: compact
                                    ? Alignment.bottomCenter
                                    : Alignment.bottomLeft,
                                child: _buildSelectionBar(_selectedBlock!),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
        floatingActionButton: _isLoading
            ? null
            : Padding(
                // На узком экране панель выделения занимает всю нижнюю полосу,
                // поэтому FAB поднимаются над ней и не перекрывают кнопки.
                padding: EdgeInsets.only(
                  bottom: compact && hasSelection ? 68 : 0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!_isConditionalScript)
                      FloatingActionButton.small(
                        heroTag: 'scratch-add-event',
                        onPressed: _addEvent,
                        tooltip: tr('Добавить событие'),
                        child: const Icon(Icons.flag_rounded),
                      ),
                    const SizedBox(height: 10),
                    FloatingActionButton.extended(
                      heroTag: 'scratch-add-block',
                      onPressed: _addBlock,
                      icon: const Icon(Icons.add_rounded),
                      label: Text(tr('Блок')),
                      tooltip: tr('Добавить блок'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            final factor = math.exp(-event.scrollDelta.dy / 420);
            _camera.zoomAt(_camera.scale * factor, event.localPosition);
          },
          onPointerDown: (event) => _pressLocal = event.localPosition,
          onPointerCancel: (_) {
            _pressLocal = null;
            if (_dragging) _abortDrag();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _handleTap,
            onSecondaryTapUp: _handleSecondaryTap,
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            child: CustomPaint(
              painter: ScratchScriptPainter(
                layout: _layout,
                camera: _camera,
                cache: _paintCache,
                colorScheme: Theme.of(context).colorScheme,
                brightness: Theme.of(context).brightness,
                selectedId: _dragging ? null : _selectedId,
                dropLine: _dropLine,
                hiddenIds: _hiddenIds,
                ghostBlock: _dragging ? _dragBlock : null,
                ghostRect: _dragging && _dragBlock != null
                    ? Rect.fromLTWH(
                        _ghostTopLeft.dx,
                        _ghostTopLeft.dy,
                        _engine.blockWidth(_dragBlock!),
                        _engine.blockHeight(_dragBlock!),
                      )
                    : null,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_tree_rounded, size: 40, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              tr('Скрипт пуст'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              tr('Добавьте событие или блок, чтобы начать'),
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: _addEvent,
              icon: const Icon(Icons.flag_rounded),
              label: Text(tr('Добавить событие')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildZoomControls() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _roundButton(
          icon: Icons.add_rounded,
          tooltip: tr('Приблизить'),
          onPressed: () => _zoomBy(1.25),
        ),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: _camera,
          builder: (context, _) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Text(
              '${(_camera.scale * 100).round()}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _roundButton(
          icon: Icons.remove_rounded,
          tooltip: tr('Отдалить'),
          onPressed: () => _zoomBy(0.8),
        ),
      ],
    );
  }

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: IconButton(
        icon: Icon(icon, size: 20),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildSelectionBar(VisualScriptBlock block) {
    final scheme = Theme.of(context).colorScheme;
    final collapsible = scratchIsCollapsible(block);
    Widget actionButton({
      required String tooltip,
      required VoidCallback onPressed,
      required IconData icon,
    }) {
      return IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        iconSize: 20,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      );
    }

    return Card(
      elevation: 3,
      margin: EdgeInsets.zero,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (collapsible)
                actionButton(
                  tooltip: scratchIsCollapsed(block)
                      ? tr('Развернуть')
                      : tr('Свернуть'),
                  onPressed: () => _toggleCollapsed(block),
                  icon: scratchIsCollapsed(block)
                      ? Icons.unfold_more_rounded
                      : Icons.unfold_less_rounded,
                ),
              actionButton(
                tooltip: tr('Дублировать'),
                onPressed: () =>
                    _handleMenuAction(ScriptBlockMenuAction.duplicate, block),
                icon: Icons.copy_all_rounded,
              ),
              actionButton(
                tooltip: tr('Копировать'),
                onPressed: () =>
                    _handleMenuAction(ScriptBlockMenuAction.copy, block),
                icon: Icons.copy_rounded,
              ),
              actionButton(
                tooltip: tr('Вырезать'),
                onPressed: () =>
                    _handleMenuAction(ScriptBlockMenuAction.cut, block),
                icon: Icons.content_cut_rounded,
              ),
              actionButton(
                tooltip: tr('Вставить после'),
                onPressed: () =>
                    _handleMenuAction(ScriptBlockMenuAction.paste, block),
                icon: Icons.content_paste_rounded,
              ),
              actionButton(
                tooltip: tr('Удалить'),
                onPressed: () =>
                    _handleMenuAction(ScriptBlockMenuAction.delete, block),
                icon: Icons.delete_outline_rounded,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Строка, к которой прилипает перетаскиваемый блок.
class _SnapRow {
  const _SnapRow(this.row);
  final ScratchRow row;
}
