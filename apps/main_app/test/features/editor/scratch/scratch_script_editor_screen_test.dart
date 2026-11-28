import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mnd_core/utils/quest_paths.dart';
import 'package:mnd_player/utils/file_storage.dart';

import 'package:canvas_app/features/editor/screens/visual_script_editor/action_picker_screen.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/block_models.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/block_factory.dart';
import 'package:canvas_app/features/editor/screens/visual_script_editor/expression_editor_screen.dart';
import 'package:canvas_app/features/editor/screens/scratch_script_editor/scratch_layout.dart';
import 'package:canvas_app/features/editor/workspace/script_document_store.dart';
import 'package:canvas_app/features/editor/screens/scratch_script_editor/scratch_script_editor_screen.dart';
import 'package:canvas_app/features/editor/screens/scratch_script_editor/scratch_script_painter.dart';

/// Экран канваса открывается на реальном файле скрипта и рисует дерево
/// painter'ом. Тест держит контракт «файл прочитан → блоки на канвасе», а не
/// пиксели: раскладка проверена отдельно.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory appDir;
  const questId = 'scratch-smoke-quest';
  const scriptId = 'intro';

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_scratch_smoke');
    FileStorage.overrideAppDirectory(appDir);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ScriptDocumentStore.resetQueuesForTest();
    final file = File(
      '${appDir.path}/${QuestPaths.scriptFile(questId, '$scriptId.json')}',
    );
    if (!file.parent.existsSync()) file.parent.createSync(recursive: true);
    file.writeAsStringSync('''
{
  "id": "$scriptId",
  "name": "Вступление",
  "blocks": [
    {
      "type": "event",
      "id": "event-1",
      "eventType": "onNodeEnter",
      "children": [
        {"type": "wait", "id": "wait-1", "expression": "500"}
      ]
    }
  ]
}
''');
  });

  tearDown(() {
    FileStorage.invalidateJsonCache([
      QuestPaths.scriptFile(questId, '$scriptId.json'),
    ]);
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  testWidgets('открывает скрипт и раскладывает блоки', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
      ),
    );
    await _letDiskRead(tester);

    expect(find.text('Вступление'), findsOneWidget);
    expect(find.text('Скрипт пуст'), findsNothing);

    final canvas = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .where((c) => c.painter is ScratchScriptPainter)
        .toList();
    expect(canvas, hasLength(1));

    final painter = canvas.single.painter! as ScratchScriptPainter;
    expect(painter.layout.rows.length, greaterThanOrEqualTo(2));
    expect(
      painter.layout.rows.map((r) => r.block.id),
      containsAll(<String>['event-1', 'wait-1']),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('пустой скрипт показывает приглашение', (tester) async {
    const emptyScriptId = 'empty';
    final file = File(
      '${appDir.path}/${QuestPaths.scriptFile(questId, '$emptyScriptId.json')}',
    );
    file.writeAsStringSync(
      '{"id": "$emptyScriptId", "name": "", "blocks": []}',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(
          questId: questId,
          scriptId: emptyScriptId,
        ),
      ),
    );
    await _letDiskRead(tester);

    expect(find.text('Скрипт пуст'), findsOneWidget);
    expect(find.text('Добавить событие'), findsOneWidget);

    FileStorage.invalidateJsonCache([
      QuestPaths.scriptFile(questId, '$emptyScriptId.json'),
    ]);
  });

  testWidgets('событие добавляется кнопкой и при непустом скрипте', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
      ),
    );
    await _letDiskRead(tester);
    await tester.pumpAndSettle();

    final before = _painter(tester).layout;
    final cameraBefore = _painter(tester).camera;
    final offsetBefore = cameraBefore.offset;
    final scaleBefore = cameraBefore.scale;
    final headsBefore = before.rows
        .where((r) => r.kind == ScratchRowKind.head)
        .map((r) => r.block.id)
        .toSet();

    await tester.tap(find.byTooltip('Добавить событие'));
    await tester.pump();

    final after = _painter(tester).layout;
    final headsAfter = after.rows
        .where((r) => r.kind == ScratchRowKind.head)
        .map((r) => r.block.id)
        .toSet();
    expect(headsAfter.length, headsBefore.length + 1);
    final added = headsAfter.difference(headsBefore).single;
    // Новое событие — отдельный стек: у него есть своя шляпа и зона броска
    // под ней (фрейма у события нет, это не C-форма).
    expect(after.headRectOf(added), isNotNull);
    expect(after.slots.any((s) => s.key == '$added:0'), isTrue);
    final afterPainter = _painter(tester);
    expect(afterPainter.camera.offset, offsetBefore);
    expect(afterPainter.camera.scale, scaleBefore);
    final addedRect = after.headRectOf(added)!;
    final eventRect = after.headRectOf('event-1')!;
    final waitRect = after.headRectOf('wait-1')!;
    expect(addedRect.overlaps(eventRect), isFalse);
    expect(addedRect.overlaps(waitRect), isFalse);
    final visible = afterPainter.camera.visibleWorldRect(
      _canvasRect(tester).size,
    );
    expect(visible.contains(addedRect.center), isTrue);
    expect(
      (addedRect.center - _viewportCenter(tester, afterPainter)).distance,
      lessThan(220),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'новый блок остаётся в центре камеры и не вкладывается в выбранный',
    (tester) async {
      const waitType = BlockPaletteEntry(
        name: 'wait',
        displayName: 'Задержка',
        category: 'flow',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ScratchScriptEditorScreen(
            questId: questId,
            scriptId: scriptId,
            paletteEntries: const [waitType],
          ),
        ),
      );
      await _letDiskRead(tester);
      await tester.pumpAndSettle();

      final painter = _painter(tester);
      final eventHead = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'event-1',
      );
      await tester.tapAt(_globalOf(tester, painter, _titlePoint(eventHead)));
      await tester.pump();

      final offsetBefore = painter.camera.offset;
      final scaleBefore = painter.camera.scale;
      final idsBefore = painter.layout.rows
          .where((r) => r.kind == ScratchRowKind.head)
          .map((r) => r.block.id)
          .toSet();

      await tester.tap(find.byTooltip('Добавить блок'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('block-palette-search')),
        waitType.displayName,
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(BlockPalette),
          matching: find.widgetWithText(InkWell, waitType.displayName),
        ),
      );
      await tester.pumpAndSettle();

      final after = _painter(tester);
      final added = after.layout.rows
          .where(
            (r) =>
                r.kind == ScratchRowKind.head &&
                !idsBefore.contains(r.block.id),
          )
          .single;
      expect(added.depth, 0);
      expect((eventHead.block as EventBlock).children, hasLength(1));
      expect(after.camera.offset, offsetBefore);
      expect(after.camera.scale, scaleBefore);
      final eventRect = after.layout.headRectOf('event-1')!;
      final waitRect = after.layout.headRectOf('wait-1')!;
      expect(added.rect.overlaps(eventRect), isFalse);
      expect(added.rect.overlaps(waitRect), isFalse);
      final visible = after.camera.visibleWorldRect(_canvasRect(tester).size);
      expect(visible.contains(added.rect.center), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('двойной тап по шапке не открывает окно блока', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
      ),
    );
    await _letDiskRead(tester);
    await tester.pumpAndSettle();

    final painter = _painter(tester);
    final head = painter.layout.rows.firstWhere(
      (r) => r.kind == ScratchRowKind.head,
    );
    final point = _globalOf(tester, painter, _titlePoint(head));
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(point);
    await tester.pumpAndSettle();

    expect(find.byType(BlockFactory), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('тап по формуле сразу открывает редактор и сохраняет значение', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
        ),
      ),
    );
    await _letDiskRead(tester);
    await tester.pumpAndSettle();

    final painter = _painter(tester);
    final wait = painter.layout.rows.firstWhere(
      (r) => r.kind == ScratchRowKind.head && r.block.id == 'wait-1',
    );
    expect(wait.chipRects, hasLength(2));
    final offsetBefore = painter.camera.offset;
    final scaleBefore = painter.camera.scale;

    await tester.tapAt(_globalOf(tester, painter, wait.chipRects.first.center));
    await tester.pumpAndSettle();

    expect(find.byType(ExpressionEditorScreen), findsOneWidget);
    expect(find.byType(BlockFactory), findsNothing);
    final input = tester.widget<TextField>(find.byType(TextField));
    input.controller!.text = '750';
    await tester.tap(find.byTooltip('Готово'));
    await tester.pumpAndSettle();

    expect(find.byType(ExpressionEditorScreen), findsNothing);
    expect((wait.block as DelayBlock).expression, '750');
    final after = _painter(tester);
    expect(after.camera.offset, offsetBefore);
    expect(after.camera.scale, scaleBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('панель выделения не пересекается с FAB', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
      ),
    );
    await _letDiskRead(tester);
    await tester.pumpAndSettle();

    final painter = _painter(tester);
    final head = painter.layout.rows.firstWhere(
      (r) => r.kind == ScratchRowKind.head,
    );
    await tester.tapAt(_globalOf(tester, painter, _titlePoint(head)));
    await tester.pump();

    expect(find.byTooltip('Дублировать'), findsOneWidget);
    final bar = tester.getRect(
      find.ancestor(
        of: find.byTooltip('Дублировать'),
        matching: find.byType(Card),
      ),
    );
    final fab = tester.getRect(
      find.ancestor(
        of: find.text('Блок'),
        matching: find.byType(FloatingActionButton),
      ),
    );
    expect(bar.overlaps(fab), isFalse, reason: 'панель лежит под кнопкой +');
  });

  testWidgets('блок остаётся там, куда его бросили', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
      ),
    );
    await _letDiskRead(tester);
    await tester.pumpAndSettle();

    final painter = _painter(tester);
    final head = painter.layout.rows.firstWhere(
      (r) => r.kind == ScratchRowKind.head,
    );
    final start = _globalOf(tester, painter, head.rect.center);
    // Экранная дельта переводится в мировую делителем масштаба.
    final delta = const Offset(180, 160) / painter.camera.scale;
    final expected = head.rect.topLeft + delta;

    await tester.dragFrom(start, const Offset(180, 160));
    await tester.pump(const Duration(milliseconds: 100));

    final moved = _painter(
      tester,
    ).layout.rows.firstWhere((r) => r.block.id == head.block.id);
    // Схватили за середину шапки: верхний левый угол уезжает на ту же дельту.
    expect(moved.rect.topLeft.dx, closeTo(expected.dx, 1.5));
    expect(moved.rect.topLeft.dy, closeTo(expected.dy, 1.5));

    // Автосейв — таймер на 1 с: сначала кадр через него, потом настоящий диск.
    await tester.pump(const Duration(milliseconds: 1200));
    final file = File(
      '${appDir.path}/${QuestPaths.scriptFile(questId, '$scriptId.json')}',
    );
    var saved = '';
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      saved = file.readAsStringSync();
      if (saved.contains('"layout"')) break;
    }
    expect(saved, contains('"layout"'));
    expect(saved, contains(head.block.id));
  });

  testWidgets(
    'бросок в ветку вкладывает блок, бросок в пустоту — возвращает в корень',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
        ),
      );
      await _letDiskRead(tester);
      await tester.pumpAndSettle();

      final canvas = _canvasRect(tester);
      await tester.dragFrom(
        canvas.topLeft + Offset(canvas.width / 2, 80),
        const Offset(-260, -30),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final idsBefore = _painter(tester).layout.rows
          .where((r) => r.kind == ScratchRowKind.head)
          .map((r) => r.block.id)
          .toSet();
      await tester.tap(find.byTooltip('Добавить событие'));
      await tester.pump();

      final painter = _painter(tester);
      final eventHead = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'event-1',
      );
      final added = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && !idsBefore.contains(r.block.id),
        orElse: () => throw StateError('новое событие не разложено'),
      );
      expect(added.block.id, isNot('event-1'));

      final slot = painter.layout.slots.firstWhere((s) => s.key == 'event-1:0');
      final start = _globalOf(tester, painter, added.rect.center);
      final drop = _globalOf(tester, painter, slot.rect.center);
      await tester.dragFrom(start, drop - start);
      await tester.pump(const Duration(milliseconds: 100));

      final nested = _painter(tester).layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == added.block.id,
      );
      expect(nested.depth, greaterThan(0), reason: 'блок должен лечь в ветку');

      // Теперь обратно: из ветки в пустое место справа-снизу.
      final nestedPic = _painter(tester);
      final visible = nestedPic.camera.visibleWorldRect(
        _canvasRect(tester).size,
      );
      final freeWorld = visible.bottomRight - const Offset(40, 40);
      expect(nestedPic.layout.blockAt(freeWorld), isNull);
      final from = _globalOf(tester, nestedPic, nested.rect.center);
      final to = _globalOf(tester, nestedPic, freeWorld);
      await tester.dragFrom(from, to - from);
      await tester.pump(const Duration(milliseconds: 100));

      final freed = _painter(tester).layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == added.block.id,
      );
      expect(freed.depth, 0, reason: 'бросок в пустоту делает блок корнем');
      expect(eventHead.block.id, 'event-1');
    },
  );

  testWidgets(
    'блок примагничивается снизу к условию внутри события и в корне',
    (tester) async {
      const condScriptId = 'cond_snap';
      final file = File(
        '${appDir.path}/${QuestPaths.scriptFile(questId, '$condScriptId.json')}',
      );
      file.writeAsStringSync('''
{
  "id": "$condScriptId",
  "name": "Условие",
  "blocks": [
    {
      "type": "event",
      "id": "event-1",
      "eventType": "onNodeEnter",
      "children": [
        {
          "type": "condition",
          "id": "cond-1",
          "expression": "a == 1",
          "then_blocks": [],
          "else_blocks": []
        }
      ]
    },
    {
      "type": "wait",
      "id": "wait-free",
      "expression": "100"
    }
  ]
}
''');

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: ScratchScriptEditorScreen(
              questId: questId,
              scriptId: condScriptId,
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Условие').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final painter = _painter(tester);
      final condFrame = painter.layout.frameRectOf('cond-1')!;
      final freeRow = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'wait-free',
      );
      // Бросаем блок в зону примагничивания сразу под хвостом условия (снаружи
      // event-1:0, чтобы сработало именно прилипание _snapBlockAt).
      final snapTarget = Offset(
        condFrame.left + 80,
        condFrame.bottom + 14,
      );
      final start = _globalOf(tester, painter, freeRow.rect.center);
      final drop = _globalOf(tester, painter, snapTarget);
      await tester.dragFrom(start, drop - start);
      await tester.pump(const Duration(milliseconds: 100));

      final after = _painter(tester).layout;
      final event = after.rows
          .firstWhere((r) => r.block.id == 'event-1')
          .block as EventBlock;
      expect(
        event.children.map((b) => b.id).toList(),
        ['cond-1', 'wait-free'],
        reason: 'блок должен примагнититься снизу к условию внутри события',
      );
      final snappedRow = after.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'wait-free',
      );
      expect(snappedRow.rect.top, closeTo(condFrame.bottom, 0.5));

      FileStorage.invalidateJsonCache([
        QuestPaths.scriptFile(questId, '$condScriptId.json'),
      ]);
    },
  );

  testWidgets(
    'вставка после события добавляет блок в его стек, а не в корень',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: ScratchScriptEditorScreen(
              questId: questId,
              scriptId: scriptId,
            ),
          ),
        ),
      );
      await _letDiskRead(tester);
      await tester.pumpAndSettle();

      final painter = _painter(tester);
      final waitRow = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'wait-1',
      );
      await tester.tapAt(_globalOf(tester, painter, _titlePoint(waitRow)));
      await tester.pump();
      await tester.tap(find.byTooltip('Копировать'));
      await tester.pump();

      final eventRow = _painter(tester).layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head && r.block.id == 'event-1',
      );
      await tester.tapAt(_globalOf(tester, painter, _titlePoint(eventRow)));
      await tester.pump();
      await tester.tap(find.byTooltip('Вставить после'));
      await tester.pump();

      final after = _painter(tester).layout;
      final event = after.rows
          .firstWhere((r) => r.block.id == 'event-1')
          .block as EventBlock;
      expect(event.children, hasLength(2));
      expect(
        after.rows
            .where((r) => r.kind == ScratchRowKind.head && r.depth == 0)
            .length,
        1,
        reason: 'вставленный блок не должен оказаться сиротой в корне',
      );
    },
  );

  testWidgets(
    'повторная вставка и дублирование в корне не накладывают блоки друг на друга',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: ScratchScriptEditorScreen(
              questId: questId,
              scriptId: scriptId,
            ),
          ),
        ),
      );
      await _letDiskRead(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Добавить событие'));
      await tester.pump();
      await tester.tap(find.byTooltip('Добавить событие'));
      await tester.pump();

      final rootsAfterAdd = _painter(tester).layout.rows
          .where((r) => r.kind == ScratchRowKind.head && r.depth == 0)
          .toList();
      expect(rootsAfterAdd, hasLength(3));
      for (var i = 0; i < rootsAfterAdd.length; i++) {
        for (var j = i + 1; j < rootsAfterAdd.length; j++) {
          expect(
            rootsAfterAdd[i].rect.overlaps(rootsAfterAdd[j].rect),
            isFalse,
            reason: 'добавленные корневые блоки не должны перекрываться',
          );
        }
      }

      // Дублируем первый корневой блок: копия не должна лечь поверх соседей.
      final painter = _painter(tester);
      await tester.tapAt(
        _globalOf(tester, painter, _titlePoint(rootsAfterAdd.first)),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Дублировать'));
      await tester.pump();

      final rootsAfterDup = _painter(tester).layout.rows
          .where((r) => r.kind == ScratchRowKind.head && r.depth == 0)
          .toList();
      expect(rootsAfterDup, hasLength(4));
      for (var i = 0; i < rootsAfterDup.length; i++) {
        for (var j = i + 1; j < rootsAfterDup.length; j++) {
          expect(
            rootsAfterDup[i].rect.overlaps(rootsAfterDup[j].rect),
            isFalse,
            reason: 'дубликат в корне не должен накладываться на соседей',
          );
        }
      }
    },
  );

  testWidgets(
    'на узком мобильном экране подсказка и панель выделения не лезут на зум и системный бар',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(
        const MaterialApp(
          home: ScratchScriptEditorScreen(questId: questId, scriptId: scriptId),
        ),
      );
      await _letDiskRead(tester);
      await tester.pumpAndSettle();

      final hint = tester.getRect(
        find.ancestor(
          of: find.textContaining('Тяните блоки свободно'),
          matching: find.byType(Container),
        ).first,
      );
      final zoomIn = tester.getRect(find.byTooltip('Приблизить'));
      expect(
        hint.overlaps(zoomIn),
        isFalse,
        reason: 'подсказка не должна залезать на кнопки зума',
      );
      expect(hint.right, lessThanOrEqualTo(zoomIn.left));

      final painter = _painter(tester);
      final head = painter.layout.rows.firstWhere(
        (r) => r.kind == ScratchRowKind.head,
      );
      await tester.tapAt(_globalOf(tester, painter, _titlePoint(head)));
      await tester.pump();

      final bar = tester.getRect(
        find.ancestor(
          of: find.byTooltip('Дублировать'),
          matching: find.byType(Card),
        ),
      );
      final fab = tester.getRect(
        find.ancestor(
          of: find.text('Блок'),
          matching: find.byType(FloatingActionButton),
        ),
      );
      expect(bar.overlaps(fab), isFalse);
      expect(
        bar.bottom,
        lessThanOrEqualTo(760 - 48),
        reason: 'панель выделения должна быть выше системной навигации',
      );
      final deleteBtn = tester.getRect(find.byTooltip('Удалить'));
      expect(deleteBtn.right, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    },
  );
}

