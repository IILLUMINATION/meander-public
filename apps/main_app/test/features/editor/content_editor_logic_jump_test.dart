import 'package:canvas_app/features/editor/screens/node_content/content_editor_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('кнопка-переход создаётся сразу как обычная кнопка с целью', () {
    final item = ContentEditorLogic.createJumpButtonItem(
      targetId: 'node-2',
      title: 'Финал',
    );

    expect(item.type, 'button');
    expect(item.text, 'Финал');
    expect(item.targetNodeId, 'node-2');
    expect(item.scriptTriggers, isNull);
  });

  test('пустое название ноды даёт безопасный текст кнопки', () {
    final item = ContentEditorLogic.createJumpButtonItem(
      targetId: 'node-2',
      title: '   ',
    );

    expect(item.text, 'Далее');
    expect(item.targetNodeId, 'node-2');
  });
}
