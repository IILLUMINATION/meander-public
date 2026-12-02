import 'dart:io';

import 'package:canvas_app/features/editor/screens/node_content/content_editor_logic.dart';
import 'package:canvas_app/models/content_item_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_core/utils/quest_paths.dart';
import 'package:mnd_player/utils/file_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _questId = 'q-jump-flow';

void main() {
  late Directory appDir;

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_jump_button');
    FileStorage.overrideAppDirectory(appDir);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await FileStorage.writeJsonFile(QuestPaths.nodesLegacy(_questId), {
      'nodes': [
        {
          'id': 'node-1',
          'title': 'Старт',
          'chapterId': 'ch-1',
          'content': {'items': <dynamic>[]},
        },
        {
          'id': 'node-2',
          'title': 'Финал',
          'chapterId': 'ch-1',
          'content': {'items': <dynamic>[]},
        },
      ],
    });
    await FileStorage.writeJsonFile(QuestPaths.config(_questId), {
      'tags': [
        {'id': 'ch-1', 'name': 'Глава'},
      ],
      'connections': <dynamic>[],
    });
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  /// Провайдеры пикера читают настоящий диск, поэтому одних `pump` мало:
  /// чередуем реальный event loop и кадры.
  Future<void> pumpReal(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('«Кнопка-переход» сразу создаёт кнопку после выбора ноды', (
    tester,
  ) async {
    ContentItem? created;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  created = await ContentEditorLogic(
                    context: ctx,
                    questId: _questId,
                    currentNodeId: 'node-1',
                  ).createItemByType('button_jump');
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    for (var i = 0; i < 100 && find.text('Финал').evaluate().isEmpty; i++) {
      await pumpReal(tester);
    }
    expect(find.text('Финал'), findsOneWidget);

    await tester.tap(find.text('Финал'));
    for (var i = 0; i < 100 && created == null; i++) {
      await pumpReal(tester);
    }

    expect(created, isNotNull);
    expect(created!.type, 'button');
    expect(created!.text, 'Финал');
    expect(created!.targetNodeId, 'node-2');
    expect(created!.scriptTriggers, isNull);

    final config = await tester.runAsync(
      () => FileStorage.readJsonFile(QuestPaths.config(_questId)),
    );
    final connections = (config!['connections'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    expect(
      connections.any((c) => c['fromId'] == 'node-1' && c['toId'] == 'node-2'),
      isTrue,
      reason: 'кнопка-переход обязана добавить ребро в граф нод',
    );
  });
}
