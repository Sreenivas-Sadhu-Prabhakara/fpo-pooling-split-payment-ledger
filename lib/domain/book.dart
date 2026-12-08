/// The collection centre's book: members, deposits, pooled lots and each
/// member's passbook.
///
/// [Book] is immutable. Every change returns a new book or throws a
/// [BookException] that says, in words a counter clerk can act on, why the
/// change was refused. Ids and timestamps are passed in, so every rule here
/// runs and is tested without a device or a clock.
library;

import 'money.dart';
import 'pooling.dart';
import 'quality.dart';

class BookException implements Exception {
  const BookException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Member {
  const Member({required this.id, required this.name, this.memberNo = ''});

  final String id;
  final String name;

  /// The FPO/coop's own membership or folio number, if it uses one.
  final String memberNo;

  Member copyWith({String? name, String? memberNo}) => Member(
    id: id,
    name: name ?? this.name,
    memberNo: memberNo ?? this.memberNo,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'memberNo': memberNo,
  };

  static Member? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final no = json['memberNo'];
    if (id is! String || name is! String) return null;
    return Member(id: id, name: name, memberNo: no is String ? no : '');
  }
}

/// One weighing at the counter, with the quality figures frozen as they were.
class Deposit {
  const Deposit({
    required this.id,
    required this.memberId,
    required this.commodity,
    required this.grossGrams,
    required this.moistureBp,
    required this.gradeCode,
    required this.gradeFactorPerMille,
    required this.standardMoistureBp,
    required this.adjustedGrams,
    required this.at,
    this.lotId,
  });

  final String id;
  final String memberId;
  final String commodity;
  final int grossGrams;
  final int moistureBp;
  final String gradeCode;
  final int gradeFactorPerMille;
  final int standardMoistureBp;
  final int adjustedGrams;
  final DateTime at;

  /// The lot it was pooled into, or null while it waits at the centre.
  final String? lotId;

  int get contributionUnits => adjustedGrams * gradeFactorPerMille;

  Deposit withLot(String? lotId) => Deposit(
    id: id,
    memberId: memberId,
    commodity: commodity,
    grossGrams: grossGrams,
    moistureBp: moistureBp,
    gradeCode: gradeCode,
    gradeFactorPerMille: gradeFactorPerMille,
    standardMoistureBp: standardMoistureBp,
    adjustedGrams: adjustedGrams,
    at: at,
    lotId: lotId,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'memberId': memberId,
    'commodity': commodity,
    'grossGrams': grossGrams,
    'moistureBp': moistureBp,
    'gradeCode': gradeCode,
    'gradeFactor': gradeFactorPerMille,
    'standardMoistureBp': standardMoistureBp,
    'adjustedGrams': adjustedGrams,
    'at': at.toIso8601String(),
    'lotId': lotId,
  };

  static Deposit? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final memberId = json['memberId'];
    final commodity = json['commodity'];
    final gross = json['grossGrams'];
    final moisture = json['moistureBp'];
    final grade = json['gradeCode'];
    final factor = json['gradeFactor'];
    final std = json['standardMoistureBp'];
    final adjusted = json['adjustedGrams'];
    final at = DateTime.tryParse('${json['at']}');
    final lotId = json['lotId'];
    if (id is! String ||
        memberId is! String ||
        commodity is! String ||
        gross is! int ||
        moisture is! int ||
        grade is! String ||
        factor is! int ||
        std is! int ||
        adjusted is! int ||
        at == null) {
      return null;
    }
    return Deposit(
      id: id,
      memberId: memberId,
      commodity: commodity,
      grossGrams: gross,
      moistureBp: moisture,
      gradeCode: grade,
      gradeFactorPerMille: factor,
      standardMoistureBp: std,
      adjustedGrams: adjusted,
      at: at,
      lotId: lotId is String ? lotId : null,
    );
  }
}

/// What the buyer paid for a lot, and how it was split.
class Sale {
  const Sale({
    required this.buyer,
    required this.invoiceRef,
    required this.grossMinor,
    required this.costs,
    required this.costAmounts,
    required this.allocations,
    required this.at,
  });

