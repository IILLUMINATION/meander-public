// Настройки пресета кнопки: размер inline-смайлов и фиксация высоты строки.
//
// `[img=...]` рисуется WidgetSpan'ом; без фиксации его квадрат (fontSize*1.2)
// задаёт высоту строки и кнопка с эмодзи становится выше соседней. Проверяем
// два пользовательских параметра из редактора пресетов:
//   * inlineImageScale масштабирует и картинку, и её placeholder;
//   * lockLineHeight включает StrutStyle с forceStrutHeight, поэтому даже
//     увеличенный placeholder не раздувает строку.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_core/mnd_core.dart';
import 'package:mnd_player/providers/game_state_provider.dart';
import 'package:mnd_player/widgets/content_display_factory.dart';

const _imagePath = 'res/images/emoji.png';

Future<Rect> renderButton(
  WidgetTester tester, {
  required ButtonStyleConfig config,
  String text = 'А[img=$_imagePath]Б',
}) async {
  final container = ProviderContainer()..listen(gameStateProvider, (_, __) {});
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassButton(
              onPressed: () {},
              text: text,
              styleConfig: config,
              questId: 'q1',
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  final label = find
      .descendant(of: find.byType(GlassButton), matching: find.byType(RichText))
      .first;
  return tester.getRect(label);
}

ButtonStyleConfig _style({
  double? inlineImageScale,
  bool lockLineHeight = false,
}) {
  return ButtonStyleConfig(
    moduleSize: 12,
    horizontalModules: 6,
    centerModules: 10,
    verticalModules: 2,
    textSize: 16,
    inlineImageScale: inlineImageScale,
    lockLineHeight: lockLineHeight,
  );
}

void main() {
  group('настройки смайлов в пресете кнопки', () {
    testWidgets('масштаб увеличивает картинку и её место в строке', (
      tester,
    ) async {
      final normal = await renderButton(
        tester,
        config: _style(inlineImageScale: 1),
      );
      final scaled = await renderButton(
        tester,
        config: _style(inlineImageScale: 2),
      );

      expect(
        scaled.width - normal.width,
        greaterThan(10),
        reason: 'placeholder не вырос вместе с inlineImageScale',
      );
      expect(scaled.height, greaterThan(normal.height));
    });

    testWidgets('фиксация высоты строки не даёт смайлу растянуть кнопку', (
      tester,
    ) async {
      final unlocked = await renderButton(
        tester,
        config: _style(inlineImageScale: 2),
      );
      final locked = await renderButton(
        tester,
        config: _style(inlineImageScale: 2, lockLineHeight: true),
      );

      expect(
        unlocked.height,
        greaterThan(30),
        reason:
            'без фиксации увеличенный placeholder должен растягивать строку',
      );
      expect(
        locked.height,
        closeTo(16 * 1.2, 1.0),
        reason: 'StrutStyle не зафиксировал высоту строки',
      );
    });

    testWidgets('с фиксацией текст и смайл дают одинаковую высоту', (
      tester,
    ) async {
      final plain = await renderButton(
        tester,
        config: _style(lockLineHeight: true),
        text: 'Идти',
      );
      final withEmoji = await renderButton(
        tester,
        config: _style(inlineImageScale: 2, lockLineHeight: true),
      );

      expect(
        withEmoji.height,
        closeTo(plain.height, 0.5),
        reason: 'зафиксированная строка всё ещё зависит от размера смайла',
      );
      expect(plain.height, closeTo(16 * 1.2, 1.0));
    });
  });
}
