/// How a deposit's weight, moisture and grade become its share of a pool.
///
/// Two adjustments, both set by the collection centre and both stamped onto
/// each deposit the moment it is recorded, so changing the settings later can
/// never rewrite a deposit that was already weighed:
///
/// 1. **Moisture shrink.** Wet produce weighs more than it will sell for. Above
///    the standard moisture, the weight is brought down to what it would weigh
///    at the standard, using the usual dry-matter formula:
///
///        adjusted = gross × (100 − actual%) ÷ (100 − standard%)
///
///    At or below the standard, the gross weight stands — no bonus for dry
///    produce. Above the rejection limit the deposit is refused.
///
/// 2. **Grade factor.** Each grade carries a factor in thousandths (A = 1000,
///    B = 950 …). A deposit's *contribution units* are its adjusted grams times
///    its grade factor; proceeds are split in proportion to these units.
///
/// The standard, the limit and the factors are **parameters**, not law: they
/// come from the buyer's contract, the commodity's procurement specification
/// or the FPO/coop's own bye-laws. The defaults are placeholders to check
/// against the current rules for your commodity.
library;

import 'money.dart';

/// One grade and its factor in thousandths of the base price.
class Grade {
  const Grade(this.code, this.factorPerMille);

  /// Short code shown on slips, e.g. `A` or `FAQ`.
  final String code;

  /// 1000 = full share; 950 = 95% of a grade-1000 kilogram.
  final int factorPerMille;

  Map<String, Object?> toJson() => {'code': code, 'factor': factorPerMille};

  static Grade? fromJson(Object? json) {
    if (json is! Map) return null;
    final code = json['code'];
    final factor = json['factor'];
    if (code is! String || code.trim().isEmpty || factor is! int) return null;
    if (factor < 0 || factor > 2000) return null;
    return Grade(code.trim(), factor);
  }
}

/// The centre's quality settings.
class QualityRules {
  const QualityRules({
    required this.standardMoistureBp,
    required this.rejectAboveMoistureBp,
    required this.grades,
  });

  /// Placeholder defaults. Check them against your buyer's contract or the
  /// commodity specification before use.
  static const QualityRules defaults = QualityRules(
    standardMoistureBp: 1400,
    rejectAboveMoistureBp: 2500,
    grades: [Grade('A', 1000), Grade('B', 950), Grade('C', 900)],
  );

  /// Moisture the price assumes, in basis points (1400 = 14%).
  final int standardMoistureBp;

  /// Moisture above which a deposit is refused, in basis points.
  final int rejectAboveMoistureBp;

  /// Grades in the order they are offered at the counter.
  final List<Grade> grades;

  Grade? gradeByCode(String code) {
    for (final g in grades) {
      if (g.code == code) return g;
    }
    return null;
  }

  /// Why these settings cannot be used, or null if they can.
  String? get problem {
    if (standardMoistureBp >= 10000) {
      return 'Standard moisture must be below 100%.';
    }
    if (rejectAboveMoistureBp < standardMoistureBp) {
      return 'The rejection limit cannot be below the standard moisture.';
    }
    if (rejectAboveMoistureBp >= 10000) {
      return 'The rejection limit must be below 100%.';
    }
    if (grades.isEmpty) return 'Add at least one grade.';
    final seen = <String>{};
    for (final g in grades) {
      if (!seen.add(g.code)) return 'Grade ${g.code} is listed twice.';
    }
    return null;
  }

  QualityRules copyWith({
    int? standardMoistureBp,
    int? rejectAboveMoistureBp,
    List<Grade>? grades,
  }) => QualityRules(
    standardMoistureBp: standardMoistureBp ?? this.standardMoistureBp,
    rejectAboveMoistureBp: rejectAboveMoistureBp ?? this.rejectAboveMoistureBp,
    grades: grades ?? this.grades,
  );

  Map<String, Object?> toJson() => {
    'standardMoistureBp': standardMoistureBp,
    'rejectAboveMoistureBp': rejectAboveMoistureBp,
    'grades': [for (final g in grades) g.toJson()],
  };

  static QualityRules fromJson(Object? json) {
    if (json is! Map) return defaults;
    final std = json['standardMoistureBp'];
    final rej = json['rejectAboveMoistureBp'];
    final rawGrades = json['grades'];
    final grades = <Grade>[
      if (rawGrades is List)
        for (final g in rawGrades) ?Grade.fromJson(g),
    ];
    final rules = QualityRules(
      standardMoistureBp: std is int ? std : defaults.standardMoistureBp,
      rejectAboveMoistureBp: rej is int ? rej : defaults.rejectAboveMoistureBp,
      grades: grades.isEmpty ? defaults.grades : grades,
    );
    return rules.problem == null ? rules : defaults;
  }
}

