import 'package:flutter_nfc/history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

CardReading reading(String uid, {List<String> more = const []}) => CardReading(
  time: DateTime(2027, 1, 1, 9, 30),
  lines: ['Type: NTAG213', 'UID: $uid', ...more],
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('keeps readings, newest first', () async {
    final history = CardHistory();
    await history.add(reading('01'));
    await history.add(reading('02', more: ['SAK: 00']));
    final saved = await CardHistory().load();
    expect([for (final r in saved) r.uid], ['02', '01']);
    expect(saved.first.time, DateTime(2027, 1, 1, 9, 30));
    expect(saved.first.details, ['SAK: 00']);
  });

  test('drops the oldest readings when full', () async {
    final history = CardHistory();
    for (var i = 0; i <= CardHistory.maxReadings; i++) {
      await history.add(reading('$i'));
    }
    final saved = await history.load();
    expect(saved, hasLength(CardHistory.maxReadings));
    expect(saved.last.uid, '1');
  });

  test('writes CSV and escapes quotes', () {
    expect(
      toCsv([
        reading('01', more: ['NDEF content: say "hi", ok']),
      ]),
      'time,type,uid,details\r\n'
      '"2027-01-01T09:30:00.000","NTAG213","01",'
      '"NDEF content: say ""hi"", ok"\r\n',
    );
  });

  test('a field cannot become a spreadsheet formula', () {
    expect(toCsv([reading('=1+1')]), contains('"\'=1+1"'));
  });
}
