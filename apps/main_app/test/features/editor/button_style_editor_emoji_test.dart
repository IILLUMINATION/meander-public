import 'package:canvas_app/features/editor/screens/button_style_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_core/models/content_item.dart';

void main() {
  testWidgets('в редакторе кнопки есть настройки смайлов и высоты строки', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    ButtonStyleConfig? changed;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ButtonStyleEditorScreen(
            questId: 'q1',
            onChanged: (config) => changed = config,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Размер смайлов-картинок'), findsOneWidget);
    expect(find.text('Фиксировать высоту строки'), findsOneWidget);
    expect(
      find.text('Unicode-смайлы и иконки не увеличивают высоту кнопки.'),
      findsOneWidget,
    );

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(changed?.lockLineHeight, isTrue);
  });
}