  final String buyer;

  /// The sale invoice number — and its IRN, if the sale was e-invoiced —
  /// copied from the invoice the FPO raised. Recorded, not generated.
  final String invoiceRef;
  final int grossMinor;
  final List<CostLine> costs;
  final List<int> costAmounts;
  final List<Allocation> allocations;
  final DateTime at;

  int get totalCosts => costAmounts.fold(0, (a, b) => a + b);
  int get netMinor => grossMinor - totalCosts;

  Map<String, Object?> toJson() => {
    'buyer': buyer,
    'invoiceRef': invoiceRef,
    'grossMinor': grossMinor,
    'costs': [for (final c in costs) c.toJson()],
    'costAmounts': costAmounts,
    'allocations': [for (final a in allocations) a.toJson()],
    'at': at.toIso8601String(),
  };

  static Sale? fromJson(Object? json) {
    if (json is! Map) return null;
    final buyer = json['buyer'];
    final ref = json['invoiceRef'];
    final gross = json['grossMinor'];
    final at = DateTime.tryParse('${json['at']}');
    final rawCosts = json['costs'];
    final rawAmounts = json['costAmounts'];
    final rawAlloc = json['allocations'];
    if (buyer is! String ||
        ref is! String ||
        gross is! int ||
        at == null ||
        rawCosts is! List ||
        rawAmounts is! List ||
        rawAlloc is! List) {
      return null;
    }
    final costs = [for (final c in rawCosts) ?CostLine.fromJson(c)];
    final amounts = [for (final a in rawAmounts) ?(a is int ? a : null)];
    final allocations = [for (final a in rawAlloc) ?Allocation.fromJson(a)];
    if (costs.length != rawCosts.length ||
        amounts.length != costs.length ||
        allocations.length != rawAlloc.length) {
      return null;
    }
    return Sale(
      buyer: buyer,
      invoiceRef: ref,
      grossMinor: gross,
      costs: costs,
      costAmounts: amounts,
      allocations: allocations,
      at: at,
    );
  }
}

/// A pool of deposits of one commodity, sold together.
class Lot {
  const Lot({
    required this.id,
    required this.code,
    required this.commodity,
    required this.createdAt,
    this.sale,
  });

  final String id;

  /// The name the centre writes on the bags, e.g. `PADDY-2026-07`.
  final String code;
  final String commodity;
  final DateTime createdAt;
  final Sale? sale;

  bool get isSold => sale != null;

  Lot withSale(Sale? sale) => Lot(
    id: id,
    code: code,
    commodity: commodity,
    createdAt: createdAt,
    sale: sale,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'commodity': commodity,
    'createdAt': createdAt.toIso8601String(),
    'sale': sale?.toJson(),
  };

  static Lot? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final code = json['code'];
    final commodity = json['commodity'];
    final at = DateTime.tryParse('${json['createdAt']}');
    if (id is! String ||
        code is! String ||
        commodity is! String ||
        at == null) {
      return null;
    }
    final rawSale = json['sale'];
    final sale = rawSale == null ? null : Sale.fromJson(rawSale);
    if (rawSale != null && sale == null) return null;
    return Lot(
      id: id,
      code: code,
      commodity: commodity,
      createdAt: at,
      sale: sale,
    );
  }
}

enum EntryKind {
  /// The member's share of a settled lot: the FPO now owes it to them.
  payout,

  /// Cash or bank transfer handed to the member: reduces what is owed.
  payment,

  /// Money the member owes the FPO — an input advance, a loan instalment —
  /// recovered from their payouts.
  advance,
}

/// One money line in a member's passbook.
class PassbookEntry {
  const PassbookEntry({
    required this.id,
    required this.memberId,
    required this.kind,
    required this.amount,
    required this.at,
    this.note = '',
    this.lotId,
  });

  final String id;
  final String memberId;
  final EntryKind kind;

  /// Always positive; [kind] says which way it moves the balance.
  final int amount;
  final DateTime at;
  final String note;
  final String? lotId;

