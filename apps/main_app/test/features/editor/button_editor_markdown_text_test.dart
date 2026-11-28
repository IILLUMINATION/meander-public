import 'dart:io';

import 'package:canvas_app/features/editor/screens/node_content/button_editor_screen.dart';
import 'package:canvas_app/features/resources/screens/markdown_editor_screen.dart';
import 'package:canvas_app/models/content_item_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_player/utils/file_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory appDir;

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_btn_md_editor');
    FileStorage.overrideAppDirectory(appDir);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  testWidgets(
    'кнопка «Текст» открывает MarkdownEditorScreen и сохраняет текст и шрифт',
    (tester) async {
      final changes = <ContentItem>[];
      ContentItem? saved;
      final existing = ContentItem(
        id: 'btn-1',
        type: 'button',
        text: 'Старая',
        targetNodeId: 'node-2',
        fontFamily: 'res/fonts/serif.ttf',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      saved = await Navigator.push<ContentItem>(
                        ctx,
                        MaterialPageRoute(
                          builder: (_) => ButtonEditorScreen(
                            questId: 'q-btn-md',
                            currentNodeId: 'node-1',
                            existingItem: existing,
                            onChanged: changes.add,
                          ),
                        ),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Текст'));
      await tester.pumpAndSettle();

      expect(find.byType(MarkdownEditorScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byTooltip('Вставить эмодзи'), findsOneWidget);

      await tester.tap(find.byTooltip('Оформление текста'));
      await tester.pumpAndSettle();
      expect(find.text('Шрифт блока: serif.ttf'), findsOneWidget);
      expect(find.text('Размер'), findsNothing);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '**Новая кнопка**');
      await tester.pumpAndSettle();

      expect(changes, isNotEmpty);
      expect(changes.last.text, '**Новая кнопка**');
      expect(changes.last.fontFamily, 'res/fonts/serif.ttf');

      await tester.tap(find.byTooltip('Закрыть и сохранить'));
      await tester.pumpAndSettle();

      expect(find.byType(ButtonEditorScreen), findsOneWidget);
      expect(find.text('**Новая кнопка**'), findsOneWidget);

      await tester.tap(find.byTooltip('Сохранить'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.text, '**Новая кнопка**');
      expect(saved!.fontFamily, 'res/fonts/serif.ttf');
    },
  );
}
