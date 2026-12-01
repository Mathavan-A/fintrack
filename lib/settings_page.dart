import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'accounts_page.dart';
import 'categories_page.dart';
import 'db.dart';
import 'message_log_page.dart';
import 'native.dart';
import 'onboarding_page.dart';
import 'reminders.dart';
import 'transfers.dart';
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
  bool postGranted = false;
  bool smsOn = true;
  bool notifOn = true;
  bool showBills = true;
  bool remindOn = true;
  bool weeklyOn = true;
  bool cashPrompt = true;
  int leadDays = 1;
  int remindHour = 9;
  int importDays = 30;
  bool busy = false;
  final TextEditingController names = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    names.dispose();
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
    final sb = (await Db.getKv('showBills')) != '0';
    final ro = (await Db.getKv('remindOn')) != '0';
    final wk = (await Db.getKv('weeklyOn')) != '0';
    final cp = (await Db.getKv('cashPrompt')) != '0';
    final ld = int.tryParse(await Db.getKv('leadDays') ?? '') ?? 1;
    final rh = int.tryParse(await Db.getKv('remindHour') ?? '') ?? 9;
    final nm = await Db.getKv('selfNames') ?? '';
    if (!mounted) return;
    setState(() {
      smsGranted = s['sms'] == true;
      notifGranted = s['notif'] == true;
      postGranted = s['post'] == true;
      smsOn = so;
      notifOn = no;
      showBills = sb;
      remindOn = ro;
      weeklyOn = wk;
      cashPrompt = cp;
      leadDays = ld;
      remindHour = rh;
      if (names.text.isEmpty) names.text = nm;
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

  Future<void> _rebuildSms() async {
    final ok = await confirm(
        context,
        'Re-read SMS?',
        'Transactions captured from SMS are deleted and read again with the improved name detection. Entries you added by hand are kept. Changes you made to SMS entries may be lost.');
    if (!ok) return;
    if (!smsGranted && !await Native.requestSms()) {
      if (mounted) snack(context, 'Allow SMS access first.');
      return;
    }
    setState(() => busy = true);
    await Db.clearSms();
    final n = await Sync.run(importDays: importDays);
    await Transfers.applyNames();
    await Transfers.pair();
    if (!mounted) return;
    setState(() => busy = false);
    snack(context, 'Re-read $n item(s) from the last $importDays days');
  }

  Future<void> _saveNames() async {
    await Db.setKv('selfNames', names.text.trim());
    final n = await Transfers.applyNames();
    if (!mounted) return;
    snack(context,
        n > 0 ? 'Marked $n existing entries as your own transfers' : 'Saved');
  }

  Future<void> _setRemind(String key, String value) async {
    await Db.setKv(key, value);
    await Reminders.sync();
  }

  Future<void> _exportCsv() async {
    final all = await Db.allTxns();
    final b = StringBuffer(
        'Date,Type,Amount,Merchant,Category,Account,Source,Note\n');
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

  Future<void> _setTheme(ThemeMode m) async {
    themeNotifier.value = m;
    await Db.setKv('theme', m == ThemeMode.dark ? 'dark' : m == ThemeMode.system ? 'system' : 'light');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // ---------------- appearance
          const SectionTitle('Appearance'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Theme'),
                const SizedBox(height: 8),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeNotifier,
                  builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode),
                          label: Text('Light')),
                      ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode),
                          label: Text('Dark')),
                      ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.phone_android),
                          label: Text('System')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => _setTheme(s.first),
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('Show upcoming bills on Home'),
            value: showBills,
            onChanged: (v) async {
              await Db.setKv('showBills', v ? '1' : '0');
              setState(() => showBills = v);
              Db.bump();
            },
          ),

          const SectionTitle('Manage'),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Manage categories'),
            subtitle: const Text('Add your own, choose what counts in reports'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CategoriesPage())),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Accounts & balances'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AccountsPage())),
          ),
          SwitchListTile(
            title: const Text('Weekly summary'),
            subtitle: const Text('Sunday notification with your week\'s spending'),
            value: weeklyOn,
            onChanged: (v) async {
              await Db.setKv('weeklyOn', v ? '1' : '0');
              setState(() => weeklyOn = v);
              await Reminders.sync();
            },
          ),
          SwitchListTile(
            title: const Text('Ask about cash withdrawals'),
            subtitle: const Text('"How did you spend it?" after an ATM withdrawal'),
            value: cashPrompt,
            onChanged: (v) async {
              await Db.setKv('cashPrompt', v ? '1' : '0');
              setState(() => cashPrompt = v);
              await Reminders.sync();
            },
          ),

          // ---------------- reminders
          const SectionTitle('Reminders'),
          SwitchListTile(
            title: const Text('Remind me about bills & subscriptions'),
            subtitle: const Text('Wi-Fi, mobile recharge, rent, EMI and more'),
            value: remindOn,
            onChanged: (v) async {
              setState(() => remindOn = v);
              await _setRemind('remindOn', v ? '1' : '0');
            },
          ),
          if (remindOn) ...[
            ListTile(
              title: const Text('Remind me'),
              trailing: DropdownButton<int>(
                value: leadDays,
                items: const [
                  DropdownMenuItem(value: 0, child: Text('On the day only')),
                  DropdownMenuItem(value: 1, child: Text('1 day before + day')),
                  DropdownMenuItem(value: 2, child: Text('2 days before + day')),
                  DropdownMenuItem(value: 3, child: Text('3 days before + day')),
                ],
                onChanged: (v) async {
                  setState(() => leadDays = v ?? 1);
                  await _setRemind('leadDays', '${v ?? 1}');
                },
              ),
            ),
            ListTile(
              title: const Text('At what time'),
              trailing: DropdownButton<int>(
                value: remindHour,
                items: [
                  for (final h in [7, 8, 9, 10, 12, 15, 18, 20])
                    DropdownMenuItem(
                        value: h,
                        child: Text(
                            '${h > 12 ? h - 12 : h}:00 ${h >= 12 ? 'PM' : 'AM'}')),
                ],
                onChanged: (v) async {
                  setState(() => remindHour = v ?? 9);
                  await _setRemind('remindHour', '${v ?? 9}');
                },
              ),
            ),
            ListTile(
              leading: Icon(
                  postGranted ? Icons.check_circle : Icons.notifications_active,
                  color: postGranted ? const Color(0xFF2E7D32) : null),
              title: Text(postGranted
                  ? 'Notifications are allowed'
                  : 'Allow notifications'),
              subtitle: const Text('Needed to show the reminder alerts'),
              trailing: TextButton(
                onPressed: () async {
                  if (!postGranted) {
                    await Native.requestNotifPermission();
                    await _refresh();
                    await Reminders.sync();
                  }
                  await Native.testReminder();
                },
                child: const Text('Send test'),
              ),
            ),
          ],

          // ---------------- transfers
          const SectionTitle('Your own accounts'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'Money you move between your own bank accounts is detected automatically and not counted as spending.'),
                const SizedBox(height: 10),
                TextField(
                  controller: names,
                  decoration: const InputDecoration(
                    labelText: 'My names / UPI names (optional)',
                    hintText: 'e.g. madhavan, madhavan k',
                    helperText:
                        'Payments to these names are treated as self transfers. Separate with commas.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(
                      onPressed: _saveNames, child: const Text('Save')),
                ),
              ],
            ),
          ),

          // ---------------- sms / notifications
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
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Re-read all SMS'),
            subtitle: const Text('Fixes names and categories on old SMS entries'),
            onTap: busy ? null : _rebuildSms,
          ),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Message log'),
            subtitle: const Text('See what was captured and how it was read'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MessageLogPage())),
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
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Permission setup guide'),
            subtitle: const Text('Step-by-step help, including "restricted settings"'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => OnboardingPage(
                    onDone: () => Navigator.of(context).pop(), isGuide: true))),
          ),

          // ---------------- data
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
