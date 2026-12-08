import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../models/sale.dart';
import '../widgets/common.dart';
import '../l10n/strings.dart';

/// A customer bringing something back (PRD 1, 10).
///
/// The counter is where this happens, so the phone is the right place for it.
/// It asks only what the person behind the counter can answer: how many of
/// each line are coming back, whether they can be sold again, and why. Stock,
/// value and money all follow on the server from the sale's own lines — an
/// outstanding balance absorbs the value before any cash leaves the till.
class SaleReturnScreen extends StatefulWidget {
  const SaleReturnScreen({super.key, required this.saleId});

  final String saleId;

  @override
  State<SaleReturnScreen> createState() => _SaleReturnScreenState();
}

class _SaleReturnScreenState extends State<SaleReturnScreen> {
  final _reason = TextEditingController();
  final _quantities = <String, TextEditingController>{};
  final _restock = <String, bool>{};

  /// Lines sold by the pack where single pieces are coming back instead:
  /// six bars out of a carton.
  final _inPieces = <String, bool>{};

  bool _pieces(ReturnableLine line) =>
      line.inPacks &&
      (_inPieces[line.saleLineId] ??
          // Part of a pack already back leaves a part only pieces can say.
          line.piecesReturnable / line.unitsPerPack !=
              (line.piecesReturnable / line.unitsPerPack).roundToDouble());

  /// What can still come back, in what is being typed.
  double _limit(ReturnableLine line) =>
      _pieces(line) ? line.piecesReturnable : line.returnable;

  /// The price of one of what is being typed.
  double _price(ReturnableLine line) =>
      _pieces(line) ? line.piecePrice : line.unitPrice;

  /// "1 Carton", "18 pcs", "2.5 kg": a quantity of this line, said whole.
  String _said(ReturnableLine line, double quantity) {
    final count = Money.quantity(quantity);
    if (line.inPacks && !_pieces(line)) return '$count ${line.packName}';
    final unit = line.unit == null ? '' : unitLabel(line.unit!);
    return '$count $unit'.trim();
  }

  List<ReturnableLine> _lines = const [];
  bool _loading = true;
  bool _saving = false;
  bool _offline = false;
  String? _error;
  String _idempotencyKey = Outbox.newId();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reason.dispose();
    for (final field in _quantities.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    try {
      final dynamic payload =
          await state.api.get('/sales/${widget.saleId}/returnable');
      if (!mounted) return;
      setState(() {
        _lines = ((payload as Map<String, dynamic>)['lines'] as List<dynamic>)
            .map((item) => ReturnableLine.fromJson(Map<String, dynamic>.from(item as Map)))
            .where((line) => line.returnable > 0)
            .toList();
        _offline = false;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
        _loading = false;
      });
    }
  }

  /// What the counter has actually typed, within what each line can give back.
  Map<String, double> get _coming {
    final coming = <String, double>{};
    for (final line in _lines) {
      final text = _quantities[line.saleLineId]?.text.trim() ?? '';
      if (text.isEmpty) continue;
      final typed = double.tryParse(text);
      if (typed == null || typed <= 0) continue;
      final limit = _limit(line);
      coming[line.saleLineId] = typed > limit ? limit : typed;
    }
    return coming;
  }

  bool get _ready => _coming.isNotEmpty && _reason.text.trim().length >= 3;

  /// What the goods coming back are worth.
  ///
  /// The one figure both sides of the counter care about, and the one this
  /// screen never said until it was over: a customer handing back two of
  /// something wants to hear the number before anybody agrees to it.
  double get _worth {
    final coming = _coming;
    var total = 0.0;
    for (final line in _lines) {
      final quantity = coming[line.saleLineId];
      if (quantity != null) total += quantity * _price(line);
    }
    return total;
  }

  /// True where somebody typed more than the line can give back.
  bool _overTyped(ReturnableLine line) {
    final typed = double.tryParse(_quantities[line.saleLineId]?.text.trim() ?? '');
    return typed != null && typed > _limit(line);
  }

