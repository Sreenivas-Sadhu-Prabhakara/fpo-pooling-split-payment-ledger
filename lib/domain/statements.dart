/// What the centre hands out on paper: a member's passbook, a lot's
/// settlement sheet, and CSV for the accountant.
library;

import 'book.dart';
import 'money.dart';

/// One line of a member's passbook. A deposit line carries weight and no
/// money; a money line carries the running balance after it.
class PassbookLine {
  const PassbookLine({
    required this.at,
    required this.description,
    this.deposit,
    this.entry,
    required this.balanceAfter,
  });

  final DateTime at;
  final String description;
  final Deposit? deposit;
  final PassbookEntry? entry;

  /// What the FPO owes the member after this line.
  final int balanceAfter;
}

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// The deposit described the way a slip would: `52.5 kg paddy, 16% moisture,
/// grade B → 51.279 kg at standard`.
String describeDeposit(Deposit d) {
  final adjusted = d.adjustedGrams == d.grossGrams
      ? ''
      : ' → ${formatKg(d.adjustedGrams)} at ${formatPercent(d.standardMoistureBp)}';
  return '${formatKg(d.grossGrams)} ${d.commodity}, '
      '${formatPercent(d.moistureBp)} moisture, grade ${d.gradeCode}$adjusted';
}

String describeEntry(PassbookEntry e, Currency c) {
  final what = switch (e.kind) {
    EntryKind.payout => 'Payout',
    EntryKind.payment => 'Paid to member',
    EntryKind.advance => 'Advance / deduction',
  };
  return e.note.isEmpty ? what : '$what — ${e.note}';
}

/// Every deposit and money line for [memberId], oldest first, with the
/// running balance. On the same instant, deposits come before money lines.
List<PassbookLine> passbookFor(Book book, String memberId) {
  final items = <(DateTime, int, Deposit?, PassbookEntry?)>[
    for (final d in book.deposits.where((d) => d.memberId == memberId))
      (d.at, 0, d, null),
    for (final e in book.entries.where((e) => e.memberId == memberId))
      (e.at, 1, null, e),
  ];
  items.sort((a, b) {
    final t = a.$1.compareTo(b.$1);
    return t != 0 ? t : a.$2.compareTo(b.$2);
  });
  var balance = 0;
  return [
    for (final (at, _, d, e) in items)
      if (d != null)
        PassbookLine(
          at: at,
          description: describeDeposit(d),
          deposit: d,
          balanceAfter: balance,
        )
      else
        PassbookLine(
          at: at,
          description: describeEntry(e!, book.currency),
          entry: e,
          balanceAfter: balance += e.signedAmount,
        ),
  ];
}

/// A plain-text passbook to copy into a chat or print for the member.
String passbookText(Book book, String memberId) {
  final m = book.memberById(memberId);
  if (m == null) return '';
  final c = book.currency;
  final grams = book.gramsFor(memberId);
  final out = StringBuffer()
    ..writeln(book.centreName.isEmpty ? 'Passbook' : book.centreName)
    ..writeln(
      'Member: ${m.name}${m.memberNo.isEmpty ? '' : ' (${m.memberNo})'}',
    )
    ..writeln(
      'Deposited: ${formatKg(grams.gross)} gross, '
      '${formatKg(grams.adjusted)} after moisture',
    )
    ..writeln();
  for (final line in passbookFor(book, memberId)) {
    final e = line.entry;
    final money = e == null
        ? ''
        : '  ${e.signedAmount >= 0 ? '+' : '-'}${formatMoney(e.amount, c)}'
              '  bal ${formatMoney(line.balanceAfter, c)}';
    out.writeln('${_date(line.at)}  ${line.description}$money');
  }
  final bal = book.balanceFor(memberId);
  out
    ..writeln()
    ..writeln(
      bal >= 0
          ? 'Due to member: ${formatMoney(bal, c)}'
          : 'Member owes: ${formatMoney(-bal, c)}',
    );
  return out.toString();
}

