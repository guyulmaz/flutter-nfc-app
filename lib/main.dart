import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'card_info.dart';
import 'desfire.dart';
import 'history.dart';
import 'history_page.dart';

void main() => runApp(const NfcApp());

class NfcApp extends StatelessWidget {
  const NfcApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Flutter NFC',
      debugShowCheckedModeBanner: false,
      home: CardPage(),
    );
  }
}

/// Talks to an ISO 14443-4 (IsoDep) card through the platform code in
/// MainActivity.java. The card stays connected between calls.
class CardPage extends StatefulWidget {
  const CardPage({super.key});

  @override
  State<CardPage> createState() => _CardPageState();
}

class _CardPageState extends State<CardPage> {
  static const _channel = MethodChannel('nfc');

  // MIFARE DESFire GetVersion, sent as three wrapped APDUs. The second and
  // third ask for the next frame and only work right after the previous one.
  static const _getVersionStart = '9060000000';
  static const _getVersionNext = '90AF000000';
  static const _getVersionAll =
      '$_getVersionStart#$_getVersionNext#$_getVersionNext';

  final _history = CardHistory();

  String _cardInfo = 'card info unknown.';
  String _cardUid = 'card uid unknown.';
  String _version1 = 'getVersion1 init';
  String _version2 = 'getVersion2 init';
  String _version3 = 'getVersion3 init';
  String _versionAll = 'getVersionAll init';
  String _applications = 'application list unknown.';
  String _freeMemory = 'free memory unknown.';

  // One card command at a time, so multi-frame answers do not get mixed up.
  bool _busy = false;

  static Future<String> _transceive(String apdu) async {
    final response = await _channel.invokeMethod<String>('getVersion', {
      'commands': apdu,
    });
    return response ?? '';
  }

  static const _desfire = Desfire(_transceive);

  Future<void> _run(
    String label,
    Future<String> Function() read,
    void Function(String text) store,
  ) async {
    setState(() => _busy = true);
    String text;
    try {
      text = '$label: ${await read()}';
    } on PlatformException catch (e) {
      text = '$label failed: ${e.message ?? e.code}';
    } on MissingPluginException {
      text = '$label failed: NFC is only implemented on Android';
    } on CardStatusException catch (e) {
      text = '$label failed: ${e.message}';
    } on FormatException catch (e) {
      text = '$label failed: ${e.message}';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      store(text);
    });
  }

  Future<void> _getCardInfo() => _run('Card info', () async {
    final raw = await _channel.invokeMapMethod<String, Object?>('getCardInfo');
    final lines = await describeCard(raw ?? const {}, _transceive);
    await _history.add(CardReading(time: DateTime.now(), lines: lines));
    return '\n${lines.join('\n')}';
  }, (text) => _cardInfo = text);

  Future<void> _getCardUid() => _run(
    'Get UID',
    () async =>
        await _channel.invokeMethod<String>('getCardUID') ?? 'no answer',
    (text) => _cardUid = text,
  );

  Future<void> _getVersion(String commands, void Function(String text) store) =>
      _run(
        'getVersion',
        () async =>
            await _channel.invokeMethod<String>('getVersion', {
              'commands': commands,
            }) ??
            'no answer',
        store,
      );

  Future<void> _getApplications() => _run('Applications', () async {
    final ids = await _desfire.applicationIds();
    return ids.isEmpty ? 'none' : '${ids.length} (${ids.join(', ')})';
  }, (text) => _applications = text);

  Future<void> _getFreeMemory() => _run(
    'Free memory',
    () async => '${await _desfire.freeMemory()} bytes',
    (text) => _freeMemory = text,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flutter NFC'),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => HistoryPage(history: _history),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Hold a card against the phone, then press a button.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            _CommandTile(
              enabled: !_busy,
              text: _cardInfo,
              button: 'read card',
              onPressed: _getCardInfo,
            ),
            _CommandTile(
              enabled: !_busy,
              text: _cardUid,
              button: 'get uid',
              onPressed: _getCardUid,
            ),
            _CommandTile(
              enabled: !_busy,
              text: _applications,
              button: 'get applications',
              onPressed: _getApplications,
            ),
            _CommandTile(
              enabled: !_busy,
              text: _freeMemory,
              button: 'get free memory',
              onPressed: _getFreeMemory,
            ),
            _CommandTile(
              enabled: !_busy,
              text: _version1,
              button: 'getVersionPart1',
              onPressed: () =>
                  _getVersion(_getVersionStart, (text) => _version1 = text),
            ),
            _CommandTile(
              enabled: !_busy,
              text: _version2,
              button: 'getVersionPart2',
              onPressed: () =>
                  _getVersion(_getVersionNext, (text) => _version2 = text),
            ),
            _CommandTile(
              enabled: !_busy,
              text: _version3,
              button: 'getVersionPart3',
              onPressed: () =>
                  _getVersion(_getVersionNext, (text) => _version3 = text),
            ),
            _CommandTile(
              enabled: !_busy,
              text: _versionAll,
              button: 'getVersionAll',
              onPressed: () =>
                  _getVersion(_getVersionAll, (text) => _versionAll = text),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommandTile extends StatelessWidget {
  const _CommandTile({
    required this.enabled,
    required this.text,
    required this.button,
    required this.onPressed,
  });

  final bool enabled;
  final String text;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: enabled ? onPressed : null,
            child: Text(button),
          ),
        ],
      ),
    );
  }
}
