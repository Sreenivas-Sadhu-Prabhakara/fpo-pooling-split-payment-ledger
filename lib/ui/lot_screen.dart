import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/money.dart';
import '../domain/pooling.dart';
import '../domain/statements.dart';
import 'app_scope.dart';
import 'common.dart';

/// One lot: what is in it, and — once the buyer pays — the sale and how it
/// was split. The split is shown in full before it is committed.
class LotScreen extends StatefulWidget {
  const LotScreen({required this.lotId, super.key});

  final String lotId;

  @override
  State<LotScreen> createState() => _LotScreenState();
}

class _LotScreenState extends State<LotScreen> {
  final _buyer = TextEditingController();
  final _invoice = TextEditingController();
  final _amount = TextEditingController();
  final List<CostLine> _costs = [];

  @override
  void initState() {
    super.initState();
    for (final c in [_buyer, _invoice, _amount]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_buyer, _invoice, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  SaleInput get _sale => SaleInput(
    buyer: _buyer.text,
    invoiceRef: _invoice.text,
    grossMinor: parseMoney(_amount.text) ?? 0,
    costs: List.of(_costs),
  );

  @override
  Widget build(BuildContext context) {
    final book = BookScope.of(context).book;
    final lot = book.lotById(widget.lotId);
    if (lot == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyNote(title: 'Lot not found', body: 'It was deleted.'),
      );
    }
    final deposits = book.depositsInLot(lot.id)
      ..sort((a, b) => a.at.compareTo(b.at));
    final totalUnits = deposits.fold<int>(0, (s, d) => s + d.contributionUnits);
    final grams = deposits.fold<int>(0, (s, d) => s + d.adjustedGrams);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Lot ${lot.code}'),
        actions: [
          if (!lot.isSold)
            IconButton(
              tooltip: 'Break up this lot',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteLot(lot),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Headline(
            caption: '${lot.commodity} · at standard moisture',
            value: formatKg(grams),
            detail: '${deposits.length} deposits',
          ),
          const Divider(),
          for (final d in deposits)
            ListTile(
              title: Text(book.memberById(d.memberId)?.name ?? '?'),
              subtitle: Text(describeDeposit(d)),
              trailing: lot.isSold
                  ? Text(_shareOf(lot.sale!, d.id, book.currency))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_percentOf(d.contributionUnits, totalUnits)),
                        IconButton(
                          tooltip: 'Take out of the lot',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => _removeDeposit(d),
                        ),
                      ],
                    ),
            ),
          const Divider(),
          if (lot.isSold)
            _SoldSummary(book: book, lot: lot)
          else ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Record the sale', style: t.titleLarge),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _buyer,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Buyer'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _invoice,
                    decoration: const InputDecoration(
                      labelText: 'Invoice no. / IRN (optional)',
                      helperText: 'Copied from the invoice you raised.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Buyer paid (${book.currency.symbol})',
                      errorText:
                          _amount.text.isNotEmpty &&
                              parseMoney(_amount.text) == null
                          ? 'Write it like 40000 or 40000.50'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Shared costs', style: t.titleMedium),
                  for (var i = 0; i < _costs.length; i++)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_costs[i].label),
                      subtitle: Text(
                        _costDescription(_costs[i], book.currency),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove cost',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _costs.removeAt(i)),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _addCost(book.currency),
                    icon: const Icon(Icons.add),
                    label: const Text('Add a shared cost'),
                  ),
                ],
              ),
            ),
            _Preview(book: book, lotId: lot.id, sale: _sale),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton(
                onPressed: _canSettle(book, lot.id) ? () => _settle(lot) : null,
                child: const Text('Settle and credit passbooks'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _canSettle(Book book, String lotId) {
    if (_buyer.text.trim().isEmpty) return false;
    try {
      book.previewSettlement(lotId, _sale);
      return true;
    } on SettlementException {
      return false;
    }
  }

  static String _percentOf(int units, int total) {
    if (total == 0) return '0%';
    // Basis points, rounded, for display only.
    return formatPercent(
      roundDiv(BigInt.from(units) * BigInt.from(10000), BigInt.from(total)),
    );
  }

  static String _shareOf(Sale sale, String depositId, Currency c) {
    final a = sale.allocations.where((a) => a.depositId == depositId);
    return a.isEmpty ? '' : formatMoney(a.first.amount, c);
  }

  static String _costDescription(CostLine cost, Currency c) =>
      switch (cost.kind) {
        CostKind.flat => formatMoney(cost.value, c),
        CostKind.percentOfSale => '${formatPercent(cost.value)} of the sale',
      };

  Future<void> _addCost(Currency currency) async {
    final cost = await showDialog<CostLine>(
      context: context,
      builder: (_) => _CostDialog(currency: currency),
    );
    if (cost != null) setState(() => _costs.add(cost));
  }

  Future<void> _settle(Lot lot) async {
    final store = BookScope.read(context);
    final s = store.book.previewSettlement(lot.id, _sale);
    final yes = await confirm(
      context,
      title: 'Settle lot ${lot.code}?',
      body:
          '${formatMoney(s.netMinor, store.book.currency)} will be credited to '
          '${s.perMember.length} members’ passbooks. You can reverse this '
          'later if a figure was wrong.',
      yes: 'Settle',
    );
    if (!yes || !mounted) return;
    final error = await store.apply(
      (b) => b.settleLot(
        lotId: lot.id,
        sale: _sale,
        at: store.now(),
        newEntryId: () => store.newId('e'),
      ),
    );
    if (!mounted) return;
    say(context, error ?? 'Lot ${lot.code} settled.');
  }

  Future<void> _removeDeposit(Deposit d) async {
    final error = await BookScope.read(
      context,
    ).apply((b) => b.removeFromLot(d.id));
    if (error != null && mounted) say(context, error);
  }

  Future<void> _deleteLot(Lot lot) async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Break up lot ${lot.code}?',
      body: 'Its deposits go back to waiting at the centre.',
      yes: 'Break up',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final error = await store.apply((b) => b.deleteLot(lot.id));
    if (!mounted) return;
    if (error != null) {
      say(context, error);
    } else {
      Navigator.pop(context);
    }
  }
}

