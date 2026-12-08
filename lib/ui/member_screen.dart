import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/money.dart';
import '../domain/statements.dart';
import 'app_scope.dart';
import 'common.dart';
import 'deposit_sheet.dart';
import 'theme.dart';

/// Adds a member without a deposit, e.g. when enrolling the FPO's roll.
Future<void> addMemberDialog(BuildContext context) async {
  final store = BookScope.read(context);
  final result = await showDialog<(String, String)>(
    context: context,
    builder: (_) => const _MemberDialog(),
  );
  if (result == null) return;
  final error = await store.apply(
    (b) =>
        b.addMember(id: store.newId('m'), name: result.$1, memberNo: result.$2),
  );
  if (context.mounted) say(context, error ?? '${result.$1.trim()} added.');
}

/// One member's passbook: every deposit and every rupee or peso, with the
/// running balance, and the two things a clerk does with it — pay the member,
/// or record an advance to recover.
class MemberScreen extends StatelessWidget {
  const MemberScreen({required this.memberId, super.key});

  final String memberId;

  @override
  Widget build(BuildContext context) {
    final book = BookScope.of(context).book;
    final m = book.memberById(memberId);
    if (m == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyNote(title: 'Member not found', body: ''),
      );
    }
    final c = book.currency;
    final balance = book.balanceFor(m.id);
    final scheme = Theme.of(context).colorScheme;
    final grams = book.gramsFor(m.id);
    final lines = passbookFor(book, m.id).reversed.toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(m.name),
        actions: [
          IconButton(
            tooltip: 'Copy passbook',
            icon: const Icon(Icons.copy),
            onPressed: () =>
                copyOut(context, passbookText(book, m.id), 'Passbook'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) =>
                v == 'edit' ? _edit(context, m) : _remove(context, m),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit name / number')),
              PopupMenuItem(value: 'remove', child: Text('Remove member')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Headline(
            caption: balance >= 0 ? 'Due to ${m.name}' : '${m.name} owes',
            value: formatMoney(balance.abs(), c),
            color: AppTheme.balanceInk(balance, scheme),
            detail:
                '${m.memberNo.isEmpty ? '' : '${m.memberNo} · '}'
                '${formatKg(grams.gross)} deposited, '
                '${formatKg(grams.adjusted)} after moisture',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: balance > 0
                        ? () => _money(context, m, EntryKind.payment)
                        : null,
                    child: const Text('Pay member'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _money(context, m, EntryKind.advance),
                    child: const Text('Advance'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              onPressed: () => showDepositSheet(context, memberName: m.name),
              icon: const Icon(Icons.scale_outlined),
              label: const Text('New deposit'),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(),
          if (lines.isEmpty)
            const EmptyNote(
              title: 'Nothing in the passbook yet',
              body: 'Deposits, payouts and payments will appear here.',
            ),
          for (final line in lines)
            ListTile(
              title: Text(line.description),
              subtitle: Text(shortDate(line.at)),
              trailing: line.entry == null
                  ? null
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${line.entry!.signedAmount >= 0 ? '+' : '−'}'
                          '${formatMoney(line.entry!.amount, c)}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text('bal ${formatMoney(line.balanceAfter, c)}'),
                      ],
                    ),
              onLongPress:
                  line.entry != null && line.entry!.kind != EntryKind.payout
                  ? () => _deleteLine(context, line.entry!)
                  : null,
            ),
        ],
      ),
    );
  }

  Future<void> _money(BuildContext context, Member m, EntryKind kind) async {
    final store = BookScope.read(context);
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _MoneyDialog(
        title: kind == EntryKind.payment
            ? 'Pay ${m.name}'
            : 'Advance to ${m.name}',
        hint: kind == EntryKind.payment
            ? 'Cash, UPI / GCash ref, cheque no.'
            : 'Seed, fertiliser, cash advance…',
        currency: store.book.currency,
      ),
    );
    if (result == null) return;
    final (amount, note) = result;
    final id = store.newId('e');
    final at = store.now();
    final error = await store.apply(
      (b) => kind == EntryKind.payment
          ? b.recordPayment(
              id: id,
              memberId: m.id,
              amount: amount,
              at: at,
              note: note,
            )
          : b.recordAdvance(
              id: id,
              memberId: m.id,
              amount: amount,
              at: at,
              note: note,
            ),
    );
    if (context.mounted && error != null) say(context, error);
  }

  Future<void> _deleteLine(BuildContext context, PassbookEntry e) async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Strike out this line?',
      body:
          '${describeEntry(e, store.book.currency)}: '
          '${formatMoney(e.amount, store.book.currency)}',
      yes: 'Strike out',
      destructive: true,
    );
    if (!yes) return;
    final error = await store.apply((b) => b.deleteEntry(e.id));
    if (context.mounted && error != null) say(context, error);
  }

  Future<void> _edit(BuildContext context, Member m) async {
    final store = BookScope.read(context);
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _MemberDialog(name: m.name, memberNo: m.memberNo),
    );
    if (result == null) return;
    final error = await store.apply(
      (b) => b.updateMember(m.id, name: result.$1, memberNo: result.$2),
    );
    if (context.mounted && error != null) say(context, error);
  }

  Future<void> _remove(BuildContext context, Member m) async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Remove ${m.name}?',
      body:
          'Only a member with no deposits and no passbook lines can be '
          'removed.',
      yes: 'Remove',
      destructive: true,
    );
    if (!yes) return;
    final error = await store.apply((b) => b.removeMember(m.id));
    if (!context.mounted) return;
    if (error != null) {
      say(context, error);
    } else {
      Navigator.pop(context);
    }
  }
}

class _MemberDialog extends StatefulWidget {
  const _MemberDialog({this.name = '', this.memberNo = ''});

  final String name;
  final String memberNo;

  @override
  State<_MemberDialog> createState() => _MemberDialogState();
}

class _MemberDialogState extends State<_MemberDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _no = TextEditingController(text: widget.memberNo);

  @override
  void dispose() {
    _name.dispose();
    _no.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.name.isEmpty ? 'New member' : 'Edit member'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _no,
            decoration: const InputDecoration(
              labelText: 'Member / folio no. (optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (_name.text, _no.text)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _MoneyDialog extends StatefulWidget {
  const _MoneyDialog({
    required this.title,
    required this.hint,
    required this.currency,
  });

  final String title;
  final String hint;
  final Currency currency;

  @override
  State<_MoneyDialog> createState() => _MoneyDialogState();
}

class _MoneyDialogState extends State<_MoneyDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseMoney(_amount.text);
    final bad = _amount.text.isNotEmpty && (amount == null || amount == 0);
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _amount,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount (${widget.currency.symbol})',
              errorText: bad ? 'Write it like 1500 or 1500.50' : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: InputDecoration(
              labelText: 'Note (optional)',
              hintText: widget.hint,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: amount == null || amount == 0
              ? null
              : () => Navigator.pop(context, (amount, _note.text)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
