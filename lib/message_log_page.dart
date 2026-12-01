import 'package:flutter/material.dart';

import 'native.dart';
import 'util.dart';

/// Shows the last messages FinTrack picked up and how it read them.
/// Handy to see what a payment app (Navi, GPay...) actually sends.
class MessageLogPage extends StatefulWidget {
  const MessageLogPage({super.key});
  @override
  State<MessageLogPage> createState() => _MessageLogPageState();
}

class _MessageLogPageState extends State<MessageLogPage> {
  List<Map<String, dynamic>>? items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Sync.messageLog();
    if (mounted) setState(() => items = l);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = items;
    return Scaffold(
      appBar: AppBar(title: const Text('Message log')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : l.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                      'Nothing captured yet. Make a payment or use "Re-read all SMS" in Settings.',
                      textAlign: TextAlign.center),
                ))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: l.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final m = l[i];
                    final ts = int.tryParse('${m['ts']}') ?? 0;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${m['src'] == 'notif' ? 'Notification' : 'SMS'} from ${m['from']} · ${dateTimeStr(ts)}',
                              style: TextStyle(
                                  color: cs.onSurfaceVariant, fontSize: 12)),
                          const SizedBox(height: 6),
                          SelectableText('${m['body']}',
                              style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 8),
                          Text('${m['result']}',
                              style: TextStyle(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13)),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
