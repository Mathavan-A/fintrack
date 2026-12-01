import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'parser.dart';

const String selfCat = 'Self Transfer';

class Txn {
  int? id;
  double amount;
  bool expense;
  String merchant;
  String category;
  int ts;
  String source; // manual | sms | notif
  String note;
  String account;
  String? hash;

  Txn({
    this.id,
    required this.amount,
    required this.expense,
    required this.merchant,
    required this.category,
    required this.ts,
    this.source = 'manual',
    this.note = '',
    this.account = '',
    this.hash,
  });

  /// Own-account transfers are not real spending or income.
  bool get counts => category != selfCat && !uncounted.contains(category);

  /// Categories the user switched off in "Manage categories".
  static Set<String> uncounted = {'Cash & ATM'};

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'amount': amount,
        'expense': expense ? 1 : 0,
        'merchant': merchant,
        'category': category,
        'ts': ts,
        'source': source,
        'note': note,
        'account': account,
        'hash': hash,
      };

  static Txn fromMap(Map<String, Object?> m) => Txn(
        id: m['id'] as int?,
        amount: (m['amount'] as num).toDouble(),
        expense: (m['expense'] as int) == 1,
        merchant: m['merchant'] as String,
        category: m['category'] as String,
        ts: m['ts'] as int,
        source: m['source'] as String,
        note: (m['note'] as String?) ?? '',
        account: (m['account'] as String?) ?? '',
        hash: m['hash'] as String?,
      );
}

class Bill {
  int? id;
  String name;
  double amount;
  int due;
  bool paid;
  String source;
  String? hash;
  bool remind;
  bool hidden;
  int paidTs; // 0 when unpaid
  int rcvd; // when the bill arrived (0 = unknown)

  Bill({
    this.id,
    required this.name,
    required this.amount,
    required this.due,
    this.paid = false,
    this.source = 'manual',
    this.hash,
    this.remind = true,
    this.hidden = false,
    this.paidTs = 0,
    this.rcvd = 0,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'remind': remind ? 1 : 0,
        'hidden': hidden ? 1 : 0,
        'paidts': paidTs,
        'rcvd': rcvd,
        'name': name,
        'amount': amount,
        'due': due,
        'paid': paid ? 1 : 0,
        'source': source,
        'hash': hash,
      };

  static Bill fromMap(Map<String, Object?> m) => Bill(
        id: m['id'] as int?,
        name: m['name'] as String,
        amount: (m['amount'] as num).toDouble(),
        due: m['due'] as int,
        paid: (m['paid'] as int) == 1,
        source: m['source'] as String,
        hash: m['hash'] as String?,
        remind: ((m['remind'] as int?) ?? 1) == 1,
        hidden: ((m['hidden'] as int?) ?? 0) == 1,
        paidTs: (m['paidts'] as int?) ?? 0,
        rcvd: (m['rcvd'] as int?) ?? 0,
      );
}

class Account {
  int? id;
  String key;
  String name;
  String kind; // bank | card | wallet
  String last4;
  double? balance;
  int balanceTs;
  bool isLimit;
  bool hidden;

  Account({
    this.id,
    required this.key,
    required this.name,
    required this.kind,
    this.last4 = '',
    this.balance,
    this.balanceTs = 0,
    this.isLimit = false,
    this.hidden = false,
  });

  static Account fromMap(Map<String, Object?> m) => Account(
        id: m['id'] as int?,
        key: m['key'] as String,
        name: m['name'] as String,
        kind: m['kind'] as String,
        last4: (m['last4'] as String?) ?? '',
        balance: (m['balance'] as num?)?.toDouble(),
        balanceTs: (m['bts'] as int?) ?? 0,
        isLimit: ((m['islimit'] as int?) ?? 0) == 1,
        hidden: ((m['hidden'] as int?) ?? 0) == 1,
      );
}

class Sub {
  int? id;
  String name;
  double amount;
  int day; // day of month
  bool active;
  bool remind;

