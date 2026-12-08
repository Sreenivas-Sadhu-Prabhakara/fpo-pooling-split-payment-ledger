import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/money.dart';
import '../domain/statements.dart';
import 'app_scope.dart';
import 'common.dart';

Future<void> showNewLotSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const NewLotSheet(),
    );

/// Pools waiting deposits of one crop into a lot for sale. Every waiting
/// deposit of the crop starts ticked; untick any that stay behind.
class NewLotSheet extends StatefulWidget {
  const NewLotSheet({super.key});

  @override
  State<NewLotSheet> createState() => _NewLotSheetState();
}

class _NewLotSheetState extends State<NewLotSheet> {
  String? _commodity;
  final _code = TextEditingController();
  Set<String> _picked = {};

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _choose(String commodity) {
    final store = BookScope.read(context);
    final now = store.now();
    setState(() {
      _commodity = commodity;
      _picked = store.book.unpooledOf(commodity).map((d) => d.id).toSet();
      _code.text =
          '${commodity.toUpperCase().replaceAll(RegExp(r'\s+'), '-')}-'
          '${shortDate(now).replaceAll('-', '')}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final book = BookScope.of(context).book;
    final waiting = book.unpooledDeposits;
    final crops = <String>{};
    final choices = [
      for (final d in waiting)
        if (crops.add(d.commodity.toLowerCase())) d.commodity,
    ];
    if (_commodity == null && choices.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _commodity == null) _choose(choices.first);
      });
    }
    final List<Deposit> list = _commodity == null
        ? const []
        : book.unpooledOf(_commodity!);
    final grams = list
        .where((d) => _picked.contains(d.id))
        .fold<int>(0, (s, d) => s + d.adjustedGrams);
    final t = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Pool a lot', style: t.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final c in choices)
                ChoiceChip(
                  label: Text(c),
                  selected: c.toLowerCase() == _commodity?.toLowerCase(),
                  onSelected: (_) => _choose(c),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'Lot name'),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final d in list)
                  CheckboxListTile(
                    value: _picked.contains(d.id),
                    onChanged: (v) => setState(
                      () =>
                          v == true ? _picked.add(d.id) : _picked.remove(d.id),
                    ),
                    title: Text(book.memberById(d.memberId)?.name ?? '?'),
                    subtitle: Text(describeDeposit(d)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${_picked.length} deposits · ${formatKg(grams)} at standard moisture',
            style: t.titleMedium,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _picked.isEmpty ? null : _create,
            child: const Text('Create lot'),
          ),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final store = BookScope.read(context);
    final error = await store.apply(
      (b) => b.createLot(
        id: store.newId('l'),
        code: _code.text,
        depositIds: _picked.toList(),
        at: store.now(),
      ),
    );
    if (!mounted) return;
    if (error != null) {
      say(context, error);
      return;
    }
    Navigator.pop(context);
    say(context, 'Lot ${_code.text.trim()} created.');
  }
}
