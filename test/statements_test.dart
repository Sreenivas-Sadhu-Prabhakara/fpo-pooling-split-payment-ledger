import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/domain/book.dart';
import 'package:fpo_pool_ledger/domain/statements.dart';

import 'book_test.dart' show seeded, sale, t0;

void main() {
  Book sold() {
    var n = 0;
    return seeded()
        .copyWith(centreName: 'Kaveri FPO')
        .createLot(
          id: 'L1',
          code: 'PADDY-OCT',
          depositIds: ['d1', 'd2', 'd3'],
          at: t0,
        )
        .settleLot(
          lotId: 'L1',
          sale: sale,
          at: t0.add(const Duration(days: 3)),
          newEntryId: () => 'e${n++}',
        );
  }

  test('passbook lists deposits then money with a running balance', () {
    final b = sold().recordPayment(
      id: 'p1',
      memberId: 'm2',
      amount: 100000,
      at: t0.add(const Duration(days: 4)),
      note: 'Cash',
    );
    final lines = passbookFor(b, 'm2');
    expect(lines.map((l) => l.deposit != null), [true, true, false, false]);
    final payout = lines[2].balanceAfter;
    expect(payout, greaterThan(0));
    expect(lines[3].balanceAfter, payout - 100000);
    expect(lines.last.balanceAfter, b.balanceFor('m2'));
    expect(lines[1].description, contains('40 kg Maize'));
    expect(lines[0].description, contains('→ 48.256 kg at 14%'));
  });

  test('passbook text names the member and the balance', () {
    final text = passbookText(sold(), 'm1');
    expect(text, startsWith('Kaveri FPO'));
    expect(text, contains('Member: Lakshmi (F-101)'));
    expect(text, contains('Deposited: 125 kg gross, 125 kg after moisture'));
    expect(text, contains('Due to member: ₹'));
    expect(passbookText(sold(), 'nobody'), isEmpty);
  });

  test('settlement sheet shows sale, costs, net and every member', () {
    final text = settlementText(sold(), 'L1');
    expect(text, contains('Lot PADDY-OCT (Paddy)'));
    expect(text, contains('Sri Rama Rice Mill'));
    expect(text, contains('Invoice: INV-2026-044'));
    expect(text, contains('Sale amount: ₹40,000'));
    expect(text, contains('less Transport: ₹1,500'));
    expect(text, contains('less Commission: ₹600'));
    expect(text, contains('Net to members: ₹37,900'));
    // The worked example on the explainer site, to the paisa.
    expect(text, contains('Lakshmi: 125 kg → ₹27,730.11'));
    expect(text, contains('Ravi: 48.256 kg → ₹10,169.89'));
    expect(settlementText(seeded(), 'L1'), isEmpty);
  });

  test('deposits CSV carries the frozen figures and each share', () {
    final csv = depositsCsv(sold()).split('\n');
    expect(csv.first, startsWith('date,member,member_no,commodity,gross_kg'));
    expect(csv.first, endsWith('share_inr'));
    expect(csv, hasLength(5));
    expect(
      csv[2],
      contains('Ravi,,Paddy,50.000,17.00,B,950,14.00,48.256,PADDY-OCT,'),
    );
    expect(csv[4], endsWith('Maize,40.000,13.00,A,1000,14.00,40.000,,'));
  });

  test('passbook CSV signs the amounts and defuses formulas', () {
    final b = sold().recordAdvance(
      id: 'a1',
      memberId: 'm1',
      amount: 2550,
      at: t0,
      note: '=HYPERLINK()',
    );
    final csv = passbookCsv(b);
    expect(csv, contains('advance,-25.50,,\'=HYPERLINK()'));
    expect(csv, contains(',payout,'));
  });
}
