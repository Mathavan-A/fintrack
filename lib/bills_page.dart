import 'package:flutter/material.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

class BillsPage extends StatefulWidget {
  const BillsPage({super.key});
  @override
  State<BillsPage> createState() => _BillsPageState();
}

class _BillsPageState extends State<BillsPage>
    with SingleTickerProviderStateMixin, Reloader<BillsPage> {
  late final TabController tabs = TabController(length: 2, vsync: this);
  List<Bill> bills = [];
  List<Sub> subs = [];
  bool showHidden = false;

  @override
  void initState() {
    super.initState();
    tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Future<void> load() async {
    final b = await Db.bills();
    final s = await Db.subs();
    if (!mounted) return;
    setState(() {
      bills = b;
      subs = s;
    });
  }

  // ---------------------------------------------------------------- dialogs

  Future<void> _addBill() async {
    final name = TextEditingController();
    final amt = TextEditingController();
    DateTime due = DateTime.now().add(const Duration(days: 7));
    bool remind = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Text('Add bill'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Bill name')),
                TextField(
                    controller: amt,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        prefixText: '₹ ', labelText: 'Amount')),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  label: Text('Due ${dateStr(due.millisecondsSinceEpoch)}'),
                  onPressed: () async {
                    final p = await showDatePicker(
                        context: d,
                        initialDate: due,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100));
                    if (p != null) setD(() => due = p);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remind me'),
                  value: remind,
                  onChanged: (v) => setD(() => remind = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Add')),
          ],
        ),
      ),
    );
    final a = double.tryParse(amt.text.replaceAll(',', '').trim()) ?? 0;
    final n = name.text.trim();
    if (ok != true || n.isEmpty) return;
    await Db.addBill(Bill(
        name: n,
        amount: a,
        remind: remind,
        rcvd: DateTime.now().millisecondsSinceEpoch,
        due: DateTime(due.year, due.month, due.day, 9).millisecondsSinceEpoch));
  }

  static const List<(String, IconData)> _quick = [
    ('Wi-Fi', Icons.wifi),
    ('Mobile recharge', Icons.phone_android),
    ('Electricity', Icons.bolt),
    ('Netflix', Icons.movie),
    ('Rent', Icons.home),
    ('EMI', Icons.account_balance),
    ('Insurance', Icons.shield),
  ];

  Future<void> _subDialog([Sub? edit]) async {
    final name = TextEditingController(text: edit?.name ?? '');
    final amt = TextEditingController(
        text: (edit == null || edit.amount <= 0)
            ? ''
            : edit.amount.toStringAsFixed(0));
    final day =
        TextEditingController(text: '${edit?.day ?? DateTime.now().day}');
    bool remind = edit?.remind ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text(edit == null ? 'Add recurring payment' : 'Edit'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (edit == null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 0,
                    children: [
                      for (final q in _quick)
                        ActionChip(
                          avatar: Icon(q.$2, size: 16),
                          label: Text(q.$1, style: const TextStyle(fontSize: 12)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setD(() => name.text = q.$1),
                        ),
                    ],
                  ),
                TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name')),
                TextField(
                    controller: amt,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        prefixText: '₹ ',
                        labelText: 'Monthly amount (optional)')),
                TextField(
                    controller: day,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Date every month (1-28)')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remind me'),
                  subtitle: const Text('Alert before and on the date'),
                  value: remind,
                  onChanged: (v) => setD(() => remind = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: Text(edit == null ? 'Add' : 'Save')),
          ],
        ),
      ),
    );
    final a = double.tryParse(amt.text.replaceAll(',', '').trim()) ?? 0;
    final dd = (int.tryParse(day.text.trim()) ?? 1).clamp(1, 28).toInt();
    final n = name.text.trim();
    if (ok != true || n.isEmpty) return;
    if (edit == null) {
      await Db.addSub(Sub(name: n, amount: a, day: dd, remind: remind));
    } else {
      edit
        ..name = n
        ..amount = a
        ..day = dd
        ..remind = remind;
      await Db.updateSub(edit);
    }
  }

  /// Looks at the last 4 months of expenses for merchants charged in 2+ months
  /// with a similar amount.
  Future<void> _detect() async {
    final now = DateTime.now();
    final since = DateTime(now.year, now.month - 3, 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(since, now.millisecondsSinceEpoch + 1);
    final groups = <String, List<Txn>>{};
    for (final x in t.where((x) => x.expense && x.counts)) {
      groups.putIfAbsent(x.merchant.toLowerCase(), () => []).add(x);
    }
    final known = subs.map((s) => s.name.toLowerCase()).toSet();
    final found = <Sub>[];
    groups.forEach((k, list) {
      if (known.contains(k)) return;
      final months = <int>{};
      double lo = double.infinity, hi = 0;
      for (final x in list) {
        final d = DateTime.fromMillisecondsSinceEpoch(x.ts);
        months.add(d.year * 12 + d.month);
        if (x.amount < lo) lo = x.amount;
        if (x.amount > hi) hi = x.amount;
      }
      if (months.length >= 2 && lo > 0 && hi / lo <= 1.1) {
        final latest = list.first;
        found.add(Sub(
            name: latest.merchant,
            amount: latest.amount,
            day: DateTime.fromMillisecondsSinceEpoch(latest.ts)
                .day
                .clamp(1, 28)
                .toInt()));
      }
    });
    if (!mounted) return;
    if (found.isEmpty) {
      snack(context, 'No recurring payments found yet');
      return;
    }
    final chosen = <Sub>{...found};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Text('Recurring payments found'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final s in found)
                  CheckboxListTile(
                    value: chosen.contains(s),
                    title: Text(s.name),
                    subtitle: Text('${money(s.amount)} • around day ${s.day}'),
                    onChanged: (v) => setD(() {
                      if (v == true) {
                        chosen.add(s);
                      } else {
                        chosen.remove(s);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Add selected')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final s in chosen) {
      await Db.addSub(s);
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final onBills = tabs.index == 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bills & Subscriptions'),
        bottom: TabBar(
          controller: tabs,
          tabs: const [Tab(text: 'Bills'), Tab(text: 'Recurring')],
        ),
        actions: [
          if (!onBills)
            IconButton(
                tooltip: 'Find recurring payments',
                icon: const Icon(Icons.auto_awesome),
                onPressed: _detect),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: onBills ? _addBill : () => _subDialog(),
        icon: const Icon(Icons.add),
        label: Text(onBills ? 'Add bill' : 'Add recurring'),
      ),
      body: TabBarView(
        controller: tabs,
        children: [_billsTab(context), _subsTab(context)],
      ),
    );
  }

  Widget _billsTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hiddenCount = bills.where((b) => b.hidden).length;
    final visible = bills.where((b) => showHidden || !b.hidden).toList();
    if (visible.isEmpty && hiddenCount == 0) {
      return const SingleChildScrollView(
          child: EmptyState(
              icon: Icons.receipt_long,
              text:
                  'No bills yet.\nBill reminders in your SMS are added automatically, or tap Add bill.'));
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = visible.where((b) => !b.paid).toList();
    final history = visible.where((b) => b.paid).toList();
    final unpaid = pending.fold<double>(0, (s, b) => s + b.amount);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text('Unpaid: ${money(unpaid)}',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (hiddenCount > 0)
                TextButton.icon(
                  onPressed: () => setState(() => showHidden = !showHidden),
                  icon: Icon(
                      showHidden ? Icons.visibility_off : Icons.visibility,
                      size: 18),
                  label: Text(showHidden
                      ? 'Hide hidden'
                      : 'Show $hiddenCount hidden'),
                ),
            ],
          ),
        ),
        if (pending.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('No pending bills!',
                style: TextStyle(color: Color(0xFF2E7D32), fontWeight: FontWeight.w600)),
          ),
        for (final b in pending) _billTile(b, cs, now),
        if (history.isNotEmpty) ...[
          const SectionTitle('History'),
          for (final b in history) _billTile(b, cs, now),
        ],
      ],
    );
  }

  Widget _billTile(Bill b, ColorScheme cs, int now) {
    return Dismissible(
            key: ValueKey('bill${b.id}'),
            direction: DismissDirection.endToStart,
            background: Container(
              color: cs.errorContainer,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: Icon(Icons.delete, color: cs.error),
            ),
            confirmDismiss: (_) => confirm(context, 'Delete bill?', b.name),
            onDismissed: (_) => Db.deleteBill(b.id!),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: b.paid
                    ? cs.surfaceContainerHighest
                    : (b.due < now ? cs.errorContainer : cs.secondaryContainer),
                child: Icon(b.paid ? Icons.check : Icons.receipt_long,
                    color: b.paid
                        ? cs.outline
                        : (b.due < now ? cs.error : cs.secondary)),
              ),
              title: Text(b.name,
                  style: TextStyle(
                      color: b.hidden ? cs.outline : null,
                      decoration: b.paid ? TextDecoration.lineThrough : null)),
              subtitle: Text(
                (b.paid
                        ? (b.paidTs > 0
                            ? 'Paid ${shortDate(b.paidTs)}'
                            : 'Paid')
                        : (b.due < now
                            ? 'Overdue since ${shortDate(b.due)}'
                            : 'Due ${shortDate(b.due)}')) +
                    (b.rcvd > 0 ? ' • Rcvd ${shortDate(b.rcvd)}' : '') +
                    (b.remind && !b.paid ? ' • 🔔' : '') +
                    (b.hidden ? ' • hidden' : ''),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(b.amount > 0 ? money(b.amount) : '—',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'paid') Db.setBillPaid(b.id!, !b.paid);
                      if (v == 'remind') Db.setBillRemind(b.id!, !b.remind);
                      if (v == 'hide') Db.setBillHidden(b.id!, !b.hidden);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'paid',
                          child: Text(b.paid ? 'Mark unpaid' : 'Mark paid')),
                      PopupMenuItem(
                          value: 'remind',
                          child: Text(b.remind ? 'Turn reminder off' : 'Remind me')),
                      PopupMenuItem(
                          value: 'hide',
                          child: Text(b.hidden ? 'Unhide' : 'Hide this bill')),
                    ],
                  ),
                ],
              ),
            ),
          );
  }

  Widget _subsTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (subs.isEmpty) {
      return SingleChildScrollView(
        child: Column(
          children: [
            const EmptyState(
                icon: Icons.autorenew,
                text:
                    'Add things you pay every month, like Wi-Fi, mobile recharge or Netflix, and FinTrack will remind you before the date.'),
            FilledButton.icon(
                onPressed: () => _subDialog(),
                icon: const Icon(Icons.add_alert),
                label: const Text('Add recurring payment')),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
                onPressed: _detect,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Find from my history')),
          ],
        ),
      );
    }
    final monthly =
        subs.where((s) => s.active).fold<double>(0, (a, s) => a + s.amount);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
              '${money(monthly)} per month • ${money(monthly * 12)} per year',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
        for (final s in subs)
          Dismissible(
            key: ValueKey('sub${s.id}'),
            direction: DismissDirection.endToStart,
            background: Container(
              color: cs.errorContainer,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: Icon(Icons.delete, color: cs.error),
            ),
            confirmDismiss: (_) =>
                confirm(context, 'Delete recurring payment?', s.name),
            onDismissed: (_) => Db.deleteSub(s.id!),
            child: ListTile(
              onTap: () => _subDialog(s),
              leading: CircleAvatar(
                  backgroundColor: cs.tertiaryContainer,
                  child: Icon(Icons.autorenew, color: cs.tertiary)),
              title: Text(s.name),
              subtitle: Text(
                  '${s.amount > 0 ? money(s.amount) : 'Amount varies'} • next ${dateStr(nextMonthly(s.day).millisecondsSinceEpoch)}${s.remind ? ' • 🔔' : ''}'),
              trailing: Switch(
                  value: s.active,
                  onChanged: (v) => Db.setSubActive(s.id!, v)),
            ),
          ),
      ],
    );
  }
}
