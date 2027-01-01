import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One card that was read.
class CardReading {
  const CardReading({required this.time, required this.lines});

  factory CardReading.fromJson(Map<String, dynamic> json) => CardReading(
    time: DateTime.parse(json['time'] as String),
    lines: (json['lines'] as List).cast<String>(),
  );

  final DateTime time;

  /// The "Label: value" lines shown on the screen.
  final List<String> lines;

  String get type => _value('Type') ?? 'unknown';
  String get uid => _value('UID') ?? 'unknown';

  /// Everything except the type and UID.
  List<String> get details => [
    for (final line in lines)
      if (!line.startsWith('Type: ') && !line.startsWith('UID: ')) line,
  ];

  String? _value(String label) {
    for (final line in lines) {
      if (line.startsWith('$label: ')) return line.substring(label.length + 2);
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'lines': lines,
  };
}

/// Keeps the latest readings on this phone, newest first.
class CardHistory {
  CardHistory([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const maxReadings = 500;
  static const _key = 'readings';

  final SharedPreferencesAsync _preferences;

  Future<List<CardReading>> load() async {
    final saved = await _preferences.getStringList(_key) ?? const [];
    return [
      for (final text in saved)
        CardReading.fromJson(jsonDecode(text) as Map<String, dynamic>),
    ];
  }

  Future<void> add(CardReading reading) async {
    final saved = await _preferences.getStringList(_key) ?? const [];
    await _preferences.setStringList(_key, [
      jsonEncode(reading.toJson()),
      ...saved.take(maxReadings - 1),
    ]);
  }

  Future<void> clear() => _preferences.remove(_key);
}

/// Readings as CSV, with a header line.
String toCsv(List<CardReading> readings) => [
  'time,type,uid,details',
  for (final reading in readings)
    [
      reading.time.toIso8601String(),
      reading.type,
      reading.uid,
      reading.details.join('; '),
    ].map(_csvField).join(','),
  '',
].join('\r\n');

String _csvField(String value) {
  // Card content is untrusted: a spreadsheet would run a field that starts
  // like a formula, so make it plain text.
  final text = value.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$value" : value;
  return '"${text.replaceAll('"', '""')}"';
}