  Sub({
    this.id,
    required this.name,
    required this.amount,
    required this.day,
    this.active = true,
    this.remind = true,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'amount': amount,
        'day': day,
        'active': active ? 1 : 0,
        'remind': remind ? 1 : 0,
      };

  static Sub fromMap(Map<String, Object?> m) => Sub(
        id: m['id'] as int?,
        name: m['name'] as String,
        amount: (m['amount'] as num).toDouble(),
        day: m['day'] as int,
        active: (m['active'] as int) == 1,
        remind: ((m['remind'] as int?) ?? 1) == 1,
      );
}

class Db {
  static Database? _db;

  /// Bumped whenever data changes so screens can reload.
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static void bump() => version.value++;

  static Future<Database> get db async => _db ??= await _open();

  static Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'fintrack.db');
    return openDatabase(
      path,
      version: 4,
      onUpgrade: (d, oldV, newV) async {
        if (oldV < 2) {
          await d.execute(
              'ALTER TABLE subs ADD COLUMN remind INTEGER NOT NULL DEFAULT 1');
          await d.execute(
              'ALTER TABLE bills ADD COLUMN remind INTEGER NOT NULL DEFAULT 1');
          await d.execute(
              'ALTER TABLE bills ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0');
        }
        if (oldV < 3) {
          await d.execute(
              'ALTER TABLE bills ADD COLUMN paidts INTEGER NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE bills ADD COLUMN rcvd INTEGER NOT NULL DEFAULT 0');
          await _createV3(d);
        }
        if (oldV < 4) {
          const ren = {
            'Food & Dining': 'Food & drinks',
            'Bills & Utilities': 'Bills',
            'Health': 'Hospital & medicines',
            'Transfers': 'People',
          };
          for (final e in ren.entries) {
            await d.rawUpdate(
                'UPDATE txns SET category=? WHERE category=?', [e.value, e.key]);
            await d.rawUpdate(
                'UPDATE OR IGNORE rules SET category=? WHERE category=?',
                [e.value, e.key]);
            await d.rawUpdate(
                'UPDATE OR IGNORE budgets SET category=? WHERE category=?',
                [e.value, e.key]);
            await d.rawUpdate(
                'UPDATE OR IGNORE cats SET name=? WHERE name=?', [e.value, e.key]);
          }
        }
      },
      onCreate: (d, v) async {
        await d.execute('''
CREATE TABLE txns(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  amount REAL NOT NULL,
  expense INTEGER NOT NULL,
  merchant TEXT NOT NULL,
  category TEXT NOT NULL,
  ts INTEGER NOT NULL,
  source TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  account TEXT NOT NULL DEFAULT '',
  hash TEXT UNIQUE
)''');
        await d.execute('CREATE INDEX idx_txn_ts ON txns(ts)');
        await d.execute(
            'CREATE TABLE budgets(category TEXT PRIMARY KEY, lim REAL NOT NULL)');
        await d.execute('''
CREATE TABLE bills(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  amount REAL NOT NULL,
  due INTEGER NOT NULL,
  paid INTEGER NOT NULL DEFAULT 0,
  source TEXT NOT NULL DEFAULT 'manual',
  hash TEXT UNIQUE,
  remind INTEGER NOT NULL DEFAULT 1,
  hidden INTEGER NOT NULL DEFAULT 0,
  paidts INTEGER NOT NULL DEFAULT 0,
  rcvd INTEGER NOT NULL DEFAULT 0
)''');
        await d.execute('''
CREATE TABLE subs(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  amount REAL NOT NULL,
  day INTEGER NOT NULL,
  active INTEGER NOT NULL DEFAULT 1,
  remind INTEGER NOT NULL DEFAULT 1
)''');
        await d.execute(
            'CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT NOT NULL)');
        await d.execute(
            'CREATE TABLE rules(merchant TEXT PRIMARY KEY, category TEXT NOT NULL)');
        await _createV3(d);
      },
    );
  }

