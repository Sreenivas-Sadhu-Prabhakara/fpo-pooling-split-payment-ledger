import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/domain/quality.dart';

void main() {
  group('moistureAdjustedGrams', () {
    test('above standard shrinks by the dry-matter formula', () {
      // 100 kg at 17% brought to 14%: 100 × 83 / 86 = 96.512 kg.
      expect(
        moistureAdjustedGrams(
          grossGrams: 100000,
          moistureBp: 1700,
          standardMoistureBp: 1400,
        ),
        96512,
      );
    });

    test('at or below standard the gross weight stands', () {
      for (final m in [1400, 1200, 0]) {
        expect(
          moistureAdjustedGrams(
            grossGrams: 50000,
            moistureBp: m,
            standardMoistureBp: 1400,
          ),
          50000,
        );
      }
    });

    test('rounds to the nearest gram', () {
      // 1 kg at 15% to 14%: 1000 × 85 / 86 = 988.37 → 988.
      expect(
        moistureAdjustedGrams(
          grossGrams: 1000,
          moistureBp: 1500,
          standardMoistureBp: 1400,
        ),
        988,
      );
    });
  });

  group('assessDeposit', () {
    const rules = QualityRules.defaults;

    DepositInput input({
      String name = 'Lakshmi',
      String crop = 'Paddy',
      String kg = '100',
      String moisture = '17',
      String grade = 'B',
    }) => DepositInput(
      memberName: name,
      commodity: crop,
      grossKg: kg,
      moisturePercent: moisture,
      gradeCode: grade,
    );

    test('a good slip yields adjusted weight and contribution units', () {
      final check = assessDeposit(input(), rules);
      expect(check.ok, isTrue);
      final d = check.deposit!;
      expect(d.grossGrams, 100000);
      expect(d.adjustedGrams, 96512);
      expect(d.grade.factorPerMille, 950);
      expect(d.contributionUnits, 96512 * 950);
      expect(d.standardMoistureBp, 1400);
    });

    test('every bad field is reported at once', () {
      final check = assessDeposit(
        input(name: ' ', crop: '', kg: 'abc', moisture: '', grade: 'Z'),
        rules,
      );
      expect(check.ok, isFalse);
      expect(check.errors.keys, {
        'member',
        'commodity',
        'weight',
        'moisture',
        'grade',
      });
    });

    test('zero weight is refused', () {
      expect(assessDeposit(input(kg: '0'), rules).errors['weight'], isNotNull);
    });

    test('moisture above the rejection limit is refused', () {
      final check = assessDeposit(input(moisture: '25.01'), rules);
      expect(check.errors['moisture'], contains('25%'));
      expect(assessDeposit(input(moisture: '25'), rules).ok, isTrue);
    });
  });

  group('QualityRules', () {
    test('defaults are valid and round-trip through JSON', () {
      expect(QualityRules.defaults.problem, isNull);
      final back = QualityRules.fromJson(QualityRules.defaults.toJson());
      expect(back.standardMoistureBp, 1400);
      expect(back.grades.map((g) => g.code), ['A', 'B', 'C']);
    });

    test('nonsense settings are caught', () {
      const base = QualityRules.defaults;
      expect(base.copyWith(rejectAboveMoistureBp: 1000).problem, isNotNull);
      expect(base.copyWith(grades: []).problem, isNotNull);
      expect(
        base.copyWith(grades: [Grade('A', 1000), Grade('A', 900)]).problem,
        contains('twice'),
      );
    });

    test('a corrupt stored rule set falls back to the defaults', () {
      final r = QualityRules.fromJson({
        'standardMoistureBp': 3000,
        'rejectAboveMoistureBp': 1000,
      });
      expect(r.standardMoistureBp, 1400);
      expect(QualityRules.fromJson('junk').grades, hasLength(3));
    });
  });

  group('grades as text', () {
    test('parses codes and percent shares', () {
      final g = parseGrades('A=100, B=95, C = 97.5%')!;
      expect(g.map((x) => x.code), ['A', 'B', 'C']);
      expect(g.map((x) => x.factorPerMille), [1000, 950, 975]);
      expect(gradesText(g), 'A=100, B=95, C=97.5');
    });

    test('refuses anything unclear', () {
      for (final bad in ['', 'A', 'A=x', '=90', 'A=95.25', 'A=250']) {
        expect(parseGrades(bad), isNull, reason: bad);
      }
    });
  });
}
