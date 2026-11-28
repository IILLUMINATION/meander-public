import 'dart:convert';
import 'dart:io';

import 'package:canvas_app/features/editor/screens/node_content/content_item_card.dart';
import 'package:canvas_app/models/content_item_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_player/utils/file_storage.dart';
import 'package:mnd_player/utils/quest_image_source.dart';
import 'package:mnd_player/widgets/shared/quest_inline_image.dart';

const _questId = 'card-inline-image-quest';
const _imagePath = 'res/images/emoji.png';
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFklEQVR42mO4o2EDR3IVz+CIYWhJAAD+t1eBlf3/1wAAAABJRU5ErkJggg==';

void main() {
  late Directory appDir;

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_card_inline_image');
    FileStorage.overrideAppDirectory(appDir);
    QuestImageSource.invalidate();
    final file = File('${appDir.path}/quests/$_questId/$_imagePath');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(base64Decode(_png));
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    QuestImageSource.invalidate();
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  Future<void> pumpCard(WidgetTester tester, ContentItem item) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 480,
              child: ContentItemCard(
                item: item,
                index: 0,
                questId: _questId,
                onDelete: () {},
                onEdit: () {},
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump();
      final images = tester.allRenderObjects.whereType<RenderImage>();
      if (images.isNotEmpty && images.every((img) => img.image != null)) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();
  }

  testWidgets('превью кнопки и чата в ContentItemCard рисует кастомное эмодзи', (
    tester,
  ) async {
    await pumpCard(
      tester,
      ContentItem(
        id: 'btn-1',
        type: 'button',
        text: '[img=$_imagePath] СИЛА: **{ST}**',
      ),
    );

    expect(find.byType(QuestInlineImage), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    final texts = [
      for (final rich in tester.allWidgets.whereType<RichText>())
        rich.text.toPlainText(),
    ];
    expect(texts, anyElement(contains('СИЛА: {ST}')));
    expect(texts, everyElement(isNot(contains('[img='))));

    await pumpCard(
      tester,
      ContentItem(
        id: 'chat-1',
        type: 'chat',
        isIncoming: true,
        text: 'Привет [img=$_imagePath]',
      ),
    );

    expect(find.byType(QuestInlineImage), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
