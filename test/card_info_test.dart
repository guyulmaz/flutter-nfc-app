import 'package:flutter/services.dart';
import 'package:flutter_nfc/card_info.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> noCommands(String apdu) async => fail('unexpected $apdu');

Future<String> Function(String) answers(Map<String, String> script) =>
    (apdu) async => script[apdu] ?? '6D00';

void main() {
  const ppse = '00A404000E325041592E5359532E444446303100';

  test('DESFire EV2: generation, capacity, date, applications', () async {
    final lines = await describeCard(
      {
        'uid': '04112233445566',
        'techs': ['IsoDep', 'NfcA'],
        'atqa': '4403',
        'sak': 0x20,
      },
      answers({
        // Hardware, software, then UID, batch, week 23 and year 19.
        '9060000000':
            '04010112001A05'
            '04010102011A05'
            '04112233445566'
            'BA11223344'
            '2319'
            '9100',
        '905A00000300000000': '9100',
        '906A000000': '919D',
        '906E000000': '0014009100',
      }),
    );
    expect(
      lines,
      containsAllInOrder([
        'Type: MIFARE DESFire EV2',
        'Hardware version: 12.00',
        'Capacity: 8192 bytes',
        'Produced: week 23 of 2019',
        'Applications: the card needs a key for this (919D)',
        'Free memory: 5120 bytes',
        'UID: 04112233445566',
        'Chip maker: NXP',
        'ATQA: 0344',
        'SAK: 20',
      ]),
    );
  });

  test('DESFire generations', () {
    String type(String major) =>
        describeDesfireVersion('040101${major}001805').first;
    expect(type('00'), 'Type: MIFARE DESFire (first generation)');
    expect(type('01'), 'Type: MIFARE DESFire EV1');
    expect(type('33'), 'Type: MIFARE DESFire EV3');
    expect(type('7F'), 'Type: MIFARE DESFire');
  });

  test('payment card: only application names, no further commands', () async {
    final sent = <String>[];
    final lines = await describeCard(
      {
        'uid': '08AABBCC',
        'techs': ['IsoDep', 'NfcA'],
      },
      (apdu) async {
        sent.add(apdu);
        if (apdu != ppse) return '6E00';
        return '6F28' // FCI template
            '8402AABB'
            'A522'
            'BF0C1F'
            '610F4F07A00000022810105004' // mada, label "mada"
            '6D616461'
            '610C4F07A0000000041010870101'
            '9000';
      },
    );
    expect(lines.first, 'Type: payment card');
    expect(lines[1], 'Payment applications: mada, Mastercard');
    expect(lines, contains('UID: 08AABBCC (random)'));
    expect(sent, ['9060000000', ppse]);
  });

  test('broken payment data does not crash', () {
    expect(paymentApplications('6F'), isEmpty);
    expect(paymentApplications('6F82FF'), isEmpty);
    expect(paymentApplications('9F'), isEmpty);
  });

  test('other ISO 14443-4 card', () async {
    final lines = await describeCard({
      'uid': '11223344',
      'techs': ['IsoDep', 'NfcB'],
    }, answers({}));
    expect(lines.first, 'Type: ISO 14443-4 card');
  });

  test('a card removed half way still shows what is known', () async {
    final lines = await describeCard(
      {
        'uid': '04112233445566',
        'techs': ['IsoDep', 'NfcA'],
      },
      (_) async => throw PlatformException(code: 'CARD_ERROR', message: 'lost'),
    );
    expect(lines, contains('Details failed: lost'));
    expect(lines, contains('UID: 04112233445566'));
  });

  test('NTAG215 with a link', () async {
    final lines = await describeCard({
      'uid': '04112233445566',
      'techs': ['NfcA', 'MifareUltralight', 'Ndef'],
      'sak': 0,
      'ultralightC': false,
      'version': '0004040201001103',
      'ndefSize': 492,
      'ndefWritable': true,
      'ndefRecords': ['https://example.com'],
    }, noCommands);
    expect(
      lines,
      containsAllInOrder([
        'Type: NTAG215',
        'Capacity: 504 bytes for data',
        'NDEF: up to 492 bytes, writable',
        'NDEF content: https://example.com',
      ]),
    );
  });

  test('Ultralight without a version command', () async {
    final lines = await describeCard({
      'uid': '04112233445566',
      'techs': ['NfcA', 'MifareUltralight'],
      'sak': 0,
      'ultralightC': false,
    }, noCommands);
    expect(lines.first, 'Type: MIFARE Ultralight');
  });

  test('MIFARE Classic, with and without phone support', () async {
    final supported = await describeCard({
      'uid': '11223344',
      'techs': ['NfcA', 'MifareClassic'],
      'sak': 0x08,
      'classicSize': 1024,
      'classicSectors': 16,
      'classicBlocks': 64,
    }, noCommands);
    expect(supported.first, 'Type: MIFARE Classic 1K');
    expect(supported[1], 'Capacity: 1024 bytes, 16 sectors, 64 blocks');

    final unsupported = await describeCard({
      'uid': '11223344',
      'techs': ['NfcA'],
      'sak': 0x18,
    }, noCommands);
    expect(unsupported.first, 'Type: probably MIFARE Classic 4K');
  });

  test('NFC-V memory size and maker', () async {
    final lines = await describeCard({
      'uid': '66554433221104E0',
      'techs': ['NfcV'],
      // Flags 0F, UID, DSFID, AFI, 28 blocks of 4 bytes, chip reference.
      'systemInfo': '000F66554433221104E000001B0301',
    }, noCommands);
    expect(lines[1], 'Capacity: 112 bytes, 28 blocks of 4');
    expect(lines, contains('Chip maker: NXP'));
  });

  test('FeliCa', () async {
    final lines = await describeCard({
      'uid': '0101010101010101',
      'techs': ['NfcF'],
      'systemCode': '0003',
    }, noCommands);
    expect(
      lines,
      containsAllInOrder([
        'Type: FeliCa',
        'System code: 0003 (Japanese transit)',
      ]),
    );
  });
}