/// The settlement sheet for a sold lot, for the notice board: what it sold
/// for, what came off, and each member's share with the weights behind it.
String settlementText(Book book, String lotId) {
  final lot = book.lotById(lotId);
  final sale = lot?.sale;
  if (lot == null || sale == null) return '';
  final c = book.currency;
  final deposits = {for (final d in book.depositsInLot(lotId)) d.id: d};
  final out = StringBuffer()
    ..writeln(
      '${book.centreName.isEmpty ? '' : '${book.centreName} — '}'
      'Lot ${lot.code} (${lot.commodity})',
    )
    ..writeln('Sold ${_date(sale.at)} to ${sale.buyer}');
  if (sale.invoiceRef.isNotEmpty) out.writeln('Invoice: ${sale.invoiceRef}');
  out.writeln('Sale amount: ${formatMoney(sale.grossMinor, c)}');
  for (var i = 0; i < sale.costs.length; i++) {
    out.writeln(
      '  less ${sale.costs[i].label}: ${formatMoney(sale.costAmounts[i], c)}',
    );
  }
  out
    ..writeln('Net to members: ${formatMoney(sale.netMinor, c)}')
    ..writeln();
  final byMember = <String, ({int grams, int amount})>{};
  for (final a in sale.allocations) {
    final prev = byMember[a.memberId] ?? (grams: 0, amount: 0);
    byMember[a.memberId] = (
      grams: prev.grams + (deposits[a.depositId]?.adjustedGrams ?? 0),
      amount: prev.amount + a.amount,
    );
  }
  for (final MapEntry(key: id, value: v) in byMember.entries) {
    final name = book.memberById(id)?.name ?? id;
    out.writeln('$name: ${formatKg(v.grams)} → ${formatMoney(v.amount, c)}');
  }
  return out.toString();
}

String _csvField(String s) {
  // Guard against spreadsheet formula injection from a typed name or note.
  // A plain number such as -25.50 is left alone.
  final number = RegExp(r'^-?\d+(\.\d+)?$').hasMatch(s);
  final safe = !number && RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s;
  return safe.contains(RegExp(r'[",\n\r]'))
      ? '"${safe.replaceAll('"', '""')}"'
      : safe;
}

String _major(int minor) {
  final neg = minor < 0 ? '-' : '';
  final a = minor.abs();
  return '$neg${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
}

String _kg(int grams) =>
    '${grams ~/ 1000}.${(grams % 1000).toString().padLeft(3, '0')}';

/// Every deposit, one row each, for the accountant or a spreadsheet.
String depositsCsv(Book book) {
  final rows = <List<String>>[
    [
      'date',
      'member',
      'member_no',
      'commodity',
      'gross_kg',
      'moisture_pct',
      'grade',
      'grade_factor',
      'standard_moisture_pct',
      'adjusted_kg',
      'lot',
      'share_${book.currency.code.toLowerCase()}',
    ],
  ];
  final shares = <String, int>{};
  for (final l in book.lots) {
    for (final a in l.sale?.allocations ?? const []) {
      shares[a.depositId] = a.amount;
    }
  }
  for (final d in book.deposits) {
    final m = book.memberById(d.memberId);
    final share = shares[d.id];
    rows.add([
      _date(d.at),
      m?.name ?? '',
      m?.memberNo ?? '',
      d.commodity,
      _kg(d.grossGrams),
      _major(d.moistureBp),
      d.gradeCode,
      '${d.gradeFactorPerMille}',
      _major(d.standardMoistureBp),
      _kg(d.adjustedGrams),
      d.lotId == null ? '' : book.lotById(d.lotId!)?.code ?? '',
      share == null ? '' : _major(share),
    ]);
  }
  return rows.map((r) => r.map(_csvField).join(',')).join('\n');
}

/// Every passbook money line, one row each.
String passbookCsv(Book book) {
  final rows = <List<String>>[
    ['date', 'member', 'member_no', 'kind', 'amount', 'lot', 'note'],
  ];
  for (final e in book.entries) {
    final m = book.memberById(e.memberId);
    rows.add([
      _date(e.at),
      m?.name ?? '',
      m?.memberNo ?? '',
      e.kind.name,
      _major(e.signedAmount),
      e.lotId == null ? '' : book.lotById(e.lotId!)?.code ?? '',
      e.note,
    ]);
  }
  return rows.map((r) => r.map(_csvField).join(',')).join('\n');
}