  /// The change this line makes to what the FPO owes the member.
  int get signedAmount => kind == EntryKind.payout ? amount : -amount;

  Map<String, Object?> toJson() => {
    'id': id,
    'memberId': memberId,
    'kind': kind.name,
    'amount': amount,
    'at': at.toIso8601String(),
    'note': note,
    'lotId': lotId,
  };

  static PassbookEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final memberId = json['memberId'];
    final kind = EntryKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull;
    final amount = json['amount'];
    final at = DateTime.tryParse('${json['at']}');
    final note = json['note'];
    final lotId = json['lotId'];
    if (id is! String ||
        memberId is! String ||
        kind == null ||
        amount is! int ||
        amount <= 0 ||
        at == null) {
      return null;
    }
    return PassbookEntry(
      id: id,
      memberId: memberId,
      kind: kind,
      amount: amount,
      at: at,
      note: note is String ? note : '',
      lotId: lotId is String ? lotId : null,
    );
  }
}

/// A draft sale typed in on the lot screen, before it is split.
class SaleInput {
  const SaleInput({
    required this.buyer,
    required this.invoiceRef,
    required this.grossMinor,
    required this.costs,
  });

  final String buyer;
  final String invoiceRef;
  final int grossMinor;
  final List<CostLine> costs;
}