ScratchScriptPainter _painter(WidgetTester tester) {
  final paint = tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .firstWhere((c) => c.painter is ScratchScriptPainter);
  return paint.painter! as ScratchScriptPainter;
}

/// Экранная точка канваса → глобальная: жесты идут в глобальных координатах.
Offset _globalOf(
  WidgetTester tester,
  ScratchScriptPainter painter,
  Offset world,
) {
  return _canvasRect(tester).topLeft + painter.camera.worldToScreen(world);
}

Offset _titlePoint(ScratchRow row) =>
    row.rect.topLeft + Offset(24, row.rect.height / 2);

Offset _viewportCenter(WidgetTester tester, ScratchScriptPainter painter) {
  final canvas = _canvasRect(tester);
  return painter.camera.screenToWorld(canvas.center - canvas.topLeft);
}

Rect _canvasRect(WidgetTester tester) => tester.getRect(
  find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is ScratchScriptPainter,
  ),
);

/// Дождаться настоящего диска: `pumpAndSettle` ждёт только кадры, а чтение
/// файла идёт в реальном времени, и пока идёт загрузка, индикатор крутится —
/// то есть кадры не заканчиваются никогда.
Future<void> _letDiskRead(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (find.text('Вступление').evaluate().isNotEmpty ||
        find.text('Скрипт пуст').evaluate().isNotEmpty) {
      return;
    }
  }
}
