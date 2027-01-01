// Draws the README screenshots from sample data, without a phone:
//   flutter test --update-goldens tool/screenshots_test.dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_nfc/history.dart';
import 'package:flutter_nfc/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<void> loadFont(String family, String file) async {
  final root = Platform.environment['FLUTTER_ROOT']!;
  final bytes = File('$root/bin/cache/artifacts/material_fonts/$file')
      .readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

void main() {
  testWidgets('screenshots', (tester) async {
    await loadFont('Roboto', 'Roboto-Regular.ttf');
    await loadFont('MaterialIcons', 'MaterialIcons-Regular.otf');
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final history = CardHistory();
    await history.add(
      CardReading(
        time: DateTime(2027, 1, 1, 9, 12),
        lines: ['Type: MIFARE Classic 1K', 'UID: 11223344'],
      ),
    );
    await history.add(
      CardReading(
        time: DateTime(2027, 1, 1, 9, 30),
        lines: ['Type: NTAG215', 'UID: 04AABBCCDDEEFF'],
      ),
    );

    const answers = {
      '9060000000':
          '04010133001A05'
          '04010103001A05'
          '04112233445566'
          'BA11223344'
          '2325'
          '9100',
      '905A00000300000000': '9100',
      '906A000000': '0100F42081F49100',
      '906E000000': '0014009100',
    };
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('nfc'),
      (call) async {
        if (call.method == 'getCardInfo') {
          return {
            'uid': '04112233445566',
            'techs': ['IsoDep', 'NfcA'],
            'atqa': '4403',
            'sak': 0x20,
          };
        }
        return answers[(call.arguments as Map)['commands']];
      },
    );

    await tester.pumpWidget(const NfcApp());
    await tester.tap(find.text('read card'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(NfcApp),
      matchesGoldenFile('../docs/read-card.png'),
    );

    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(NfcApp),
      matchesGoldenFile('../docs/history.png'),
    );
  });
}
