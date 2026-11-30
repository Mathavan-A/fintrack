import 'package:flutter/material.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

void openTxn(BuildContext context, [Txn? t, String presetNote = '']) {
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TxnEditPage(txn: t, presetNote: presetNote)));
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
  String? category;
  String? account;
  bool sortAmount = false;
  String preset = 'all'; // all | month | last | d30 | custom
  DateTime? from;
  DateTime? to; // exclusive

  @override
  void initState() {
    super.initState();
    pendingFilter.addListener(_applyPending);
  }

  @override
  void dispose() {
    pendingFilter.removeListener(_applyPending);
    super.dispose();
  }

  void _applyPending() {
    final f = pendingFilter.value;
    if (f == null) return;
    pendingFilter.value = null;
    setState(() {
      category = f.category;
      account = f.account;
      from = f.from;
      to = f.to;
      preset = f.from == null ? 'all' : 'custom';
      source = 'all';
      mode = 0;
      query = '';
    });
  }

  @override
  Future<void> load() async {
    final r = await Db.allTxns();
    if (!mounted) return;
    setState(() => all = r);
  }

  void _setPreset(String p) {
    final now = DateTime.now();
    setState(() {
      preset = p;
      if (p == 'all') {
        from = null;
        to = null;
      } else if (p == 'month') {
        from = DateTime(now.year, now.month);
        to = DateTime(now.year, now.month + 1);
      } else if (p == 'last') {
        from = DateTime(now.year, now.month - 1);
        to = DateTime(now.year, now.month);
      } else if (p == 'd30') {
        from = DateTime(now.year, now.month, now.day - 29);
        to = DateTime(now.year, now.month, now.day + 1);
      }
    });
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year, now.month, now.day + 1),
      initialDateRange: (from != null && to != null)
          ? DateTimeRange(
              start: from!, end: to!.subtract(const Duration(days: 1)))
          : null,
      helpText: 'Show transactions from … to …',
    );
    if (r == null || !mounted) return;
    setState(() {
      preset = 'custom';
      from = DateTime(r.start.year, r.start.month, r.start.day);
      to = DateTime(r.end.year, r.end.month, r.end.day + 1);
    });
  }

  Future<void> _delete(Txn t) async {
    await Db.deleteTxn(t.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted ${t.merchant}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            t.id = null;
            Db.addTxn(t);
          },
        ),
      ));
  }

  String _rangeLabel() {
    if (from == null || to == null) return 'Pick dates';
    final end = to!.subtract(const Duration(days: 1));
    return '${dateStr(from!.millisecondsSinceEpoch)} – ${dateStr(end.millisecondsSinceEpoch)}';
  }

  Widget _stripItem(String? name, String label, IconData icon, Color color) {
    final sel = category == name;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => category = sel && name != null ? null : name),
      child: Container(
        width: 74,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: sel ? color : color.withAlpha(35),
              child: Icon(icon, size: 19, color: sel ? Colors.white : color),
            ),
            const SizedBox(height: 4),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                    color: sel ? color : null)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = query.trim().toLowerCase();
    final fromMs = from?.millisecondsSinceEpoch;
    final toMs = to?.millisecondsSinceEpoch;
    final list = all.where((t) {
      if (mode == 1 && !t.expense) return false;
      if (mode == 2 && t.expense) return false;
      if (source != 'all' && t.source != source) return false;
      if (category != null && t.category != category) return false;
      if (account != null) {
        if (account == 'Cash') {
          if (!(t.source == 'manual' && t.account.isEmpty)) return false;
        } else if (account == 'Other / UPI') {
          if (!(t.source != 'manual' && t.account.isEmpty)) return false;
        } else if (t.account != account) {
          return false;
        }
      }
      if (fromMs != null && t.ts < fromMs) return false;
      if (toMs != null && t.ts >= toMs) return false;
      if (q.isEmpty) return true;
      return t.merchant.toLowerCase().contains(q) ||
          t.category.toLowerCase().contains(q) ||
          t.note.toLowerCase().contains(q);
    }).toList();
    if (sortAmount) list.sort((a, b) => b.amount.compareTo(a.amount));

    double spent = 0, income = 0;
    for (final t in list) {
      if (!t.counts) continue;
      if (t.expense) {
        spent += t.amount;
      } else {
        income += t.amount;
      }
    }

    final items = <Widget>[];
    String? lastDay;
    for (final t in list) {
      final d = dayLabel(t.ts);
      if (!sortAmount && d != lastDay) {
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 4),
          child: Text(d,
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary)),
        ));
        lastDay = d;
      }
      items.add(Dismissible(
        key: ValueKey('t${t.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          color: cs.errorContainer,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          child: Icon(Icons.delete, color: cs.error),
        ),
        onDismissed: (_) => _delete(t),
        child: TxnTile(t: t, onTap: () => openTxn(context, t)),
      ));
    }

    Widget chip(String label, String value, {VoidCallback? onTap}) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: preset == value,
          onSelected: (_) => onTap != null ? onTap() : _setPreset(value),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        actions: [
          IconButton(
            tooltip: sortAmount ? 'Sorted by amount' : 'Sorted by date',
            icon: Icon(sortAmount ? Icons.attach_money : Icons.schedule),
            onPressed: () => setState(() => sortAmount = !sortAmount),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => openTxn(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search merchant, category, note',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide.none),
                filled: true,
                fillColor: cs.surfaceContainerHighest.withAlpha(120),
                isDense: true,
              ),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          SizedBox(
            height: 66,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _stripItem(null, 'All', Icons.apps, cs.primary),
                for (final c in allCats)
                  if (c.name != selfCat) _stripItem(c.name, c.name, c.icon, c.color),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                chip('All time', 'all'),
                chip('This month', 'month'),
                chip('Last month', 'last'),
                chip('Last 30 days', 'd30'),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: const Icon(Icons.date_range, size: 18),
                    label: Text(preset == 'custom' ? _rangeLabel() : 'Pick dates'),
                    selected: preset == 'custom',
                    onSelected: (_) => _pickRange(),
                  ),
                ),
                if (account != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip(
                      avatar: const Icon(Icons.account_balance_wallet, size: 18),
                      label: Text(account!),
                      onDeleted: () => setState(() => account = null),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                        visualDensity: VisualDensity.compact),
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
                      color: source == 'all' ? null : cs.primary),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Row(
              children: [
                Text('${list.length} entries',
                    style: TextStyle(color: cs.onSurfaceVariant)),
                const Spacer(),
                Text('Spent ${money(spent)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 12),
                Text('Income ${money(income)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: Color(0xFF2E7D32))),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const SingleChildScrollView(
                    child: EmptyState(
                        icon: Icons.receipt_long,
                        text:
                            'Nothing matches these filters.\nTry a different date range or tap Add for a cash expense.'))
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
  final String presetNote;
  const TxnEditPage({super.key, this.txn, this.presetNote = ''});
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
    note = TextEditingController(text: t?.note ?? widget.presetNote);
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
    final cat = category;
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
    final cats = editCats(expense);
    if (!cats.any((c) => c.name == category)) {
      category = expense ? 'Others' : 'Income';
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
