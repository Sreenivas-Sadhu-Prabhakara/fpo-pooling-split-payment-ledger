import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpo_pool_ledger/data/book_repository.dart';
import 'package:fpo_pool_ledger/data/book_store.dart';
import 'package:fpo_pool_ledger/domain/book.dart';
import 'package:fpo_pool_ledger/main.dart';

/// These drive the real widget tree over a book held in memory: the counter
/// slip, pooling, the sale, and the passbook. `BookRepository.unavailable()`
/// keeps them off the storage plugin; everything else is the real thing.
Future<BookStore> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  var tick = 0;
  final store = BookStore(
    BookRepository.unavailable(),
    clock: () => DateTime(2026, 10, 1, 9).add(Duration(minutes: tick++)),
  );
  await tester.pumpWidget(FpoPoolApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

Future<void> recordDeposit(
  WidgetTester tester, {
  required String member,
  required String crop,
  required String kg,
  required String moisture,
  String grade = 'A',
}) async {
  await tester.tap(find.text('Record deposit'));
  await tester.pumpAndSettle();
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), member);
  await tester.enterText(fields.at(1), crop);
  await tester.enterText(fields.at(2), kg);
  await tester.enterText(fields.at(3), moisture);
  await tester.tap(find.textContaining('$grade ×'));
  await tester.pumpAndSettle();
  final save = find.widgetWithText(FilledButton, 'Save deposit');
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty book explains itself and warns about storage', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('FPO Pool Ledger'), findsOneWidget);
    expect(find.text('No deposits yet'), findsOneWidget);
    expect(find.text('0 kg'), findsOneWidget);
    expect(find.textContaining('Nothing will be kept'), findsOneWidget);
  });

  testWidgets('the counter slip refuses wet produce and saves good produce', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await tester.tap(find.text('Record deposit'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing is saved until you press Save.'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Lakshmi');
    await tester.enterText(fields.at(1), 'Paddy');
    await tester.enterText(fields.at(2), '100');
    await tester.enterText(fields.at(3), '30');
    await tester.pumpAndSettle();
    expect(find.textContaining('dry it and bring it back'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Save deposit');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(fields.at(3), '17');
    await tester.pumpAndSettle();
    expect(find.text('New member — will be added to the book'), findsOneWidget);
    expect(find.textContaining('Counts as 96.512 kg'), findsOneWidget);
    expect(store.book.deposits, isEmpty);

    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.book.deposits.single.adjustedGrams, 96512);
    expect(store.book.members.single.name, 'Lakshmi');
  });

  testWidgets('deposit → lot → sale → passbook → payment', (tester) async {
    final store = await pumpApp(tester);
    await recordDeposit(
      tester,
      member: 'Lakshmi',
      crop: 'Paddy',
      kg: '100',
      moisture: '14',
    );
    await recordDeposit(
      tester,
      member: 'Ravi',
      crop: 'Paddy',
      kg: '100',
      moisture: '14',
    );
    expect(find.text('200 kg'), findsOneWidget);

    // Pool both into a lot.
    await tester.tap(find.text('Lots'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pool a lot'));
    await tester.pumpAndSettle();
    expect(
      find.text('2 deposits · 200 kg at standard moisture'),
      findsOneWidget,
    );
    await tester.tap(find.text('Create lot'));
    await tester.pumpAndSettle();
    final lot = store.book.lots.single;
    expect(store.book.depositsInLot(lot.id), hasLength(2));

    // Record the sale with one shared cost.
    await tester.tap(find.text('${lot.code} · Paddy'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Rice Mill');
    await tester.enterText(fields.at(1), 'INV-1');
    await tester.enterText(fields.at(2), '40000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a shared cost'));
    await tester.tap(find.text('Add a shared cost'));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogFields.at(0), 'Transport');
    await tester.enterText(dialogFields.at(1), '1000.01');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // 40,000 − 1,000.01 = 38,999.99 split evenly: one spare paisa to the
    // earlier deposit.
    expect(find.text('₹38,999.99'), findsOneWidget);
    expect(find.text('₹19,500'), findsOneWidget);
    expect(find.text('₹19,499.99'), findsOneWidget);
    expect(store.book.entries, isEmpty);

    final settle = find.text('Settle and credit passbooks');
    await tester.ensureVisible(settle);
    await tester.tap(settle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settle').last);
    await tester.pumpAndSettle();
    expect(store.book.lots.single.isSold, isTrue);
    expect(store.book.totalDueToMembers, 3899999);
    expect(find.textContaining('Net to members: ₹38,999.99'), findsOneWidget);

    // Lakshmi's passbook, and paying her part of it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(find.text('₹38,999.99'), findsOneWidget);
    await tester.tap(find.text('Lakshmi'));
    await tester.pumpAndSettle();
    expect(find.text('Due to Lakshmi'), findsOneWidget);
    expect(find.text('₹19,500'), findsWidgets);

    await tester.tap(find.text('Pay member'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '20000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Record the rest as an advance'),
      findsOneWidget,
    );
    final lakshmi = store.book.memberByName('Lakshmi')!.id;
    expect(store.book.balanceFor(lakshmi), 1950000);

    await tester.tap(find.text('Pay member'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '19500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.book.balanceFor(lakshmi), 0);
    expect(
      store.book.entries.where((e) => e.kind == EntryKind.payment),
      hasLength(1),
    );
  });

  testWidgets('settings refuse nonsense quality rules', (tester) async {
    final store = await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), '20');
    await tester.enterText(fields.at(2), '15');
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('rejection limit cannot be below'),
      findsOneWidget,
    );
    expect(store.book.rules.standardMoistureBp, 1400);

    await tester.enterText(fields.at(2), '22');
    await tester.enterText(fields.at(3), 'FAQ=100, Non-FAQ=80');
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(store.book.rules.standardMoistureBp, 2000);
    expect(store.book.rules.grades.map((g) => g.factorPerMille), [1000, 800]);

    await tester.scrollUntilVisible(
      find.text('What this app does not do'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('does not raise GST e-invoices'),
      findsOneWidget,
    );
  });
}
