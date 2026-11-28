import 'package:canvas_app/features/editor/screens/node_content/stack_canvas/stack_canvas_screen.dart';
import 'package:canvas_app/models/content_item_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ContentItem _textChild(
  String id, {
  String text = 'label',
  double left = 16,
  double top = 8,
  double width = 160,
  double height = 90,
}) => ContentItem(
  id: id,
  type: 'text',
  text: text,
  anchorLeft: 0,
  anchorTop: 0,
  anchorRight: 0,
  anchorBottom: 0,
  offsetLeft: left,
  offsetTop: top,
  offsetRight: left + width,
  offsetBottom: top + height,
);

ContentItem _nestedStack(
  String id, {
  String? layerName,
  List<ContentItem> children = const [],
  double left = 40,
  double top = 20,
  double width = 260,
  double height = 140,
}) => ContentItem(
  id: id,
  type: 'stack',
  layerName: layerName,
  stackWidth: 400,
  stackHeight: 200,
  anchorLeft: 0,
  anchorTop: 0,
  anchorRight: 0,
  anchorBottom: 0,
  offsetLeft: left,
  offsetTop: top,
  offsetRight: left + width,
  offsetBottom: top + height,
  children: children,
);

ContentItem _rootStack({List<ContentItem> children = const []}) => ContentItem(
  id: 'root',
  type: 'stack',
  stackHeight: 240,
  children: children,
);