  static Future<void> _createV3(Database d) async {
    await d.execute('''
CREATE TABLE IF NOT EXISTS cats(
  name TEXT PRIMARY KEY,
  color INTEGER NOT NULL DEFAULT 0,
  icon TEXT NOT NULL DEFAULT '',
  counted INTEGER NOT NULL DEFAULT 1,
  custom INTEGER NOT NULL DEFAULT 0
)''');
    await d.execute('''
CREATE TABLE IF NOT EXISTS accounts(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  key TEXT UNIQUE NOT NULL,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  last4 TEXT NOT NULL DEFAULT '',
  balance REAL,
  bts INTEGER NOT NULL DEFAULT 0,
  islimit INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0
)''');
  }

  // ---- transactions ----
  static Future<bool> addTxn(Txn t,
      {bool dedupe = false, bool notify = true}) async {
    final d = await db;
    if (dedupe) {
      final rows = await d.query(
        'txns',
        where:
            "amount = ? AND expense = ? AND source IN ('sms','notif') AND source != ? AND ts BETWEEN ? AND ?",
        whereArgs: [
          t.amount,
          t.expense ? 1 : 0,
          t.source,
          t.ts - 600000,
          t.ts + 600000
        ],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        // Same payment seen twice (SMS + app notification). Keep one entry but
        // take the best of both: the real payee name and the bank account.
        final ex = Txn.fromMap(rows.first);
        var changed = false;
        if (Parser.isGeneric(ex.merchant) && !Parser.isGeneric(t.merchant)) {
          ex.merchant = t.merchant;
          ex.category = t.category;
          changed = true;
        }
        if (ex.account.isEmpty && t.account.isNotEmpty) {
          ex.account = t.account;
          changed = true;
        }
        if (changed) {
          await d.update('txns', ex.toMap(),
              where: 'id = ?', whereArgs: [ex.id]);
          if (notify) bump();
        }
        return false;
      }
    }
    final id = await d.insert('txns', t.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id > 0 && notify) bump();
    return id > 0;
  }

  static Future<void> updateTxn(Txn t, {bool notify = true}) async {
    final d = await db;
    await d.update('txns', t.toMap(), where: 'id = ?', whereArgs: [t.id]);
    if (notify) bump();
  }

  static Future<void> deleteTxn(int id) async {
    final d = await db;
    await d.delete('txns', where: 'id = ?', whereArgs: [id]);
    bump();
  }

  static Future<List<Txn>> txnsBetween(int from, int to) async {
    final d = await db;
    final rows = await d.query('txns',
        where: 'ts >= ? AND ts < ?',
        whereArgs: [from, to],
        orderBy: 'ts DESC');
    return rows.map(Txn.fromMap).toList();
  }

  static Future<List<Txn>> allTxns() async {
    final d = await db;
    final rows = await d.query('txns', orderBy: 'ts DESC');
    return rows.map(Txn.fromMap).toList();
  }

  // ---- budgets ----
  static Future<Map<String, double>> budgets() async {
    final d = await db;
    final rows = await d.query('budgets');
    return {
      for (final r in rows) r['category'] as String: (r['lim'] as num).toDouble()
    };
  }

