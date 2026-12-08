import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/quality.dart';
import '../domain/statements.dart';
import 'app_scope.dart';
import 'common.dart';

/// The centre's name, currency and quality rules; exports; and a plain
/// statement of what the app will not do.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name;
  late final TextEditingController _standard;
  late final TextEditingController _reject;
  late final TextEditingController _grades;
  String? _rulesError;

  @override
  void initState() {
    super.initState();
    final book = BookScope.read(context).book;
    _name = TextEditingController(text: book.centreName);
    _standard = TextEditingController(
      text: _plainPercent(book.rules.standardMoistureBp),
    );
    _reject = TextEditingController(
      text: _plainPercent(book.rules.rejectAboveMoistureBp),
    );
    _grades = TextEditingController(text: gradesText(book.rules.grades));
  }

  static String _plainPercent(int bp) => formatPercent(bp).replaceAll('%', '');

  @override
  void dispose() {
    for (final c in [_name, _standard, _reject, _grades]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final t = Theme.of(context).textTheme;
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Collection centre', style: t.titleLarge),
          gap,
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'FPO / coop name'),
            onSubmitted: (v) => store.apply((b) => b.copyWith(centreName: v)),
          ),
          gap,
          SegmentedButton<Currency>(
            segments: const [
              ButtonSegment(value: Currency.inr, label: Text('₹ Rupee')),
              ButtonSegment(value: Currency.php, label: Text('₱ Peso')),
            ],
            selected: {book.currency},
            onSelectionChanged: (s) =>
                store.apply((b) => b.copyWith(currency: s.first)),
          ),
          const SizedBox(height: 24),
          Text('Quality rules', style: t.titleLarge),
          const SizedBox(height: 4),
          Text(
            'These come from your buyer’s contract, the commodity '
            'specification or your bye-laws — the starting values are '
            'placeholders, so check them against the current rules. A change '
            'applies to new deposits only; recorded deposits keep the figures '
            'they were weighed under.',
            style: t.bodyMedium,
          ),
          gap,
          TextField(
            controller: _standard,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Standard moisture (%)',
            ),
          ),
          gap,
          TextField(
            controller: _reject,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Refuse deposits above moisture (%)',
            ),
          ),
          gap,
          TextField(
            controller: _grades,
            decoration: const InputDecoration(
              labelText: 'Grades and their share (%)',
              helperText: 'Like A=100, B=95, C=90',
            ),
          ),
          if (_rulesError != null) ...[
            gap,
            Text(
              _rulesError!,
              style: t.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          gap,
          FilledButton(
            onPressed: _saveCentre,
            child: const Text('Save settings'),
          ),
          const SizedBox(height: 24),
          Text('Export', style: t.titleLarge),
          const SizedBox(height: 4),
          Text(
            'The book lives only on this phone. Copy these now and then and '
            'keep them somewhere safe — they are your only backup.',
            style: t.bodyMedium,
          ),
          gap,
          OutlinedButton(
            onPressed: () =>
                copyOut(context, depositsCsv(book), 'Deposits CSV'),
            child: const Text('Copy every deposit (CSV)'),
          ),
          gap,
          OutlinedButton(
            onPressed: () =>
                copyOut(context, passbookCsv(book), 'Passbook CSV'),
            child: const Text('Copy every passbook line (CSV)'),
          ),
          const SizedBox(height: 24),
          Text('What this app does not do', style: t.titleLarge),
          gap,
          Text(
            'No account, no cloud, no sync: the book is on this phone only, '
            'and if the phone is lost the book goes with it.\n\n'
            'It does not raise GST e-invoices or talk to any government '
            'portal. Record the invoice number (and IRN, if your sale was '
            'e-invoiced) from the invoice you raised.\n\n'
            'It does not move money. Payouts and payments are records of what '
            'you pay through your own cash, bank, UPI or GCash.\n\n'
            'It is not an accounting package, not a statutory register, and '
            'does not compute dividends, patronage refunds or taxes.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: _deleteEverything,
            child: const Text('Delete the whole book'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveCentre() async {
    final store = BookScope.read(context);
    final std = parsePercent(_standard.text);
    final rej = parsePercent(_reject.text);
    final grades = parseGrades(_grades.text);
    String? problem;
    if (std == null || rej == null) {
      problem = 'Write the moisture figures like 14 or 13.5.';
    } else if (grades == null) {
      problem = 'Write the grades like A=100, B=95, C=90.';
    } else {
      problem = QualityRules(
        standardMoistureBp: std,
        rejectAboveMoistureBp: rej,
        grades: grades,
      ).problem;
    }
    setState(() => _rulesError = problem);
    if (problem != null) return;
    await store.apply(
      (b) => b.copyWith(
        centreName: _name.text.trim(),
        rules: QualityRules(
          standardMoistureBp: std!,
          rejectAboveMoistureBp: rej!,
          grades: grades!,
        ),
      ),
    );
    if (mounted) say(context, 'Settings saved.');
  }

  Future<void> _deleteEverything() async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Delete the whole book?',
      body:
          'Every member, deposit, lot and passbook line on this phone will be '
          'gone. There is no other copy. Export first if you need one.',
      yes: 'Delete everything',
      destructive: true,
    );
    if (!yes) return;
    await store.deleteEverything();
    if (mounted) Navigator.pop(context);
  }
}
