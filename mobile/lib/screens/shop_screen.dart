import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/phone.dart';
import '../widgets/common.dart';
import 'proforma_form_screen.dart';
import 'shop_order_screen.dart';
import '../l10n/strings.dart';

/// What a customer's question is waiting on, in a couple of words.
String enquiryLabel(String status) => tr(switch (status) {
      'new' => 'new',
      'in_review' => 'seen',
      'quoted' => 'priced',
      'closed' => 'answered',
      final other => other.replaceAll('_', ' '),
    });

/// The online shop as the person who runs it sees it: what is waiting on
/// them first, and everything else after.
///
/// It used to be a card saying the shop was live and a list of enquiries
/// nobody could open, while the orders the shop exists to take — and the
/// customers saying they had paid for them — were on the web only.  The
/// phone is where the seller is when the order comes in.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, this.openEnquiryId});

  /// A customer's question to open as soon as the list is in, for a notice
  /// that was about it.
  final String? openEnquiryId;

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  Map<String, dynamic>? _store;
  List<Map<String, dynamic>> _orders = const [];
  List<Map<String, dynamic>> _enquiries = const [];
  bool _loading = true;
  bool _fetching = false;
  bool _offline = false;
  bool _busy = false;
  bool _showEarlier = false;
  String? _error;

  /// The count behind the tab's badge as this list last knew it.
  int? _seen;

  /// Whether the question this was opened for has been shown, so that a
  /// pull to refresh does not open it again.
  bool _openedAsked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The badge moved while this list was not looking: an order came in,
    // or one was answered from somewhere else.  A badge saying "1" over a
    // list that does not have it is worse than no badge.
    final now = AppScope.of(context).shopNeedsYou;
    if (_seen != null && now != _seen && !_loading && !_fetching) {
      _seen = now;
      _load();
    }
  }

  static List<Map<String, dynamic>> _rows(dynamic page) =>
      (((page as Map?)?['items'] as List<dynamic>?) ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  Future<void> _load() async {
    final state = AppScope.of(context);
    final session = state.session;
    if (!(session?.can('shop:view') ?? false)) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    _fetching = true;
    try {
      final dynamic store = await state.api.get('/shop/settings');
      var orders = const <Map<String, dynamic>>[];
      if (session!.can('quotation:view')) {
        orders = _rows(
          await state.api.get('/shop/quotations', query: {'limit': '100'}),
        );
      }
      var enquiries = const <Map<String, dynamic>>[];
      if (session.can('enquiry:view')) {
        enquiries = _rows(
          await state.api.get('/shop/enquiries', query: {'limit': '50'}),
        );
      }
      // The badge and the list are asked for together, so that neither is
      // ever the older of the two.
      await state.refreshShopWaiting();
      if (!mounted) return;
      setState(() {
        _store = Map<String, dynamic>.from(store as Map);
        _orders = orders;
        _enquiries = enquiries;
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
    } finally {
      _fetching = false;
      _seen = state.shopNeedsYou;
    }
    if (mounted) await _openAsked();
  }

  /// The question a notice was about, opened once the list is in.
  Future<void> _openAsked() async {
    final id = widget.openEnquiryId;
    if (id == null || _openedAsked || _store == null) return;
    _openedAsked = true;
    var row = _enquiries.where((row) => row['id'] == id).firstOrNull;
    if (row == null) {
      try {
        final dynamic one =
            await AppScope.of(context).api.get('/shop/enquiries/$id');
        row = Map<String, dynamic>.from(one as Map);
      } on ApiException {
        return;
      }
    }
    if (mounted) await _openEnquiry(row);
  }

  /// A proforma for somebody who asked in person or on the phone.
  Future<void> _newProforma() async {
    final opened = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(builder: (_) => const NewProformaScreen()),
    );
    // The form hands over to the proforma it made: wait for that to close.
    if (opened is Future) await opened;
    if (mounted) await _load();
  }

  Future<void> _openOrder(Map<String, dynamic> order) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ShopOrderScreen(orderId: order['id'] as String),
      ),
    );
    // Reloaded whether or not anything was done: the customer may have
    // answered while it was open.
    if (mounted) await _load();
  }

  Future<void> _copyLink(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    messenger.showSnackBar(SnackBar(
      content: Text(tr('Link copied. Paste it wherever your customers are.')),
    ));
  }

  Future<void> _launch(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger.showSnackBar(SnackBar(
        content: Text(tr('This phone has nothing to open that with.')),
      ));
    }
  }

  /// Open the shop to customers, or close it.
  Future<void> _setOpen(bool open) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!open) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(tr('Close your online shop?')),
          content: Text(
            tr('Customers will not be able to see it or order from it until you open it again. Orders you already have stay as they are.'),
          ),
          actions: [
            DialogActions(
              back: OutlinedButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(tr('Keep it open')),
              ),
              confirm: FilledButton(
                key: const Key('shopCloseConfirm'),
                onPressed: () => Navigator.of(dialog).pop(true),
                child: Text(tr('Close it')),
              ),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic store =
          await state.api.patch('/shop/settings', body: {'is_published': open});
      if (!mounted) return;
      setState(() => _store = Map<String, dynamic>.from(store as Map));
      messenger.showSnackBar(SnackBar(
        content: Text(open
            ? tr('Your shop is open. Customers can see it now.')
            : tr('Your shop is closed.')),
      ));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection, so the shop is as it was.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The phone number and Telegram name buyers see on the shop's page and
  /// in their basket.
  Future<void> _editContacts() async {
    final store = _store;
    if (store == null) return;
    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ContactSheet(store: store),
    );
    if (saved == null || !mounted) return;
    setState(() => _store = saved);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Saved.'))));
  }

  Future<void> _openEnquiry(Map<String, dynamic> enquiry) async {
    final state = AppScope.of(context);
    final manage = state.session?.can('enquiry:manage') ?? false;
    // Opening it is reading it: it stops being "new" for everyone, so the
    // badge counts questions nobody has looked at and not ones somebody
    // has and is dealing with.
    if (manage && enquiry['status'] == 'new') {
      unawaited(_setEnquiry(enquiry, 'in_review', quiet: true));
    }
    final answered = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => _EnquirySheet(
        enquiry: enquiry,
        manage: manage,
        onCall: (phone) => _launch('tel:$phone'),
      ),
    );
    if (answered == true && mounted) {
      await _setEnquiry(enquiry, 'closed');
    }
  }

  Future<void> _setEnquiry(
    Map<String, dynamic> enquiry,
    String status, {
    bool quiet = false,
  }) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await state.api.patch('/shop/enquiries/${enquiry['id']}?status=$status');
      if (!mounted) return;
      setState(() => enquiry['status'] = status);
      if (!quiet) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('Marked as answered.'))),
        );
      }
      await state.refreshShopWaiting();
      _seen = state.shopNeedsYou;
    } on ApiException catch (exception) {
      if (!mounted || quiet) return;
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('No connection — it is still open.')
            : exception.message),
      ));
    }
  }

  // ------------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    if (!(state.session?.can('shop:view') ?? false)) {
      return EmptyState(
        icon: Icons.lock_outline,
        title: tr('Not available for your role'),
        message: tr(
            'Ask an owner or manager if you need access to the online shop.'),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_offline && _store == null)
            EmptyState(
              icon: Icons.cloud_off,
              title: tr('The shop needs a connection'),
              message: tr(
                  'Orders and questions from customers are kept on the server. Pull down to try again once you are back online.'),
            )
          else if (_store == null)
            EmptyState(
              icon: Icons.error_outline,
              title: tr('The shop could not be opened'),
              message: _error,
            )
          else
            ..._sections(context, state),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    final session = state.session;
    final seesOrders = session?.can('quotation:view') ?? false;

    // What is the shop's move comes first, the most pressing of it at the
    // top and whoever has waited longest before whoever has not.
    final waiting = _orders.where(orderNeedsYou).toList()
      ..sort((a, b) {
        final byUrgency = orderUrgency(a).compareTo(orderUrgency(b));
        if (byUrgency != 0) return byUrgency;
        return '${a['created_at']}'.compareTo('${b['created_at']}');
      });
    final withCustomer = _orders
        .where((order) => !orderNeedsYou(order) && order['status'] == 'sent')
        .toList();
    final earlier = _orders
        .where((order) => !orderNeedsYou(order) && order['status'] != 'sent')
        .toList();

    return [
      if (_offline)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            tr('No connection. This is the shop as it was when last loaded.'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      _storeCard(context, state),
      if (session?.can('quotation:manage') ?? false)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FilledButton.tonalIcon(
            key: const Key('newProforma'),
            onPressed: _newProforma,
            icon: const Icon(Icons.request_quote_outlined),
            label: Text(tr('New proforma')),
          ),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(
            _error!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      if (seesOrders) ...[
        if (_orders.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: Text(
              tr('No orders yet. When a customer orders from your online shop, it shows here and this tab gets a red number.'),
            ),
          ),
        if (waiting.isNotEmpty) ...[
          SectionTitle(
              tr('Waiting for you ({count})', {'count': waiting.length})),
          TileGroup(
              dividerIndent: 72, children: waiting.map(_orderRow).toList()),
        ] else if (_orders.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: Text(
                tr('Nothing is waiting for you. Every order is answered.')),
          ),
        if (withCustomer.isNotEmpty) ...[
          SectionTitle(tr('Waiting for the customer ({count})',
              {'count': withCustomer.length})),
          TileGroup(
              dividerIndent: 72,
              children: withCustomer.map(_orderRow).toList()),
        ],
        if (earlier.isNotEmpty) ...[
          SectionTitle(
            tr('Earlier orders ({count})', {'count': earlier.length}),
            trailing: TextButton(
              key: const Key('shopEarlier'),
              onPressed: () => setState(() => _showEarlier = !_showEarlier),
              child: Text(_showEarlier ? tr('Hide') : tr('Show')),
            ),
          ),
          if (_showEarlier)
            TileGroup(
                dividerIndent: 72, children: earlier.map(_orderRow).toList()),
        ],
      ],
      if (_enquiries.isNotEmpty) ...[
        SectionTitle(tr('Questions from customers ({count})',
            {'count': _enquiries.length})),
        TileGroup(children: _enquiries.map(_enquiryRow).toList()),
      ],
    ];
  }

  Widget _storeCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    final store = _store!;
    final open = store['is_published'] as bool? ?? false;
    final url = store['public_url'] as String?;
    final manage = state.session?.can('shop:manage') ?? false;
    final onShow = state.products.where((p) => p.isPublished).length;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      store['display_name'] as String? ?? tr('Your shop'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  StatusChip(
                    status: open ? 'ok' : 'warning',
                    label: tr(open ? 'open' : 'closed'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                !open
                    ? tr('Customers cannot see your shop or order from it.')
                    : onShow == 0
                        ? tr(
                            'Open, but nothing is on show yet. Choose which products customers see from the web.')
                        : tr('{products} on show to customers.',
                            {'products': countOf(onShow, 'product')}),
                style: muted,
              ),
            ),
            if (url != null && open) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  url.replaceFirst(RegExp(r'^https?://'), ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
              ),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    key: const Key('shopCopyLink'),
                    onPressed: () => _copyLink(url),
                    icon: const Icon(Icons.copy, size: 18),
                    label: Text(tr('Copy the link')),
                  ),
                  TextButton.icon(
                    key: const Key('shopOpenLink'),
                    onPressed: () => _launch(url),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(tr('See it as a customer')),
                  ),
                ],
              ),
            ],
            if (manage)
              SwitchListTile(
                key: const Key('shopOpenSwitch'),
                contentPadding: const EdgeInsets.only(right: 4),
                dense: true,
                title: Text(tr('Open to customers')),
                value: open,
                onChanged: _busy ? null : _setOpen,
              ),
            if (manage)
              ListTile(
                key: const Key('shopContacts'),
                contentPadding: const EdgeInsets.only(right: 4),
                dense: true,
                title: Text(tr('How buyers contact you')),
                subtitle: Text(_contactLine(store)),
                trailing: const Icon(Icons.edit_outlined, size: 20),
                onTap: _busy ? null : _editContacts,
              ),
          ],
        ),
      ),
    );
  }

  /// "0911 22 33 44 · Telegram @merkato_shop", or what is missing.
  String _contactLine(Map<String, dynamic> store) {
    final phone = (store['contact_phone'] as String?)?.trim() ?? '';
    final telegram = telegramName(store['telegram_username'] as String?);
    return [
      phone.isEmpty ? tr('No phone number') : localPhone(phone),
      telegram == null
          ? tr('No Telegram yet')
          : tr('Telegram @{name}', {'name': telegram}),
    ].join(' · ');
  }

  Widget _orderRow(Map<String, dynamic> order) {
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    final lines = (order['lines'] as List<dynamic>?)?.length ?? 0;
    final customer = order['customer_name'] as String? ?? tr('A customer');
    return ListTile(
      key: Key('order-${order['id']}'),
      leading: Monogram(customer),
      title: Text(customer),
      subtitle: Text(
        [
          countOf(lines, 'item'),
          Money.format(order['total_amount'], currency: currency),
          Money.dateTime(order['created_at']),
        ].join(' · '),
      ),
      trailing: StatusChip(
        status: orderTone(order),
        label: orderLabel(order),
      ),
      onTap: () => _openOrder(order),
    );
  }

  Widget _enquiryRow(Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final status = row['status'] as String? ?? 'new';
    final message = row['message'] as String?;
    final items = (row['items'] as List<dynamic>?) ?? const [];
    return ListTile(
      key: Key('enquiry-${row['id']}'),
      title: Text(row['contact_name'] as String? ?? ''),
      subtitle: Text(
        message != null && message.isNotEmpty
            ? message
            : items.isEmpty
                ? '${row['contact_phone'] ?? ''}'
                : tr('Asked about {products}',
                    {'products': countOf(items.length, 'product')}),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          StatusChip(
            status: status == 'new' ? 'warning' : 'neutral',
            label: enquiryLabel(status),
          ),
          Text(
            Money.dateTime(row['created_at']),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      onTap: () => _openEnquiry(row),
    );
  }
}

/// One customer's question, with the way to answer it: their number.
class _EnquirySheet extends StatelessWidget {
  const _EnquirySheet({
    required this.enquiry,
    required this.manage,
    required this.onCall,
  });

  final Map<String, dynamic> enquiry;
  final bool manage;
  final void Function(String phone) onCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = enquiry['contact_phone'] as String? ?? '';
    final message = enquiry['message'] as String?;
    final items = ((enquiry['items'] as List<dynamic>?) ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              enquiry['contact_name'] as String? ?? tr('A customer'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              [
                if (phone.isNotEmpty) phone,
                if (enquiry['company'] != null) '${enquiry['company']}',
                if (enquiry['delivery_location'] != null)
                  tr('Deliver to {place}',
                      {'place': enquiry['delivery_location']}),
                Money.dateTime(enquiry['created_at']),
              ].join(' · '),
              style: muted,
            ),
            if (message != null && message.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                '“$message”',
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontStyle: FontStyle.italic),
              ),
            ],
            if (items.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(tr('Asked about'), style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${Money.quantity(item['quantity'] ?? 1)} × ${item['name'] ?? tr('a product')}',
                  ),
                ),
            ],
            const SizedBox(height: 16),
            Text(
              tr('A question holds no stock. Call them back with a price; if they want it, sell it at the till.'),
              style: muted,
            ),
            const SizedBox(height: 12),
            if (phone.isNotEmpty)
              FilledButton.icon(
                key: const Key('enquiryCall'),
                onPressed: () => onCall(phone),
                icon: const Icon(Icons.phone_outlined),
                label: Text(tr('Call {phone}', {'phone': phone})),
              ),
            if (manage && enquiry['status'] != 'closed') ...[
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('enquiryAnswered'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(tr('I have answered it')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The shop's phone number and Telegram name, as buyers see them.
class _ContactSheet extends StatefulWidget {
  const _ContactSheet({required this.store});

  final Map<String, dynamic> store;

  @override
  State<_ContactSheet> createState() => _ContactSheetState();
}

class _ContactSheetState extends State<_ContactSheet> {
  final _form = GlobalKey<FormState>();
  late final _phone =
      TextEditingController(text: widget.store['contact_phone'] as String?);
  late final _telegram =
      TextEditingController(text: widget.store['telegram_username'] as String?);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _telegram.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final api = AppScope.of(context).api;
    final navigator = Navigator.of(context);
    final phone = _phone.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic saved = await api.patch('/shop/settings', body: {
        'contact_phone': phone.isEmpty ? null : phone,
        'telegram_username': telegramName(_telegram.text),
      });
      navigator.pop(Map<String, dynamic>.from(saved as Map));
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
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('How buyers contact you'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Text(_error!,
                      style: TextStyle(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                ],
                TextFormField(
                  key: const Key('shopContactPhone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('Phone number'),
                    helperText: tr('Buyers call you on this number.'),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('shopTelegram'),
                  controller: _telegram,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: tr('Telegram username (optional)'),
                    hintText: '@merkato_shop',
                    helperText: tr(
                        'Set this so buyers can contact you on Telegram. It shows on your shop page and in their basket.'),
                    helperMaxLines: 3,
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty ||
                          telegramName(value) != null
                      ? null
                      : tr(
                          'A Telegram username is 5 to 32 letters, numbers or _, and starts with a letter'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('shopContactsSave'),
                  onPressed: _busy ? null : _save,
                  child: Text(tr('Save')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
