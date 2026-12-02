import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_core/models/content_item.dart';

void main() {
  group('layoutScope', () {
    test('по умолчанию блок виден в обеих ориентациях', () {
      final item = ContentItem(id: 'a', type: 'text', text: 'hi');
      expect(item.layoutScope, kLayoutScopeAny);
      expect(item.toJson().containsKey('layoutScope'), isFalse);
      expect(layoutScopeVisibleIn(item.layoutScope, 'portrait'), isTrue);
      expect(layoutScopeVisibleIn(item.layoutScope, 'landscape'), isTrue);
    });

    test('портретный блок не виден в альбоме', () {
      final item = ContentItem(
        id: 'a',
        type: 'text',
        text: 'hi',
        layoutScope: kLayoutScopePortrait,
      );
      expect(layoutScopeVisibleIn(item.layoutScope, 'portrait'), isTrue);
      expect(layoutScopeVisibleIn(item.layoutScope, 'landscape'), isFalse);
      expect(item.toJson()['layoutScope'], kLayoutScopePortrait);
    });

    test('неизвестное значение из json становится any', () {
      final item = ContentItem.fromJson({
        'id': 'a',
        'type': 'text',
        'layoutScope': 'sideways',
      });
      expect(item.layoutScope, kLayoutScopeAny);
    });

    test('copyWith меняет только ориентацию', () {
      final item = ContentItem(id: 'a', type: 'text', text: 'hi');
      final scoped = item.copyWith(layoutScope: kLayoutScopeLandscape);
      expect(scoped.text, 'hi');
      expect(scoped.layoutScope, kLayoutScopeLandscape);
    });
  });
}
