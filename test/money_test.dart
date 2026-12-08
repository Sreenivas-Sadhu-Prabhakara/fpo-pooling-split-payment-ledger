import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/domain/money.dart';

void main() {
  group('parseFixed', () {
    final cases = <(String, int, int?)>[
      ('12.5', 3, 12500),
      ('12', 3, 12000),
      ('.5', 3, 500),
      ('1,250.125', 3, 1250125),
      (' 7 ', 2, 700),
      ('0', 2, 0),
      ('', 2, null),
      ('.', 2, null),
      ('1.2.3', 2, null),
      ('-5', 2, null),
      ('12a', 2, null),
      ('1.234', 2, null), // more decimals than allowed: refused, not rounded
    ];
    for (final (raw, decimals, want) in cases) {
      test('"$raw" at $decimals decimals → $want', () {
        expect(parseFixed(raw, decimals), want);
      });
    }
  });

  test('parseMoney accepts a currency symbol and caps the size', () {
    expect(parseMoney('₹1,200.50'), 120050);
    expect(parseMoney('₱99'), 9900);
    expect(parseMoney('100000000000000'), isNull);
  });

  test('parsePercent caps at 100%', () {
    expect(parsePercent('14'), 1400);
    expect(parsePercent('14.25%'), 1425);
    expect(parsePercent('100'), 10000);
    expect(parsePercent('100.01'), isNull);
  });

  test('parseKg reads grams', () {
    expect(parseKg('52.5'), 52500);
    expect(parseKg('0.001'), 1);
    expect(parseKg('1.0001'), isNull);
  });

  test('formatMoney groups by currency and drops .00', () {
    expect(formatMoney(123456750, Currency.inr), '₹12,34,567.50');
    expect(formatMoney(123456750, Currency.php), '₱1,234,567.50');
    expect(formatMoney(20000, Currency.inr), '₹200');
    expect(formatMoney(-5, Currency.inr), '-₹0.05');
  });

  test('formatKg and formatPercent trim trailing zeros', () {
    expect(formatKg(1250500), '1,250.5 kg');
    expect(formatKg(750), '0.75 kg');
    expect(formatKg(52000), '52 kg');
    expect(formatPercent(1450), '14.5%');
    expect(formatPercent(1425), '14.25%');
    expect(formatPercent(1400), '14%');
  });

  test('roundDiv rounds half up and survives huge products', () {
    expect(roundDiv(BigInt.from(5), BigInt.from(2)), 3);
    expect(roundDiv(BigInt.from(4), BigInt.from(3)), 1);
    expect(applyBasisPoints(12345, 150), 185); // 185.175 → 185
    expect(applyBasisPoints(10000, 50), 50);
    // 10^11 paise × 10^13 units would overflow int64 without BigInt.
    final big = BigInt.from(100000000000) * BigInt.from(10000000000000);
    expect(roundDiv(big, BigInt.from(10000000000000)), 100000000000);
  });
}
