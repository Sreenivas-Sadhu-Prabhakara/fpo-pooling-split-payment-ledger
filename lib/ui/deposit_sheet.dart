import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/quality.dart';
import 'app_scope.dart';
import 'common.dart';

/// Opens the counter slip for one deposit.
Future<void> showDepositSheet(BuildContext context, {String? memberName}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DepositSheet(memberName: memberName),
    );

/// The counter slip: who, what crop, how many kg, the moisture-meter reading
/// and the grade. The sheet shows what the deposit will count for before
/// anything is saved, and saves only on the button.
class DepositSheet extends StatefulWidget {
  const DepositSheet({this.memberName, super.key});

  final String? memberName;

  @override
  State<DepositSheet> createState() => _DepositSheetState();
}

class _DepositSheetState extends State<DepositSheet> {
  late final TextEditingController _member = TextEditingController(
    text: widget.memberName ?? '',
  );
  final _commodity = TextEditingController();
  final _kg = TextEditingController();
  final _moisture = TextEditingController();
  String _grade = '';
  bool _touched = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_member, _commodity, _kg, _moisture]) {
      c.addListener(() => setState(() => _touched = true));
    }
  }

  @override
  void dispose() {
    for (final c in [_member, _commodity, _kg, _moisture]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final rules = book.rules;
    if (_grade.isEmpty) _grade = rules.grades.first.code;

    final check = assessDeposit(
      DepositInput(
        memberName: _member.text,
        commodity: _commodity.text,
        grossKg: _kg.text,
        moisturePercent: _moisture.text,
        gradeCode: _grade,
      ),
      rules,
    );
    String? err(String field) =>
        _touched && _fieldHasText(field) ? check.errors[field] : null;
    final existing = book.memberByName(_member.text);
    final t = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('New deposit', style: t.titleLarge),
            const SizedBox(height: 4),
            Text('Nothing is saved until you press Save.', style: t.bodyMedium),
            const SizedBox(height: 16),
            TextField(
              controller: _member,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Member',
                helperText: _member.text.trim().isEmpty
                    ? null
                    : existing != null
                    ? (existing.memberNo.isEmpty
                          ? 'Existing member'
                          : 'Existing member · ${existing.memberNo}')
                    : 'New member — will be added to the book',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _commodity,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Crop',
                errorText: err('commodity'),
              ),
            ),
            if (book.commodities.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final c in book.commodities)
                    ActionChip(
                      label: Text(c),
                      onPressed: () => _commodity.text = c,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _kg,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Weight (kg)',
                      errorText: err('weight'),
                      errorMaxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _moisture,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Moisture (%)',
                      errorText: err('moisture'),
                      errorMaxLines: 3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Grade', style: t.titleMedium),
            Wrap(
              spacing: 8,
              children: [
                for (final g in rules.grades)
                  ChoiceChip(
                    label: Text('${g.code} ×${_factor(g.factorPerMille)}'),
                    selected: g.code == _grade,
                    onSelected: (_) => setState(() => _grade = g.code),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (check.deposit case final d?)
              Text(
                d.adjustedGrams == d.grossGrams
                    ? 'Counts as ${formatKg(d.adjustedGrams)} at grade '
                          '${d.grade.code}.'
                    : 'Counts as ${formatKg(d.adjustedGrams)} after drying '
                          'to ${formatPercent(d.standardMoistureBp)}, at '
                          'grade ${d.grade.code}.',
                style: t.titleMedium,
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: check.ok && !_saving ? () => _save(check) : null,
              child: const Text('Save deposit'),
            ),
          ],
        ),
      ),
    );
  }

  bool _fieldHasText(String field) => switch (field) {
    'commodity' => _commodity.text.isNotEmpty,
    'weight' => _kg.text.isNotEmpty,
    'moisture' => _moisture.text.isNotEmpty,
    _ => true,
  };

  static String _factor(int perMille) {
    final frac = (perMille % 1000).toString().padLeft(3, '0');
    final trimmed = frac.replaceAll(RegExp(r'0+$'), '');
    return trimmed.isEmpty
        ? '${perMille ~/ 1000}'
        : '${perMille ~/ 1000}.$trimmed';
  }

  Future<void> _save(DepositCheck check) async {
    final d = check.deposit!;
    final store = BookScope.read(context);
    setState(() => _saving = true);
    final existing = store.book.memberByName(d.memberName);
    final memberId = existing?.id ?? store.newId('m');
    final depositId = store.newId('d');
    final error = await store.apply((b) {
      final withMember = existing == null
          ? b.addMember(id: memberId, name: d.memberName)
          : b;
      return withMember.recordDeposit(
        id: depositId,
        memberId: memberId,
        assessed: d,
        at: store.now(),
      );
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      say(context, error);
      return;
    }
    Navigator.pop(context);
    say(context, 'Deposit saved for ${d.memberName}.');
  }
}