  Future<void> _submit() async {
    if (!_ready) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final currency = state.session?.currency ?? 'ETB';
    try {
      final dynamic created =
          await state.api.post('/sales/${widget.saleId}/returns', body: {
        'lines': [
          for (final entry in _coming.entries)
            {
              'sale_line_id': entry.key,
              'quantity': entry.value.toString(),
              'restock': _restock[entry.key] ?? true,
              if (_lines.any((line) =>
                  line.saleLineId == entry.key && _pieces(line)))
                'in_product_unit': true,
            }
        ],
        'reason': _reason.text.trim(),
        'idempotency_key': _idempotencyKey,
      });
      final result = SaleReturn.fromJson(Map<String, dynamic>.from(created as Map));
      _idempotencyKey = Outbox.newId();
      messenger.showSnackBar(SnackBar(
        content: Text(
          [
            result.number,
            if (result.refunded > 0)
              tr('{amount} back',
                  {'amount': Money.format(result.refunded, currency: currency)}),
            if (result.credited > 0)
              tr('{amount} off what was owed',
                  {'amount': Money.format(result.credited, currency: currency)}),
          ].join(' · '),
        ),
      ));
      navigator.pop(true);
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection. A return moves stock and money, so it cannot wait in the outbox.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final coming = _coming.length;
    final currency = AppScope.of(context).session?.currency ?? 'ETB';

    return Scaffold(
      appBar: AppBar(title: Text(tr('Take goods back'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: tr('A return needs a connection'),
                    message:
                        tr('It moves stock and money together, so it cannot wait in the outbox the way a sale can.'),
                  )
                : _lines.isEmpty
                    ? EmptyState(
                        icon: Icons.assignment_turned_in_outlined,
                        title: tr('Nothing left to come back'),
                        message:
                            tr('Every line of this sale has already been returned.'),
                      )
                    : Column(
                        children: [
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 8),
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 12, 16, 4),
                                  child: Text(
                                    tr('Type how many of each are coming back. Anything not fit to sell again still comes back on the ledger and is then written off, so the loss has a reason.'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                for (final line in _lines) _line(context, line),
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 12, 16, 0),
                                  child: TextField(
                                    controller: _reason,
                                    decoration: InputDecoration(
                                      labelText: tr('Why it is coming back'),
                                      hintText: tr('e.g. wrong size'),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                if (_error != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 12, 16, 0),
                                    child: Text(
                                      _error!,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          SafeArea(
                            top: false,
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 8, 16, 12),
                              child: FilledButton(
                                onPressed: _saving || !_ready ? null : _submit,
                                child: Text(
                                  _saving
                                      ? tr('Saving…')
                                      : coming == 0
                                          ? tr('Type what is coming back')
                                          : _reason.text.trim().length < 3
                                              ? tr('Say why it is coming back')
                                              : tr('Take back {amount} of goods', {
                                                  'amount': Money.format(_worth,
                                                      currency: currency),
                                                }),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }

  Widget _line(BuildContext context, ReturnableLine line) {
    final theme = Theme.of(context);
    final field =
        _quantities.putIfAbsent(line.saleLineId, TextEditingController.new);
    final typed = (double.tryParse(field.text.trim()) ?? 0) > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: Text(line.description),
          subtitle: Text(
            [
              tr('{quantity} can come back',
                  {'quantity': _said(line, _limit(line))}),
              tr('{amount} each', {'amount': Money.amount(_price(line))}),
              if (line.returned > 0 && !_pieces(line))
                tr('{quantity} already back',
                    {'quantity': _said(line, line.returned)}),
            ].join(' · '),
            style: _overTyped(line)
                ? TextStyle(color: theme.colorScheme.error)
                : null,
          ),
          trailing: SizedBox(
            width: 128,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Expanded(
                  child: TextField(
                    controller: field,
                    textAlign: TextAlign.right,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: InputDecoration(
                      isDense: true,
                      errorText: _overTyped(line) ? '' : null,
                      errorStyle: const TextStyle(height: 0),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                // Most returns are the whole line, so it is one tap.
                TextButton(
                  onPressed: () => setState(() {
                    field.text = Money.plain(_limit(line));
                  }),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(36, 36),
                  ),
                  child: Text(tr('All|every one')),
                ),
              ],
            ),
          ),
        ),
        // Sold by the carton: the whole carton, or loose pieces of it.
        if (line.inPacks)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: Key('returnPacks-${line.saleLineId}'),
                  label: Text(line.packName!),
                  selected: !_pieces(line),
                  onSelected: (_) => setState(() {
                    _inPieces[line.saleLineId] = false;
                    field.clear();
                  }),
                ),
                ChoiceChip(
                  key: Key('returnPieces-${line.saleLineId}'),
                  label: Text(tr('Single pieces')),
                  selected: _pieces(line),
                  onSelected: (_) => setState(() {
                    _inPieces[line.saleLineId] = true;
                    field.clear();
                  }),
                ),
              ],
            ),
          ),
        // Only once something is coming back: until then it is a question
        // about nothing.
        if (typed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Fit to sell again')),
              subtitle: Text(
                (_restock[line.saleLineId] ?? true)
                    ? tr('Goes back on the shelf')
                    : tr('Comes back and is written off'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              value: _restock[line.saleLineId] ?? true,
              onChanged: (value) =>
                  setState(() => _restock[line.saleLineId] = value),
            ),
          ),
        if (_overTyped(line))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              tr('Only {quantity} of this line can come back; that is what will be taken.',
                  {'quantity': _said(line, _limit(line))}),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}
