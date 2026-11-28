// Rule-based parser that turns bank / UPI / bill SMS and notification text
// into structured transactions. Everything runs on the phone.

class Parsed {
  final double amount;
  final bool expense;
  final String merchant;
  final String account;
  final String category;
  final bool isBill;
  final int? dueTs;
  const Parsed({
    required this.amount,
    required this.expense,
    required this.merchant,
    required this.account,
    required this.category,
    this.isBill = false,
    this.dueTs,
  });
}

String fnv(String s) {
  int h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16);
}

class Parser {
  static final RegExp _amt = RegExp(
      r'(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false);
  static final RegExp _skip = RegExp(
      r'\b(otp|one time password|verification code|failed|declined|unsuccessful|request(?:ed)?|will be debited|blocked)\b');
  static final RegExp _debit = RegExp(
      r'\b(debited|spent|paid|purchase|purchased|withdrawn|sent|deducted|used (?:at|for|on))\b');
  static final RegExp _credit =
      RegExp(r'\b(credited|received|deposited|refund(?:ed)?)\b');
  static final RegExp _due = RegExp(
      r'\b(due date|due on|due by|due amount|amount due|payment due|bill due|is due|are due|overdue|minimum due|min due|total due|total amount due)\b');
  static final RegExp _ack = RegExp(
      r'(payment|amount).{0,40}received|received.{0,20}towards|thank you for (?:your )?payment');
  static final RegExp _vpa =
      RegExp(r'vpa\s+([a-z0-9._\-]+)@', caseSensitive: false);
  static final RegExp _upiRef =
      RegExp(r'upi[/\-]\d+[/\-]([A-Za-z0-9 &.]+)', caseSensitive: false);
  static const String _term =
      r"(?=\bon\b|\bvia\b|\bref\b|\bupi\b|\busing\b|\bthrough\b|\bfor\b|\bfrom\b|\bavl\b|\bbal\b|\bat\b|\bis\b|[,;(\n]|\.\s|\.$|$)";
  static RegExp _kw(String k) => RegExp(
      '(?:$k)' r"\s+([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,32}?)\s*" + _term,
      caseSensitive: false);
  static final RegExp _expMer = _kw(r'\bat|\bto|towards|\binfo:?');
  static final RegExp _incMer = _kw(r'\bfrom|\bby');
  static const List<String> _bad = [
    'a/c', 'ac ', 'your', 'account', 'card', 'vpa', 'upi', 'bank', 'you', 'the '
  ];
  static final RegExp _acc = RegExp(
      r'(?:a/c|acct|account|card|\bac)\.?\s*(?:no\.?|number)?\s*(?:ending(?: with| in)?|[x*]+|-)?\s*[x*]*(\d{3,4})\b',
      caseSensitive: false);
  static final RegExp _dueDate = RegExp(
      r'due.{0,25}?(\d{1,2})[-/ ]([a-z]{3,9}|\d{1,2})[-/ ,]*(\d{2,4})',
      caseSensitive: false);

  static const Map<String, int> _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// [label] is the cleaned-up sender (bank / app) used when no merchant is found.
  static Parsed? parse(String body, String label) {
    final l = body.toLowerCase();
    if (_skip.hasMatch(l)) return null;

    final dm = _debit.firstMatch(l);
    final cm = _credit.firstMatch(l);
    bool? expense;
    if (dm != null && cm != null) {
      expense = dm.start < cm.start;
    } else if (dm != null) {
      expense = true;
    } else if (cm != null) {
      expense = false;
    }
    if (cm != null && _ack.hasMatch(l)) expense = true;

    final isBill = _due.hasMatch(l) &&
        cm == null &&
        (dm == null ||
            l.contains('ignore') ||
            l.contains('already paid') ||
            l.contains('if paid'));
    if (expense == null && !isBill) return null;

    double? amount;
    for (final m in _amt.allMatches(l)) {
      final start = m.start - 22 < 0 ? 0 : m.start - 22;
      final pre = l.substring(start, m.start);
      if (RegExp(r'bal|avl|limit|avail').hasMatch(pre)) continue;
      amount = double.tryParse(m.group(1)!.replaceAll(',', ''));
      if (amount != null) break;
    }
    if (amount == null || amount <= 0) return null;

    final account = _accountOf(l);

    if (isBill) {
      return Parsed(
        amount: amount,
        expense: true,
        merchant: label,
        account: account,
        category: 'Bills & Utilities',
        isBill: true,
        dueTs: _parseDue(l),
      );
    }

    final isExpense = expense ?? true;
    String? merchant;
    final v = _vpa.firstMatch(body);
    if (v != null) merchant = v.group(1);
    if (merchant == null) {
      for (final m in (isExpense ? _expMer : _incMer).allMatches(body)) {
        var c = m.group(1)!.trim();
        c = c.replaceAll(RegExp(r"[.\-_ ]+$"), '');
        final cl = c.toLowerCase();
        if (c.length < 3) continue;
        if (_bad.any((b) => cl.startsWith(b))) continue;
        merchant = c;
        break;
      }
    }
    if (merchant == null) {
      final u = _upiRef.firstMatch(body);
      if (u != null) merchant = u.group(1)!.trim();
    }
    merchant = _tidy(merchant);
    if (merchant.isEmpty || RegExp(r'^[0-9]+$').hasMatch(merchant)) {
      merchant = l.contains('atm') ? 'ATM Withdrawal' : label;
    }

    return Parsed(
      amount: amount,
      expense: isExpense,
      merchant: merchant,
      account: account,
      category: categorize(merchant, l, isExpense),
    );
  }

  static String _accountOf(String l) {
    final a = _acc.firstMatch(l);
    return a == null ? '' : 'xx${a.group(1)}';
  }

  static int? _parseDue(String l) {
    final m = _dueDate.firstMatch(l);
    if (m == null) return null;
    final d = int.tryParse(m.group(1)!);
    final ms = m.group(2)!;
    final mo = int.tryParse(ms) ??
        _months[ms.substring(0, ms.length < 3 ? ms.length : 3)];
    var y = int.tryParse(m.group(3)!);
    if (d == null || mo == null || y == null) return null;
    if (y < 100) y += 2000;
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime(y, mo, d, 9).millisecondsSinceEpoch;
  }

  static String _tidy(String? s) {
    if (s == null) return '';
    var t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return '';
    final letters = t.replaceAll(RegExp(r'[^A-Za-z]'), '');
    final allLower = letters == letters.toLowerCase();
    final allUpper = letters == letters.toUpperCase();
    if (allLower || allUpper) {
      t = t
          .split(' ')
          .map((w) => w.isEmpty
              ? w
              : w[0].toUpperCase() + w.substring(1).toLowerCase())
          .join(' ');
    }
    return t;
  }

  static const Map<String, List<String>> _rules = {
    'Food & Dining': [
      'swiggy', 'zomato', 'restaurant', 'cafe', 'dominos', 'domino', 'pizza',
      'kfc', 'mcdonald', 'burger', 'biryani', 'hotel', 'bakery', 'tea',
      'coffee', 'starbucks', 'eatfit', 'food', 'mess', 'canteen', 'sweets'
    ],
    'Groceries': [
      'bigbasket', 'blinkit', 'zepto', 'grocery', 'dmart', 'supermarket',
      'instamart', 'reliance fresh', 'more retail', 'provision', 'milk',
      'vegetable', 'fruits'
    ],
    'Transport': [
      'uber', 'ola', 'rapido', 'irctc', 'redbus', 'petrol', 'fuel', 'diesel',
      'indian oil', 'iocl', 'bharat petroleum', 'hpcl', 'fastag', 'metro',
      'parking', 'tnstc', 'ksrtc', 'bus'
    ],
    'Shopping': [
      'amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa', 'lenskart',
      'decathlon', 'croma', 'reliance digital', 'store', 'mart', 'textile',
      'fashion', 'mall'
    ],
    'Bills & Utilities': [
      'electricity', 'tneb', 'tangedco', 'bescom', 'bsnl', 'airtel', 'jio',
      'vodafone', 'recharge', 'broadband', 'gas', 'water', 'dth', 'tata sky',
      'tatasky', 'postpaid', 'insurance', 'lic', 'act fibernet', 'bill'
    ],
    'Entertainment': [
      'netflix', 'hotstar', 'spotify', 'prime video', 'bookmyshow', 'youtube',
      'sonyliv', 'zee5', 'gaming', 'cinema', 'pvr', 'inox', 'apple.com'
    ],
    'Health': [
      'pharmacy', 'apollo', 'hospital', 'medplus', 'clinic', 'pharmeasy',
      '1mg', 'medical', 'diagnostic', 'lab', 'dental', 'doctor'
    ],
    'Education': [
      'school', 'college', 'tuition', 'udemy', 'coursera', 'byju', 'unacademy',
      'exam', 'university', 'books', 'fees'
    ],
    'Travel': [
      'makemytrip', 'goibibo', 'flight', 'indigo', 'airlines', 'airasia',
      'yatra', 'cleartrip', 'oyo', 'booking.com', 'agoda'
    ],
    'Rent & Home': ['rent', 'maintenance', 'society', 'housing', 'urban company'],
    'EMI & Loans': ['emi', 'loan', 'bajaj finance', 'finserv', 'credit card'],
    'Investments': [
      'zerodha', 'groww', 'mutual fund', 'sip', 'upstox', 'coin', 'nps',
      'ppf', 'smallcase'
    ],
  };

  static String categorize(String merchant, String bodyLower, bool expense) {
    final m = merchant.toLowerCase();
    if (!expense) {
      if (bodyLower.contains('refund') || bodyLower.contains('reversal')) {
        return 'Refund';
      }
      return 'Income';
    }
    if (bodyLower.contains('atm') && bodyLower.contains('withdraw')) {
      return 'Cash & ATM';
    }
    for (final e in _rules.entries) {
      for (final k in e.value) {
        if (k.length <= 3) {
          if (RegExp('\\b${RegExp.escape(k)}\\b').hasMatch(m)) return e.key;
        } else if (m.contains(k)) {
          return e.key;
        }
      }
    }
    // A person-to-person UPI payment (merchant looks like a personal name).
    if (RegExp(r'^[A-Za-z]+( [A-Za-z]+){0,2}$').hasMatch(merchant) &&
        bodyLower.contains('upi')) {
      return 'Transfers';
    }
    return 'Others';
  }

  /// Clean an SMS sender id such as "VM-AIRTEL-S" into "Airtel".
  static String senderLabel(String sender) {
    var s = sender.trim();
    if (s.isEmpty) return 'Unknown';
    if (RegExp(r'^[+0-9 ]+$').hasMatch(s)) return s;
    s = s.replaceFirst(RegExp(r'^[A-Za-z]{2}-'), '');
    s = s.replaceFirst(RegExp(r'-[A-Za-z]$'), '');
    return _tidy(s);
  }

  static const Map<String, String> _apps = {
    'com.google.android.apps.nbu.paisa.user': 'Google Pay',
    'com.phonepe.app': 'PhonePe',
    'net.one97.paytm': 'Paytm',
    'in.org.npci.upiapp': 'BHIM',
    'com.amazon.mShop.android.shopping': 'Amazon Pay',
    'com.whatsapp': 'WhatsApp Pay',
    'com.dreamplug.androidapp': 'CRED',
  };

  static String appLabel(String pkg) {
    final k = _apps[pkg];
    if (k != null) return k;
    final parts = pkg.split('.');
    return _tidy(parts.isEmpty ? pkg : parts.last);
  }
}
