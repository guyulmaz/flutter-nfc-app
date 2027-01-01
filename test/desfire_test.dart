import 'package:flutter_nfc/desfire.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers a fixed list of commands, in order.
Desfire card(List<(String, String)> script) {
  final steps = [...script];
  addTearDown(() => expect(steps, isEmpty, reason: 'commands not sent'));
  return Desfire((apdu) async {
    final (expected, response) = steps.removeAt(0);
    expect(apdu, expected);
    return response;
  });
}

Matcher refusedWith(String status) => throwsA(
  isA<CardStatusException>().having((e) => e.status, 'status', status),
);

void main() {
  const select = ('905A00000300000000', '9100');

  test('reads a list that spans two frames', () async {
    final desfire = card([
      select,
      ('906A000000', '01000002000091AF'),
      ('90AF000000', '0300009100'),
    ]);
    expect(await desfire.applicationIds(), ['000001', '000002', '000003']);
  });

  test('an empty card has no applications', () async {
    final desfire = card([select, ('906A000000', '9100')]);
    expect(await desfire.applicationIds(), isEmpty);
  });

  test('reads free memory least significant byte first', () async {
    final desfire = card([select, ('906E000000', '0014009100')]);
    expect(await desfire.freeMemory(), 5120);
  });

  test('reports a card that needs a key', () async {
    final desfire = card([select, ('906A000000', '919D')]);
    await expectLater(desfire.applicationIds(), refusedWith('919D'));
  });

  test('reports a card that is not DESFire', () async {
    final desfire = card([('905A00000300000000', '6E00')]);
    await expectLater(desfire.freeMemory(), refusedWith('6E00'));
  });

  test('retries once when an unfinished command was cancelled', () async {
    final desfire = card([
      ('905A00000300000000', '91CA'),
      select,
      ('906E000000', '0000009100'),
    ]);
    expect(await desfire.freeMemory(), 0);
  });

  test('rejects an empty response', () async {
    final desfire = card([('905A00000300000000', '')]);
    await expectLater(desfire.freeMemory(), throwsFormatException);
  });

  test('stops when a card never finishes its answer', () async {
    final desfire = Desfire(
      (apdu) async => apdu.startsWith('905A') ? '9100' : '01000091AF',
    );
    await expectLater(desfire.applicationIds(), throwsFormatException);
  });
}
