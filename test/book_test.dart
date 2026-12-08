import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/domain/book.dart';
import 'package:fpo_pool_ledger/domain/money.dart';
import 'package:fpo_pool_ledger/domain/pooling.dart';
import 'package:fpo_pool_ledger/domain/quality.dart';

final t0 = DateTime(2026, 10, 1, 9);

AssessedDeposit assess(
  String name,
  String kg,
  String moisture,
  String grade, {
  String crop = 'Paddy',
}) {
  final check = assessDeposit(
    DepositInput(
      memberName: name,
      commodity: crop,
      grossKg: kg,
      moisturePercent: moisture,
      gradeCode: grade,
    ),
    QualityRules.defaults,
  );
  return check.deposit!;
}

/// Two members, three paddy deposits, one maize deposit.
Book seeded() {
  var b = Book.empty
      .addMember(id: 'm1', name: 'Lakshmi', memberNo: 'F-101')
      .addMember(id: 'm2', name: 'Ravi');
  b = b.recordDeposit(
    id: 'd1',
    memberId: 'm1',
    assessed: assess('Lakshmi', '100', '14', 'A'),
    at: t0,
  );
  b = b.recordDeposit(
    id: 'd2',
    memberId: 'm2',
    assessed: assess('Ravi', '50', '17', 'B'),
    at: t0.add(const Duration(hours: 1)),
  );
  b = b.recordDeposit(
    id: 'd3',
    memberId: 'm1',
    assessed: assess('Lakshmi', '25', '12', 'A'),
    at: t0.add(const Duration(hours: 2)),
  );
  b = b.recordDeposit(
    id: 'd4',
    memberId: 'm2',
    assessed: assess('Ravi', '40', '13', 'A', crop: 'Maize'),
    at: t0.add(const Duration(hours: 3)),
  );
  return b;
}

const sale = SaleInput(
  buyer: 'Sri Rama Rice Mill',
  invoiceRef: 'INV-2026-044',
  grossMinor: 4000000,
  costs: [
    CostLine(label: 'Transport', kind: CostKind.flat, value: 150000),
    CostLine(label: 'Commission', kind: CostKind.percentOfSale, value: 150),
  ],
);

