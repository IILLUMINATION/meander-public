import 'package:flutter_test/flutter_test.dart';
import 'package:mnd_core/models/quest_descriptor.dart';

void main() {
  test('ориентация квеста читается из config и переживает toJson', () {
    final quest = Quest.fromJson({
      'id': 'q1',
      'title': 'Quest',
      'screenOrientation': 'portrait',
    });
    expect(quest.screenOrientation, kQuestOrientationPortrait);
    expect(quest.toJson()['screenOrientation'], kQuestOrientationPortrait);

    final roundTrip = Quest.fromJson(quest.toJson());
    expect(roundTrip.screenOrientation, kQuestOrientationPortrait);
  });

  test('старый config без поля считается both', () {
    final quest = Quest.fromJson({'id': 'q1', 'title': 'Quest'});
    expect(quest.screenOrientation, kQuestOrientationBoth);
  });

  test('неизвестная ориентация не ломает загрузку', () {
    final quest = Quest.fromJson({
      'id': 'q1',
      'title': 'Quest',
      'screenOrientation': 'diagonal',
    });
    expect(quest.screenOrientation, kQuestOrientationBoth);
  });
}
