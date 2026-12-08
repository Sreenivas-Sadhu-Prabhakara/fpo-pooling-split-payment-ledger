import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/domain/pooling.dart';

void main() {
  group('splitByLargestRemainder', () {
    test('always sums to the total', () {
      final cases = <(int, List<int>)>[
        (100, [1, 1, 1]),
        (1, [1, 1, 1]),
        (0, [5, 7]),
        (999999, [3, 7, 11, 13]),
        (10, [1]),
        (7, [0, 1, 0]),
      ];
      for (final (total, weights) in cases) {
        final parts = splitByLargestRemainder(total, weights);
        expect(parts.fold<int>(0, (a, b) => a + b), total, reason: '$weights');
        expect(parts, hasLength(weights.length));
      }
    });

    test('leftover paise go to the largest fractions, earliest on a tie', () {
      expect(splitByLargestRemainder(100, [1, 1, 1]), [34, 33, 33]);
      expect(splitByLargestRemainder(2, [1, 1, 1]), [1, 1, 0]);
      // 10 × 2/7 = 2.857, 10 × 5/7 = 7.142 → the first gets the spare.
      expect(splitByLargestRemainder(10, [2, 5]), [3, 7]);
    });

    test('a zero weight gets nothing', () {
      expect(splitByLargestRemainder(100, [0, 3, 1]), [0, 75, 25]);
    });

    test('bad inputs are rejected', () {
      expect(() => splitByLargestRemainder(10, [0, 0]), throwsArgumentError);
      expect(() => splitByLargestRemainder(-1, [1]), throwsArgumentError);
      expect(() => splitByLargestRemainder(10, [1, -1]), throwsArgumentError);
    });

    test('huge sale × huge weight does not overflow', () {
      final parts = splitByLargestRemainder(100000000000, [
        9000000000000,
        1000000000000,
      ]);
      expect(parts, [90000000000, 10000000000]);
    });
  });

  group('CostLine', () {
    test('flat and percentage amounts', () {
      const flat = CostLine(
        label: 'Transport',
        kind: CostKind.flat,
        value: 150000,
      );
      const pct = CostLine(
        label: 'Commission',
        kind: CostKind.percentOfSale,
        value: 150,
      );
      expect(flat.amountOn(9999999), 150000);
      expect(pct.amountOn(1000000), 15000);
      expect(CostLine.fromJson(pct.toJson())!.value, 150);
      expect(
        CostLine.fromJson({'label': 'x', 'kind': 'nope', 'value': 1}),
        isNull,
      );
    });
  });

  group('settle', () {
    const contributions = [
      Contribution(depositId: 'd1', memberId: 'm1', units: 100000 * 1000),
      Contribution(depositId: 'd2', memberId: 'm2', units: 50000 * 950),
      Contribution(depositId: 'd3', memberId: 'm1', units: 25000 * 1000),
    ];

    test('a worked example: net split by units, reconciles to the paisa', () {
      // Sale ₹40,000; transport ₹1,500 flat; commission 1.5%.
      final s = settle(
        grossMinor: 4000000,
        costs: const [
          CostLine(label: 'Transport', kind: CostKind.flat, value: 150000),
          CostLine(
            label: 'Commission',
            kind: CostKind.percentOfSale,
            value: 150,
          ),
        ],
        contributions: contributions,
      );
      expect(s.costAmounts, [150000, 60000]);
      expect(s.netMinor, 3790000);
      // Units: 100,000,000 + 47,500,000 + 25,000,000 = 172,500,000.
      // d1 = 3,790,000 × 100/172.5 = 2,197,101.449 → 2,197,101 (+1 spare)
      // d2 = 3,790,000 × 47.5/172.5 = 1,043,623.188 → 1,043,623
      // d3 = 3,790,000 × 25/172.5  =   549,275.362 →   549,275
      // Floors sum to 3,789,999; the one spare paisa goes to the largest
      // fraction, .449 (d1).
      expect(s.allocations.map((a) => a.amount), [2197102, 1043623, 549275]);
      expect(s.allocations.fold<int>(0, (a, b) => a + b.amount), s.netMinor);
      expect(s.perMember, {'m1': 2197102 + 549275, 'm2': 1043623});
      expect(s.totalUnits, 172500000);
    });

    test('no costs: everything goes to members', () {
      final s = settle(
        grossMinor: 300,
        costs: const [],
        contributions: const [
          Contribution(depositId: 'a', memberId: 'x', units: 1),
          Contribution(depositId: 'b', memberId: 'y', units: 2),
        ],
      );
      expect(s.allocations.map((a) => a.amount), [100, 200]);
    });

    test('costs equal to the sale leave zero to split', () {
      final s = settle(
        grossMinor: 1000,
        costs: const [CostLine(label: 'x', kind: CostKind.flat, value: 1000)],
        contributions: contributions,
      );
      expect(s.netMinor, 0);
      expect(s.allocations.every((a) => a.amount == 0), isTrue);
    });

    test('refusals', () {
      expect(
        () =>
            settle(grossMinor: 1000, costs: const [], contributions: const []),
        throwsA(isA<SettlementException>()),
      );
      expect(
        () => settle(
          grossMinor: 0,
          costs: const [],
          contributions: contributions,
        ),
        throwsA(isA<SettlementException>()),
      );
      expect(
        () => settle(
          grossMinor: 1000,
          costs: const [CostLine(label: 'x', kind: CostKind.flat, value: 1001)],
          contributions: contributions,
        ),
        throwsA(
          isA<SettlementException>().having(
            (e) => e.message,
            'message',
            contains('more than the sale'),
          ),
        ),
      );
      expect(
        () => settle(
          grossMinor: 1000,
          costs: const [],
          contributions: const [
            Contribution(depositId: 'a', memberId: 'x', units: 0),
          ],
        ),
        throwsA(isA<SettlementException>()),
      );
    });
  });
}
