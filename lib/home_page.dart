import 'package:flutter/material.dart';

import 'db.dart';
import 'native.dart';
import 'txn_pages.dart';
import 'util.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  final VoidCallback onSeeAll;
  const HomePage({super.key, required this.onSeeAll});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Reloader<HomePage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Txn> txns = [];
  List<Bill> bills = [];
  Map<String, double> budgets = {};
  bool syncing = false;

  @override
  Future<void> load() async {
    final from = month.millisecondsSinceEpoch;
    final to = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
    final t = await Db.txnsBetween(from, to);
    final b = await Db.bills();
    final bu = await Db.budgets();
    if (!mounted) return;
    setState(() {
      txns = t;
      bills = b;
      budgets = bu;
    });
  }

  void _shift(int delta) {
    setState(() => month = DateTime(month.year, month.month + delta));
    load();
  }

  Future<void> _sync() async {
    setState(() => syncing = true);
    final n = await Sync.run();
    if (!mounted) return;
    setState(() => syncing = false);
    snack(context, n > 0 ? '$n new item(s) found' : 'Nothing new');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    double spent = 0, income = 0;
    final byCat = <String, double>{};
    final byMerchant = <String, double>{};
    for (final t in txns) {
      if (t.expense) {
        spent += t.amount;
        byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
        byMerchant[t.merchant] = (byMerchant[t.merchant] ?? 0) + t.amount;
      } else {
        income += t.amount;
      }
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final merchants = byMerchant.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final now = DateTime.now().millisecondsSinceEpoch;
    final soon = now + 14 * 86400000;
    final dueBills =
        bills.where((b) => !b.paid && b.due <= soon).take(4).toList();

    double totalBudget = 0, budgetSpent = 0;
    budgets.forEach((c, l) {
      totalBudget += l;
      budgetSpent += byCat[c] ?? 0;
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('FinTrack'),
        actions: [
          syncing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(
                  tooltip: 'Check for new SMS / notifications',
                  icon: const Icon(Icons.sync),
                  onPressed: _sync),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => openTxn(context),
        icon: const Icon(Icons.add),
        label: const Text('Cash expense'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _shift(-1)),
              Text(monthStr(month),
                  style: Theme.of(context).textTheme.titleMedium),
              IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _shift(1)),
            ],
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Spent this month',
                      style: TextStyle(color: cs.onPrimaryContainer)),
                  const SizedBox(height: 4),
                  Text(money(spent),
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onPrimaryContainer)),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _stat('Income', money(income), cs.onPrimaryContainer),
                      _stat('Net', money(income - spent), cs.onPrimaryContainer),
                      _stat('Transactions', '${txns.length}',
                          cs.onPrimaryContainer),
                    ],
                  ),
                  if (totalBudget > 0) ...[
                    const SizedBox(height: 16),
                    Text(
                        'Budget: ${money(budgetSpent)} of ${money(totalBudget)}',
                        style: TextStyle(color: cs.onPrimaryContainer)),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (budgetSpent / totalBudget).clamp(0.0, 1.0).toDouble(),
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (dueBills.isNotEmpty) ...[
            const SectionTitle('Bills due soon'),
            for (final b in dueBills)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: (b.due < now ? cs.errorContainer : cs.secondaryContainer),
                  child: Icon(Icons.receipt_long,
                      color: b.due < now ? cs.error : cs.secondary),
                ),
                title: Text(b.name),
                subtitle: Text(b.due < now
                    ? 'Overdue since ${dateStr(b.due)}'
                    : 'Due ${dateStr(b.due)}'),
                trailing: Text(money(b.amount),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
          ],
          const SectionTitle('Spending by category'),
          if (cats.isEmpty)
            const EmptyState(
                icon: Icons.pie_chart_outline,
                text: 'No spending recorded for this month yet.')
          else
            for (final e in cats.take(8))
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(catOf(e.key).icon,
                            size: 18, color: catOf(e.key).color),
                        const SizedBox(width: 8),
                        Expanded(child: Text(e.key)),
                        Text(money(e.value),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: spent == 0 ? 0 : e.value / spent,
                      minHeight: 6,
                      color: catOf(e.key).color,
                      backgroundColor: catOf(e.key).color.withAlpha(35),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ],
                ),
              ),
          if (merchants.isNotEmpty) ...[
            const SectionTitle('Top merchants'),
            for (final e in merchants.take(5))
              ListTile(
                dense: true,
                title: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Text(money(e.value),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
          ],
          SectionTitle('Recent',
              trailing: TextButton(
                  onPressed: widget.onSeeAll, child: const Text('See all'))),
          if (txns.isEmpty)
            const EmptyState(
                icon: Icons.receipt_long,
                text: 'Nothing here yet. Add a cash expense or enable SMS tracking in Settings.')
          else
            for (final t in txns.take(6))
              TxnTile(t: t, onTap: () => openTxn(context, t)),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: color.withAlpha(190))),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}
