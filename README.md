# FPO Pool Ledger — pooling and split-payment ledger for FPO and coop collection centres

An offline Android/iOS app for the collection centre of a Farmer Producer Organisation or an
agricultural cooperative. It records each member's deposit (weight, moisture, grade), pools
deposits into lots, splits the net sale proceeds back to members by contribution — exactly, to
the paisa or centavo — and keeps a passbook per member.

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/) ·
explainer site: **[docs/index.html](docs/index.html)**
(<https://sreenivas-sadhu-prabhakara.github.io/fpo-pooling-split-payment-ledger/>).

## What it does

- **Counter slip.** Member, crop, weight in kg, moisture-meter reading, grade. The sheet shows
  what the deposit will count for before it is saved. A new name adds the member.
- **Moisture shrink.** Above the standard moisture, weight is brought down to the standard with
  the dry-matter formula `gross × (100 − m) ÷ (100 − standard)`, rounded to the gram. At or below
  the standard the gross weight stands. Above the rejection limit the deposit is refused.
- **Grade factors.** Each grade carries a share in thousandths (A = 1000, B = 950 …).
  *Contribution units* = adjusted grams × grade factor.
- **Frozen slips.** The standard, limit and factor used are stored on each deposit, so a later
  settings change never rewrites a weighed deposit.
- **Lots.** Waiting deposits of one crop are pooled into a lot; deposits can be taken out or the
  lot broken up until it is sold.
- **Settlement.** Sale amount less shared costs (flat, or a percentage of the sale) gives the net.
  The net is split per deposit by contribution units using the **largest-remainder method**, so
  the shares always sum to the net exactly. The full split is previewed before it is committed;
  on settlement each member gets one payout line. A settlement can be reversed and redone.
- **Passbook.** Deposits, payouts, payments to the member and advances (seed, fertiliser, cash)
  with a running balance. A payment larger than what is owed is refused — the excess is an
  advance, recorded as one.
- **Out of the phone.** Settlement sheet and passbook as plain text (copy to clipboard), CSV of
  every deposit and every passbook line. The app never sends anything itself.

## Who it's for

FPO / producer-company collection centres in India and agricultural cooperatives in the
Philippines that aggregate members' produce and sell it in bulk — the operator at the
weighbridge, and the members who want to see how their share was worked out.

## Rules it implements

| Rule | What the app does with it |
| --- | --- |
| Producer Companies — Chapter XXIA of the Companies Act, 2013 (India) | Per-member record of produce supplied and the amount paid for it. No patronage bonus, dividend or limited-return computation. |
| Philippine Cooperative Code of 2008 (Republic Act No. 9520), Cooperative Development Authority | The same per-member record of marketing transactions. No interest on share capital or patronage-refund computation. |
| GST e-invoicing (India) / BIR invoicing (Philippines) on the bulk sale | Records the invoice number and, if the sale was e-invoiced, the IRN against the lot. Whether a sale needs an e-invoice depends on the goods, their tax treatment and your turnover — **check current rules**. No invoice is generated. |
| Standard moisture, rejection limit, grade factors | **User-editable parameters** (buyer contract, commodity specification, bye-laws). Defaults 14% / 25% / A=100, B=95, C=90 are placeholders — **check current rules** for your crop. |

## Install and run

Flutter 3.44 or newer (Dart 3.12).

```sh
flutter pub get
flutter run                 # on a connected phone or emulator

flutter test                # domain unit tests + widget tests of the whole flow
flutter analyze

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

### Layout

```
lib/
  domain/   pure Dart, every rule, no Flutter imports (a test enforces this)
    money.dart       integer paise/centavos, grams, basis points; parsing and formatting
    quality.dart     moisture shrink, grades, deposit validation
    pooling.dart     cost lines, largest-remainder split, settlement
    book.dart        members, deposits, lots, passbook; every change and its refusals; JSON
    statements.dart  passbook lines, settlement sheet, CSV export
  data/     one JSON document in shared_preferences
  ui/       screens
test/       unit tests per domain file + widget tests of the counter → lot → sale → payment flow
docs/       the GitHub Pages explainer
```

One runtime dependency besides Flutter: `shared_preferences`, to keep the book on the phone.
No state-management, HTTP, analytics or crash-reporting package; copying out uses Flutter's own
clipboard.

## Scope and accuracy — what it does NOT do

- **No cloud, no sync, no backup.** One book on one phone. Two clerks cannot keep it at once. If
  the phone is lost, the book goes with it; the CSV export is the only backup.
- **No money movement.** Payouts and payments record what you pay through cash, bank, UPI or
  GCash. Nothing is paid by the app.
- **No invoicing.** It does not raise GST e-invoices or BIR invoices or talk to any portal.
- **Not an accounting package or statutory register.** No dividends, patronage bonus/refunds,
  interest on share capital, taxes or TDS, share-capital register, or annual accounts.
- **One price per lot.** Quality differences are a single share factor per grade, not separate
  per-grade prices; storage losses, warehouse receipts and partial lot sales are not modelled.
- **Losses are refused.** If shared costs exceed the sale, the app will not settle; a loss is a
  board decision recorded outside the app.
- **Placeholder quality defaults.** The moisture standard, limit and grade factors must be set
  from your own contract or specification.
- **English-only interface**; ₹ and ₱ supported.

Calls made while building, noted for review: deposits below the standard moisture get no weight
bonus; shares are rounded per deposit (not per member) so each slip has a traceable amount;
reversing a settlement keeps payments already made, which can leave a member showing as owing.

MIT licensed.
