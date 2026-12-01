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
  final double? balance;
  final bool balanceIsLimit;
  final String kind; // bank | card | wallet
  const Parsed({
    required this.amount,
    required this.expense,
    required this.merchant,
    required this.account,
    required this.category,
    this.isBill = false,
    this.dueTs,
    this.balance,
    this.balanceIsLimit = false,
    this.kind = 'bank',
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
  static final RegExp _toMe = RegExp(
      r'\b(?:has\s+)?(?:paid|sent|transferred)\s+you\b|\b(?:paid|sent) to you\b|\breceived from\b|\bmoney received\b|\bpayment received\b(?!.{0,30}towards)');
  static final RegExp _payer = RegExp(
      r"^\W*([A-Za-z][A-Za-z.' ]{2,40}?)\s+(?:has\s+)?(?:paid|sent)\s+you\b",
      caseSensitive: false);
  static final RegExp _ack = RegExp(
      r'(payment|amount).{0,40}received|received.{0,20}towards|thank you for (?:your )?payment');
  static final RegExp _vpa =
      RegExp(r'vpa\s+([a-z0-9._\-]+)@', caseSensitive: false);
  static final RegExp _upiRef =
      RegExp(r'upi[/\-](?:[a-z0-9]{2,4}[/\-])?\d{6,}[/\-]([A-Za-z0-9 &.]+)',
          caseSensitive: false);
  static final RegExp _amtLoose = RegExp(
      r'\b(?:debited|credited|spent|paid|sent|withdrawn|deducted)\s+(?:by|for|with|of)?\s*(?:rs\.?|inr|₹)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)');
  static const String _term =
      r"(?=\bon\b|\bvia\b|\bref\b|\brefno\b|\bref\.?\s?no\b|\bupi\b|\bimps\b|\bneft\b|\busing\b|\bthrough\b|\bfor\b|\bfrom\b|\bavl\b|\bbal\b|\bat\b|\bis\b|[,;(\n]|\.\s|\.$|$)";
  static RegExp _kw(String k) => RegExp(
      '(?:$k)' r"\s+([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,32}?)\s*" + _term,
      caseSensitive: false);
  static final RegExp _expMer = _kw(r'\bpayee|\bat|\bto|towards|\binfo:?');
  static final RegExp _incMer = _kw(r'\bfrom|\bby');
  static const List<String> _bad = [
    'a/c', 'ac ', 'your', 'account', 'card', 'vpa', 'upi', 'bank', 'you', 'the '
  ];
  static final RegExp _acc = RegExp(
      r'(?:a/c|acct|account|card|\bac)\.?\s*(?:no\.?|number)?\s*(?:ending(?: with| in)?|[x*]+|-)?\s*[x*]*(\d{2,4})\b',
      caseSensitive: false);
  static final RegExp _bal = RegExp(
      r'(?:avl\.?|available)?\s*bal(?:ance)?\.?\s*(?:is|:|-)?\s*(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false);
  static final RegExp _lim = RegExp(
      r'(?:avl\.?|available)\s*(?:credit\s*)?limit\s*(?:is|:|-)?\s*(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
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
    // "X paid you", "received from X", "money sent to you" are incoming.
    final toMe = _toMe.hasMatch(l);
    if (toMe) expense = false;
    if (cm != null && !toMe && _ack.hasMatch(l)) expense = true;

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
    if (amount == null) {
      final lm0 = _amtLoose.firstMatch(l);
      if (lm0 != null) amount = double.tryParse(lm0.group(1)!.replaceAll(',', ''));
    }
    if (amount == null || amount <= 0) return null;

    final account = _accountOf(l);
    double? balance;
    var balanceIsLimit = false;
    final bm = _bal.firstMatch(l);
    final lm = _lim.firstMatch(l);
    if (bm != null) {
      balance = double.tryParse(bm.group(1)!.replaceAll(',', ''));
    } else if (lm != null) {
      balance = double.tryParse(lm.group(1)!.replaceAll(',', ''));
      balanceIsLimit = balance != null;
    }
    final kind = (l.contains('credit card') || lm != null)
        ? 'card'
        : (l.contains('wallet') ? 'wallet' : 'bank');

    if (isBill) {
      return Parsed(
        amount: amount,
        expense: true,
        merchant: label,
        account: account,
        category: 'Bills',
        isBill: true,
        dueTs: _parseDue(l),
      );
    }

    final isExpense = expense ?? true;
    String? merchant;
    final u = _upiRef.firstMatch(body);
    if (u != null) merchant = u.group(1)!.trim();
    if (merchant == null) {
      final py = _payer.firstMatch(body);
      if (py != null) merchant = py.group(1)!.trim();
    }
    if (merchant == null || merchant.length < 3) {
      final sm = (isExpense ? _semi : _semiIn).firstMatch(body);
      final c = sm?.group(1)?.trim();
      if (c != null && c.length >= 3 && !_bad.any((b) => c.toLowerCase().startsWith(b))) {
        merchant = c;
      }
    }
    if (merchant == null || merchant.length < 3) {
      merchant = null;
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
      final v = _vpa.firstMatch(body) ?? _vpaAny.firstMatch(body);
      if (v != null) merchant = _vpaName(v.group(1)!);
    }
    merchant = _tidy(merchant);
    if (merchant.isEmpty || RegExp(r'^[0-9 ]+$').hasMatch(merchant)) {
      merchant = _fallback(l, isExpense);
    }

    return Parsed(
      amount: amount,
      expense: isExpense,
      merchant: merchant,
      account: account,
      category: categorize(merchant, l, isExpense),
      balance: balance,
      balanceIsLimit: balanceIsLimit,
      kind: kind,
    );
  }

  // ICICI style: "...debited for Rs 60.00 on 01-Dec-26; SHOP NAME credited. UPI:123"
  static final RegExp _semi = RegExp(
      r"[;:]\s*([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,40}?)\s+credited",
      caseSensitive: false);
  static final RegExp _semiIn = RegExp(
      r"[;:]\s*([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,40}?)\s+debited",
      caseSensitive: false);

  static final RegExp _vpaAny =
      RegExp(r'([a-z0-9._\-]{3,})@[a-z]{2,}', caseSensitive: false);

  /// Turns a UPI handle like "swiggy.stores" into "swiggy stores".
  static String _vpaName(String h) {
    var n = h.toLowerCase();
    if (RegExp(r'^(paytmqr|paytm\.s|q\d{6,}|bharatpe|bpay)').hasMatch(n)) {
      return 'Paytm Merchant';
    }
    n = n.replaceAll(RegExp(r'^(gpay|phonepe|ybl|paytm)[\-_.]?'), '');
    n = n.replaceAll(RegExp(r'\d{5,}'), '');
    n = n.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
    n = n.replaceAll(RegExp(r'\d+$'), '').trim();
    return n.length < 3 ? '' : n;
  }

  /// Used when the SMS does not name a payee. Never the bank's name.
  static String _fallback(String l, bool expense) {
    if (l.contains('atm') || l.contains('cash wdl') || l.contains('withdrawn')) {
      return 'ATM Withdrawal';
    }
    if (l.contains('upi')) return expense ? 'UPI Payment' : 'UPI Received';
    if (l.contains('neft') || l.contains('imps') || l.contains('rtgs')) {
      return expense ? 'Bank Transfer' : 'Bank Transfer In';
    }
    if (l.contains('card')) return expense ? 'Card Payment' : 'Card Refund';
    return expense ? 'Bank Debit' : 'Bank Credit';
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
    'Food & drinks': [
      'swiggy', 'zomato', 'restaurant', 'cafe', 'dominos', 'domino', 'pizza',
      'kfc', 'mcdonald', 'burger', 'biryani', 'hotel', 'bakery', 'tea',
      'coffee', 'starbucks', 'eatfit', 'food', 'mess', 'canteen', 'sweets',
      'kabab', 'kebab', 'shawarma', 'juice', 'tiffin', 'meals', 'parotta',
      'chicken', 'mutton', 'ice cream', 'snacks', 'bakes', 'karuppatti',
      'fast food', 'foods', 'dosa', 'idly', 'briyani', 'biriyani', 'chaat'
    ],
    'Hospital & medicines': [
      'pharmacy', 'apollo', 'hospital', 'medplus', 'clinic', 'pharmeasy',
      '1mg', 'medical', 'medicals', 'diagnostic', 'lab', 'dental', 'doctor', 'drug',
      'chemist', 'scan', 'eye care', 'optical'
    ],
    'Groceries': [
      'bigbasket', 'blinkit', 'zepto', 'grocery', 'dmart', 'supermarket',
      'instamart', 'reliance fresh', 'more retail', 'provision', 'milk',
      'vegetable', 'fruits', 'stores', 'market', 'kirana', 'general store',
      'vegetables', 'departmental', 'fresh'
    ],
    'Transport': [
      'uber', 'ola', 'rapido', 'irctc', 'redbus', 'fastag', 'metro',
      'parking', 'tnstc', 'ksrtc', 'bus'
    ],
    'Fuel': [
      'petrol', 'fuel', 'diesel', 'indian oil', 'iocl', 'bharat petroleum',
      'hpcl', 'bpcl', 'shell', 'nayara', 'filling station', 'bunk'
    ],
    'Gadgets': [
      'croma', 'reliance digital', 'apple', 'samsung', 'oneplus', 'xiaomi',
      'mi store', 'electronics', 'mobile', 'vijay sales', 'poorvika', 'sangeetha'
    ],
    'Grooming': [
      'salon', 'barber', 'spa', 'parlour', 'parlor', 'beauty', 'nykaa',
      'haircut', 'trimmers'
    ],
    'Household': [
      'furniture', 'ikea', 'appliance', 'hardware', 'plumber', 'electrician',
      'pepperfry', 'home centre', 'utensil', 'paint'
    ],
    'Kids': ['toys', 'hamleys', 'firstcry', 'kids', 'baby', 'playschool'],
    'Office': ['stationery', 'coworking', 'wework', 'office', 'xerox', 'printing'],
    'Shopping': [
      'amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa', 'lenskart',
      'decathlon', 'croma', 'reliance digital', 'store', 'mart', 'textile',
      'fashion', 'mall'
    ],
    'Bills': [
      'electricity', 'tneb', 'tangedco', 'bescom', 'bsnl', 'airtel', 'jio',
      'vodafone', 'recharge', 'broadband', 'gas', 'water', 'dth', 'tata sky',
      'tatasky', 'postpaid', 'insurance', 'lic', 'act fibernet', 'bill'
    ],
    'Entertainment': [
      'netflix', 'hotstar', 'spotify', 'prime video', 'bookmyshow', 'youtube',
      'sonyliv', 'zee5', 'gaming', 'cinema', 'pvr', 'inox', 'apple.com'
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
    // Merchant text gave nothing: try distinctive brand words in the SMS itself.
    const generic = {'credit card', 'mobile', 'office', 'hotel', 'school',
        'college', 'books', 'store', 'insurance', 'loan', 'water', 'coffee'};
    for (final e in _rules.entries) {
      for (final k in e.value) {
        if (k.length >= 5 && !generic.contains(k) && bodyLower.contains(k)) {
          return e.key;
        }
      }
    }
    // A person-to-person UPI payment (merchant looks like a personal name).
    if (RegExp(r'^[A-Za-z]+( [A-Za-z]+){0,3}$').hasMatch(merchant) &&
        !RegExp(r'\b(private|pvt|ltd|limited|ventures|enterprises|traders|agencies|solutions|services|technologies|industries|corporation|company|shop|center|centre|house|works|stores?)\b',
                caseSensitive: false)
            .hasMatch(merchant) &&
        !_generic.contains(merchant) &&
        bodyLower.contains('upi')) {
      return 'People';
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

  static const Map<String, String> _banks = {
    'hdfc': 'HDFC', 'icici': 'ICICI', 'sbi': 'SBI', 'axis': 'Axis',
    'kotak': 'Kotak', 'iob': 'IOB', 'pnb': 'PNB', 'bob': 'Bank of Baroda',
    'canara': 'Canara', 'union': 'Union Bank', 'idfc': 'IDFC First',
    'yesbnk': 'Yes Bank', 'indus': 'IndusInd', 'federal': 'Federal',
    'kvb': 'KVB', 'karur': 'KVB', 'tmb': 'TMB', 'tnmb': 'TMB',
    'boi': 'BOI', 'cbi': 'Central Bank', 'idbi': 'IDBI', 'rbl': 'RBL',
    'paytm': 'Paytm', 'epfo': 'EPFO', 'ippb': 'India Post', 'airtel': 'Airtel',
  };

  /// "VM-HDFCBK" -> "HDFC". Empty when the sender is not a known bank.
  static String bankName(String sender) {
    final s = sender.toLowerCase();
    for (final e in _banks.entries) {
      if (s.contains(e.key)) return e.value;
    }
    return '';
  }

  static const Set<String> _generic = {
    'UPI Payment', 'UPI Received', 'Bank Transfer', 'Bank Transfer In',
    'Card Payment', 'Card Refund', 'Bank Debit', 'Bank Credit',
    'ATM Withdrawal', 'Paytm Merchant'
  };

  /// True when [name] is one of the placeholders used when no payee was found.
  static bool isGeneric(String name) => _generic.contains(name);

  static const Map<String, String> _apps = {
    'com.naviapp': 'Navi',
    'com.navi.upi': 'Navi',
    'com.google.android.apps.walletnfcrel': 'Google Wallet',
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
