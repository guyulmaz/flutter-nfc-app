import 'package:flutter/services.dart';

import 'desfire.dart';

/// Turns the raw answer of `getCardInfo` into lines for the screen. ISO 14443-4
/// cards are also asked a few public questions through [transceive].
Future<List<String>> describeCard(
  Map<String, Object?> raw,
  Transceive transceive,
) async {
  final techs = (raw['techs'] as List?)?.cast<String>() ?? const <String>[];
  final uid = raw['uid'] as String? ?? '';
  final sak = raw['sak'] as int?;
  final lines = <String>[];

  if (techs.contains('IsoDep')) {
    lines.addAll(await _isoDepLines(transceive));
  } else if (techs.contains('NfcA')) {
    lines.addAll(_nfcALines(raw, sak));
  } else if (techs.contains('NfcF')) {
    lines.addAll(_felicaLines(raw));
  } else if (techs.contains('NfcV')) {
    lines.addAll(_nfcVLines(raw));
  } else {
    lines.add('Type: unknown');
  }

  lines.add('UID: $uid${_isRandomUid(uid, techs) ? ' (random)' : ''}');
  final maker = _maker(uid, techs);
  if (maker != null) lines.add('Chip maker: $maker');
  lines.addAll(_ndefLines(raw));

  void addRaw(String label, String key) {
    if (raw[key] case final String value) lines.add('$label: $value');
  }

  if (raw['atqa'] case final String atqa) {
    lines.add('ATQA: ${reverseBytes(atqa)}');
  }
  if (sak != null) lines.add('SAK: ${_hexByte(sak)}');
  addRaw('Historical bytes', 'historicalBytes');
  addRaw('Application data', 'applicationData');
  addRaw('Protocol info', 'protocolInfo');
  addRaw('Manufacturer data', 'manufacturer');
  lines.add('Technologies: ${techs.join(', ')}');
  return lines;
}

// --- ISO 14443-4: DESFire, payment cards and others

Future<List<String>> _isoDepLines(Transceive transceive) async {
  final desfire = Desfire(transceive);
  try {
    final String version;
    try {
      version = await desfire.version();
    } on CardStatusException {
      return await _paymentLines(transceive);
    }
    final lines = describeDesfireVersion(version);
    lines.add(
      await _orRefusal('Applications', () async {
        final ids = await desfire.applicationIds();
        return ids.isEmpty ? 'none' : '${ids.length} (${ids.join(', ')})';
      }),
    );
    lines.add(
      await _orRefusal(
        'Free memory',
        () async => '${await desfire.freeMemory()} bytes',
      ),
    );
    return lines;
  } on PlatformException catch (e) {
    return ['Type: ISO 14443-4 card', 'Details failed: ${e.message ?? e.code}'];
  } on FormatException catch (e) {
    return ['Type: ISO 14443-4 card', 'Details failed: ${e.message}'];
  }
}

Future<String> _orRefusal(String label, Future<String> Function() read) async {
  try {
    return '$label: ${await read()}';
  } on CardStatusException catch (e) {
    return '$label: ${e.message}';
  }
}

/// Decodes a GetVersion answer from DESFire and related NXP chips.
List<String> describeDesfireVersion(String hex) {
  final bytes = _bytes(hex);
  if (bytes.length < 7) return ['Type: NXP card, unknown version'];
  final major = bytes[3];
  final minor = bytes[4];
  final type = switch (bytes[1] & 0x0F) {
    0x01 => switch (major) {
      0x00 => 'MIFARE DESFire (first generation)',
      0x01 => 'MIFARE DESFire EV1',
      0x12 => 'MIFARE DESFire EV2',
      0x22 => 'MIFARE DESFire EV2 XL',
      0x33 => 'MIFARE DESFire EV3',
      _ => 'MIFARE DESFire',
    },
    0x02 => 'MIFARE Plus',
    0x04 => 'NTAG 4xx',
    0x08 => 'MIFARE DESFire Light',
    _ => 'NXP card, type ${_hexByte(bytes[1])}',
  };
  final lines = [
    'Type: $type',
    'Hardware version: ${_hexByte(major)}.${_hexByte(minor)}',
    'Capacity: ${_storage(bytes[5])}',
  ];
  if (bytes.length >= 28) {
    // Week and year are binary-coded decimal, so their hex reads as decimal.
    final week = int.tryParse(_hexByte(bytes[26]));
    final year = _hexByte(bytes[27]);
    if (week != null && week >= 1 && week <= 53 && int.tryParse(year) != null) {
      lines.add('Produced: week $week of 20$year');
    }
  }
  return lines;
}

