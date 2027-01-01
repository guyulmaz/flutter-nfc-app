/// Sends one hex APDU to the card and returns its hex response.
typedef Transceive = Future<String> Function(String apdu);

/// The card answered, but refused or did not understand the command.
class CardStatusException implements Exception {
  const CardStatusException(this.status);

  /// The two status bytes in hex, such as `919D`.
  final String status;

  String get message => switch (status) {
    '919D' || '91AE' => 'the card needs a key for this ($status)',
    '911C' ||
    '6D00' ||
    '6E00' => 'not supported, maybe not a DESFire card ($status)',
    _ => 'card returned status $status',
  };

  @override
  String toString() => message;
}

/// Read-only MIFARE DESFire commands that work without a key on most cards.
class Desfire {
  const Desfire(this._transceive);

  final Transceive _transceive;

  static const _getVersion = '9060000000';
  static const _selectCard = '905A00000300000000';
  static const _getApplicationIds = '906A000000';
  static const _getFreeMemory = '906E000000';
  static const _nextFrame = '90AF000000';

  // More frames than any real card sends; stops a faulty one looping forever.
  static const _maxFrames = 64;

  /// Hardware, software and production data, 28 bytes of hex on most cards.
  Future<String> version() => _run(_getVersion);

  /// Application IDs as six hex digits, most significant byte first.
  Future<List<String>> applicationIds() async {
    await _run(_selectCard);
    final data = await _run(_getApplicationIds);
    if (data.length % 6 != 0) {
      throw FormatException('unexpected application list', data);
    }
    return [
      for (var i = 0; i < data.length; i += 6)
        reverseBytes(data.substring(i, i + 6)),
    ];
  }

  /// Free memory on the card, in bytes.
  Future<int> freeMemory() async {
    await _run(_selectCard);
    final data = await _run(_getFreeMemory);
    if (data.length != 6) {
      throw FormatException('unexpected free memory response', data);
    }
    return int.parse(reverseBytes(data), radix: 16);
  }

  /// Sends a command, collects every frame and returns the data without status.
  Future<String> _run(String apdu) async {
    var response = await _transceive(apdu);
    if (_status(response) == '91CA') {
      // An unfinished earlier command was cancelled, so ask again.
      response = await _transceive(apdu);
    }
    final data = StringBuffer();
    for (var frame = 0; frame < _maxFrames; frame++) {
      final status = _status(response);
      if (status != '9100' && status != '91AF') {
        throw CardStatusException(status);
      }
      data.write(response.substring(0, response.length - 4));
      if (status == '9100') return data.toString();
      response = await _transceive(_nextFrame);
    }
    throw const FormatException('the card sent too many frames');
  }

  static String _status(String response) {
    if (response.length < 4) {
      throw FormatException('response is too short', response);
    }
    return response.substring(response.length - 4).toUpperCase();
  }
}

/// Swaps the byte order of hex text; cards send numbers lowest byte first.
String reverseBytes(String hex) =>
    [for (var i = hex.length - 2; i >= 0; i -= 2) hex.substring(i, i + 2)]
        .join();
