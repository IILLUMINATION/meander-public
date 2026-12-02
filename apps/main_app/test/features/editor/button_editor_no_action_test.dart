import 'dart:io';

import 'package:canvas_app/features/editor/screens/node_content/button_editor_screen.dart';
import 'package:canvas_app/models/content_item_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_player/utils/file_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory appDir;

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_btn_no_action');
    FileStorage.overrideAppDirectory(appDir);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  testWidgets('новую кнопку можно сохранить без перехода и скрипта', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    ContentItem? saved;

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
                        builder: (_) => const ButtonEditorScreen(
                          questId: 'q-btn-no-action',
                          currentNodeId: 'node-1',
                          draftId: 'draft-1',
                          initialText: 'Просто кнопка',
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

    expect(find.text('Нет'), findsOneWidget);
    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.type, 'button');
    expect(saved!.text, 'Просто кнопка');
    expect(saved!.targetNodeId, isNull);
    expect(saved!.scriptTriggers, isNull);
  });
}
