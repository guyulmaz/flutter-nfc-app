import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'history.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.history});

  final CardHistory history;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<CardReading>? _readings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final readings = await widget.history.load();
    if (mounted) setState(() => _readings = readings);
  }

  Future<void> _share() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(toCsv(_readings!)),
              mimeType: 'text/csv',
            ),
          ],
          fileNameOverrides: ['card-readings.csv'],
        ),
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sharing failed: ${e.message ?? e.code}')),
      );
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete history?'),
        content: const Text('This deletes every saved reading on this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.history.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final readings = _readings;
    final hasReadings = readings != null && readings.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'Share as CSV',
            icon: const Icon(Icons.share),
            onPressed: hasReadings ? _share : null,
          ),
          IconButton(
            tooltip: 'Delete history',
            icon: const Icon(Icons.delete),
            onPressed: hasReadings ? _clear : null,
          ),
        ],
      ),
      body: switch (readings) {
        null => const Center(child: CircularProgressIndicator()),
        [] => const Center(child: Text('No cards read yet.')),
        _ => ListView.builder(
          itemCount: readings.length,
          itemBuilder: (context, index) => _tile(readings[index]),
        ),
      },
    );
  }

  Widget _tile(CardReading reading) {
    final time = reading.time.toString().split('.').first;
    return ExpansionTile(
      title: Text(reading.type),
      subtitle: Text('${reading.uid}\n$time'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [for (final line in reading.details) Text(line)],
    );
  }
}
