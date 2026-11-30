import 'package:flutter/material.dart';

import 'db.dart';
import 'native.dart';
import 'util.dart';
import 'widgets.dart';

const List<Color> _bankColors = [
  Color(0xFF3949AB),
  Color(0xFFD84315),
  Color(0xFF00897B),
  Color(0xFF8E24AA),
  Color(0xFF1E88E5),
  Color(0xFFF9A825),
  Color(0xFF546E7A),
  Color(0xFFC2185B),
];

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> with Reloader<AccountsPage> {
  List<Account> accounts = [];
  double cash = 0;
  bool refreshing = false;

  @override
  Future<void> load() async {
    final a = await Db.accounts();
    final c = await Db.cashBalance();
    if (!mounted) return;
    setState(() {
      accounts = a;
      cash = c;
    });
  }

  Color _colorFor(String name) =>
      _bankColors[name.codeUnits.fold<int>(0, (a, b) => a + b) % _bankColors.length];

  Future<void> _refresh() async {
    setState(() => refreshing = true);
    final ok = (await Native.status())['sms'] == true;
    if (!ok) {
      if (!mounted) return;
      setState(() => refreshing = false);
      snack(context, 'Allow SMS access in Settings first.');
      return;
    }
    await Sync.run(importDays: 90);
    if (!mounted) return;
    setState(() => refreshing = false);
    snack(context, 'Balances updated from your SMS');
  }

  Future<void> _setCash() async {
    final ctl = TextEditingController(text: cash.toStringAsFixed(0));
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Cash in hand'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Enter how much cash you have right now. ATM withdrawals add to it and cash expenses you log reduce it.'),
            const SizedBox(height: 8),
            TextField(
              controller: ctl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(prefixText: '₹ ', labelText: 'Amount'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, ctl.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (r == null) return;
    final v = double.tryParse(r.replaceAll(',', '').trim());
    if (v == null) return;
    await Db.setKv('cashBase', '$v');
    await Db.setKv('cashTs', '${DateTime.now().millisecondsSinceEpoch}');
    Db.bump();
  }

  Future<void> _editAccount([Account? a]) async {
    final name = TextEditingController(text: a?.name ?? '');
    final last4 = TextEditingController(text: a?.last4 ?? '');
    final bal = TextEditingController(
        text: a?.balance == null ? '' : a!.balance!.toStringAsFixed(2));
    var kind = a?.kind ?? 'bank';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text(a == null ? 'Add account' : 'Edit account'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'bank', label: Text('Bank')),
                    ButtonSegment(value: 'card', label: Text('Card')),
                    ButtonSegment(value: 'wallet', label: Text('Wallet')),
                  ],
                  selected: {kind},
                  onSelectionChanged: (s) => setD(() => kind = s.first),
                ),
                TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name')),
                TextField(
                    controller: last4,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    decoration: const InputDecoration(
                        labelText: 'Last digits (optional)')),
                TextField(
                    controller: bal,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    decoration: InputDecoration(
                        prefixText: '₹ ',
                        labelText:
                            kind == 'card' ? 'Available limit' : 'Balance')),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    if (ok != true || n.isEmpty) return;
    final l4 = last4.text.trim();
    final b = double.tryParse(bal.text.replaceAll(',', '').trim());
    final now = DateTime.now().millisecondsSinceEpoch;
    if (a == null) {
      await Db.saveAccount(Account(
        key: l4.isEmpty ? 'manual|$n' : '$n xx$l4',
        name: n,
        kind: kind,
        last4: l4,
        balance: b,
        balanceTs: b == null ? 0 : now,
        isLimit: kind == 'card',
      ));
    } else {
      a
        ..name = n
        ..kind = kind
        ..last4 = l4
        ..balance = b
        ..balanceTs = b == null ? a.balanceTs : now
        ..isLimit = kind == 'card';
      await Db.saveAccount(a);
    }
  }

  void _openTxns(Account a) {
    Navigator.of(context).pop();
    pendingFilter.value = TxnFilter(account: a.key);
  }

  Widget _tile(Account a) {
    final cs = Theme.of(context).colorScheme;
    final color = _colorFor(a.name);
    final initials =
        a.name.trim().isEmpty ? '?' : a.name.trim().substring(0, a.name.trim().length < 2 ? 1 : 2).toUpperCase();
    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 5, 16, 5),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      onTap: () => _openTxns(a),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: color,
            child: Text(initials,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(a.last4.isEmpty ? 'Manual' : 'A/c xx${a.last4}',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                  a.balance == null ? '—' : money(a.balance!),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: (a.balance ?? 0) >= 0
                          ? const Color(0xFF2E7D32)
                          : cs.error)),
              const SizedBox(height: 2),
              Text(
                  a.balance == null
                      ? 'No balance yet'
                      : '${a.isLimit ? 'Avl limit • ' : ''}${asOn(a.balanceTs)}',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11)),
            ],
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') await _editAccount(a);
              if (v == 'hide') {
                a.hidden = true;
                await Db.saveAccount(a);
              }
              if (v == 'delete') {
                final ok = await confirm(
                    context, 'Remove account?', '${a.name} ${a.last4}');
                if (ok) await Db.deleteAccount(a.id!);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit balance')),
              PopupMenuItem(value: 'hide', child: Text('Hide')),
              PopupMenuItem(value: 'delete', child: Text('Remove')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visible = accounts.where((a) => !a.hidden).toList();
    final banks = visible.where((a) => a.kind == 'bank').toList();
    final others = visible.where((a) => a.kind != 'bank').toList();
    final bankTotal =
        banks.fold<double>(0, (s, a) => s + (a.balance ?? 0));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            tooltip: hideAmounts.value ? 'Show amounts' : 'Hide amounts',
            icon: Icon(hideAmounts.value
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined),
            onPressed: () async {
              hideAmounts.value = !hideAmounts.value;
              await Db.setKv('hideAmounts', hideAmounts.value ? '1' : '0');
              Db.bump();
            },
          ),
          refreshing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(
                  tooltip: 'Refresh balances from SMS',
                  icon: const Icon(Icons.refresh),
                  onPressed: _refresh),
          IconButton(
              tooltip: 'Add account',
              icon: const Icon(Icons.add),
              onPressed: () => _editAccount()),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              'Balances come from the "Avl Bal" in your bank SMS, so they are as fresh as your last message.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          AppCard(
            onTap: _setCash,
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 22,
                  backgroundColor: Color(0xFF43A047),
                  child: Icon(Icons.payments, color: Colors.white),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text('Cash in hand',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                Text(money(cash),
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2E7D32))),
                const SizedBox(width: 4),
                Icon(Icons.edit_outlined, size: 18, color: cs.outline),
              ],
            ),
          ),
          SectionTitle('Bank accounts',
              trailing: Text(money(bankTotal),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16))),
          if (banks.isEmpty)
            const EmptyState(
                icon: Icons.account_balance,
                text:
                    'No bank accounts yet. Import your SMS in Settings, or tap + to add one by hand.')
          else
            for (final a in banks) _tile(a),
          if (others.isNotEmpty) ...[
            const SectionTitle('Credit cards & wallets'),
            for (final a in others) _tile(a),
          ],
        ],
      ),
    );
  }
}
