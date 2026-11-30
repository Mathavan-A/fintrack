import 'package:flutter/material.dart';

import 'db.dart';
import 'donut_chart.dart';
import 'trend_chart.dart';
import 'util.dart';
import 'widgets.dart';

const List<Color> _acctColors = [
  Color(0xFF0F9D7A),
  Color(0xFF3949AB),
  Color(0xFFEF6C00),
  Color(0xFFD81B60),
  Color(0xFF00ACC1),
  Color(0xFF8E24AA),
  Color(0xFF7CB342),
  Color(0xFF546E7A),
];

/// Shared month arithmetic for the detail screens.
class _MonthData {
  final List<Txn> month;
  final List<Txn> trend;
  _MonthData(this.month, this.trend);
}

Future<_MonthData> _loadMonth(DateTime month) async {
  final from = month.millisecondsSinceEpoch;
  final to = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
  final n = DateTime.now();
  final start = DateTime(n.year, n.month - 5);
  final t = await Db.txnsBetween(from, to);
  final tt = await Db.txnsBetween(start.millisecondsSinceEpoch,
      DateTime(n.year, n.month + 1).millisecondsSinceEpoch);
  return _MonthData(t, tt);
}

Widget _monthBar(BuildContext context, DateTime month, void Function(int) shift) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
          icon: const Icon(Icons.chevron_left), onPressed: () => shift(-1)),
      SizedBox(
        width: 150,
        child: Text(monthStr(month),
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
      ),
      IconButton(
          icon: const Icon(Icons.chevron_right), onPressed: () => shift(1)),
    ],
  );
}