String _key(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

class Book {
  const Book({
    this.centreName = '',
    this.currency = Currency.inr,
    this.rules = QualityRules.defaults,
    this.members = const [],
    this.deposits = const [],
    this.lots = const [],
    this.entries = const [],
  });

  static const Book empty = Book();

  final String centreName;
  final Currency currency;
  final QualityRules rules;
  final List<Member> members;
  final List<Deposit> deposits;
  final List<Lot> lots;
  final List<PassbookEntry> entries;

  Book copyWith({
    String? centreName,
    Currency? currency,
    QualityRules? rules,
    List<Member>? members,
    List<Deposit>? deposits,
    List<Lot>? lots,
    List<PassbookEntry>? entries,
  }) => Book(
    centreName: centreName ?? this.centreName,
    currency: currency ?? this.currency,
    rules: rules ?? this.rules,
    members: members ?? this.members,
    deposits: deposits ?? this.deposits,
    lots: lots ?? this.lots,
    entries: entries ?? this.entries,
  );

  // ---- lookups ------------------------------------------------------------

  Member? memberById(String id) => members.where((m) => m.id == id).firstOrNull;

  Member? memberByName(String name) =>
      members.where((m) => _key(m.name) == _key(name)).firstOrNull;

  Deposit? depositById(String id) =>
      deposits.where((d) => d.id == id).firstOrNull;

  Lot? lotById(String id) => lots.where((l) => l.id == id).firstOrNull;

  List<Deposit> depositsInLot(String lotId) =>
      deposits.where((d) => d.lotId == lotId).toList();

  /// Deposits still waiting at the centre, oldest first.
  List<Deposit> get unpooledDeposits =>
      deposits.where((d) => d.lotId == null).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  /// Unpooled deposits of [commodity], matched ignoring case and spacing.
  List<Deposit> unpooledOf(String commodity) => unpooledDeposits
      .where((d) => _key(d.commodity) == _key(commodity))
      .toList();

  /// Every commodity name the centre has seen, in first-seen spelling.
  List<String> get commodities {
    final seen = <String, String>{};
    for (final d in deposits) {
      seen.putIfAbsent(_key(d.commodity), () => d.commodity);
    }
    return seen.values.toList();
  }

  /// What the FPO owes [memberId] right now. Negative means the member owes
  /// the FPO (an advance larger than their payouts so far).
  int balanceFor(String memberId) => entries
      .where((e) => e.memberId == memberId)
      .fold(0, (sum, e) => sum + e.signedAmount);

  /// Sum of every positive balance: what the FPO must still pay out.
  int get totalDueToMembers => members
      .map((m) => balanceFor(m.id))
      .where((b) => b > 0)
      .fold(0, (a, b) => a + b);

  /// Sum of every negative balance, as a positive number: advances still to
  /// be recovered.
  int get totalRecoverable => members
      .map((m) => balanceFor(m.id))
      .where((b) => b < 0)
      .fold(0, (a, b) => a - b);

  /// Gross and adjusted grams deposited by [memberId].
  ({int gross, int adjusted}) gramsFor(String memberId) {
    var gross = 0;
    var adjusted = 0;
    for (final d in deposits.where((d) => d.memberId == memberId)) {
      gross += d.grossGrams;
      adjusted += d.adjustedGrams;
    }
    return (gross: gross, adjusted: adjusted);
  }

  // ---- changes ------------------------------------------------------------

  Book addMember({
    required String id,
    required String name,
    String memberNo = '',
  }) {
    if (name.trim().isEmpty) throw const BookException('Enter a name.');
    if (memberByName(name) != null) {
      throw BookException('${name.trim()} is already a member.');
    }
    if (memberById(id) != null) throw const BookException('Duplicate id.');
    return copyWith(
      members: [
        ...members,
        Member(id: id, name: name.trim(), memberNo: memberNo.trim()),
      ],
    );
  }

  Book updateMember(String id, {String? name, String? memberNo}) {
    final m = memberById(id);
    if (m == null) throw const BookException('No such member.');
    if (name != null) {
      if (name.trim().isEmpty) throw const BookException('Enter a name.');
      final clash = memberByName(name);
      if (clash != null && clash.id != id) {
        throw BookException('${name.trim()} is already a member.');
      }
    }
    final next = m.copyWith(name: name?.trim(), memberNo: memberNo?.trim());
    return copyWith(members: [for (final x in members) x.id == id ? next : x]);
  }

  /// A member with nothing recorded against them can be removed. Anyone with
  /// a deposit or a passbook line stays, because their history is the record.
  Book removeMember(String id) {
    if (deposits.any((d) => d.memberId == id) ||
        entries.any((e) => e.memberId == id)) {
      throw const BookException(
        'This member has deposits or passbook lines and cannot be removed.',
      );
    }
    return copyWith(members: members.where((m) => m.id != id).toList());
  }

  Book recordDeposit({
    required String id,
    required String memberId,
    required AssessedDeposit assessed,
    required DateTime at,
  }) {
    if (memberById(memberId) == null) {
      throw const BookException('No such member.');
    }
    if (depositById(id) != null) throw const BookException('Duplicate id.');
    return copyWith(
      deposits: [
        ...deposits,
        Deposit(
          id: id,
          memberId: memberId,
          commodity: assessed.commodity,
          grossGrams: assessed.grossGrams,
          moistureBp: assessed.moistureBp,
          gradeCode: assessed.grade.code,
          gradeFactorPerMille: assessed.grade.factorPerMille,
          standardMoistureBp: assessed.standardMoistureBp,
          adjustedGrams: assessed.adjustedGrams,
          at: at,
        ),
      ],
    );
  }

  /// Only a deposit still waiting at the centre can be struck out.
  Book deleteDeposit(String id) {
    final d = depositById(id);
    if (d == null) throw const BookException('No such deposit.');
    if (d.lotId != null) {
      throw const BookException(
        'This deposit is in a lot. Take it out of the lot first.',
      );
    }
    return copyWith(deposits: deposits.where((x) => x.id != id).toList());
  }

  /// Pools [depositIds] into a new lot. They must all be waiting at the
  /// centre and all be of the lot's commodity.
  Book createLot({
    required String id,
    required String code,
    required List<String> depositIds,
    required DateTime at,
  }) {
    if (code.trim().isEmpty) throw const BookException('Name the lot.');
    if (lots.any((l) => _key(l.code) == _key(code))) {
      throw BookException('There is already a lot called ${code.trim()}.');
    }
    if (depositIds.isEmpty) {
      throw const BookException('Pick at least one deposit for the lot.');
    }
    final picked = <Deposit>[];
    for (final dId in depositIds.toSet()) {
      final d = depositById(dId);
      if (d == null) throw const BookException('No such deposit.');
      if (d.lotId != null) {
        throw const BookException('A deposit can only be in one lot.');
      }
      picked.add(d);
    }
    final commodity = picked.first.commodity;
    if (picked.any((d) => _key(d.commodity) != _key(commodity))) {
      throw const BookException('A lot holds one commodity only.');
    }
    final ids = picked.map((d) => d.id).toSet();
    return copyWith(
      lots: [
        ...lots,
        Lot(id: id, code: code.trim(), commodity: commodity, createdAt: at),
      ],
      deposits: [
        for (final d in deposits) ids.contains(d.id) ? d.withLot(id) : d,
      ],
    );
  }

  /// Takes one deposit back out of an unsold lot.
  Book removeFromLot(String depositId) {
    final d = depositById(depositId);
    if (d == null || d.lotId == null) {
      throw const BookException('That deposit is not in a lot.');
    }
    if (lotById(d.lotId!)!.isSold) {
      throw const BookException('The lot is already sold.');
    }
    return copyWith(
      deposits: [
        for (final x in deposits) x.id == depositId ? x.withLot(null) : x,
      ],
    );
  }

  /// Breaks up an unsold lot; its deposits go back to waiting.
  Book deleteLot(String lotId) {
    final lot = lotById(lotId);
    if (lot == null) throw const BookException('No such lot.');
    if (lot.isSold) {
      throw const BookException('Reverse the sale before deleting the lot.');
    }
    return copyWith(
      lots: lots.where((l) => l.id != lotId).toList(),
      deposits: [
        for (final d in deposits) d.lotId == lotId ? d.withLot(null) : d,
      ],
    );
  }

  /// The split a sale would produce, without changing the book. The lot
  /// screen shows this before anything is committed.
  Settlement previewSettlement(String lotId, SaleInput sale) {
    final lot = lotById(lotId);
    if (lot == null) throw const SettlementException('No such lot.');
    final inLot = depositsInLot(lotId)..sort((a, b) => a.at.compareTo(b.at));
    return settle(
      grossMinor: sale.grossMinor,
      costs: sale.costs,
      contributions: [
        for (final d in inLot)
          Contribution(
            depositId: d.id,
            memberId: d.memberId,
            units: d.contributionUnits,
          ),
      ],
    );
  }

  /// Records the sale of a lot and credits every member's passbook with their
  /// share, one payout line per member. [newEntryId] supplies an id for each.
  Book settleLot({
    required String lotId,
    required SaleInput sale,
    required DateTime at,
    required String Function() newEntryId,
  }) {
    final lot = lotById(lotId);
    if (lot == null) throw const BookException('No such lot.');
    if (lot.isSold) throw const BookException('This lot is already settled.');
    if (sale.buyer.trim().isEmpty) {
      throw const BookException('Who bought the lot?');
    }
    final Settlement s;
    try {
      s = previewSettlement(lotId, sale);
    } on SettlementException catch (e) {
      throw BookException(e.message);
    }
    final payouts = <PassbookEntry>[
      for (final MapEntry(key: memberId, value: amount) in s.perMember.entries)
        if (amount > 0)
          PassbookEntry(
            id: newEntryId(),
            memberId: memberId,
            kind: EntryKind.payout,
            amount: amount,
            at: at,
            note: 'Share of lot ${lot.code}',
            lotId: lotId,
          ),
    ];
    final recorded = Sale(
      buyer: sale.buyer.trim(),
      invoiceRef: sale.invoiceRef.trim(),
      grossMinor: s.grossMinor,
      costs: s.costs,
      costAmounts: s.costAmounts,
      allocations: s.allocations,
      at: at,
    );
    return copyWith(
      lots: [for (final l in lots) l.id == lotId ? l.withSale(recorded) : l],
      entries: [...entries, ...payouts],
    );
  }

  /// Undoes a settlement: the sale is forgotten and the payout lines come out
  /// of every passbook. Payments already made stay, so a member who was paid
  /// shows as overpaid until the corrected sale is settled again.
  Book reverseSettlement(String lotId) {
    final lot = lotById(lotId);
    if (lot == null || !lot.isSold) {
      throw const BookException('This lot has not been settled.');
    }
    return copyWith(
      lots: [for (final l in lots) l.id == lotId ? l.withSale(null) : l],
      entries: entries
          .where((e) => !(e.kind == EntryKind.payout && e.lotId == lotId))
          .toList(),
    );
  }

  /// Money paid to a member. It cannot exceed what they are owed: anything
  /// handed over beyond that is an advance and is recorded as one.
  Book recordPayment({
    required String id,
    required String memberId,
    required int amount,
    required DateTime at,
    String note = '',
  }) {
    _checkMoneyLine(memberId, amount);
    final due = balanceFor(memberId);
    if (amount > due) {
      throw BookException(
        due <= 0
            ? 'Nothing is owed to this member. Record it as an advance.'
            : 'Only ${formatMoney(due, currency)} is owed. Record the rest '
                  'as an advance.',
      );
    }
    return _withEntry(id, memberId, EntryKind.payment, amount, at, note);
  }

  /// Money the member owes the FPO, to be recovered from later payouts.
  Book recordAdvance({
    required String id,
    required String memberId,
    required int amount,
    required DateTime at,
    String note = '',
  }) {
    _checkMoneyLine(memberId, amount);
    return _withEntry(id, memberId, EntryKind.advance, amount, at, note);
  }

  /// Payments and advances can be struck out. Payouts belong to their lot and
  /// only leave with [reverseSettlement].
  Book deleteEntry(String entryId) {
    final e = entries.where((x) => x.id == entryId).firstOrNull;
    if (e == null) throw const BookException('No such line.');
    if (e.kind == EntryKind.payout) {
      throw const BookException(
        'A payout belongs to its lot. Reverse the lot’s sale instead.',
      );
    }
    return copyWith(entries: entries.where((x) => x.id != entryId).toList());
  }

  void _checkMoneyLine(String memberId, int amount) {
    if (memberById(memberId) == null) {
      throw const BookException('No such member.');
    }
    if (amount <= 0) throw const BookException('Enter an amount above zero.');
    if (amount > maxAmountMinor) {
      throw const BookException('That amount is too large.');
    }
  }

  Book _withEntry(
    String id,
    String memberId,
    EntryKind kind,
    int amount,
    DateTime at,
    String note,
  ) {
    if (entries.any((e) => e.id == id)) {
      throw const BookException('Duplicate id.');
    }
    return copyWith(
      entries: [
        ...entries,
        PassbookEntry(
          id: id,
          memberId: memberId,
          kind: kind,
          amount: amount,
          at: at,
          note: note.trim(),
        ),
      ],
    );
  }

  // ---- storage format -----------------------------------------------------

  static const int formatVersion = 1;

  Map<String, Object?> toJson() => {
    'version': formatVersion,
    'centreName': centreName,
    'currency': currency.code,
    'rules': rules.toJson(),
    'members': [for (final m in members) m.toJson()],
    'deposits': [for (final d in deposits) d.toJson()],
    'lots': [for (final l in lots) l.toJson()],
    'entries': [for (final e in entries) e.toJson()],
  };

  /// Reads a stored book. Records that do not parse are dropped one by one
  /// rather than losing the whole book; a document that is not a book at all
  /// throws [FormatException].
  static Book fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Not a book.');
    final v = json['version'];
    if (v is int && v > formatVersion) {
      throw const FormatException('Book written by a newer version.');
    }
    List<T> read<T>(String key, T? Function(Object?) parse) {
      final raw = json[key];
      if (raw is! List) return <T>[];
      return [for (final x in raw) ?parse(x)];
    }

    final name = json['centreName'];
    return Book(
      centreName: name is String ? name : '',
      currency: Currency.fromCode(
        json['currency'] is String ? json['currency'] as String : null,
      ),
      rules: QualityRules.fromJson(json['rules']),
      members: read('members', Member.fromJson),
      deposits: read('deposits', Deposit.fromJson),
      lots: read('lots', Lot.fromJson),
      entries: read('entries', PassbookEntry.fromJson),
    );
  }
}
