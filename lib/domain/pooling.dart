/// Splitting a pooled lot's sale proceeds back to the members who filled it.
///
///     net proceeds = sale amount − shared costs
///     member share = net × (member's contribution units ÷ lot's units)
///
/// Shares are worked out per deposit in whole paise/centavos with the
/// **largest-remainder method**: everyone gets the floor of their exact share,
/// and the few paise left over go one each to the deposits with the largest
/// fractions (earliest deposit first on a tie). The shares therefore always
/// add up to the net proceeds exactly — no paise is created or lost, which is
/// what makes the settlement reconcilable against the bank credit.
library;

import 'money.dart';

/// How a shared cost is charged against the sale.
enum CostKind {
  /// A fixed amount in minor units — a transport bill, a loading charge.
  flat,

  /// A share of the gross sale in basis points — a commission, a market fee.
  percentOfSale,
}

/// One shared cost deducted from the sale before the split.
class CostLine {
  const CostLine({
    required this.label,
    required this.kind,
    required this.value,
  });

  final String label;
  final CostKind kind;

  /// Minor units for [CostKind.flat], basis points for
  /// [CostKind.percentOfSale].
  final int value;

  /// What this line takes out of a sale of [grossMinor], rounded half up.
  int amountOn(int grossMinor) => switch (kind) {
    CostKind.flat => value,
    CostKind.percentOfSale => applyBasisPoints(grossMinor, value),
  };

  Map<String, Object?> toJson() => {
    'label': label,
    'kind': kind.name,
    'value': value,
  };

  static CostLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final label = json['label'];
    final kind = json['kind'];
    final value = json['value'];
    if (label is! String || kind is! String || value is! int || value < 0) {
      return null;
    }
    final k = CostKind.values.where((c) => c.name == kind).firstOrNull;
    if (k == null) return null;
    return CostLine(label: label, kind: k, value: value);
  }
}

/// One deposit's claim on the pool.
class Contribution {
  const Contribution({
    required this.depositId,
    required this.memberId,
    required this.units,
  });

  final String depositId;
  final String memberId;
  final int units;
}

/// One deposit's share of the net proceeds.
class Allocation {
  const Allocation({
    required this.depositId,
    required this.memberId,
    required this.units,
    required this.amount,
  });

  final String depositId;
  final String memberId;
  final int units;
  final int amount;

  Map<String, Object?> toJson() => {
    'depositId': depositId,
    'memberId': memberId,
    'units': units,
    'amount': amount,
  };

  static Allocation? fromJson(Object? json) {
    if (json is! Map) return null;
    final d = json['depositId'];
    final m = json['memberId'];
    final u = json['units'];
    final a = json['amount'];
    if (d is! String || m is! String || u is! int || a is! int) return null;
    return Allocation(depositId: d, memberId: m, units: u, amount: a);
  }
}

/// Why a lot cannot be settled with the figures given.
class SettlementException implements Exception {
  const SettlementException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The worked-out split of one sale.
class Settlement {
  const Settlement({
    required this.grossMinor,
    required this.costs,
    required this.costAmounts,
    required this.allocations,
  });

  final int grossMinor;
  final List<CostLine> costs;

  /// The amount each of [costs] took, in the same order.
  final List<int> costAmounts;

  /// One per deposit, in the order the contributions were given.
  final List<Allocation> allocations;

  int get totalCosts => costAmounts.fold(0, (a, b) => a + b);
  int get netMinor => grossMinor - totalCosts;
  int get totalUnits => allocations.fold(0, (a, b) => a + b.units);

  /// Member id → total paid for all their deposits in the lot, in the order
  /// each member first appears.
  Map<String, int> get perMember {
    final out = <String, int>{};
    for (final a in allocations) {
      out[a.memberId] = (out[a.memberId] ?? 0) + a.amount;
    }
    return out;
  }
}

/// Splits [total] in proportion to [weights] so the parts sum to [total]
/// exactly. Leftover units go to the largest fractional remainders; ties go to
/// the earlier index. All weights zero is an error, since nothing earned a
/// share.
List<int> splitByLargestRemainder(int total, List<int> weights) {
  if (total < 0) throw ArgumentError.value(total, 'total', 'negative');
  if (weights.any((w) => w < 0)) {
    throw ArgumentError.value(weights, 'weights', 'negative weight');
  }
  final sum = weights.fold<int>(0, (a, b) => a + b);
  if (sum == 0) throw ArgumentError.value(weights, 'weights', 'all zero');

  final t = BigInt.from(total);
  final s = BigInt.from(sum);
  final parts = <int>[];
  final remainders = <BigInt>[];
  var given = 0;
  for (final w in weights) {
    final exact = t * BigInt.from(w);
    final floor = exact ~/ s;
    parts.add(floor.toInt());
    remainders.add(exact - floor * s);
    given += floor.toInt();
  }

  final order = List<int>.generate(weights.length, (i) => i)
    ..sort((a, b) {
      final byRemainder = remainders[b].compareTo(remainders[a]);
      return byRemainder != 0 ? byRemainder : a.compareTo(b);
    });
  var left = total - given;
  for (final i in order) {
    if (left == 0) break;
    parts[i]++;
    left--;
  }
  return parts;
}

/// Works out the split of a sale of [grossMinor] less [costs] over
/// [contributions].
///
/// Refuses, with a reason, a lot with no deposits or no contribution units, a
/// sale of zero, and costs larger than the sale: a loss has to be decided by
/// the board, not spread silently by an app.
Settlement settle({
  required int grossMinor,
  required List<CostLine> costs,
  required List<Contribution> contributions,
}) {
  if (contributions.isEmpty) {
    throw const SettlementException('The lot has no deposits in it.');
  }
  if (grossMinor <= 0) {
    throw const SettlementException('Enter what the buyer paid for the lot.');
  }
  if (grossMinor > maxAmountMinor) {
    throw const SettlementException('That sale amount is too large.');
  }
  final costAmounts = [for (final c in costs) c.amountOn(grossMinor)];
  final totalCosts = costAmounts.fold(0, (a, b) => a + b);
  if (totalCosts > grossMinor) {
    throw const SettlementException(
      'The shared costs are more than the sale. Settle a loss outside the '
      'app, with the board’s decision on record.',
    );
  }
  final weights = [for (final c in contributions) c.units];
  if (weights.fold<int>(0, (a, b) => a + b) == 0) {
    throw const SettlementException(
      'No deposit in the lot carries any weight after grading.',
    );
  }
  final amounts = splitByLargestRemainder(grossMinor - totalCosts, weights);
  return Settlement(
    grossMinor: grossMinor,
    costs: List.unmodifiable(costs),
    costAmounts: List.unmodifiable(costAmounts),
    allocations: List.unmodifiable([
      for (var i = 0; i < contributions.length; i++)
        Allocation(
          depositId: contributions[i].depositId,
          memberId: contributions[i].memberId,
          units: contributions[i].units,
          amount: amounts[i],
        ),
    ]),
  );
}