void main() {
  group('members', () {
    test('names are unique ignoring case and spacing', () {
      final b = Book.empty.addMember(id: 'm1', name: 'Lakshmi Devi');
      expect(
        () => b.addMember(id: 'm2', name: '  lakshmi   devi '),
        throwsA(isA<BookException>()),
      );
      expect(b.memberByName('LAKSHMI DEVI')!.id, 'm1');
    });

    test('a member with history cannot be removed; one without can', () {
      final b = seeded().addMember(id: 'm3', name: 'Nobody');
      expect(() => b.removeMember('m1'), throwsA(isA<BookException>()));
      expect(b.removeMember('m3').members, hasLength(2));
    });

    test('rename refuses a clash', () {
      final b = seeded();
      expect(
        () => b.updateMember('m2', name: 'lakshmi'),
        throwsA(isA<BookException>()),
      );
      expect(
        b.updateMember('m2', name: 'Ravi K').memberById('m2')!.name,
        'Ravi K',
      );
    });
  });

  group('deposits', () {
    test('the quality figures are frozen on the deposit', () {
      final d = seeded().depositById('d2')!;
      expect(d.grossGrams, 50000);
      expect(d.adjustedGrams, 48256); // 50 × 83/86
      expect(d.gradeFactorPerMille, 950);
      expect(d.standardMoistureBp, 1400);
    });

    test('changing the rules later does not rewrite past deposits', () {
      final b = seeded().copyWith(
        rules: QualityRules.defaults.copyWith(standardMoistureBp: 1000),
      );
      expect(b.depositById('d2')!.adjustedGrams, 48256);
    });

    test('a deposit needs a known member', () {
      expect(
        () => Book.empty.recordDeposit(
          id: 'd',
          memberId: 'ghost',
          assessed: assess('x', '1', '1', 'A'),
          at: t0,
        ),
        throwsA(isA<BookException>()),
      );
    });

    test('a pooled deposit cannot be deleted', () {
      final b = seeded().createLot(
        id: 'L1',
        code: 'P-1',
        depositIds: ['d1'],
        at: t0,
      );
      expect(() => b.deleteDeposit('d1'), throwsA(isA<BookException>()));
      expect(b.deleteDeposit('d2').deposits, hasLength(3));
    });
  });

  group('lots', () {
    test('a lot pools waiting deposits of one commodity', () {
      final b = seeded().createLot(
        id: 'L1',
        code: 'PADDY-OCT',
        depositIds: ['d1', 'd2', 'd3'],
        at: t0,
      );
      expect(b.depositsInLot('L1'), hasLength(3));
      expect(b.lotById('L1')!.commodity, 'Paddy');
      expect(b.unpooledDeposits.map((d) => d.id), ['d4']);
      expect(b.unpooledOf('paddy'), isEmpty);
      expect(b.unpooledOf('MAIZE'), hasLength(1));
    });

    test(
      'mixed commodities, reused deposits and duplicate codes are refused',
      () {
        final b = seeded();
        expect(
          () => b.createLot(
            id: 'L1',
            code: 'X',
            depositIds: ['d1', 'd4'],
            at: t0,
          ),
          throwsA(isA<BookException>()),
        );
        final pooled = b.createLot(
          id: 'L1',
          code: 'X',
          depositIds: ['d1'],
          at: t0,
        );
        expect(
          () =>
              pooled.createLot(id: 'L2', code: 'Y', depositIds: ['d1'], at: t0),
          throwsA(isA<BookException>()),
        );
        expect(
          () => pooled.createLot(
            id: 'L2',
            code: ' x ',
            depositIds: ['d2'],
            at: t0,
          ),
          throwsA(isA<BookException>()),
        );
        expect(
          () => b.createLot(id: 'L1', code: 'X', depositIds: [], at: t0),
          throwsA(isA<BookException>()),
        );
      },
    );

    test('deleting an unsold lot releases its deposits', () {
      final b = seeded()
          .createLot(id: 'L1', code: 'X', depositIds: ['d1', 'd2'], at: t0)
          .deleteLot('L1');
      expect(b.lots, isEmpty);
      expect(b.unpooledDeposits, hasLength(4));
    });

    test('a deposit can be taken out of an unsold lot only', () {
      final b = seeded().createLot(
        id: 'L1',
        code: 'X',
        depositIds: ['d1', 'd2'],
        at: t0,
      );
      expect(b.removeFromLot('d2').depositsInLot('L1'), hasLength(1));
      final sold = b.settleLot(
        lotId: 'L1',
        sale: sale,
        at: t0,
        newEntryId: _ids(),
      );
      expect(() => sold.removeFromLot('d2'), throwsA(isA<BookException>()));
      expect(() => sold.deleteLot('L1'), throwsA(isA<BookException>()));
    });
  });

  group('settlement', () {
    Book soldBook() => seeded()
        .createLot(
          id: 'L1',
          code: 'PADDY-OCT',
          depositIds: ['d1', 'd2', 'd3'],
          at: t0,
        )
        .settleLot(lotId: 'L1', sale: sale, at: t0, newEntryId: _ids());

    test('credits each member once with their share; shares reconcile', () {
      final b = soldBook();
      final s = b.lotById('L1')!.sale!;
      expect(s.netMinor, 3790000);
      final payouts = b.entries
          .where((e) => e.kind == EntryKind.payout)
          .toList();
      expect(payouts, hasLength(2));
      expect(payouts.fold<int>(0, (a, e) => a + e.amount), s.netMinor);
      expect(b.balanceFor('m1') + b.balanceFor('m2'), 3790000);
      expect(b.totalDueToMembers, 3790000);
      // Lakshmi's two deposits: 100 kg + 25 kg at grade A vs Ravi's
      // 48.256 kg at grade B.
      expect(b.balanceFor('m1'), greaterThan(b.balanceFor('m2')));
    });

    test('a settled lot cannot be settled twice', () {
      expect(
        () => soldBook().settleLot(
          lotId: 'L1',
          sale: sale,
          at: t0,
          newEntryId: _ids(),
        ),
        throwsA(isA<BookException>()),
      );
    });

    test('a settlement needs a buyer and a sensible sale', () {
      final b = seeded().createLot(
        id: 'L1',
        code: 'X',
        depositIds: ['d1'],
        at: t0,
      );
      expect(
        () => b.settleLot(
          lotId: 'L1',
          sale: const SaleInput(
            buyer: ' ',
            invoiceRef: '',
            grossMinor: 100,
            costs: [],
          ),
          at: t0,
          newEntryId: _ids(),
        ),
        throwsA(isA<BookException>()),
      );
      expect(
        () => b.settleLot(
          lotId: 'L1',
          sale: const SaleInput(
            buyer: 'M',
            invoiceRef: '',
            grossMinor: 100,
            costs: [CostLine(label: 'x', kind: CostKind.flat, value: 101)],
          ),
          at: t0,
          newEntryId: _ids(),
        ),
        throwsA(
          isA<BookException>().having(
            (e) => e.message,
            'message',
            contains('more than the sale'),
          ),
        ),
      );
    });

    test('reversing a sale removes the payouts but keeps payments', () {
      var b = soldBook();
      b = b.recordPayment(id: 'p1', memberId: 'm2', amount: 10000, at: t0);
      b = b.reverseSettlement('L1');
      expect(b.lotById('L1')!.isSold, isFalse);
      expect(b.balanceFor('m1'), 0);
      expect(b.balanceFor('m2'), -10000); // overpaid until re-settled
      expect(b.totalRecoverable, 10000);
    });

    test('a payout line cannot be deleted on its own', () {
      final b = soldBook();
      final payout = b.entries.firstWhere((e) => e.kind == EntryKind.payout);
      expect(() => b.deleteEntry(payout.id), throwsA(isA<BookException>()));
    });
  });

  group('passbook money', () {
    test('payments cannot exceed what is owed', () {
      final b = seeded();
      expect(
        () => b.recordPayment(id: 'p', memberId: 'm1', amount: 1, at: t0),
        throwsA(
          isA<BookException>().having(
            (e) => e.message,
            'message',
            contains('advance'),
          ),
        ),
      );
    });

    test('advances push the balance below zero and are recovered later', () {
      var b = seeded()
          .recordAdvance(
            id: 'a1',
            memberId: 'm2',
            amount: 500000,
            at: t0,
            note: 'Seed',
          )
          .createLot(
            id: 'L1',
            code: 'X',
            depositIds: ['d1', 'd2', 'd3'],
            at: t0,
          );
      expect(b.balanceFor('m2'), -500000);
      b = b.settleLot(lotId: 'L1', sale: sale, at: t0, newEntryId: _ids());
      final share = b
          .lotById('L1')!
          .sale!
          .allocations
          .where((a) => a.memberId == 'm2')
          .fold<int>(0, (s, a) => s + a.amount);
      expect(b.balanceFor('m2'), share - 500000);
      b = b.recordPayment(
        id: 'p1',
        memberId: 'm2',
        amount: share - 500000,
        at: t0,
      );
      expect(b.balanceFor('m2'), 0);
      expect(b.deleteEntry('p1').balanceFor('m2'), share - 500000);
    });

    test('zero and negative amounts are refused', () {
      expect(
        () =>
            seeded().recordAdvance(id: 'a', memberId: 'm1', amount: 0, at: t0),
        throwsA(isA<BookException>()),
      );
    });
  });

  group('storage format', () {
    test('a full book survives a JSON round trip', () {
      final b = seeded()
          .copyWith(centreName: 'Kaveri FPO', currency: Currency.php)
          .createLot(id: 'L1', code: 'X', depositIds: ['d1', 'd2'], at: t0)
          .settleLot(lotId: 'L1', sale: sale, at: t0, newEntryId: _ids())
          .recordAdvance(id: 'a1', memberId: 'm1', amount: 100, at: t0);
      final back = Book.fromJson(jsonDecode(jsonEncode(b.toJson())));
      expect(back.centreName, 'Kaveri FPO');
      expect(back.currency, Currency.php);
      expect(back.members.map((m) => m.memberNo), ['F-101', '']);
      expect(back.deposits, hasLength(4));
      expect(back.depositById('d2')!.adjustedGrams, 48256);
      expect(back.lotById('L1')!.sale!.allocations, hasLength(2));
      expect(back.lotById('L1')!.sale!.costs.last.kind, CostKind.percentOfSale);
      expect(back.balanceFor('m1'), b.balanceFor('m1'));
      expect(back.entries, hasLength(b.entries.length));
    });

    test('a broken record is dropped, not the whole book', () {
      final json = seeded().toJson();
      (json['deposits'] as List).add({'id': 'bad'});
      final back = Book.fromJson(jsonDecode(jsonEncode(json)));
      expect(back.deposits, hasLength(4));
    });

    test('something that is not a book, or a newer book, is refused', () {
      expect(() => Book.fromJson('hello'), throwsFormatException);
      expect(() => Book.fromJson({'version': 99}), throwsFormatException);
    });
  });
}

String Function() _ids() {
  var n = 0;
  return () => 'e${n++}';
}