  static Future<void> setBudget(String category, double limit) async {
    final d = await db;
    if (limit <= 0) {
      await d.delete('budgets', where: 'category = ?', whereArgs: [category]);
    } else {
      await d.insert('budgets', {'category': category, 'lim': limit},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    bump();
  }

  // ---- bills ----
  static Future<List<Bill>> bills() async {
    final d = await db;
    final rows = await d.query('bills', orderBy: 'paid ASC, due ASC');
    return rows.map(Bill.fromMap).toList();
  }

  static Future<bool> addBill(Bill b, {bool notify = true}) async {
    final d = await db;
    final id = await d.insert('bills', b.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id > 0 && notify) bump();
    return id > 0;
  }

  static Future<void> setBillPaid(int id, bool paid) async {
    final d = await db;
    await d.update(
        'bills',
        {
          'paid': paid ? 1 : 0,
          'paidts': paid ? DateTime.now().millisecondsSinceEpoch : 0
        },
        where: 'id = ?',
        whereArgs: [id]);
    bump();
  }

  static Future<void> setBillHidden(int id, bool hidden) async {
    final d = await db;
    await d.update('bills', {'hidden': hidden ? 1 : 0},
        where: 'id = ?', whereArgs: [id]);
    bump();
  }

  static Future<void> setBillRemind(int id, bool remind) async {
    final d = await db;
    await d.update('bills', {'remind': remind ? 1 : 0},
        where: 'id = ?', whereArgs: [id]);
    bump();
  }

  static Future<void> deleteBill(int id) async {
    final d = await db;
    await d.delete('bills', where: 'id = ?', whereArgs: [id]);
    bump();
  }

  // ---- subscriptions ----
  static Future<List<Sub>> subs() async {
    final d = await db;
    final rows = await d.query('subs', orderBy: 'active DESC, name ASC');
    return rows.map(Sub.fromMap).toList();
  }

  static Future<void> addSub(Sub s) async {
    final d = await db;
    await d.insert('subs', s.toMap());
    bump();
  }

  static Future<void> updateSub(Sub s) async {
    final d = await db;
    await d.update('subs', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
    bump();
  }

  static Future<void> setSubActive(int id, bool active) async {
    final d = await db;
    await d.update('subs', {'active': active ? 1 : 0},
        where: 'id = ?', whereArgs: [id]);
    bump();
  }

  static Future<void> deleteSub(int id) async {
    final d = await db;
    await d.delete('subs', where: 'id = ?', whereArgs: [id]);
    bump();
  }

  // ---- key/value + merchant rules ----
  static Future<String?> getKv(String k) async {
    final d = await db;
    final rows = await d.query('kv', where: 'k = ?', whereArgs: [k], limit: 1);
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  static Future<void> setKv(String k, String v) async {
    final d = await db;
    await d.insert('kv', {'k': k, 'v': v},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<String?> ruleFor(String merchantLower) async {
    final d = await db;
    final rows = await d.query('rules',
        where: 'merchant = ?', whereArgs: [merchantLower], limit: 1);
    return rows.isEmpty ? null : rows.first['category'] as String;
  }

  static Future<void> setRule(String merchantLower, String category) async {
    final d = await db;
    await d.insert('rules', {'merchant': merchantLower, 'category': category},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---- categories (user settings + custom) ----
  static Future<List<Map<String, Object?>>> catRows() async {
    final d = await db;
    return d.query('cats');
  }

  static Future<void> saveCat(String name,
      {int color = 0,
      String icon = '',
      bool counted = true,
      bool custom = false}) async {
    final d = await db;
    await d.insert(
        'cats',
        {
          'name': name,
          'color': color,
          'icon': icon,
          'counted': counted ? 1 : 0,
          'custom': custom ? 1 : 0
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> deleteCat(String name) async {
    final d = await db;
    await d.delete('cats', where: 'name = ?', whereArgs: [name]);
    await d.update('txns', {'category': 'Others'},
        where: 'category = ?', whereArgs: [name]);
    bump();
  }

  // ---- accounts ----
  static Future<List<Account>> accounts() async {
    final d = await db;
    final rows = await d.query('accounts', orderBy: 'name ASC');
    return rows.map(Account.fromMap).toList();
  }

  /// Works out which saved account an SMS belongs to. Banks differ in how many
  /// digits they show (xx02 vs xx4702), so digits are matched by their ending.
  /// Returns the account key, e.g. "IOB xx4702", or just the bank name.
  static Future<String> resolveAccount(String bank, String digits) async {
    final d = await db;
    final rows = await d.query('accounts', where: 'name = ?', whereArgs: [bank]);
    final accs = rows.map(Account.fromMap).toList();
    if (digits.isEmpty) {
      return accs.length == 1 ? accs.first.key : bank;
    }
    for (final a in accs) {
      if (a.last4 == digits || (a.last4.length > digits.length && a.last4.endsWith(digits))) {
        return a.key;
      }
    }
    for (final a in accs) {
      if (a.last4.isNotEmpty && digits.length > a.last4.length && digits.endsWith(a.last4)) {
        final newKey = '$bank xx$digits';
        await d.update('accounts', {'key': newKey, 'last4': digits},
            where: 'id = ?', whereArgs: [a.id]);
        await d.update('txns', {'account': newKey},
            where: 'account = ?', whereArgs: [a.key]);
        return newKey;
      }
    }
    return '$bank xx$digits';
  }

  static Future<void> upsertAccount({
    required String key,
    required String name,
    required String kind,
    required String last4,
    double? balance,
    bool isLimit = false,
    required int ts,
  }) async {
    final d = await db;
    final rows =
        await d.query('accounts', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) {
      await d.insert('accounts', {
        'key': key,
        'name': name,
        'kind': kind,
        'last4': last4,
        'balance': balance,
        'bts': balance == null ? 0 : ts,
        'islimit': isLimit ? 1 : 0,
        'hidden': 0,
      });
    } else {
      final cur = Account.fromMap(rows.first);
      if (balance != null && ts >= cur.balanceTs) {
        await d.update(
            'accounts',
            {
              'balance': balance,
              'bts': ts,
              'islimit': isLimit ? 1 : 0,
              'kind': kind
            },
            where: 'key = ?',
            whereArgs: [key]);
      }
    }
  }

  static Future<void> saveAccount(Account a) async {
    final d = await db;
    final m = {
      'key': a.key,
      'name': a.name,
      'kind': a.kind,
      'last4': a.last4,
      'balance': a.balance,
      'bts': a.balanceTs,
      'islimit': a.isLimit ? 1 : 0,
      'hidden': a.hidden ? 1 : 0,
    };
    if (a.id == null) {
      await d.insert('accounts', m,
          conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await d.update('accounts', m, where: 'id = ?', whereArgs: [a.id]);
    }
    bump();
  }

  static Future<void> deleteAccount(int id) async {
    final d = await db;
    await d.delete('accounts', where: 'id = ?', whereArgs: [id]);
    bump();
  }

  /// Cash in hand = amount you set + ATM withdrawals - cash expenses you logged.
  static Future<double> cashBalance() async {
    final base = double.tryParse(await getKv('cashBase') ?? '') ?? 0;
    final since = int.tryParse(await getKv('cashTs') ?? '') ?? 0;
    final d = await db;
    final atm = await d.rawQuery(
        "SELECT COALESCE(SUM(amount),0) AS s FROM txns WHERE expense = 1 AND category = 'Cash & ATM' AND source != 'manual' AND ts >= ?",
        [since]);
    final man = await d.rawQuery(
        "SELECT expense AS e, COALESCE(SUM(amount),0) AS s FROM txns WHERE source = 'manual' AND account = '' AND category != ? AND ts >= ? GROUP BY expense",
        [selfCat, since]);
    var cash = base + (atm.first['s'] as num).toDouble();
    for (final r in man) {
      final v = (r['s'] as num).toDouble();
      cash += (r['e'] as int) == 1 ? -v : v;
    }
    return cash;
  }

  /// Removes everything that was captured from SMS so it can be re-read.
  static Future<void> clearSms() async {
    final d = await db;
    await d.delete('txns', where: "source = 'sms'");
    await d.delete('bills', where: "source = 'sms'");
    bump();
  }

  static Future<void> wipe() async {
    final d = await db;
    for (final t in ['txns', 'budgets', 'bills', 'subs', 'rules', 'accounts']) {
      await d.delete(t);
    }
    await d.delete('kv', where: "k = 'smsSince'");
    bump();
  }
}