/// The split as it would be, before anything is saved.
class _Preview extends StatelessWidget {
  const _Preview({required this.book, required this.lotId, required this.sale});

  final Book book;
  final String lotId;
  final SaleInput sale;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = book.currency;
    if (sale.grossMinor == 0) return const SizedBox.shrink();
    final Settlement s;
    try {
      s = book.previewSettlement(lotId, sale);
    } on SettlementException catch (e) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          e.message,
          style: t.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('The split', style: t.titleMedium),
          _row('Sale', formatMoney(s.grossMinor, c)),
          for (var i = 0; i < s.costs.length; i++)
            _row('less ${s.costs[i].label}', formatMoney(s.costAmounts[i], c)),
          _row('Net to members', formatMoney(s.netMinor, c), bold: true),
          const SizedBox(height: 8),
          for (final MapEntry(key: id, value: amount) in s.perMember.entries)
            _row(book.memberById(id)?.name ?? '?', formatMoney(amount, c)),
        ],
      ),
    );
  }

  static Widget _row(String label, String value, {bool bold = false}) {
    final style = TextStyle(
      fontSize: 16,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _SoldSummary extends StatelessWidget {
  const _SoldSummary({required this.book, required this.lot});

  final Book book;
  final Lot lot;

  @override
  Widget build(BuildContext context) {
    final text = settlementText(book, lot.id);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(text, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => copyOut(context, text, 'Settlement sheet'),
            icon: const Icon(Icons.copy),
            label: const Text('Copy settlement sheet'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _reverse(context),
            child: const Text('Reverse this sale'),
          ),
        ],
      ),
    );
  }

  Future<void> _reverse(BuildContext context) async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Reverse the sale of ${lot.code}?',
      body:
          'The payout lines come out of every member’s passbook. Payments '
          'already handed over stay, so a member who was paid will show as '
          'owing until the corrected sale is settled.',
      yes: 'Reverse',
      destructive: true,
    );
    if (!yes) return;
    final error = await store.apply((b) => b.reverseSettlement(lot.id));
    if (context.mounted) say(context, error ?? 'Sale reversed.');
  }
}

class _CostDialog extends StatefulWidget {
  const _CostDialog({required this.currency});

  final Currency currency;

  @override
  State<_CostDialog> createState() => _CostDialogState();
}

class _CostDialogState extends State<_CostDialog> {
  final _label = TextEditingController();
  final _value = TextEditingController();
  CostKind _kind = CostKind.flat;

  @override
  void dispose() {
    _label.dispose();
    _value.dispose();
    super.dispose();
  }

  int? get _parsed => _kind == CostKind.flat
      ? parseMoney(_value.text)
      : parsePercent(_value.text);

  @override
  Widget build(BuildContext context) {
    final ok = _label.text.trim().isNotEmpty && _parsed != null;
    return AlertDialog(
      title: const Text('Shared cost'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _label,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'What for',
                hintText: 'Transport, loading, commission…',
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<CostKind>(
              segments: [
                ButtonSegment(
                  value: CostKind.flat,
                  label: Text('${widget.currency.symbol} amount'),
                ),
                const ButtonSegment(
                  value: CostKind.percentOfSale,
                  label: Text('% of sale'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _value,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: _kind == CostKind.flat ? 'Amount' : 'Percent',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: ok
              ? () => Navigator.pop(
                  context,
                  CostLine(
                    label: _label.text.trim(),
                    kind: _kind,
                    value: _parsed!,
                  ),
                )
              : null,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
