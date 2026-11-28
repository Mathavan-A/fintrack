import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'db.dart';
import 'native.dart';
import 'util.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with WidgetsBindingObserver {
  bool smsGranted = false;
  bool notifGranted = false;
  bool smsOn = true;
  bool notifOn = true;
  int importDays = 30;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await Native.status();
    final so = (await Db.getKv('smsOn')) != '0';
    final no = (await Db.getKv('notifOn')) != '0';
    if (!mounted) return;
    setState(() {
      smsGranted = s['sms'] == true;
      notifGranted = s['notif'] == true;
      smsOn = so;
      notifOn = no;
    });
  }

  Future<void> _importSms() async {
    var ok = smsGranted;
    if (!ok) ok = await Native.requestSms();
    if (!ok) {
      if (!mounted) return;
      snack(context,
          'SMS permission was not granted. See the note below about restricted settings.');
      await _refresh();
      return;
    }
    setState(() => busy = true);
    final n = await Sync.run(importDays: importDays);
    if (!mounted) return;
    setState(() => busy = false);
    snack(context, 'Imported $n item(s) from the last $importDays days');
    await _refresh();
  }

  Future<void> _exportCsv() async {
    final all = await Db.allTxns();
    final b = StringBuffer('Date,Type,Amount,Merchant,Category,Account,Source,Note\n');
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    for (final t in all) {
      final d = DateTime.fromMillisecondsSinceEpoch(t.ts).toIso8601String();
      b.writeln([
        d,
        t.expense ? 'Expense' : 'Income',
        t.amount.toStringAsFixed(2),
        esc(t.merchant),
        esc(t.category),
        esc(t.account),
        t.source,
        esc(t.note),
      ].join(','));
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (!mounted) return;
    snack(context,
        'Copied ${all.length} transactions as CSV. Paste into a notes app or email.');
  }

  Future<void> _wipe() async {
    final ok = await confirm(context, 'Delete all data?',
        'This removes every transaction, budget, bill and subscription from this phone.',
        ok: 'Delete everything');
    if (!ok) return;
    await Db.wipe();
    if (!mounted) return;
    snack(context, 'All data deleted');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SectionTitle('SMS tracking'),
          SwitchListTile(
            title: const Text('Read bank & UPI SMS'),
            subtitle: Text(smsGranted
                ? 'Permission granted. New SMS are captured automatically.'
                : 'Permission needed to read SMS.'),
            value: smsOn,
            onChanged: (v) async {
              await Db.setKv('smsOn', v ? '1' : '0');
              setState(() => smsOn = v);
            },
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Import old SMS'),
            subtitle: Row(
              children: [
                const Text('Last '),
                DropdownButton<int>(
                  value: importDays,
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 days')),
                    DropdownMenuItem(value: 60, child: Text('60 days')),
                    DropdownMenuItem(value: 90, child: Text('90 days')),
                    DropdownMenuItem(value: 180, child: Text('180 days')),
                    DropdownMenuItem(value: 365, child: Text('1 year')),
                  ],
                  onChanged: (v) => setState(() => importDays = v ?? 30),
                ),
              ],
            ),
            trailing: busy
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : FilledButton(
                    onPressed: _importSms,
                    child: Text(smsGranted ? 'Import' : 'Allow & import')),
          ),
          const SectionTitle('Notification tracking'),
          SwitchListTile(
            title: const Text('Read payment notifications'),
            subtitle: Text(notifGranted
                ? 'Access granted. GPay, PhonePe, Paytm, bank apps and others are scanned.'
                : 'Needs notification access (opens Android settings).'),
            value: notifOn,
            onChanged: (v) async {
              await Db.setKv('notifOn', v ? '1' : '0');
              setState(() => notifOn = v);
            },
          ),
          ListTile(
            leading: Icon(
                notifGranted ? Icons.check_circle : Icons.notifications_active,
                color: notifGranted ? const Color(0xFF2E7D32) : null),
            title: Text(notifGranted
                ? 'Notification access is on'
                : 'Grant notification access'),
            subtitle: const Text('Find FinTrack in the list and switch it on.'),
            onTap: Native.openNotifAccess,
          ),
          Card(
            margin: const EdgeInsets.all(16),
            color: cs.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('If Android blocks the permission',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: cs.onSecondaryContainer)),
                  const SizedBox(height: 6),
                  Text(
                      'Android 13+ blocks SMS and notification access for apps installed from an APK file. '
                      'Open App info → tap the ⋮ menu (top right) → "Allow restricted settings", then try again.',
                      style: TextStyle(color: cs.onSecondaryContainer)),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: Native.openAppSettings,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open App info'),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('Your data'),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Export transactions (CSV)'),
            subtitle: const Text('Copies to the clipboard'),
            onTap: _exportCsv,
          ),
          ListTile(
            leading: Icon(Icons.delete_forever, color: cs.error),
            title: Text('Delete all data', style: TextStyle(color: cs.error)),
            onTap: _wipe,
          ),
          const SectionTitle('About'),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Everything stays on this phone'),
            subtitle: Text(
                'FinTrack has no internet permission and no account. Messages are parsed on the device with simple rules, and only the extracted amount and merchant are stored.'),
          ),
        ],
      ),
    );
  }
}