/// Breakdown (donut + category list) and 6-month trend.
class InsightsPage extends StatefulWidget {
  final DateTime month;
  final int initialTab;
  const InsightsPage({super.key, required this.month, this.initialTab = 0});
  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage>
    with Reloader<InsightsPage> {
  late DateTime month = widget.month;
  List<Txn> txns = [];
  List<Txn> trendTxns = [];
  bool byAccount = false;
  String? selected;

  @override
  Future<void> load() async {
    final d = await _loadMonth(month);
    if (!mounted) return;
    setState(() {
      txns = d.month;
      trendTxns = d.trend;
    });
  }

  void _shift(int delta) {
    setState(() {
      month = DateTime(month.year, month.month + delta);
      selected = null;
    });
    load();
  }

  void _openFilter(TxnFilter f) {
    Navigator.of(context).pop();
    pendingFilter.value = f;
  }

  DateTime get _trendStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month - 5);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    double spent = 0;
    final byCat = <String, double>{};
    final byAcct = <String, double>{};
    for (final t in txns) {
      if (t.category == selfCat || !t.counts || !t.expense) continue;
      spent += t.amount;
      byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
      final al = accountLabel(t);
      byAcct[al] = (byAcct[al] ?? 0) + t.amount;
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final accts = byAcct.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final chartData = byAccount ? accts : cats;
    final acctColor = <String, Color>{
      for (var i = 0; i < accts.length; i++)
        accts[i].key: _acctColors[i % _acctColors.length]
    };
    Color colorOf(String k) =>
        byAccount ? (acctColor[k] ?? Colors.grey) : catOf(k).color;
    if (selected != null && !chartData.any((e) => e.key == selected)) {
      selected = null;
    }
    final selAmount = selected == null
        ? 0.0
        : chartData.firstWhere((e) => e.key == selected).value;

    // ---- trend
    final start = _trendStart;
    final labels = [
      for (var i = 0; i < 6; i++)
        monthShort(DateTime(start.year, start.month + i))
    ];
    final values = List<double>.filled(6, 0);
    for (final t in trendTxns) {
      if (!t.expense || !t.counts || t.category == selfCat) continue;
      if (selected != null) {
        if (!byAccount && t.category != selected) continue;
        if (byAccount && accountLabel(t) != selected) continue;
      }
      final d = DateTime.fromMillisecondsSinceEpoch(t.ts);
      final idx = (d.year - start.year) * 12 + d.month - start.month;
      if (idx >= 0 && idx < 6) values[idx] += t.amount;
    }
    final monthIdx =
        ((month.year - start.year) * 12 + month.month - start.month)
            .clamp(0, 5)
            .toInt();
    final avg = values.fold<double>(0, (a, b) => a + b) / 6;

    final breakdown = ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _monthBar(context, month, _shift),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('By category')),
              ButtonSegment(value: true, label: Text('By account')),
            ],
            selected: {byAccount},
            onSelectionChanged: (s) => setState(() {
              byAccount = s.first;
              selected = null;
            }),
          ),
        ),
        if (chartData.isEmpty)
          const EmptyState(
              icon: Icons.donut_large,
              text: 'No spending recorded for this month.')
        else ...[
          const SizedBox(height: 8),
          Center(
            child: DonutChart(
              data: chartData,
              total: spent,
              selected: selected,
              colorOf: colorOf,
              onSelect: (c) =>
                  setState(() => selected = (c == selected) ? null : c),
              centerTop: selected ?? 'Total spent',
              centerMain: money(selected == null ? spent : selAmount),
              centerBottom: selected == null
                  ? ''
                  : '${(selAmount / spent * 100).toStringAsFixed(0)}% of spending',
            ),
          ),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final e in chartData)
                  _row(
                    context,
                    color: colorOf(e.key),
                    icon: byAccount ? Icons.account_balance : catOf(e.key).icon,
                    title: e.key,
                    amount: e.value,
                    pct: spent <= 0 ? 0 : e.value / spent,
                    highlighted: selected == e.key,
                    onTap: () => _openFilter(TxnFilter(
                      category: byAccount ? null : e.key,
                      account: byAccount ? e.key : null,
                      from: month,
                      to: DateTime(month.year, month.month + 1),
                    )),
                    onLongPress: () => setState(() =>
                        selected = selected == e.key ? null : e.key),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
            child: Text('Tap a row to see its transactions.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
          ),
        ],
      ],
    );

    final trend = ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text(selected == null ? 'Monthly spending' : '$selected',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Text('Average ${money(avg)} a month over 6 months',
              style: TextStyle(color: cs.onSurfaceVariant)),
        ),
        AppCard(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          child: TrendChart(
            labels: labels,
            values: values,
            selected: monthIdx,
            color: selected == null ? cs.primary : colorOf(selected!),
            onSelect: (i) {
              setState(() => month = DateTime(start.year, start.month + i));
              load();
            },
          ),
        ),
        const SectionTitle('Filter the trend'),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: selected == null,
                  onSelected: (_) => setState(() => selected = null),
                ),
              ),
              for (final e in chartData)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(e.key),
                    selected: selected == e.key,
                    onSelected: (_) => setState(
                        () => selected = selected == e.key ? null : e.key),
                  ),
                ),
            ],
          ),
        ),
        const SectionTitle('Month by month'),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (var i = 5; i >= 0; i--)
                ListTile(
                  dense: true,
                  title: Text(monthStr(DateTime(start.year, start.month + i))),
                  trailing: Text(money(values[i]),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  selected: i == monthIdx,
                  onTap: () {
                    setState(
                        () => month = DateTime(start.year, start.month + i));
                    load();
                  },
                ),
            ],
          ),
        ),
      ],
    );

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Insights'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Breakdown'),
            Tab(text: 'Trend'),
          ]),
        ),
        body: TabBarView(children: [breakdown, trend]),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required Color color,
    required IconData icon,
    required String title,
    required double amount,
    required double pct,
    required bool highlighted,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        color: highlighted ? color.withAlpha(24) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withAlpha(36),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: pct.clamp(0.0, 1.0).toDouble(),
                      minHeight: 4,
                      color: color,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money(amount),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${(pct * 100).toStringAsFixed(0)}%',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the money went, by payee.
class MerchantsPage extends StatefulWidget {
  final DateTime month;
  const MerchantsPage({super.key, required this.month});
  @override
  State<MerchantsPage> createState() => _MerchantsPageState();
}

class _MerchantsPageState extends State<MerchantsPage>
    with Reloader<MerchantsPage> {
  late DateTime month = widget.month;
  List<Txn> txns = [];

  @override
  Future<void> load() async {
    final d = await _loadMonth(month);
    if (!mounted) return;
    setState(() => txns = d.month);
  }

  void _shift(int delta) {
    setState(() => month = DateTime(month.year, month.month + delta));
    load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final by = <String, double>{};
    final count = <String, int>{};
    for (final t in txns) {
      if (!t.expense || !t.counts || t.category == selfCat) continue;
      by[t.merchant] = (by[t.merchant] ?? 0) + t.amount;
      count[t.merchant] = (count[t.merchant] ?? 0) + 1;
    }
    final list = by.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      appBar: AppBar(title: const Text('Top merchants')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _monthBar(context, month, _shift),
          if (list.isEmpty)
            const EmptyState(
                icon: Icons.storefront, text: 'No spending this month.')
          else
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++)
                    ListTile(
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: cs.surfaceContainerHighest,
                        child: Text('${i + 1}',
                            style: TextStyle(
                                fontSize: 12, color: cs.onSurfaceVariant)),
                      ),
                      title: Text(list[i].key,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${count[list[i].key]} payment${count[list[i].key] == 1 ? '' : 's'}'),
                      trailing: Text(money(list[i].value),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
