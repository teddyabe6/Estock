import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// The shop's price rule: how much is added to what a thing cost (PRD 8.2).
///
/// Estock suggests a selling price from it when stock arrives or a product
/// is added; any price can still be changed by hand. A worked example under
/// the numbers says what the percentage means in birr.
class PricingScreen extends StatefulWidget {
  const PricingScreen({super.key});

  @override
  State<PricingScreen> createState() => _PricingScreenState();
}

/// The price [cost] sells for under a rule, rounded the way the server rounds.
double? priceFor(double cost, {required String basis, required double percent, double? roundTo}) {
  final rate = percent / 100;
  final double price;
  if (basis == 'margin') {
    if (rate >= 1) return null;
    price = cost / (1 - rate);
  } else {
    price = cost * (1 + rate);
  }
  if (roundTo == null || roundTo <= 0) return price;
  return (price / roundTo).round() * roundTo;
}

class _PricingScreenState extends State<PricingScreen> {
  final _percent = TextEditingController(text: '25');
  String _basis = 'markup';
  double? _roundTo;
  int _ownRules = 0;
  bool _loading = true;
  bool _offline = false;
  bool _busy = false;
  String? _error;

  static const _roundings = <double?>[null, 1, 5, 10];

  @override
  void initState() {
    super.initState();
    _percent.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _percent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final rules = (await api.get('/pricing-rules') as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      if (!mounted) return;
      final shop = rules
          .where((rule) => rule['scope'] == 'business' && rule['is_active'] != false)
          .firstOrNull;
      setState(() {
        if (shop != null) {
          _basis = shop['basis'] as String? ?? 'markup';
          _percent.text = Money.plain((Money.parse(shop['rate']) ?? 0) * 100);
          _roundTo = Money.parse(shop['rounding_increment']);
          if (_roundTo == 0) _roundTo = null;
        }
        _ownRules = rules.where((rule) => rule['scope'] != 'business').length;
        _loading = false;
        _offline = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
      });
    }
  }

  double? get _typed => double.tryParse(_percent.text.trim());

  Future<void> _save() async {
    final percent = _typed;
    if (percent == null || percent < 0 || (_basis == 'margin' && percent >= 100)) {
      setState(() => _error = _basis == 'margin'
          ? tr('Type a number below 100')
          : tr('Type a number, like 25'));
      return;
    }
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.put('/pricing-rules', body: {
        'scope': 'business',
        'basis': _basis,
        'rate': (percent / 100).toStringAsFixed(4),
        'rounding_increment': _roundTo == null ? null : Money.plain(_roundTo),
      });
      messenger.showSnackBar(SnackBar(content: Text(tr('Saved.'))));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('This needs a connection')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    final percent = _typed;
    final example = percent == null
        ? null
        : priceFor(100, basis: _basis, percent: percent, roundTo: _roundTo);
    final roundings = {..._roundings, _roundTo}.toList();

    return Scaffold(
      appBar: AppBar(title: Text(tr('Price rule'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? NeedsConnection(onRetry: () {
                    setState(() => _loading = true);
                    _load();
                  })
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                    children: [
                      Text(
                        tr('Estock suggests selling prices with this rule. You can still change any price.'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) ...[
                        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                        const SizedBox(height: 8),
                      ],
                      RadioListTile<String>(
                        key: const Key('basis-markup'),
                        contentPadding: EdgeInsets.zero,
                        value: 'markup',
                        groupValue: _basis,
                        onChanged: (value) => setState(() => _basis = value!),
                        title: Text(tr('Add a share of the cost')),
                        subtitle: Text(tr('Cost 100, add 25%: sells for 125')),
                      ),
                      RadioListTile<String>(
                        key: const Key('basis-margin'),
                        contentPadding: EdgeInsets.zero,
                        value: 'margin',
                        groupValue: _basis,
                        onChanged: (value) => setState(() => _basis = value!),
                        title: Text(tr('Keep a share of the price')),
                        subtitle: Text(tr('Cost 100, keep 25%: sells for 133.33')),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('pricingPercent'),
                        controller: _percent,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        decoration: InputDecoration(
                          labelText: tr('Percent'),
                          suffixText: '%',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(tr('Round prices to'), style: theme.textTheme.labelLarge),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final step in roundings)
                            ChoiceChip(
                              key: Key('round-${step == null ? 'none' : Money.plain(step)}'),
                              label: Text(step == null
                                  ? tr('No rounding')
                                  : Money.format(step, currency: currency)),
                              selected: _roundTo == step,
                              onSelected: (_) => setState(() => _roundTo = step),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            example == null
                                ? tr('Type a number, like 25')
                                : tr('Bought for {cost}: sells for {price}', {
                                    'cost': Money.format(100, currency: currency),
                                    'price': Money.format(example, currency: currency),
                                  }),
                            key: const Key('pricingExample'),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      if (_ownRules > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                          tr('{count} products or kinds have a rule of their own.',
                              {'count': _ownRules}),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        key: const Key('pricingSave'),
                        onPressed: _busy ? null : _save,
                        child: Text(tr('Save')),
                      ),
                    ],
                  ),
      ),
    );
  }
}
