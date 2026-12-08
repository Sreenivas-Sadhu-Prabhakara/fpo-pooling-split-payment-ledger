/// Money, weight and percentage handling.
///
/// Every amount is a whole number of **minor units** in an `int` — paise for
/// Indian rupees, centavos for Philippine pesos. Weights are whole **grams**
/// and percentages are whole **basis points** (1% = 100). Nothing in the book
/// is ever a `double`, so adding up a season of deposits and payouts cannot
/// drift by a fraction of a paise or a gram.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Last three digits, then groups of two: `12,34,567`.
  indian,

  /// Groups of three: `1,234,567`.
  western,
}

/// The two currencies the ledger supports. Both have 100 minor units.
enum Currency {
  inr('INR', '₹', DigitGrouping.indian),
  php('PHP', '₱', DigitGrouping.western);

  const Currency(this.code, this.symbol, this.grouping);

  final String code;
  final String symbol;
  final DigitGrouping grouping;

  /// Parses a stored currency code, falling back to [Currency.inr].
  static Currency fromCode(String? code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return Currency.inr;
  }
}

/// The largest amount one line may carry: 100 crore rupees / 1 billion pesos.
/// A typo guard, not a business rule.
const int maxAmountMinor = 100000000000;

/// The heaviest single deposit or lot: 10,000 tonnes, in grams.
const int maxGrams = 10000000000;

/// Groups [digits] (a string of `0`-`9` only) according to [grouping].
String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > 0) {
    final start = end - size < 0 ? 0 : end - size;
    out.insert(0, digits.substring(start, end));
    end = start;
  }
  return out.join(',');
}

/// `₹12,34,567.50`, `₱1,234,567.50`, `-₹200`. Whole amounts drop the `.00`.
String formatMoney(int minor, Currency currency) {
  final negative = minor < 0;
  final abs = minor.abs();
  final whole = groupDigits((abs ~/ 100).toString(), currency.grouping);
  final cents = abs % 100;
  final frac = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}${currency.symbol}$whole$frac';
}

/// `1,250.5 kg`, `0.75 kg`. Trailing zeros of the grams are dropped.
String formatKg(int grams) {
  final negative = grams < 0;
  final abs = grams.abs();
  final whole = groupDigits((abs ~/ 1000).toString(), DigitGrouping.western);
  var frac = (abs % 1000).toString().padLeft(3, '0');
  while (frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return '${negative ? '-' : ''}$whole${frac.isEmpty ? '' : '.$frac'} kg';
}

/// `14.5%` from 1450 basis points.
String formatPercent(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final rest = basisPoints % 100;
  if (rest == 0) return '$whole%';
  final frac = rest.toString().padLeft(2, '0').replaceAll(RegExp(r'0$'), '');
  return '$whole.$frac%';
}

/// Reads a non-negative decimal typed by a person into an integer scaled by
/// 10^[decimals]: `parseFixed('12.5', 3)` is 12500.
///
/// Accepts digit-group commas and surrounding spaces. Returns null for
/// anything else — a second decimal point, letters, a minus sign, or more
/// decimal places than [decimals] — rather than guessing.
int? parseFixed(String raw, int decimals) {
  final text = raw.trim().replaceAll(',', '');
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(text);
  if (match == null) return null;
  final whole = match.group(1) ?? '';
  final frac = match.group(2) ?? '';
  if (whole.isEmpty && frac.isEmpty) return null;
  if (frac.length > decimals) return null;
  if (whole.length > 15) return null;
  var scale = 1;
  for (var i = 0; i < decimals; i++) {
    scale *= 10;
  }
  final w = whole.isEmpty ? 0 : int.parse(whole);
  final f = frac.isEmpty ? 0 : int.parse(frac.padRight(decimals, '0'));
  return w * scale + f;
}

/// Money typed as `1,200` or `1200.50`, in minor units.
int? parseMoney(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'^[₹₱]'), '');
  final v = parseFixed(cleaned, 2);
  if (v == null || v > maxAmountMinor) return null;
  return v;
}

/// Kilograms typed as `52.5`, in grams.
int? parseKg(String raw) {
  final v = parseFixed(raw, 3);
  if (v == null || v > maxGrams) return null;
  return v;
}

/// A percentage typed as `14` or `14.25`, in basis points, at most 100%.
int? parsePercent(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'%$'), '');
  final v = parseFixed(cleaned, 2);
  if (v == null || v > 10000) return null;
  return v;
}

/// `numerator / denominator`, rounded half away from zero, for non-negative
/// operands. Uses [BigInt] for the product so a large sale times a large
/// weight cannot overflow 64 bits.
int roundDiv(BigInt numerator, BigInt denominator) {
  assert(denominator > BigInt.zero);
  final q = numerator ~/ denominator;
  final r = numerator.remainder(denominator);
  return (r * BigInt.two >= denominator ? q + BigInt.one : q).toInt();
}

/// [amount] × [basisPoints] / 10000, rounded half up.
int applyBasisPoints(int amount, int basisPoints) => roundDiv(
  BigInt.from(amount) * BigInt.from(basisPoints),
  BigInt.from(10000),
);