void main() {
  late List<ContentItem> saved;

  Future<void> pumpCanvas(
    WidgetTester tester, {
    required ContentItem stack,
    Size windowSize = const Size(800, 600),
  }) async {
    saved = [];
    tester.view.physicalSize = windowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: StackCanvasScreen(
            stackItem: stack,
            questId: 'q-redesign',
            nodeId: 'n-redesign',
            onAutoSave: (payload) async {
              saved.add(payload['item']! as ContentItem);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  group('Редизайн канваса стека', () {
    testWidgets('ручной ресайз холста за край выключен по умолчанию', (
      tester,
    ) async {
      await pumpCanvas(tester, stack: _rootStack(children: [_textChild('a')]));

      expect(find.byKey(const ValueKey('canvas_edge_handle')), findsNothing);
      expect(find.byKey(const ValueKey('canvas_right_handle')), findsNothing);

      await tester.tap(find.byTooltip('Холст и фон стека'));
      await tester.pumpAndSettle();

      final viewSection = find.byKey(const ValueKey('doc_section_view'));
      await tester.ensureVisible(viewSection);
      await tester.tap(
        find.descendant(
          of: viewSection,
          matching: find.text('Вид и привязки холста').first,
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('canvas_resize_lock_toggle'));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(360, 4));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('canvas_edge_handle')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('canvas_right_handle')),
        findsOneWidget,
      );
    });

    testWidgets(
      'рамка выделения и ручки не съезжают при открытии панели слоёв',
      (tester) async {
        await pumpCanvas(
          tester,
          stack: _rootStack(
            children: [
              _textChild('a', left: 100, top: 40, width: 120, height: 60),
            ],
          ),
        );

        final beforeRect = tester.getRect(
          find.byKey(const ValueKey('stack_children_layer')),
        );
        final beforeScale = beforeRect.width / 720.0;
        await tester.tapAt(
          beforeRect.topLeft + const Offset(160, 70) * beforeScale,
        );
        await tester.pump(const Duration(milliseconds: 400));

        // Открываем панель слоёв.
        await tester.tap(
          find.byTooltip(
            'Панель слоёв: z-порядок (долгое нажатие на строку), '
            'видимость, замок, выбор',
          ),
        );
        await tester.pumpAndSettle();

        final afterRect = tester.getRect(
          find.byKey(const ValueKey('stack_children_layer')),
        );
        final afterScale = afterRect.width / 720.0;
        final tlHandle = tester
            .getRect(find.byKey(const ValueKey('handle_a-resizeTL')))
            .center;
        final brHandle = tester
            .getRect(find.byKey(const ValueKey('handle_a-resizeBR')))
            .center;

        final expectedTl =
            afterRect.topLeft + const Offset(100, 40) * afterScale;
        final expectedBr =
            afterRect.topLeft + const Offset(220, 100) * afterScale;

        expect(tlHandle.dx, closeTo(expectedTl.dx, 1.5));
        expect(tlHandle.dy, closeTo(expectedTl.dy, 1.5));
        expect(brHandle.dx, closeTo(expectedBr.dx, 1.5));
        expect(brHandle.dy, closeTo(expectedBr.dy, 1.5));
      },
    );

    testWidgets(
      'вложенный стек в стеке: добавление, раскрытие дерева, вход на глубину 2, автосейв и хлебные крошки',
      (tester) async {
        final deepLeaf = _textChild('leaf', text: 'Глубокий текст');
        final midStack = _nestedStack(
          'mid',
          layerName: 'Середина',
          children: [deepLeaf],
        );
        final outerStack = _nestedStack(
          'outer',
          layerName: 'Наружный',
          children: [midStack],
        );

        await pumpCanvas(
          tester,
          stack: _rootStack(children: [outerStack]),
          windowSize: const Size(1280, 800),
        );

        // На широком экране 1280×800 открыты левая панель слоёв и правый инспектор.
        expect(find.text('Слой'), findsWidgets);
        expect(find.text('Действия'), findsOneWidget);
        expect(find.text('Холст'), findsOneWidget);

        // Раскрываем вложенное дерево в панели слоёв.
        await tester.tap(find.byIcon(Icons.chevron_right_rounded).first);
        await tester.pumpAndSettle();
        expect(find.text('Середина'), findsWidgets);

        // Добавляем ещё один вложенный стек кнопкой в шапке слоёв.
        await tester.tap(find.byTooltip('Добавить вложенный стек'));
        await tester.pumpAndSettle();
        expect(saved.last.children!.length, 2);
        expect(saved.last.children!.last.type, 'stack');

        // Выбираем outerStack и проваливаемся в него через кнопку инспектора/HUD.
        await tester.tap(find.text('Наружный').first);
        await tester.pumpAndSettle();
        final openNested = find.text('Открыть вложенный стек');
        await tester.ensureVisible(openNested);
        await tester.pumpAndSettle();
        await tester.tap(openNested);
        await tester.pumpAndSettle();

        expect(find.text('Главный стек'), findsOneWidget);
        expect(find.text('Наружный'), findsWidgets);

        // Проваливаемся на 2-й уровень внутрь «Середина».
        await tester.tap(find.text('Середина').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(openNested);
        await tester.pumpAndSettle();
        await tester.tap(openNested);
        await tester.pumpAndSettle();

        expect(find.text('Главный стек'), findsOneWidget);
        expect(find.text('Наружный'), findsOneWidget);
        expect(find.text('Середина'), findsWidgets);

        // Правим лист на 2-м уровне вложенности — автосейв собирает полный корневой стек.
        await tester.tap(find.text('Глубокий текст').first);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
          find.byKey(const ValueKey('rect_field_x')),
          '88',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        final savedRoot = saved.last;
        final savedOuter = savedRoot.children!.firstWhere(
          (c) => c.id == 'outer',
        );
        final savedMid = savedOuter.children!.single;
        final savedLeaf = savedMid.children!.single;
        expect(savedLeaf.offsetLeft, 88);

        // Возвращаемся по хлебной крошке обратно к корню.
        await tester.tap(find.text('Главный стек'));
        await tester.pumpAndSettle();
        expect(find.text('Редактор стека (канвас)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'узкий телефон 360×760: контекстная док-панель, сдвиг 1px/10px и нижняя шторка слоёв без переполнений',
      (tester) async {
        await pumpCanvas(
          tester,
          stack: _rootStack(children: [_textChild('a')]),
          windowSize: const Size(360, 760),
        );
        expect(tester.takeException(), isNull);

        // Кнопка добавления вложенного стека в мобильной док-панели.
        await tester.tap(find.byTooltip('Добавить вложенный стек'));
        await tester.pumpAndSettle();
        expect(saved.last.children!.last.type, 'stack');

        // Новый стек выбран -> доступны контекстные действия и D-pad сдвига.
        final startX = saved.last.children!.last.offsetLeft;
        await tester.tap(find.text('Сдвиг'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Сдвинуть вправо'));
        await tester.pumpAndSettle();
        expect(saved.last.children!.last.offsetLeft, closeTo(startX + 1, 0.5));

        await tester.tap(find.text('1 px'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Сдвинуть вправо'));
        await tester.pumpAndSettle();
        expect(
          saved.last.children!.last.offsetLeft,
          closeTo(startX + 11, 0.5),
        );

        // Открываем нижнюю шторку слоёв — холст остаётся сверху во всю ширину.
        await tester.tap(
          find.byTooltip(
            'Панель слоёв: z-порядок (долгое нажатие на строку), '
            'видимость, замок, выбор',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Слой'), findsWidgets);
        expect(find.text('Стек'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'цветные стрелки гизмо X (красная), Y (зелёная), XY (синяя) и компактный инспектор свойств',
      (tester) async {
        await pumpCanvas(
          tester,
          stack: _rootStack(
            children: [
              _textChild('a', left: 120, top: 80, width: 160, height: 90),
            ],
          ),
        );

        final canvasRect = tester.getRect(
          find.byKey(const ValueKey('stack_children_layer')),
        );
        final scale = canvasRect.width / 720.0;
        await tester.tapAt(
          canvasRect.topLeft + const Offset(200, 125) * scale,
        );
        await tester.pump(const Duration(milliseconds: 400));

        final gx = find.byKey(const ValueKey('gizmo_x'));
        final gy = find.byKey(const ValueKey('gizmo_y'));
        final gxy = find.byKey(const ValueKey('gizmo_xy'));
        expect(gx, findsOneWidget);
        expect(gy, findsOneWidget);
        expect(gxy, findsNothing, reason: 'в 2D оставлены только красная X и зелёная Y');

        // Красная стрелка X: диагональный жест даёт сдвиг только по X (Y не меняется).
        await tester.drag(gx, const Offset(40, 35));
        await tester.pumpAndSettle();
        final afterX = saved.last.children!.single;
        expect(afterX.offsetLeft, greaterThan(120));
        expect(afterX.offsetTop, closeTo(80, 0.5));

        // Зелёная стрелка Y: диагональный жест даёт сдвиг только по Y (X не меняется).
        final lockedX = afterX.offsetLeft;
        await tester.drag(gy, const Offset(35, 40));
        await tester.pumpAndSettle();
        final afterY = saved.last.children!.single;
        expect(afterY.offsetLeft, closeTo(lockedX, 0.5));
        expect(afterY.offsetTop, greaterThan(80));

        // Открываем обновлённый шит свойств и проверяем аккордеоны Blender.
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Геометрия'), findsOneWidget);
        expect(find.text('Внешний вид'), findsOneWidget);
        expect(find.text('Поведение при ресайзе холста'), findsOneWidget);
      },
    );

    testWidgets(
      'ПК вкладка Холст в 296px доке не переполняется при Позиции на экране',
      (tester) async {
        await pumpCanvas(
          tester,
          windowSize: const Size(1280, 800),
          stack: _rootStack(children: [_textChild('a')]).copyWith(
            stackPin: 'custom',
          ),
        );

        // Переключаемся на вкладку «Холст» в правом доке (ширина 296px).
        await tester.tap(find.text('Холст'));
        await tester.pumpAndSettle();

        expect(find.text('Размер и рамка'), findsOneWidget);
        expect(find.text('Фон стека'), findsOneWidget);
        expect(find.text('Позиция на экране'), findsOneWidget);
        expect(find.text('Вид и привязки холста'), findsOneWidget);

        // Раскрываем «Позиция на экране» — именно здесь раньше вылезал RenderFlex overflow.
        await tester.tap(find.text('Позиция на экране'));
        await tester.pumpAndSettle();
        expect(find.text('Растянуть по ширине'), findsOneWidget);
        expect(find.text('Растянуть по высоте'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'папки слоёв: создание, перемещение выделения, сворачивание, глаз и расформирование',
      (tester) async {
        final stack = _rootStack(
          children: [_textChild('a', text: 'Первый'), _textChild('b', left: 300, text: 'Второй')],
        );
        await pumpCanvas(
          tester,
          windowSize: const Size(1280, 800),
          stack: stack,
        );
        await tester.pumpAndSettle();

        // Выделяем слой 'a' и создаём папку через панель слоёв.
        await tester.tap(find.text('Первый').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('layers_add_folder')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Фон',
        );
        await tester.tap(find.text('Создать'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('layer_folder_Фон')), findsOneWidget);
        expect(
          saved.last.children!.firstWhere((c) => c.id == 'a').folderName,
          'Фон',
        );

        // Сворачиваем папку — строка 'Первый' в списке слоёв прячется (на холсте слой остаётся).
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('layer_folder_Фон')),
            matching: find.text('Фон'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.text('Первый'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.text('Второй'),
          ),
          findsOneWidget,
        );

        // Раскрываем обратно и скрываем всю папку глазиком.
        await tester.tap(find.text('Фон'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.text('Первый'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('layer_folder_Фон')),
            matching: find.byTooltip('Скрыть папку'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          saved.last.children!.firstWhere((c) => c.id == 'a').isHidden,
          isTrue,
        );

        // Через меню папки расформируем папку — слой возвращается в корень.
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('layer_folder_Фон')),
            matching: find.byTooltip('Действия с папкой'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Расформировать папку'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('layer_folder_Фон')), findsNothing);
        expect(
          saved.last.children!.firstWhere((c) => c.id == 'a').folderName,
          isNull,
        );
      },
    );
  });
}
