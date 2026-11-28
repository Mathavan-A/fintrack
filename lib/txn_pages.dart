import 'package:flutter/material.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

void openTxn(BuildContext context, [Txn? t]) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => TxnEditPage(txn: t)));
}

// ---------------------------------------------------------------- list page

class TxnListPage extends StatefulWidget {
  const TxnListPage({super.key});
  @override
  State<TxnListPage> createState() => _TxnListPageState();
}

class _TxnListPageState extends State<TxnListPage> with Reloader<TxnListPage> {
  List<Txn> all = [];
  String query = '';
  int mode = 0; // 0 all, 1 spent, 2 income
  String source = 'all';

  @override
  Future<void> load() async {
    final r = await Db.allTxns();
    if (!mounted) return;
    setState(() => all = r);
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final list = all.where((t) {
      if (mode == 1 && !t.expense) return false;
      if (mode == 2 && t.expense) return false;
      if (source != 'all' && t.source != source) return false;
      if (q.isEmpty) return true;
      return t.merchant.toLowerCase().contains(q) ||
          t.category.toLowerCase().contains(q) ||
          t.note.toLowerCase().contains(q);
    }).toList();

    final items = <Widget>[];
    String? lastDay;
    for (final t in list) {
      final d = dayLabel(t.ts);
      if (d != lastDay) {
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text(d,
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary)),
        ));
        lastDay = d;
      }
      items.add(TxnTile(t: t, onTap: () => openTxn(context, t)));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Transactions')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => openTxn(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search merchant, category, note',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(28))),
                isDense: true,
              ),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('All')),
                      ButtonSegment(value: 1, label: Text('Spent')),
                      ButtonSegment(value: 2, label: Text('Income')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => setState(() => mode = s.first),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  icon: Icon(Icons.filter_list,
                      color: source == 'all'
                          ? null
                          : Theme.of(context).colorScheme.primary),
                  tooltip: 'Source',
                  onSelected: (v) => setState(() => source = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'all', child: Text('All sources')),
                    PopupMenuItem(value: 'sms', child: Text('SMS')),
                    PopupMenuItem(
                        value: 'notif', child: Text('Notifications')),
                    PopupMenuItem(value: 'manual', child: Text('Manual / cash')),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const SingleChildScrollView(
                    child: EmptyState(
                        icon: Icons.receipt_long,
                        text:
                            'No transactions yet.\nTap Add for a cash expense, or enable SMS / notification tracking in Settings.'))
                : ListView(
                    padding: const EdgeInsets.only(bottom: 90),
                    children: items),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- edit page

class TxnEditPage extends StatefulWidget {
  final Txn? txn;
  const TxnEditPage({super.key, this.txn});
  @override
  State<TxnEditPage> createState() => _TxnEditPageState();
}

class _TxnEditPageState extends State<TxnEditPage> {
  late bool expense;
  late TextEditingController amount;
  late TextEditingController merchant;
  late TextEditingController note;
  late TextEditingController account;
  late String category;
  late DateTime when;

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    expense = t?.expense ?? true;
    amount = TextEditingController(
        text: t == null ? '' : _plain(t.amount));
    merchant = TextEditingController(text: t?.merchant ?? '');
    note = TextEditingController(text: t?.note ?? '');
    account = TextEditingController(text: t?.account ?? '');
    category = t?.category ?? 'Others';
    when = t == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(t.ts);
  }

  String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  void dispose() {
    amount.dispose();
    merchant.dispose();
    note.dispose();
    account.dispose();
    super.dispose();
  }

  Future<void> _pickWhen() async {
    final d = await showDatePicker(
      context: context,
      initialDate: when,
      firstDate: DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(when));
    if (!mounted) return;
    setState(() => when = DateTime(
        d.year, d.month, d.day, t?.hour ?? when.hour, t?.minute ?? when.minute));
  }

  Future<void> _save() async {
    final a = double.tryParse(amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0) {
      snack(context, 'Enter a valid amount');
      return;
    }
    var m = merchant.text.trim();
    if (m.isEmpty) m = expense ? 'Cash expense' : 'Income';
    final cat = expense
        ? (category == 'Income' || category == 'Refund' ? 'Others' : category)
        : (category == 'Refund' ? 'Refund' : 'Income');
    final old = widget.txn;
    if (old == null) {
      await Db.addTxn(Txn(
        amount: a,
        expense: expense,
        merchant: m,
        category: cat,
        ts: when.millisecondsSinceEpoch,
        source: 'manual',
        note: note.text.trim(),
        account: account.text.trim(),
      ));
    } else {
      if (old.category != cat) {
        await Db.setRule(m.toLowerCase(), cat);
      }
      old
        ..amount = a
        ..expense = expense
        ..merchant = m
        ..category = cat
        ..ts = when.millisecondsSinceEpoch
        ..note = note.text.trim()
        ..account = account.text.trim();
      await Db.updateTxn(old);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cats = expense
        ? expenseCats
        : allCats.where((c) => c.name == 'Income' || c.name == 'Refund').toList();
    if (!cats.any((c) => c.name == category)) {
      category = cats.first.name == 'Income' && !expense ? 'Income' : 'Others';
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.txn == null ? 'Add transaction' : 'Edit transaction'),
        actions: [
          if (widget.txn != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await confirm(
                    context, 'Delete transaction?', 'This cannot be undone.');
                if (!ok) return;
                await Db.deleteTxn(widget.txn!.id!);
                if (mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                  value: true,
                  label: Text('Expense'),
                  icon: Icon(Icons.north_east)),
              ButtonSegment(
                  value: false,
                  label: Text('Income'),
                  icon: Icon(Icons.south_west)),
            ],
            selected: {expense},
            onSelectionChanged: (s) => setState(() {
              expense = s.first;
              category = expense ? 'Others' : 'Income';
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: amount,
            autofocus: widget.txn == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Theme.of(context).textTheme.headlineMedium,
            decoration: const InputDecoration(
                prefixText: '₹ ',
                labelText: 'Amount',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: merchant,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
                labelText: expense ? 'Paid to / description' : 'Received from',
                border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: category,
            decoration: const InputDecoration(
                labelText: 'Category', border: OutlineInputBorder()),
            items: [
              for (final c in cats)
                DropdownMenuItem(
                  value: c.name,
                  child: Row(children: [
                    Icon(c.icon, color: c.color, size: 18),
                    const SizedBox(width: 10),
                    Text(c.name),
                  ]),
                ),
            ],
            onChanged: (v) => setState(() => category = v ?? category),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: _pickWhen,
            child: InputDecorator(
              decoration: const InputDecoration(
                  labelText: 'Date & time',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.calendar_today)),
              child: Text(dateTimeStr(when.millisecondsSinceEpoch)),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: account,
            decoration: const InputDecoration(
                labelText: 'Account / card (optional)',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            maxLines: 2,
            decoration: const InputDecoration(
                labelText: 'Note (optional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Save')),
          ),
        ],
      ),
    );
  }
}
