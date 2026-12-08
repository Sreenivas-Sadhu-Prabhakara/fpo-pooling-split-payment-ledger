import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/money.dart';
import '../domain/statements.dart';
import 'app_scope.dart';
import 'common.dart';
import 'deposit_sheet.dart';
import 'lot_screen.dart';
import 'member_screen.dart';
import 'new_lot_sheet.dart';
import 'settings_screen.dart';
import 'theme.dart';

/// Three tabs, in the order the work happens: produce comes in at the
/// counter, is pooled into lots and sold, and the money goes back to members.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final warning =
        store.saveError ??
        (store.isPersistent
            ? null
            : 'This phone gave the app no storage. Nothing will be kept.');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          book.centreName.isEmpty ? 'FPO Pool Ledger' : book.centreName,
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (warning != null)
            MaterialBanner(
              content: Text(warning),
              actions: const [SizedBox.shrink()],
            ),
          Expanded(
            child: switch (_tab) {
              0 => _CollectTab(book: book),
              1 => _LotsTab(book: book),
              _ => _MembersTab(book: book),
            },
          ),
        ],
      ),
      floatingActionButton: switch (_tab) {
        0 => FloatingActionButton.extended(
          onPressed: () => showDepositSheet(context),
          icon: const Icon(Icons.scale_outlined),
          label: const Text('Record deposit'),
        ),
        1 when book.unpooledDeposits.isNotEmpty =>
          FloatingActionButton.extended(
            onPressed: () => showNewLotSheet(context),
            icon: const Icon(Icons.inventory_2_outlined),
            label: const Text('Pool a lot'),
          ),
        2 => FloatingActionButton.extended(
          onPressed: () => addMemberDialog(context),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Add member'),
        ),
        _ => null,
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.scale_outlined),
            label: 'Collect',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Lots',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            label: 'Members',
          ),
        ],
      ),
    );
  }
}

class _CollectTab extends StatelessWidget {
  const _CollectTab({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final waiting = book.unpooledDeposits;
    final grams = waiting.fold<int>(0, (s, d) => s + d.adjustedGrams);
    final all = [...book.deposits]..sort((a, b) => b.at.compareTo(a.at));
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Headline(
          caption: 'Waiting at the centre, at standard moisture',
          value: formatKg(grams),
          detail:
              '${waiting.length} deposit${waiting.length == 1 ? '' : 's'} '
              'not yet in a lot',
        ),
        const Divider(),
        if (all.isEmpty)
          const EmptyNote(
            title: 'No deposits yet',
            body:
                'Weigh a member’s produce, read the moisture meter, pick the '
                'grade, and record it here. That slip is their claim on the '
                'sale.',
          ),
        for (final d in all)
          ListTile(
            title: Text(book.memberById(d.memberId)?.name ?? '?'),
            subtitle: Text('${shortDate(d.at)} · ${describeDeposit(d)}'),
            trailing: Text(
              d.lotId == null ? 'waiting' : book.lotById(d.lotId!)?.code ?? '',
            ),
            onTap: d.lotId == null ? () => _offerDelete(context, d) : null,
          ),
      ],
    );
  }

  Future<void> _offerDelete(BuildContext context, Deposit d) async {
    final store = BookScope.read(context);
    final yes = await confirm(
      context,
      title: 'Strike out this deposit?',
      body:
          '${describeDeposit(d)}\n\nOnly do this for a slip recorded by '
          'mistake. Once a deposit is in a lot it can no longer be struck out.',
      yes: 'Strike out',
      destructive: true,
    );
    if (!yes) return;
    final error = await store.apply((b) => b.deleteDeposit(d.id));
    if (error != null && context.mounted) say(context, error);
  }
}

class _LotsTab extends StatelessWidget {
  const _LotsTab({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final lots = [...book.lots]
      ..sort((a, b) {
        if (a.isSold != b.isSold) return a.isSold ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });
    final c = book.currency;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Headline(
          caption: 'Lots waiting for a sale',
          value: '${lots.where((l) => !l.isSold).length}',
          detail: '${lots.where((l) => l.isSold).length} settled',
        ),
        const Divider(),
        if (lots.isEmpty)
          const EmptyNote(
            title: 'No lots yet',
            body:
                'When there is enough of one crop to sell, pool the waiting '
                'deposits into a lot. When the buyer pays, record the sale on '
                'the lot and the app splits it among the members.',
          ),
        for (final l in lots)
          ListTile(
            title: Text('${l.code} · ${l.commodity}'),
            subtitle: Text(_lotLine(book, l)),
            trailing: l.isSold
                ? Text(formatMoney(l.sale!.netMinor, c))
                : const Text('unsold'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => LotScreen(lotId: l.id)),
            ),
          ),
      ],
    );
  }

  static String _lotLine(Book book, Lot l) {
    final ds = book.depositsInLot(l.id);
    final grams = ds.fold<int>(0, (s, d) => s + d.adjustedGrams);
    final members = ds.map((d) => d.memberId).toSet().length;
    return '${formatKg(grams)} from $members member${members == 1 ? '' : 's'}';
  }
}

class _MembersTab extends StatelessWidget {
  const _MembersTab({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final c = book.currency;
    final scheme = Theme.of(context).colorScheme;
    final members = [...book.members]
      ..sort((a, b) {
        final byBalance = book
            .balanceFor(b.id)
            .compareTo(book.balanceFor(a.id));
        return byBalance != 0 ? byBalance : a.name.compareTo(b.name);
      });
    final recoverable = book.totalRecoverable;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Headline(
          caption: 'Still to pay out to members',
          value: formatMoney(book.totalDueToMembers, c),
          color: AppTheme.balanceInk(book.totalDueToMembers, scheme),
          detail: recoverable == 0
              ? null
              : '${formatMoney(recoverable, c)} in advances to recover',
        ),
        const Divider(),
        if (members.isEmpty)
          const EmptyNote(
            title: 'No members yet',
            body:
                'Add members here, or just type a new name when you record '
                'their first deposit.',
          ),
        for (final m in members)
          ListTile(
            title: Text(m.name),
            subtitle: Text(
              [
                if (m.memberNo.isNotEmpty) m.memberNo,
                '${formatKg(book.gramsFor(m.id).adjusted)} deposited',
              ].join(' · '),
            ),
            trailing: Text(
              formatMoney(book.balanceFor(m.id), c),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppTheme.balanceInk(book.balanceFor(m.id), scheme),
              ),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => MemberScreen(memberId: m.id),
              ),
            ),
          ),
      ],
    );
  }
}
