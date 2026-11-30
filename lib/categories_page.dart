import 'package:flutter/material.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

/// Add custom categories and choose which ones count in charts and budgets.
class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  Future<void> _toggle(Cat c, bool counted) async {
    await Db.saveCat(c.name,
        color: c.color.toARGB32(),
        icon: iconKeyOf(c.icon),
        counted: counted,
        custom: c.custom);
    await CatRegistry.load();
    Db.bump();
    if (mounted) setState(() {});
  }

  Future<void> _edit([Cat? c]) async {
    final name = TextEditingController(text: c?.name ?? '');
    var icon = c == null ? 'star' : iconKeyOf(c.icon);
    var color = c?.color ?? colorChoices.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text(c == null ? 'New category' : 'Edit category'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: name,
                  enabled: c == null,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 14),
                const Text('Icon'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in iconChoices.entries)
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setD(() => icon = e.key),
                        child: CircleAvatar(
                          radius: 19,
                          backgroundColor: icon == e.key
                              ? color
                              : color.withAlpha(30),
                          child: Icon(e.value,
                              size: 20,
                              color: icon == e.key ? Colors.white : color),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('Colour'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final col in colorChoices)
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setD(() => color = col),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: col,
                          child: color == col
                              ? const Icon(Icons.check,
                                  size: 16, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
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
                child: const Text('Save')),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    if (ok != true || n.isEmpty) return;
    if (c == null && allCats.any((x) => x.name.toLowerCase() == n.toLowerCase())) {
      if (mounted) snack(context, 'A category called "$n" already exists');
      return;
    }
    await Db.saveCat(n,
        color: color.toARGB32(),
        icon: icon,
        counted: c?.counted ?? true,
        custom: true);
    await CatRegistry.load();
    Db.bump();
    if (mounted) setState(() {});
  }

  Future<void> _delete(Cat c) async {
    final ok = await confirm(context, 'Delete "${c.name}"?',
        'Transactions in this category move to Others.');
    if (!ok) return;
    await Db.deleteCat(c.name);
    await CatRegistry.load();
    if (mounted) setState(() {});
  }

  Widget _row(Cat c) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: c.color.withAlpha(40),
        child: Icon(c.icon, color: c.color, size: 20),
      ),
      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(c.counted ? 'Counted in reports' : 'Not counted in reports'),
      onTap: c.custom ? () => _edit(c) : null,
      onLongPress: c.custom ? () => _delete(c) : null,
      trailing: Switch(value: c.counted, onChanged: (v) => _toggle(c, v)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final list = allCats.where((c) => c.name != selfCat).toList();
    final counted = list.where((c) => c.counted).toList();
    final uncounted = list.where((c) => !c.counted).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              'Switch off "counted in reports" for categories (investments, one-off costs, cash withdrawals) that should stay visible but not affect charts, totals or budgets.\n\nTap a custom category to edit it, or long-press to delete it.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('Add category')),
            ),
          ),
          const SectionTitle('Counted in reports'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [for (final c in counted) _row(c)]),
          ),
          if (uncounted.isNotEmpty) ...[
            const SectionTitle('Not counted'),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [for (final c in uncounted) _row(c)]),
            ),
          ],
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Money moved between your own accounts is handled automatically as "Self Transfer".',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
