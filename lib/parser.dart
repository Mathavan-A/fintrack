// Rule-based parser that turns bank / UPI / card / bill SMS and payment-app
// notifications into structured transactions. Everything runs on the phone.
//
// Pipeline (see Parser.parse):
//   1. normalize   – fancy unicode letters, whitespace, glued tokens
//   2. filter      – OTPs, promos, failures, reminders, card-bill acknowledgements
//   3. clean       – drop balance clauses and "not you? call..." footers
//   4. direction   – debit or credit, by ordered rules
//   5. amount, account, balance, kind
//   6. payee       – ordered strategies, with placeholders when none is named
//   7. category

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
  final String channel; // upi | imps | neft | rtgs | atm | pos | card | ach | other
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
    this.channel = 'other',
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
  // ------------------------------------------------------------ 1. normalize

  /// Maps "𝗌𝗉𝖾𝗇𝗍"-style mathematical letters/digits (used by some senders to
  /// dodge filters) back to plain ASCII.
  static String _plain(String s) {
    final sb = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0x1D400 && r <= 0x1D7FF) {
        if (r >= 0x1D7CE) {
          sb.writeCharCode(0x30 + (r - 0x1D7CE) % 10);
        } else {
          final k = (r - 0x1D400) % 52;
          sb.writeCharCode(k < 26 ? 0x41 + k : 0x61 + k - 26);
        }
      } else if (r >= 0xFF01 && r <= 0xFF5E) {
        sb.writeCharCode(r - 0xFEE0); // full-width ASCII
      } else if (r == 0xA0 || r == 0x200B || r == 0x200C || r == 0x200D) {
        sb.write(' ');
      } else {
        sb.writeCharCode(r);
      }
    }
    return sb.toString();
  }

  static String _normalize(String body) {
    var t = _plain(body);
    t = t.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
    // "Rs.1100credited" / "Rs.500Cr" / "INR100debited"
    t = t.replaceAllMapped(
        RegExp(r'(\d)(credited|debited|spent|paid|credit|debit|received|withdrawn)',
            caseSensitive: false),
        (m) => '${m[1]} ${m[2]}');
    t = t.replaceAllMapped(
        RegExp(r'\b(rs|inr)\.?(?=\d)', caseSensitive: false),
        (m) => '${m[1]}. ');
    t = t.replaceAll(RegExp(r'(?<=\d)/-'), '');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t;
  }

  // --------------------------------------------------------------- 2. filter

  static final RegExp _otp = RegExp(
      r'\b(otp|one[- ]time password|verification code|passcode|cvv)\b');
  static final RegExp _txnVerb = RegExp(
      r'\b(debited|credited|spent|withdrawn|paid|received|purchase|sent|transferred|deducted)\b');
  static final RegExp _failed = RegExp(
      r'\b(failed|failure|declined|unsuccessful|not successful|could not be processed|insufficient (?:funds|balance)|rejected|cancelled|canceled|timed out|reversal pending|pending for|is pending|payment pending)\b');
  static final RegExp _future = RegExp(
      r'will be (?:auto[- ]?)?(?:debited|charged|deducted)|to be debited|will get debited|is scheduled|scheduled (?:on|for)|upcoming|reminder|pre-?debit|please (?:maintain|ensure|keep)|ensure (?:sufficient|adequate)|maintain (?:sufficient|adequate|minimum)|keep sufficient|insufficient balance');
  static final RegExp _request = RegExp(
      r'\b(requested|requests|collect request|has requested|payment request)\b');
  static final RegExp _promo = RegExp(
      r'convert .{0,80}emi|smart ?emi|pre-?approved|loan offer|loan up to|apply (?:now|for)|avail .{0,30}(?:loan|offer)|exclusive offer|limited period|t&c apply.{0,40}(?:offer|win)|you(?:.ve| have) won|congratulations|reward points? (?:expir|will)|upgrade your|get up to|flat \d+% off|use code|we observe no|retention of funds|available balance for a/c|balance for a/c no');
  static final RegExp _cardAck = RegExp(
      r'(?:payment|amount|rs\.? ?[0-9,.]+|inr ?[0-9,.]+|₹ ?[0-9,.]+).{0,80}received.{0,80}(?:credit card|card|bobcard)|received (?:your |the )?payment.{0,60}card|received your payment.{0,40}towards|payment.{0,60}(?:has been |was )?credited to your.{0,20}card');
  static final RegExp _beneficiary =
      RegExp(r'credited to the beneficiary|credited to beneficiary');
  static final RegExp _interest = RegExp(
      r'interest .{0,40}(?:paid|credited).{0,40}(?:deposit|\bfd\b|\brd\b)|(?:deposit|\bfd\b|\brd\b).{0,40}interest');
  static final RegExp _mandateReg = RegExp(
      r'received today for processing|facility has been (?:successfully )?(?:activated|registered)|mandate (?:has been )?(?:registered|created|activated|set ?up|approved)|\bumrn\b');
  static final RegExp _noAmountClause =
      RegExp(r'does not (?:charge|deduct)|no charges');

  static bool _ignore(String l) {
    if (_otp.hasMatch(l) && !_txnVerb.hasMatch(l)) return true;
    if (_failed.hasMatch(l)) return true;
    if (_future.hasMatch(l)) return true;
    if (_request.hasMatch(l) && !l.contains('debited')) return true;
    if (_promo.hasMatch(l)) return true;
    if (_cardAck.hasMatch(l)) return true;
    if (_beneficiary.hasMatch(l)) return true;
    if (_interest.hasMatch(l)) return true;
    if (_mandateReg.hasMatch(l) && !RegExp(r'\bdebited\b').hasMatch(l)) {
      return true;
    }
    return false;
  }

  // --------------------------------------------------------------- 3. clean

  static final RegExp _balClause = RegExp(
      r'(?:(?:avl|avlbl|available|total|current|final|updated|closing|clear|ledger|running)\.?\s*(?:bal(?:ance)?|amt|amount|limit|credit limit)|\bbal(?:ance)?|available limit|avl limit)\s*(?:is|of|:|-|=)?\s*(?:rs\.?|inr|₹)?\s*(?:inr\s*|rs\.?\s*)?[0-9][0-9,]*(?:\.[0-9]+)?\s*(?:cr|dr|cx)?\b',
      caseSensitive: false);
  static final RegExp _footer = RegExp(
      r"\b(?:not you|if not you|if this (?:txn|transaction|was not)|if not done|fraud\?|dial \d|call \d|call us|sms block|block (?:your |upi|a/c|card)|to block|to dispute|dispute[, ]|report (?:it |to )|never share|do not share|for (?:any )?(?:queries|assistance)|t&c|click (?:here|on)|visit )",
      caseSensitive: false);
  static final RegExp _cardWords = RegExp(
      r'\b(?:credit|debit|prepaid|atm) card\b|\bcredit (?:limit|crd)\b|\bcredit cardmember\b|\bcardmember\b');

  /// Text used for direction/amount: balance clauses and footers removed.
  static String _core(String t) {
    var c = t.replaceAll(_balClause, ' ');
    final f = _footer.firstMatch(c);
    if (f != null && f.start > 25) c = c.substring(0, f.start);
    return c.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // ----------------------------------------------------------- 4. direction

  static final RegExp _creditWords = RegExp(
      r'\b(credited|credit|cr|deposited|deposit|refunded|refund|reversed|reversal|cashback|received|rcvd|recd)\b');
  static final RegExp _debitWords = RegExp(
      r'\b(debited|debit|dr|spent|withdrawn|withdrawal|deducted|purchase|purchased|paid|sent|transferred|charged)\b');
  static final RegExp _drShort = RegExp(
      r'\bdr\.?(?=\s*(?:inr|rs\.?|₹|[0-9]|from|to|by))|upi/dr/');
  static final RegExp _crShort = RegExp(
      r'\bcr\.?(?=\s*(?:inr|rs\.?|₹|[0-9]|to|in|by))|upi/cr/');
  static final RegExp _debitPatterns = RegExp(
      r'\btxn of\b|\btransaction of\b.{0,40}\b(?:was )?(?:made|done)\b|\bdone at\b|\bused (?:at|for|on)\b|\bpayment (?:of|successful)\b|thank you for using .{0,40}|\btransaction number\b|\bnetbanking\b');
  static final RegExp _toMe = RegExp(
      r'\b(?:has\s+)?(?:paid|sent|transferred)\s+you\b|\b(?:paid|sent) to you\b|\breceived from\b|\bmoney received\b|(?:sent|transferred|credited|deposited) (?:in)?to your (?:a/c|account|ac|bank|wallet|upi)|\bcashback\b.{0,40}\b(?:sent|credited)\b');
  static final RegExp _theyReceived = RegExp(
      r'\bhas received\b.{0,40}\bfrom your\b');

  /// true = debit, false = credit, null = can't tell.
  static bool? _direction(String c) {
    var l = c.toLowerCase().replaceAll(_cardWords, ' ');
    if (_theyReceived.hasMatch(l)) return true;
    if (_toMe.hasMatch(l)) return false;
    if (RegExp(r'\btransaction reversed\b|\breversal of\b').hasMatch(l)) {
      return false;
    }
    final cands = <MapEntry<int, bool>>[];
    for (final m in _debitWords.allMatches(l)) {
      final w = m.group(0)!;
      if (w == 'dr') continue;
      cands.add(MapEntry(m.start, true));
    }
    for (final m in _drShort.allMatches(l)) {
      cands.add(MapEntry(m.start, true));
    }
    for (final m in _debitPatterns.allMatches(l)) {
      cands.add(MapEntry(m.start, true));
    }
    for (final m in _creditWords.allMatches(l)) {
      if (m.group(0) == 'cr') continue;
      // "credited to the beneficiary" etc. are filtered earlier.
      cands.add(MapEntry(m.start, false));
    }
    for (final m in _crShort.allMatches(l)) {
      cands.add(MapEntry(m.start, false));
    }
    if (cands.isEmpty) return null;
    cands.sort((a, b) => a.key.compareTo(b.key));
    return cands.first.value;
  }

  // ------------------------------------------------------------- 5. numbers

  static final RegExp _amt = RegExp(
      r'(?:rs\.?|inr|₹|rupees)\s*(?:inr\s*|rs\.?\s*)?([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false);
  static final RegExp _amtLoose = RegExp(
      r'\b(?:debited|credited|spent|paid|sent|withdrawn|deducted)\s+(?:by|for|with|of)?\s*(?:rs\.?|inr|₹)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)');
  static final RegExp _initialAmt = RegExp(
      r'initial amount of (?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false);

  static double? _num(String s) => double.tryParse(s.replaceAll(',', ''));

  static double? _amount(String c, String l) {
    final ini = _initialAmt.firstMatch(c);
    if (ini != null) return _num(ini.group(1)!);
    for (final m in _amt.allMatches(c)) {
      final a = _num(m.group(1)!);
      if (a != null && a > 0) return a;
    }
    final lm = _amtLoose.firstMatch(c.toLowerCase());
    if (lm != null) return _num(lm.group(1)!);
    return null;
  }

  static final RegExp _bal = RegExp(
      r'(?:\bavl\.?(?=\s*(?:inr|rs))|(?:avl|avlbl|available|total|current|final|updated|closing|clear|ledger)\.?\s*(?:bal(?:ance)?|amt|amount)|\bbal(?:ance)?)\s*(?:is|of|:|-|=)?\s*(?:rs\.?|inr|₹)?\s*(?:inr\s*|rs\.?\s*)?([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false);
  static final RegExp _lim = RegExp(
      r'(?:avl|avlbl|available)\.?\s*(?:credit\s*)?limit\s*(?:is|of|:|-|=)?\s*(?:rs\.?|inr|₹)?\s*(?:inr\s*|rs\.?\s*)?([0-9][0-9,]*(?:\.[0-9]+)?)',
      caseSensitive: false);

  // account: "A/c X7661", "A/c ...5494", "Card XX4356", "ending 2844",
  // "account 123xxxx7655", "SBA1234", "A/c no. XXXXX02"
  static final List<RegExp> _accs = [
    RegExp(
        r'(?:a/c|acct?|account|accounts?|ac|card|crd)\s*(?:no\.?|number|ending(?: with| in)?|\(s\))?\s*[:\-]?\s*(?:[0-9]*[x*•.]+\s*)?([0-9]{2,})(?![0-9])',
        caseSensitive: false),
    RegExp(r'ending(?: with| in)?\s*[x*•]*\s*([0-9]{2,})', caseSensitive: false),
    RegExp(r'\bsba\s*([0-9]{3,})', caseSensitive: false),
    RegExp(r'\b(?:equitas|hdfc|icici|sbi|axis|kotak|idfc|yes|pnb|canara|union|federal|bandhan)[ -]+(?:bank[ -]+)?(?:a/c[ -]*)?([0-9]{4})\b', caseSensitive: false),
    RegExp(r'\b[x*•]{2,}\s*([0-9]{2,4})(?![0-9])', caseSensitive: false),
  ];

  static String _account(String t) {
    for (final r in _accs) {
      for (final m in r.allMatches(t)) {
        final d = m.group(1)!;
        // skip things like "card 4 months" / dates / amounts
        if (d.length > 18) continue;
        final last = d.length > 4 ? d.substring(d.length - 4) : d;
        return 'xx$last';
      }
    }
    return '';
  }

  // ---------------------------------------------------------------- 6. payee

  static const String _stop =
      r"(?=\s+(?:on|via|using|ref|refno|upi|imps|neft|rtgs|vpa|for|from|at|is|has|towards|dt|dated|avl|bal|info|rrn|txn|trf|umrn|through|if|not|call|a/c|ac|acct|account|your|rs|inr|dr|cr|by|with|and|utr|id|no|number|successful|successfully|thru|through|thro|value|vide|ending|limit|ltd|limited)\b|\s+\d{2}[-/]\d{2}[-/]\d{2,4}|[,;(/\n]|\.\s|\.$|$)";
  static const String _nm = r"([A-Za-z0-9@][A-Za-z0-9@&.'_\- ]{1,48}?)";

  static RegExp _after(String kw) =>
      RegExp('$kw\\s+' + _nm + _stop, caseSensitive: false);

  static final RegExp _pUpiPath = RegExp(
      r"(?:UPI|IMPS|NEFT)[/\-](?:[A-Za-z0-9]{2,8}[/\-])*?[A-Za-z]{0,6}\d{9,}[/\-]\s*([^/]+?)\s*(?:[/]|\bon\b|\bvalue\b|\.\s|\.$|$)",
      caseSensitive: false);
  static final RegExp _pPayee =
      RegExp(r'payee\s+(.+?)\s+(?:for|on|ref|upi|via|vpa|rs|inr)\b', caseSensitive: false);
  static final RegExp _pSemi = RegExp(
      r"[;:]\s*([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,40}?)\s+(?:credited|debited)",
      caseSensitive: false);
  static final RegExp _pColonTo = RegExp(
      r"\bto:\s*([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,40}?)(?:\.\s|\.$|$|\s+(?:total|avl|bal|ref))",
      caseSensitive: false);
  static final RegExp _pSubjectReceived = RegExp(
      r"^\W*(.{3,50}?)\s+has received\b", caseSensitive: false);
  static final RegExp _pPayer = RegExp(
      r"^\W*([A-Za-z][A-Za-z.' ]{2,40}?)\s+(?:has\s+)?(?:paid|sent)\s+you\b",
      caseSensitive: false);
  static final RegExp _pBy = RegExp(
      r"\bby\s+([A-Z][A-Za-z0-9&.' ]{2,40}?)\s+(?:on\b|\d|$)");
  static final RegExp _pInfo = RegExp(
      r"\binfo\s*[:\-]\s*([A-Za-z][A-Za-z0-9&.'_\- ]{2,40}?)" + _stop,
      caseSensitive: false);
  static final RegExp _vpaAny =
      RegExp(r'([a-z0-9._\-]{3,})@[a-z]{1,}', caseSensitive: false);
  // Axis multi-line: "...09:43:27 IST\nSwiggy Limi\nAvl Limit..."
  static final RegExp _pAxisLine = RegExp(
      r'\d{2}[-/]\d{2}[-/]\d{2,4}\s+\d{2}:\d{2}(?::\d{2})?(?:\s*(?:IST|[AP]M))?\s*\n\s*([^\n]+)');
  // Axis single line: "debited from A/c no. XX1234 on MERCHANT ABC 02-12-2025 20:38"
  static final RegExp _pOnNameDate = RegExp(
      r"\bon\s+([A-Za-z][A-Za-z0-9 &.'\-]{2,40}?)\s+\d{2}[-/]\d{2}[-/]\d{2,4}");

  static final RegExp _pCapsAfterAmt = RegExp(
      r"\bdebit:?\s*(?:rs\.?|inr)\s*[0-9,.]+\s+([A-Za-z][A-Za-z0-9 &.'\-]{2,40}?)\s*(?:\bbal\b|\bblock\b|$)",
      caseSensitive: false);
  static final RegExp _pAch = RegExp(
      r"\bach\s*(?:dr|d)\b[^\n]*?/([A-Za-z][A-Za-z0-9 &'\-]{2,30}?)\.?\s*(?:bal\b|dispute|$)",
      caseSensitive: false);
  static final RegExp _pAchStar = RegExp(r"\bach\*([^*]{3,40}?)\*", caseSensitive: false);
  static final RegExp _pByDot = RegExp(r"\bby\.([A-Za-z][A-Za-z0-9 &.']{2,40}?)(?:-[A-Za-z]{2,6})?\s*$");
  static final RegExp _pOnNameDot = RegExp(
      r"\bon\s+([A-Za-z][A-Za-z0-9 &'\-]{2,30}?)\s*\.(?:\s|$)", caseSensitive: false);
  static final RegExp _pNeftCr = RegExp(
      r"\b(?:neft|rtgs|imps)\s*cr-[A-Za-z0-9]+-([^-]{3,40}?)-", caseSensitive: false);
  static final RegExp _pFund = RegExp(
      r"\b(?:in|into)\s+([A-Za-z][A-Za-z0-9 &.'\-]{3,50}?(?:fund|etf|scheme|plan)[A-Za-z0-9 \-]{0,12}?)\s+(?:has|is|was|on)\b",
      caseSensitive: false);
  static final RegExp _pFromAcct = RegExp(
      r"\bfrom\s+(?:a/?c(?:count)?\s*)?[xX*]+\d+/\s*([A-Za-z][A-Za-z0-9 &.'\-]{2,30}?)\s*(?:\(|$|\.)",
      caseSensitive: false);
  static final RegExp _pPaymentOn = RegExp(
      r"\bpayment on\s+([A-Za-z][A-Za-z0-9 &.'\-]{2,30}?)\s+using\b",
      caseSensitive: false);
  static final RegExp _pViaMandate = RegExp(
      r"\bfor\s+([A-Za-z][A-Za-z0-9&.'\-]{2,30}?)\s+via\s+e-?mandate\b",
      caseSensitive: false);
  static final RegExp _pSpentOnAt = RegExp(
      r"\b(?:spent|used|purchase|txn|transaction)\b[^\n]*?\bat\s+\.*([A-Za-z0-9][A-Za-z0-9 &.'*_\-]{1,40}?)\s*(?:\bon\b|\.\s|\.$|$|\bavl\b|\bbal\b|\d{2}[-/]\d{2})",
      caseSensitive: false);

  static final List<RegExp> _debitPayee = [
    _after(r'(?:trf|transfer(?:red)?|sent|paid|payment|pay)\s+to(?:\s+vpa)?'),
    _after(r'\bto(?:\s+vpa)?'),
    _after(r'\bat'),
    _after(r'\btowards'),
    _after(r'\bfor'),
  ];
  static final List<RegExp> _creditPayee = [
    _after(r'\bfrom(?:\s+vpa)?'),
    _after(r'\bby\.?'),
    _after(r'\bto(?:\s+vpa)?'),
  ];

  static const List<String> _badStart = [
    'a/c', 'ac ', 'acct', 'your', 'account', 'card', 'bank', 'you', 'the ', 'rs ', 'rs.',
    'inr', 'upi', 'vpa', 'imps', 'neft', 'rtgs', 'a ', 'an ', 'this', 'date', 'xx',
    'customer', 'sbi ', 'hdfc ', 'icici ', 'axis ', 'kotak ', 'debit', 'credit', 'ref ',
    'online', 'internet', 'mobile', 'net ', 'atm', 'pos', 'ecom', 'time', 'beneficiary',
    'applicable', 'standing', 's.i', 'manage', 'dispute', 'any ', 'unit', 'clearing', 'cash acceptor'
  ];

  static bool _badName(String c) {
    final l = c.toLowerCase().trim();
    if (l.length < 3 || l == 'merchant' || l == 'online') return true;
    if (RegExp(r'^\d{1,3}\s').hasMatch(l) || RegExp(r'^\d+(\.\d+)? units').hasMatch(l)) return true;
    if (RegExp(r'^[0-9 .\-/:]+$').hasMatch(l)) return true;
    if (RegExp(r'x{3,}').hasMatch(l)) return true;
    if (RegExp(r'^\d{1,2}[-/ ][a-z0-9]{2,9}[-/ ]\d{2,4}').hasMatch(l)) return true;
    for (final b in _badStart) {
      if (l == b.trim() || l.startsWith(b)) return true;
    }
    return false;
  }

  /// Turns a UPI handle like "swiggy.stores@ybl" into "swiggy stores".
  static String _vpaName(String h) {
    var n = h.toLowerCase().split('@').first;
    if (RegExp(r'^(paytmqr|paytm\.s)').hasMatch(n)) return 'Paytm Merchant';
    if (n.startsWith('phonepeqr')) return 'PhonePe Merchant';
    if (RegExp(r'^(q\d{6,}|bharatpe|bpay|gpay-\d|\d{8,})').hasMatch(n)) return '';
    n = n.replaceAll(RegExp(r'^(gpay|phonepe|ybl|paytm|credpay|cred\.club|billdesk|bbps)[\-_.]*'), '');
    n = n.replaceAll(RegExp(r'\d{5,}'), '');
    n = n.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
    n = n.replaceAll(RegExp(r'\d+$'), '').trim();
    return n.length < 3 ? '' : n;
  }

  static String _candidate(String c) {
    var s = c.trim();
    if (s.contains('@')) {
      final v = _vpaAny.firstMatch(s);
      s = v == null ? '' : _vpaName(v.group(0)!);
    }
    s = s.replaceAll(RegExp(r"[.\-_/ ]+$"), '');
    s = s.replaceAll(RegExp(r'^(?:mr|mrs|ms|shri|smt|m/s)\.?\s+', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s+(?:ref|refno|upi|on|via)$', caseSensitive: false), '');
    return s.trim();
  }

  static String _payee(String main, bool expense, String raw) {
    final tries = <String? Function()>[];
    String? m1(RegExp r, [int g = 1, String? src]) {
      final m = r.firstMatch(src ?? main);
      return m?.group(g);
    }

    main = main
        .replaceAll(RegExp(r'\.\.+(?=[A-Za-z])'), ' ')
        .replaceAll(RegExp(r'@UPI_', caseSensitive: false), ' to ');
    final lm = main.toLowerCase();
    if (RegExp(r'cash deposit|deposited in cash|cash .{0,12}deposited|\bcdm\b|cash acceptor').hasMatch(lm)) {
      return 'Cash Deposit';
    }
    if (lm.contains('apay wallet')) return 'Amazon Pay';
    tries.add(() => m1(_pUpiPath));
    tries.add(() => m1(_pNeftCr));
    tries.add(() => m1(_pAchStar));
    if (!expense) tries.add(() => m1(_pByDot));
    if (expense && RegExp(r'\b(?:spent|used)\b').hasMatch(lm)) tries.add(() => m1(_pOnNameDot));
    tries.add(() => m1(_pViaMandate));
    tries.add(() => m1(_pPaymentOn));
    tries.add(() => m1(_pFund));
    if (!expense) tries.add(() => m1(_pFromAcct));
    if (expense) {
      tries.add(() => m1(_pSpentOnAt));
      tries.add(() => m1(_pCapsAfterAmt));
      tries.add(() => m1(_pAch));
      tries.add(() => m1(_pAxisLine, 1, raw));
      tries.add(() => m1(_pOnNameDate));
    }
    if (expense) {
      tries.add(() => m1(_pPayee));
      tries.add(() => m1(_pSemi));
      tries.add(() => m1(_pColonTo));
      tries.add(() => m1(_pSubjectReceived));
    } else {
      tries.add(() => m1(_pPayer));
      tries.add(() => m1(_pSemi));
    }
    tries.add(() => m1(_pInfo));
    for (final r in (expense ? _debitPayee : _creditPayee)) {
      tries.add(() {
        for (final m in r.allMatches(main)) {
          final c = _candidate(m.group(1)!);
          if (!_badName(c)) return c;
        }
        return null;
      });
    }
    if (!expense) tries.add(() => m1(_pBy));
    for (final t in tries) {
      final raw = t();
      if (raw == null) continue;
      final c = _candidate(raw);
      if (!_badName(c)) return c;
    }
    // any UPI handle in the text
    for (final m in _vpaAny.allMatches(main)) {
      final c = _vpaName(m.group(0)!);
      if (!_badName(c)) return c;
    }
    return '';
  }

  /// Used when the message does not name a payee. Never the bank's name.
  static String _fallback(String l, bool expense) {
    if (RegExp(r'\batm\b|cash wdl|cash withdrawal|withdrawn').hasMatch(l) && !l.contains('upi')) {
      return 'ATM Withdrawal';
    }
    if (RegExp(r'cash deposit|deposited in cash|cash .{0,12}deposited|\bcdm\b|cash acceptor').hasMatch(l)) {
      return 'Cash Deposit';
    }
    if (l.contains('upi')) return expense ? 'UPI Payment' : 'UPI Received';
    if (l.contains('neft') || l.contains('imps') || l.contains('rtgs')) {
      return expense ? 'Bank Transfer' : 'Bank Transfer In';
    }
    if (l.contains('card')) return expense ? 'Card Payment' : 'Card Refund';
    return expense ? 'Bank Debit' : 'Bank Credit';
  }

  static String _channel(String l) {
    if (RegExp(r'\bupi\b|vpa|@[a-z]{2,}').hasMatch(l)) return 'upi';
    if (l.contains('imps')) return 'imps';
    if (l.contains('neft')) return 'neft';
    if (l.contains('rtgs')) return 'rtgs';
    if (RegExp(r'\batm\b|cash wdl|cash withdrawal').hasMatch(l)) return 'atm';
    if (RegExp(r'\bnach\b|\becs\b|mandate|autopay|auto pay|standing instruction').hasMatch(l)) return 'ach';
    if (RegExp(r'\bpos\b|debit card|credit card|card').hasMatch(l)) return 'card';
    return 'other';
  }

  // ------------------------------------------------------------------- bills

  static final RegExp _due = RegExp(
      r'\b(due date|due on|due by|due amount|amount due|payment due|bill due|is due|are due|overdue|minimum due|min due|total due|total amount due|new bill|bill alert|bill generated|bill of)\b');
  static final RegExp _dueDate = RegExp(
      r'due.{0,25}?(\d{1,2})[-/ ]([a-z]{3,9}|\d{1,2})[-/ ,]*(\d{2,4})',
      caseSensitive: false);
  static const Map<String, int> _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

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

  // ------------------------------------------------------------------ entry

  /// [label] is the cleaned-up sender (bank / app) used when nothing better exists.
  /// Returns null for messages that are not a payment (OTP, promo, reminder...).
  static Parsed? parse(String body, String label, {String sender = ''}) {
    final t = _normalize(body);
    if (t.isEmpty) return null;
    final l = t.toLowerCase();

    final core = _core(t);
    final cl = core.toLowerCase();

    // Bills / dues first: "due by", "bill of Rs" with no payment having happened.
    final dueHit = _due.hasMatch(l);
    final dir = _direction(core);
    final paidAlready = RegExp(r'\b(debited|credited|spent|paid|received|sent)\b')
        .hasMatch(cl.replaceAll(RegExp(r'if paid|already paid|ignore if'), ''));
    if (dueHit && (!paidAlready || dir == null)) {
      final a = _amount(core, l);
      if (a == null || _failed.hasMatch(l)) return null;
      return Parsed(
        amount: a,
        expense: true,
        merchant: label,
        account: _account(t),
        category: 'Bills',
        isBill: true,
        dueTs: _parseDue(l),
        channel: 'other',
      );
    }

    if (_ignore(l)) return null;
    if (dir == null) return null;

    final amount = _amount(core, l);
    if (amount == null || amount <= 0) return null;

    final expense = dir;
    final account = _account(t);
    double? balance;
    var balanceIsLimit = false;
    final lm = _lim.firstMatch(t);
    final bm = _bal.firstMatch(t);
    if (lm != null) {
      balance = _num(lm.group(1)!);
      balanceIsLimit = balance != null;
    } else if (bm != null) {
      balance = _num(bm.group(1)!);
    }

    final isCard = RegExp(r'credit card|bobcard|credit crd|cardmember').hasMatch(l) ||
        (lm != null && !RegExp(r'debit card').hasMatch(l));
    final kind = isCard
        ? 'card'
        : (RegExp(r'wallet|apay balance|prepaid').hasMatch(l) ? 'wallet' : 'bank');

    var merchant = _payee(core, expense, _plain(body).replaceAll('\r', ''));
    final tidy = _tidy(merchant);
    merchant = tidy.isEmpty ? _fallback(l, expense) : tidy;

    return Parsed(
      amount: amount,
      expense: expense,
      merchant: merchant,
      account: account,
      category: categorize(merchant, cl, expense),
      balance: balance,
      balanceIsLimit: balanceIsLimit,
      kind: kind,
      channel: _channel(l),
    );
  }

  // ------------------------------------------------------------- categories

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
      'fast food', 'foods', 'dosa', 'idly', 'briyani', 'biriyani', 'chaat',
      'kitchen', 'dhaba', 'eatery', 'sandwich', 'chai', 'brew', 'bistro'
    ],
    'Hospital & medicines': [
      'pharmacy', 'apollo', 'hospital', 'medplus', 'clinic', 'pharmeasy',
      '1mg', 'medical', 'medicals', 'diagnostic', 'lab', 'dental', 'doctor', 'drug',
      'chemist', 'scan', 'eye care', 'optical', 'netmeds', 'health'
    ],
    'Groceries': [
      'bigbasket', 'blinkit', 'zepto', 'grocery', 'dmart', 'supermarket',
      'instamart', 'reliance fresh', 'more retail', 'provision', 'milk',
      'vegetable', 'fruits', 'stores', 'market', 'kirana', 'general store',
      'vegetables', 'departmental', 'fresh', 'big bazaar', 'spencer'
    ],
    'Transport': [
      'uber', 'ola', 'rapido', 'irctc', 'redbus', 'fastag', 'metro',
      'parking', 'tnstc', 'ksrtc', 'bus', 'namma yatri', 'toll'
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
      'fashion', 'mall', 'digital gold', 'jewel', 'gold'
    ],
    'Bills': [
      'electricity', 'tneb', 'tangedco', 'bescom', 'bsnl', 'airtel', 'jio',
      'vodafone', 'recharge', 'broadband', 'gas', 'water', 'dth', 'tata sky',
      'tatasky', 'postpaid', 'insurance', 'lic', 'act fibernet', 'bill',
      'tata play', 'sun direct', 'fibernet'
    ],
    'Entertainment': [
      'netflix', 'hotstar', 'spotify', 'prime video', 'bookmyshow', 'youtube',
      'sonyliv', 'zee5', 'gaming', 'cinema', 'pvr', 'inox', 'apple.com',
      'google play', 'jiocinema'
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
    'EMI & Loans': ['emi', 'loan', 'bajaj finance', 'finserv', 'loan recovery'],
    'Investments': [
      'zerodha', 'groww', 'mutual fund', 'sip', 'upstox', 'coin', 'nps',
      'ppf', 'smallcase', 'nippon', 'securities', 'clearing'
    ],
  };

  static const Set<String> _generic = {
    'UPI Payment', 'UPI Received', 'Bank Transfer', 'Bank Transfer In',
    'Card Payment', 'Card Refund', 'Bank Debit', 'Bank Credit',
    'ATM Withdrawal', 'Cash Deposit', 'Paytm Merchant'
  };

  /// True when [name] is one of the placeholders used when no payee was found.
  static bool isGeneric(String name) => _generic.contains(name);

  static String categorize(String merchant, String bodyLower, bool expense) {
    final m = merchant.toLowerCase();
    if (!expense) {
      if (bodyLower.contains('refund') ||
          bodyLower.contains('reversal') ||
          bodyLower.contains('reversed')) {
        return 'Refund';
      }
      return 'Income';
    }
    if (merchant == 'ATM Withdrawal' ||
        (bodyLower.contains('atm') && bodyLower.contains('withdraw'))) {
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
    // Merchant text gave nothing: try distinctive brand words in the message.
    const genericWords = {
      'credit card', 'mobile', 'office', 'hotel', 'school', 'college', 'books',
      'store', 'insurance', 'loan', 'water', 'coffee', 'health', 'market', 'gold',
      'kitchen', 'stores', 'fresh', 'fuel', 'mart', 'bill'
    };
    for (final e in _rules.entries) {
      for (final k in e.value) {
        if (k.length >= 5 && !genericWords.contains(k) && bodyLower.contains(k)) {
          return e.key;
        }
      }
    }
    // A person-to-person payment (merchant looks like a personal name).
    if (!isGeneric(merchant) &&
        RegExp(r'^[A-Za-z.]+( [A-Za-z.]+){0,3}$').hasMatch(merchant) &&
        !RegExp(r'\b(private|pvt|ltd|limited|ventures|enterprises|traders|agencies|solutions|services|technologies|industries|corporation|company|shop|center|centre|house|works|stores?|bank|india|fund|finance|payments?)\b',
                caseSensitive: false)
            .hasMatch(merchant) &&
        (bodyLower.contains('upi') || bodyLower.contains('imps'))) {
      return 'People';
    }
    return 'Others';
  }

  // ------------------------------------------------------------- sender maps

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
    'barodabank': 'Bank of Baroda', 'canara': 'Canara', 'union': 'Union Bank',
    'idfc': 'IDFC First', 'yesbnk': 'Yes Bank', 'yesbank': 'Yes Bank',
    'indus': 'IndusInd', 'federal': 'Federal', 'fedbnk': 'Federal',
    'kvb': 'KVB', 'karur': 'KVB', 'tmb': 'TMB', 'tnmb': 'TMB',
    'boi': 'BOI', 'cbi': 'Central Bank', 'idbi': 'IDBI', 'rbl': 'RBL',
    'paytm': 'Paytm', 'epfo': 'EPFO', 'ippb': 'India Post', 'airtel': 'Airtel',
    'sibank': 'South Indian Bank', 'sib': 'South Indian Bank',
    'cub': 'City Union', 'cityunion': 'City Union', 'aubank': 'AU Bank',
    'ausfb': 'AU Bank', 'stanch': 'Standard Chartered', 'scbank': 'Standard Chartered',
    'hsbc': 'HSBC', 'indianbk': 'Indian Bank', 'indbnk': 'Indian Bank',
    'uco': 'UCO', 'bandhan': 'Bandhan', 'dhanlaxmi': 'Dhanlaxmi',
    'equitas': 'Equitas', 'saraswat': 'Saraswat', 'ubi': 'Union Bank',
    'bobcrd': 'BOB Card', 'sbicrd': 'SBI Card', 'scapia': 'Scapia',
  };

  /// "VM-HDFCBK" -> "HDFC". Empty when the sender is not a known bank.
  static String bankName(String sender) {
    final s = sender.toLowerCase();
    for (final e in _banks.entries) {
      if (s.contains(e.key)) return e.value;
    }
    return '';
  }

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
