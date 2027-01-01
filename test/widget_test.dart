import 'package:flutter/services.dart';
import 'package:flutter_nfc/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  const channel = MethodChannel('nfc');

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  void mockCard(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call)? handler,
  ) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      handler,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
  }

  Future<void> press(WidgetTester tester, String button) async {
    await tester.scrollUntilVisible(find.text(button), 100);
    await tester.ensureVisible(find.text(button));
    await tester.pumpAndSettle();
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the card UID', (tester) async {
    mockCard(tester, (call) async {
      expect(call.method, 'getCardUID');
      return '04112233445566';
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'get uid');
    expect(find.text('Get UID: 04112233445566'), findsOneWidget);
  });

  testWidgets('getVersionAll sends the three DESFire frames', (tester) async {
    Object? arguments;
    mockCard(tester, (call) async {
      arguments = call.arguments;
      return '91AF91AF9100';
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'getVersionAll');
    expect(arguments, {'commands': '9060000000#90AF000000#90AF000000'});
    expect(find.text('getVersion: 91AF91AF9100'), findsOneWidget);
  });

  testWidgets('shows the platform error when no card is present', (
    tester,
  ) async {
    mockCard(tester, (call) async {
      throw PlatformException(code: 'NOT_CONNECTED', message: 'not connected');
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'get uid');
    expect(find.text('Get UID failed: not connected'), findsOneWidget);
  });

  testWidgets('explains itself where NFC is not implemented', (tester) async {
    mockCard(tester, (call) async => throw MissingPluginException());
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'get uid');
    expect(
      find.text('Get UID failed: NFC is only implemented on Android'),
      findsOneWidget,
    );
  });

  testWidgets('shows applications and free memory', (tester) async {
    const answers = {
      '905A00000300000000': '9100',
      '906A000000': '0100F42081F49100',
      '906E000000': '0014009100',
    };
    mockCard(tester, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>;
      return answers[arguments['commands']];
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'get applications');
    expect(find.text('Applications: 2 (F40001, F48120)'), findsOneWidget);
    await press(tester, 'get free memory');
    expect(find.text('Free memory: 5120 bytes'), findsOneWidget);
  });

  testWidgets('says so when a card only supports the UID', (tester) async {
    mockCard(tester, (call) async {
      if (call.method == 'getCardUID') return '04A1B2C3';
      throw PlatformException(
        code: 'UNSUPPORTED_CARD',
        message: 'this card type only supports reading the UID',
      );
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'get uid');
    expect(find.text('Get UID: 04A1B2C3'), findsOneWidget);
    await press(tester, 'get applications');
    expect(
      find.text(
        'Applications failed: this card type only supports reading the UID',
      ),
      findsOneWidget,
    );
  });

  testWidgets('read card shows the type and saves it to the history', (
    tester,
  ) async {
    mockCard(tester, (call) async {
      expect(call.method, 'getCardInfo');
      return {
        'uid': '04112233445566',
        'techs': ['NfcA', 'MifareUltralight'],
        'sak': 0,
        'version': '0004040201000F03',
      };
    });
    await tester.pumpWidget(const NfcApp());
    await press(tester, 'read card');
    expect(find.textContaining('Type: NTAG213'), findsOneWidget);

    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('NTAG213'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No cards read yet.'), findsOneWidget);
  });
}