String _storage(int code) {
  final size = 1 << (code >> 1);
  // An odd code means "between this size and the next power of two".
  return code.isEven ? '$size bytes' : 'between $size and ${size * 2} bytes';
}

// Selects the directory of contactless payment applications (2PAY.SYS.DDF01).
// It holds application names, not the card number.
const _selectPaymentDirectory = '00A404000E325041592E5359532E444446303100';

Future<List<String>> _paymentLines(Transceive transceive) async {
  final response = await transceive(_selectPaymentDirectory);
  if (!response.toUpperCase().endsWith('9000')) {
    return ['Type: ISO 14443-4 card'];
  }
  final names = paymentApplications(response.substring(0, response.length - 4));
  return [
    'Type: payment card',
    'Payment applications: ${names.isEmpty ? 'not listed' : names.join(', ')}',
  ];
}

/// Names of the applications in a payment directory answer.
List<String> paymentApplications(String hex) {
  final names = <String>{};

  void walk(List<int> data) {
    String? id;
    String? label;
    var i = 0;
    while (i < data.length) {
      final first = data[i++];
      var tag = first;
      if (first & 0x1F == 0x1F) {
        do {
          if (i >= data.length) return;
          tag = tag << 8 | data[i];
        } while (data[i++] & 0x80 != 0);
      }
      if (i >= data.length) return;
      var length = data[i++];
      if (length > 0x80) {
        final count = length & 0x7F;
        if (count > 2 || i + count > data.length) return;
        length = 0;
        for (var n = 0; n < count; n++) {
          length = length << 8 | data[i++];
        }
      }
      if (i + length > data.length) return;
      final value = data.sublist(i, i + length);
      i += length;
      if (tag == 0x4F) {
        id = value.map(_hexByte).join();
      } else if (tag == 0x50) {
        label = String.fromCharCodes(value.where((c) => c >= 32 && c < 127));
      } else if (first & 0x20 != 0) {
        walk(value);
      }
    }
    if (id != null) names.add(_paymentName(id) ?? label ?? id);
  }

  walk(_bytes(hex));
  return names.toList();
}

String? _paymentName(String id) {
  const names = {
    'A000000003': 'Visa',
    'A000000004': 'Mastercard',
    'A000000025': 'American Express',
    'A000000065': 'JCB',
    'A000000152': 'Discover',
    'A000000228': 'mada',
    'A000000333': 'UnionPay',
    'A000000672': 'Troy',
  };
  return id.length < 10 ? null : names[id.substring(0, 10)];
}

// --- NFC-A without ISO 14443-4: MIFARE Classic, Ultralight and NTAG

List<String> _nfcALines(Map<String, Object?> raw, int? sak) {
  if (raw['classicSize'] case final int size) {
    return [
      'Type: MIFARE Classic ${_classicName(size)}',
      'Capacity: $size bytes, ${raw['classicSectors']} sectors, '
          '${raw['classicBlocks']} blocks',
      'Content: needs the sector keys',
    ];
  }
  final classic = switch (sak) {
    0x08 || 0x88 => 1024,
    0x09 => 320,
    0x18 => 4096,
    _ => null,
  };
  if (classic != null) {
    return [
      'Type: probably MIFARE Classic ${_classicName(classic)}',
      'Capacity: $classic bytes',
      'Content: this phone cannot access MIFARE Classic',
    ];
  }
  if (raw['version'] case final String version) {
    final lines = describeType2Version(version);
    if (lines != null) return lines;
  }
  return switch (raw['ultralightC']) {
    true => ['Type: MIFARE Ultralight C', 'Capacity: 144 bytes for data'],
    false => ['Type: MIFARE Ultralight', 'Capacity: 48 bytes for data'],
    _ => ['Type: NFC-A card'],
  };
}

String _classicName(int size) => size == 320 ? 'Mini' : '${size ~/ 1024}K';

