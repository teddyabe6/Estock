import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../widgets/common.dart';
import 'credit_detail_screen.dart';
import '../l10n/strings.dart';
import 'home_screen.dart' show owedBy;

/// Who owes what, and what is overdue — or, with [payables], what the shop
/// owes its suppliers.
///
/// Credit balances come from the server. They are not cached for offline use:
/// showing a stale balance while someone is deciding whether to extend more
/// credit would be worse than showing nothing.
class CreditScreen extends StatefulWidget {
  const CreditScreen({super.key, this.payables = false});

  /// The shop's own debts: deliveries taken on credit.
  final bool payables;

  @override
  State<CreditScreen> createState() => _CreditScreenState();
}

class _CreditScreenState extends State<CreditScreen> {
  final _search = TextEditingController();

  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _items = const [];
  String _view = 'outstanding';
  bool _loading = true;
  bool _offline = false;
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Search once somebody stops typing, not once per letter.
  void _searchLater() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load();
    });
  }

  static const _views = <(String, String)>[
    ('outstanding', 'Outstanding'),
    ('overdue', 'Overdue'),
    ('due_soon', 'Due soon'),
    ('paid', 'Paid'),
  ];

  String get _kind => widget.payables ? 'payable' : 'receivable';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final state = AppScope.of(context);
    try {
      final dynamic summary =
          await state.api.get('/credit/summary', query: {'kind': _kind});
      final needle = _search.text.trim();
      final dynamic page = await state.api.get(
        '/credit/transactions',
        query: {
          'kind': _kind,
          // A name is worth more than the view it happens to sit in:
          // somebody looking up "Yonas" does not know, or care, whether
          // he is overdue or merely outstanding.
          'view': needle.isEmpty ? _view : 'all',
          if (needle.isNotEmpty) 'q': needle,
          'limit': '100',
        },
      );
      if (!mounted) return;
      setState(() {
        _summary = Map<String, dynamic>.from(summary as Map);
        _items = ((page as Map<String, dynamic>)['items'] as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _offline = false;
        _loading = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _loading = false;
      });
    }
  }

  /// One debt, and the way in to doing something about it.
  Widget _row(
    BuildContext context,
    Map<String, dynamic> row,
    String currency,
  ) {
    final overdue = row['is_overdue'] as bool? ?? false;
    final status = row['status'] as String? ?? '';
    final settled = status == 'paid';

    return ListTile(
      title: Text(row['counterparty_name'] as String? ??
          (widget.payables ? tr('No supplier named') : tr('Not named'))),
      subtitle: Text(
        '${row['reference']} · '
        '${Money.dueLabel(row['due_date'] as String?, overdue, row['days_overdue'] as int?)}',
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            Money.format(row['balance'], currency: currency),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          // Late is the thing worth colouring.  The chip used to carry
          // the bookkeeping word, so the one row that needed chasing —
          // twenty-two days overdue — wore the calmest grey on screen.
          StatusChip(
            status: settled
                ? 'ok'
                : overdue
                    ? 'critical'
                    : 'warning',
            label: tr(settled
                ? 'paid'
                : overdue
                    ? 'overdue'
                    : status.replaceAll('_', ' ')),
          ),
        ],
      ),
      onTap: () async {
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => CreditDetailScreen(
            transactionId: row['id'] as String,
          ),
        ));
        // Taking a payment changes the row that was tapped, and the
        // figures above it.
        if (mounted) await _load();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.payables ? tr('What you owe suppliers') : tr('Credit')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            if (_summary != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        label: widget.payables ? tr('You owe') : tr('Owed to you'),
                        value: Money.format(_summary!['total_outstanding'],
                            currency: currency),
                        note: owedBy(_summary!, toSuppliers: widget.payables),
                      ),
                    ),
                    Expanded(
                      child: StatTile(
                        label: tr('Overdue'),
                        value:
                            Money.format(_summary!['overdue'], currency: currency),
                        tone: (Money.parse(_summary!['overdue']) ?? 0) > 0
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: widget.payables
                      ? tr('Which supplier?')
                      : tr('Who are you looking for?'),
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            _load();
                          },
                        ),
                ),
                onChanged: (_) {
                  setState(() {});
                  _searchLater();
                },
                onSubmitted: (_) => _load(),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: _views
                    .map((entry) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(tr(entry.$2)),
                            selected: _search.text.trim().isEmpty &&
                                _view == entry.$1,
                            onSelected: (_) {
                              setState(() {
                                _view = entry.$1;
                                _search.clear();
                              });
                              _load();
                            },
                          ),
                        ))
                    .toList(),
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_offline)
              EmptyState(
                icon: Icons.cloud_off,
                title: tr('Credit needs a connection'),
                message:
                    tr('Balances are not stored on the phone, so they are never shown out of date.'),
              )
            else if (_items.isEmpty)
              EmptyState(
                icon: Icons.receipt_long_outlined,
                title: tr('Nothing here'),
                message: tr('No balances match this view.'),
              )
            else
              ..._items.map((row) => _row(context, row, currency)),
          ],
        ),
      ),
    );
  }
}