/// Gross weight brought down to the standard moisture. Never increases the
/// weight. Rounded to the nearest gram.
int moistureAdjustedGrams({
  required int grossGrams,
  required int moistureBp,
  required int standardMoistureBp,
}) {
  if (moistureBp <= standardMoistureBp) return grossGrams;
  return roundDiv(
    BigInt.from(grossGrams) * BigInt.from(10000 - moistureBp),
    BigInt.from(10000 - standardMoistureBp),
  );
}

/// What the counter clerk has typed for one deposit, before it is accepted.
class DepositInput {
  const DepositInput({
    required this.memberName,
    required this.commodity,
    required this.grossKg,
    required this.moisturePercent,
    required this.gradeCode,
  });

  final String memberName;
  final String commodity;
  final String grossKg;
  final String moisturePercent;
  final String gradeCode;
}

/// A deposit that has passed every check, with the quality maths done.
class AssessedDeposit {
  const AssessedDeposit({
    required this.memberName,
    required this.commodity,
    required this.grossGrams,
    required this.moistureBp,
    required this.grade,
    required this.adjustedGrams,
    required this.standardMoistureBp,
  });

  final String memberName;
  final String commodity;
  final int grossGrams;
  final int moistureBp;
  final Grade grade;
  final int adjustedGrams;
  final int standardMoistureBp;

  int get contributionUnits => adjustedGrams * grade.factorPerMille;
}

/// The result of checking a [DepositInput]: either an [AssessedDeposit] or a
/// message per field that is wrong.
class DepositCheck {
  const DepositCheck._(this.deposit, this.errors);

  final AssessedDeposit? deposit;

  /// Field name → what is wrong with it. Empty when [deposit] is set.
  final Map<String, String> errors;

  bool get ok => deposit != null;
}

/// Checks one deposit against the centre's [rules]. Every problem is reported
/// at once, so the clerk fixes the slip in one pass.
DepositCheck assessDeposit(DepositInput input, QualityRules rules) {
  final errors = <String, String>{};
  if (input.memberName.trim().isEmpty) errors['member'] = 'Who brought it?';
  if (input.commodity.trim().isEmpty) errors['commodity'] = 'What crop?';

  final grams = parseKg(input.grossKg);
  if (input.grossKg.trim().isEmpty) {
    errors['weight'] = 'Enter the weight in kg.';
  } else if (grams == null) {
    errors['weight'] = 'Write it like 52 or 52.5 (up to 3 decimals).';
  } else if (grams == 0) {
    errors['weight'] = 'The weight must be more than zero.';
  }

  final moisture = parsePercent(input.moisturePercent);
  if (input.moisturePercent.trim().isEmpty) {
    errors['moisture'] = 'Enter the meter reading.';
  } else if (moisture == null) {
    errors['moisture'] = 'Write it like 13 or 13.5 (0 to 100).';
  } else if (moisture > rules.rejectAboveMoistureBp) {
    errors['moisture'] =
        'Above the ${formatPercent(rules.rejectAboveMoistureBp)} limit — '
        'dry it and bring it back.';
  }

  final grade = rules.gradeByCode(input.gradeCode);
  if (grade == null) errors['grade'] = 'Pick a grade.';

  if (errors.isNotEmpty) return DepositCheck._(null, errors);

  return DepositCheck._(
    AssessedDeposit(
      memberName: input.memberName.trim(),
      commodity: input.commodity.trim(),
      grossGrams: grams!,
      moistureBp: moisture!,
      grade: grade!,
      adjustedGrams: moistureAdjustedGrams(
        grossGrams: grams,
        moistureBp: moisture,
        standardMoistureBp: rules.standardMoistureBp,
      ),
      standardMoistureBp: rules.standardMoistureBp,
    ),
    const {},
  );
}

/// Grades written the way a clerk would type them: `A=100, B=95, C=90`, each
/// a code and the percent of a full share (one decimal allowed, so 97.5 is
/// fine). Returns null if any part does not read cleanly.
List<Grade>? parseGrades(String text) {
  final out = <Grade>[];
  for (final part in text.split(RegExp(r'[,;\n]'))) {
    if (part.trim().isEmpty) continue;
    final bits = part.split('=');
    if (bits.length != 2) return null;
    final code = bits[0].trim();
    final perMille = parseFixed(bits[1].trim().replaceAll('%', ''), 1);
    if (code.isEmpty || code.length > 8 || perMille == null) return null;
    if (perMille > 2000) return null;
    out.add(Grade(code, perMille));
  }
  return out.isEmpty ? null : out;
}

/// The inverse of [parseGrades].
String gradesText(List<Grade> grades) => grades
    .map((g) {
      final whole = g.factorPerMille ~/ 10;
      final tenth = g.factorPerMille % 10;
      return '${g.code}=${tenth == 0 ? '$whole' : '$whole.$tenth'}';
    })
    .join(', ');