/// Decodes a GET_VERSION answer from Ultralight EV1 and NTAG chips.
List<String>? describeType2Version(String hex) {
  final bytes = _bytes(hex);
  if (bytes.length != 8 || bytes[1] != 0x04) return null;
  final [_, _, product, subtype, major, _, storage, _] = bytes;
  final (String, int)? known = switch ((product, major, storage)) {
    (0x03, 0x01, 0x0B) => ('MIFARE Ultralight EV1', 48),
    (0x03, 0x01, 0x0E) => ('MIFARE Ultralight EV1', 128),
    (0x03, 0x04, 0x0F) => ('MIFARE Ultralight AES', 144),
    (0x04, _, 0x13) when subtype == 0x05 => ('NTAG I2C 1K', 888),
    (0x04, _, 0x15) when subtype == 0x05 => ('NTAG I2C 2K', 1912),
    (0x04, 0x01, 0x0B) => ('NTAG210', 48),
    (0x04, 0x01, 0x0E) => ('NTAG212', 128),
    (0x04, 0x01, 0x0F) => ('NTAG213', 144),
    (0x04, 0x01, 0x11) => ('NTAG215', 504),
    (0x04, 0x01, 0x13) => ('NTAG216', 888),
    _ => null,
  };
  if (known case (final name, final size)) {
    return ['Type: $name', 'Capacity: $size bytes for data'];
  }
  final family = switch (product) {
    0x03 => 'MIFARE Ultralight family',
    0x04 => 'NTAG family',
    _ => 'NXP NFC-A chip',
  };
  return ['Type: $family', 'Capacity: ${_storage(storage)}'];
}

// --- FeliCa and NFC-V

List<String> _felicaLines(Map<String, Object?> raw) {
  final code = raw['systemCode'] as String?;
  final system = switch (code) {
    '0003' => ' (Japanese transit)',
    '8008' => ' (Octopus)',
    '88B4' => ' (FeliCa Lite)',
    '12FC' => ' (NDEF)',
    _ => '',
  };
  return ['Type: FeliCa', if (code != null) 'System code: $code$system'];
}

List<String> _nfcVLines(Map<String, Object?> raw) {
  final lines = ['Type: NFC-V (ISO 15693)'];
  final info = _bytes(raw['systemInfo'] as String? ?? '');
  // Response flags, info flags, UID (8 bytes), then the fields the flags name.
  if (info.length < 10 || info[0] & 0x01 != 0) return lines;
  final flags = info[1];
  var i = 10;
  if (flags & 0x01 != 0) i++; // DSFID
  if (flags & 0x02 != 0) i++; // AFI
  if (flags & 0x04 != 0 && i + 1 < info.length) {
    final blocks = info[i] + 1;
    final size = (info[i + 1] & 0x1F) + 1;
    lines.add('Capacity: ${blocks * size} bytes, $blocks blocks of $size');
  }
  return lines;
}

// --- Shared

List<String> _ndefLines(Map<String, Object?> raw) {
  final size = raw['ndefSize'];
  if (size == null) return const [];
  final records = (raw['ndefRecords'] as List?)?.cast<String>() ?? const [];
  final access = raw['ndefWritable'] == true ? 'writable' : 'read-only';
  return [
    'NDEF: up to $size bytes, $access',
    for (final record in records) 'NDEF content: $record',
    if (records.isEmpty) 'NDEF content: empty',
  ];
}

// ISO 14443-3 reserves four-byte UIDs that start with 08 for random ones.
bool _isRandomUid(String uid, List<String> techs) =>
    techs.contains('NfcA') && uid.length == 8 && uid.startsWith('08');

String? _maker(String uid, List<String> techs) {
  final bytes = _bytes(uid);
  final int code;
  if (techs.contains('NfcA') && bytes.length >= 7) {
    code = bytes[0];
  } else if (techs.contains('NfcV') && bytes.length == 8) {
    code = bytes[6]; // Android gives this UID least significant byte first.
  } else {
    return null;
  }
  return switch (code) {
    0x02 => 'STMicroelectronics',
    0x04 => 'NXP',
    0x05 => 'Infineon',
    0x07 => 'Texas Instruments',
    _ => null,
  };
}

List<int> _bytes(String hex) => [
  for (var i = 0; i + 1 < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

String _hexByte(int value) =>
    (value & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
