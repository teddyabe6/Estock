import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// The shop's own details and its few rules, on the phone (PRD 4).
///
/// What a receipt prints about the shop, and the rules an owner sets once.
/// Letting stock go below zero stays on the web: it is rare, and costly
/// when it is switched on by mistake.
class BusinessScreen extends StatefulWidget {
  const BusinessScreen({super.key});

  @override
  State<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends State<BusinessScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _tin = TextEditingController();
  final _kind = TextEditingController();
  final _tax = TextEditingController();
  final _discount = TextEditingController();
  final _remind = TextEditingController();
  bool _needsCustomer = true;
  bool _hideSoldOut = false;
  bool _loading = true;
  bool _offline = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _address, _tin, _kind, _tax, _discount, _remind]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final business = Map<String, dynamic>.from(await api.get('/business') as Map);
      if (!mounted) return;
      final rate = Money.parse(business['default_tax_rate']);
      final most = Money.parse(business['max_discount_percent']);
      setState(() {
        _name.text = business['name'] as String? ?? '';
        _phone.text = business['phone'] as String? ?? '';
        _address.text = business['address'] as String? ?? '';
        _tin.text = business['tin'] as String? ?? '';
        _kind.text = business['business_type'] as String? ?? '';
        _tax.text = rate == null ? '' : Money.plain(rate * 100);
        _discount.text = most == null ? '' : Money.plain(most * 100);
        _remind.text = '${business['reminder_lead_days'] ?? 1}';
        _needsCustomer = business['require_customer_for_credit'] as bool? ?? true;
        _hideSoldOut = business['hide_out_of_stock_online'] as bool? ?? false;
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

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? orNull(TextEditingController field) =>
        field.text.trim().isEmpty ? null : field.text.trim();
    final tax = Money.parse(_tax.text);
    final most = Money.parse(_discount.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await state.api.patch('/business', body: {
        'name': _name.text.trim(),
        'phone': orNull(_phone),
        'address': orNull(_address),
        'tin': orNull(_tin),
        'business_type': orNull(_kind),
        'default_tax_rate': tax == null ? null : (tax / 100).toStringAsFixed(4),
        'max_discount_percent': most == null ? null : (most / 100).toStringAsFixed(4),
        'reminder_lead_days': int.parse(_remind.text.trim()),
        'require_customer_for_credit': _needsCustomer,
        'hide_out_of_stock_online': _hideSoldOut,
      });
      // The shop's name is in the session, at the top of More.
      await state.refresh();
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
    final mayChange = AppScope.of(context).session?.can('business:manage') ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Shop details'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? NeedsConnection(onRetry: () {
                    setState(() => _loading = true);
                    _load();
                  })
                : Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                      children: [
                        if (!mayChange) ...[
                          Text(tr('Only the owner can change these.'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant)),
                          const SizedBox(height: 12),
                        ],
                        if (_error != null) ...[
                          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          key: const Key('businessName'),
                          controller: _name,
                          enabled: mayChange,
                          decoration: InputDecoration(labelText: tr('Name of the shop')),
                          validator: (value) => (value ?? '').trim().length < 2
                              ? tr('Type the name of the shop')
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('businessPhone'),
                          controller: _phone,
                          enabled: mayChange,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(labelText: tr('Phone number')),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _address,
                          enabled: mayChange,
                          decoration: InputDecoration(labelText: tr('Address')),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('businessTin'),
                          controller: _tin,
                          enabled: mayChange,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: tr('TIN'),
                            helperText: tr('Printed on receipts'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _kind,
                          enabled: mayChange,
                          decoration: InputDecoration(
                            labelText: tr('What you sell'),
                            hintText: tr('Clothes, phones, groceries…'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('businessTax'),
                          controller: _tax,
                          enabled: mayChange,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                          ],
                          decoration: InputDecoration(
                            labelText: tr('Tax (%)'),
                            helperText: tr('Leave it empty if you charge no tax'),
                          ),
                          validator: (value) {
                            final typed = (value ?? '').trim();
                            if (typed.isEmpty) return null;
                            final percent = double.tryParse(typed);
                            return percent == null || percent < 0 || percent > 100
                                ? tr('Type a number from 0 to 100')
                                : null;
                          },
                        ),
                        const SizedBox(height: 12),
                        // How far staff may cut a price without a manager —
                        // by a discount or by a lower price.
                        TextFormField(
                          key: const Key('businessDiscount'),
                          controller: _discount,
                          enabled: mayChange,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                          ],
                          decoration: InputDecoration(
                            labelText: tr('Most discount staff can give (%)'),
                            helperText: tr('Managers can give more. Leave it empty for no limit.'),
                            helperMaxLines: 2,
                          ),
                          validator: (value) {
                            final typed = (value ?? '').trim();
                            if (typed.isEmpty) return null;
                            final percent = double.tryParse(typed);
                            return percent == null || percent < 0 || percent > 100
                                ? tr('Type a number from 0 to 100')
                                : null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('businessRemind'),
                          controller: _remind,
                          enabled: mayChange,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: InputDecoration(
                            labelText: tr('Remind staff, days before a due date'),
                          ),
                          validator: (value) {
                            final days = int.tryParse((value ?? '').trim());
                            return days == null || days > 60
                                ? tr('Type a number from 0 to 60')
                                : null;
                          },
                        ),
                        const SizedBox(height: 20),
                        Text(tr('Rules'), style: theme.textTheme.titleSmall),
                        SwitchListTile(
                          key: const Key('businessNeedsCustomer'),
                          contentPadding: EdgeInsets.zero,
                          value: _needsCustomer,
                          onChanged: mayChange
                              ? (value) => setState(() => _needsCustomer = value)
                              : null,
                          title: Text(tr('A credit sale needs a customer')),
                          subtitle: Text(tr('Without a name, nobody can be asked to pay.')),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _hideSoldOut,
                          onChanged: mayChange
                              ? (value) => setState(() => _hideSoldOut = value)
                              : null,
                          title: Text(tr('Hide sold-out items in the online shop')),
                        ),
                        if (mayChange) ...[
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const Key('businessSave'),
                            onPressed: _busy ? null : _save,
                            child: _busy
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Text(tr('Save')),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }
}
