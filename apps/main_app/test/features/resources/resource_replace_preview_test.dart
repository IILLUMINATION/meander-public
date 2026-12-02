import 'dart:io';

import 'package:canvas_app/shared/widgets/local_file_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_player/utils/file_storage.dart';

void main() {
  late Directory appDir;
  const relativePath = 'res/images/pic.png';

  setUpAll(() async {
    appDir = await Directory.systemTemp.createTemp('mnd_res_replace');
    FileStorage.overrideAppDirectory(appDir);
  });

  tearDownAll(() async {
    FileStorage.overrideAppDirectory(null);
    if (appDir.existsSync()) await appDir.delete(recursive: true);
  });

  /// Декодирование файла идёт на настоящем event loop, поэтому кадры и
  /// реальные паузы чередуются: `pumpAndSettle` на заглушке картинки зависает.
  Future<void> waitForImage(WidgetTester tester) async {
    bool hasDecodedImage() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .any((image) => image.image != null);
    for (var i = 0; i < 120; i++) {
      if (hasDecodedImage()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    throw TestFailure('картинка не появилась за 120 шагов');
  }

  testWidgets('новый ключ превью перечитывает заменённый файл', (tester) async {
    final absolutePath = await FileStorage.getFilePath(relativePath);
    final file = File(absolutePath);
    await tester.runAsync(() async {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        await File(
          'test/features/resources/goldens/inline_image_picker_phone.png',
        ).readAsBytes(),
      );
    });

    var revision = 0;
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SizedBox(
                  width: 120,
                  height: 120,
                  child: LocalFileImage(
                    key: ValueKey(revision),
                    relativePath: relativePath,
                    cacheWidth: 96,
                    placeholder: const SizedBox.shrink(),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await waitForImage(tester);

    final before = tester
        .widgetList<RawImage>(find.byType(RawImage))
        .firstWhere((image) => image.image != null)
        .image;
    expect(before, isNotNull);

    await tester.runAsync(
      () => file.writeAsBytes(
        File(
          'test/features/resources/goldens/inline_image_picker_desktop.png',
        ).readAsBytesSync(),
      ),
    );
    imageCache.clear();
    imageCache.clearLiveImages();

    revision++;
    rebuild(() {});
    await tester.pump();
    await waitForImage(tester);

    final after = tester
        .widgetList<RawImage>(find.byType(RawImage))
        .firstWhere((image) => image.image != null)
        .image;
    expect(after, isNotNull);
    expect(
      identical(after, before),
      isFalse,
      reason: 'после замены файла превью обязано декодироваться заново',
    );
  });
}
