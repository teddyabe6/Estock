import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../models/product.dart';
import '../models/stock.dart';
import '../widgets/common.dart';
import 'business_screen.dart' show PickedPicture;
import 'product_form_screen.dart';
import 'stock_adjust_screen.dart';
import 'stock_receive_screen.dart';
import '../l10n/strings.dart';

/// What the ledger calls each way stock moves, in a shopkeeper's words.
const _reasons = <String, String>{
  'opening': 'Counted',
  'purchase': 'Delivery',
  'sale': 'Sold',
  'sale_return': 'Came back from a customer',
  'purchase_return': 'Sent back to the supplier',
  'transfer_out': 'Sent to another branch',
  'transfer_in': 'Arrived from another branch',
  'adjustment': 'Corrected',
  'count_adjustment': 'Counted',
  'damage': 'Broke or went off',
  'loss': 'Lost or stolen',
  'sale_void': 'Sale cancelled',
};

/// One product: how much, where, what can be done about it, and its story.
///
/// Tapping a product used to answer only "where is the rest of it".  The
/// question that follows a wrong figure is "what happened to it" — and the
/// ledger has always known: every sale, delivery, count and breakage, with
/// who and when.  This is where the phone finally says so, and where the
/// things somebody does to one product start from the product itself
/// rather than from a menu they have to find first.
class StockProductScreen extends StatefulWidget {
  const StockProductScreen({super.key, required this.productId, this.branchId});

  final String productId;

  /// The branch in view when this was opened; null for all of them.
  final String? branchId;

  /// Where a product's photo comes from: the camera, or the phone's photos,
  /// made small enough to send on a phone's data.  Tests put a picture here.
  static Future<PickedPicture?> Function(ImageSource source) pickPhoto = _pick;

  static Future<PickedPicture?> _pick(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 80,
    );
    if (picked == null) return null;
    return PickedPicture(await picked.readAsBytes(), picked.name);
  }

  @override
  State<StockProductScreen> createState() => _StockProductScreenState();
}

class _StockProductScreenState extends State<StockProductScreen> {
  static const _page = 20;

  List<Map<String, dynamic>> _moves = const [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _offline = false;
  bool _sendingPhoto = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool more = false}) async {
    setState(() => more ? _loadingMore = true : _loading = true);
    final state = AppScope.of(context);
    try {
      final dynamic page = await state.api.get('/stock/movements', query: {
        'product_id': widget.productId,
        if (widget.branchId != null) 'branch_id': widget.branchId!,
        'limit': '$_page',
        'offset': '${more ? _moves.length : 0}',
      });
      if (!mounted) return;
      final payload = Map<String, dynamic>.from(page as Map);
      final rows = (payload['items'] as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      setState(() {
        _moves = more ? [..._moves, ...rows] : rows;
        _total = (payload['total'] as num?)?.toInt() ?? _moves.length;
        _offline = false;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  /// One price, or — for a product sold in several kinds — the kind first.
  Future<void> _changePrice(Product product) async {
    if (product.variants.isEmpty) return;
    var variant = product.variants.first;
    if (product.variants.length > 1) {
      final currency = AppScope.of(context).session?.currency ?? 'ETB';
      final picked = await showModalBottomSheet<Variant>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  tr('Which one?'),
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
              ),
              for (final option in product.variants)
                ListTile(
                  title: Text(option.name ?? product.shownName),
                  trailing: Text(
                    Money.format(option.sellingPrice, currency: currency),
                  ),
                  onTap: () => Navigator.of(sheet).pop(option),
                ),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      variant = picked;
    }
    if (!mounted) return;
    await changePrice(context, product, variant);
  }

  /// A photo taken at the shelf, or one already on the phone, becomes the
  /// product's: in the online shop, and here.
  Future<void> _addPhoto(Product product, ImageSource source) async {
    final picked = await StockProductScreen.pickPhoto(source);
    if (picked == null || !mounted) return;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sendingPhoto = true);
    try {
      final dynamic fresh = await state.api.upload(
        '/products/${product.id}/image',
        bytes: picked.bytes,
        filename: picked.name,
      );
      await state.putProduct(
        Product.fromJson(Map<String, dynamic>.from(fresh as Map)),
      );
      messenger.showSnackBar(SnackBar(
        content: Text(tr('Photo saved. Buyers see it in your online shop.')),
      ));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(error.isNetworkError
            ? tr('Adding a photo needs a connection.')
            : error.message),
      ));
    } finally {
      if (mounted) setState(() => _sendingPhoto = false);
    }
  }

  Future<void> _removePhoto(Product product) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Remove the photo?')),
        content: Text(tr('Buyers will no longer see it in your online shop.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            key: const Key('confirmRemovePhoto'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Remove')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sendingPhoto = true);
    try {
      final dynamic fresh = await state.api.delete('/products/${product.id}/image');
      await state.putProduct(
        Product.fromJson(Map<String, dynamic>.from(fresh as Map)),
      );
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(error.isNetworkError
            ? tr('Removing a photo needs a connection.')
            : error.message),
      ));
    } finally {
      if (mounted) setState(() => _sendingPhoto = false);
    }
  }

  /// The product's photo, and for whoever looks after products, the way to
  /// take one: owners live on their phones, and a listing with no photo
  /// sells less online.
  Widget _photo(BuildContext context, Product product, bool mayManage) {
    final theme = Theme.of(context);
    final url = product.imageUrl;
    if (url == null && !mayManage) return const SizedBox.shrink();
    final placeholder = Icon(
      Icons.image_outlined,
      size: 32,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Row(
        children: [
          Container(
            key: const Key('productPhoto'),
            width: 72,
            height: 72,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: _sendingPhoto
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : url == null
                    ? placeholder
                    : Image.network(
                        url,
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => placeholder,
                      ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  url == null ? tr('No photo yet') : tr('Photo'),
                  style: theme.textTheme.titleSmall,
                ),
                if (mayManage)
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        key: const Key('takePhoto'),
                        onPressed: _sendingPhoto
                            ? null
                            : () => _addPhoto(product, ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: Text(tr('Take a photo')),
                      ),
                      TextButton.icon(
                        key: const Key('choosePhoto'),
                        onPressed: _sendingPhoto
                            ? null
                            : () => _addPhoto(product, ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: Text(tr('From your photos')),
                      ),
                      if (url != null)
                        TextButton.icon(
                          key: const Key('removePhoto'),
                          onPressed: _sendingPhoto ? null : () => _removePhoto(product),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: Text(tr('Remove')),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Open one of the things that change stock, and catch up afterwards.
  Future<void> _go(Widget screen) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => screen),
    );
    if (mounted && (changed ?? false)) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final product =
        state.products.where((p) => p.id == widget.productId).firstOrNull;

    final mayManage = state.session?.can('product:manage') ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(product?.name ?? tr('Product')),
        actions: [
          if (product != null && mayManage)
            IconButton(
              key: const Key('editProduct'),
              tooltip: tr('Change its name, unit or kind'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => ProductFormScreen(product: product),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: product == null
            ? EmptyState(
                icon: Icons.search_off,
                title: tr('Not in the catalogue'),
                message: tr('This product is no longer on this phone.'),
              )
            : RefreshIndicator(
                onRefresh: () async {
                  await state.refresh();
                  await _load();
                },
                child: _body(context, state, product),
              ),
      ),
    );
  }

  Widget _body(BuildContext context, AppState state, Product product) {
    final theme = Theme.of(context);
    final session = state.session;
    final currency = session?.currency ?? 'ETB';
    final stock = state.branchStock;
    final spread = stock.forProduct(product.id);
    final unit = unitLabel(product.unitOfMeasure);
    final branchId = widget.branchId;
    final many = stock.branches.length > 1;

    final here = spread == null
        ? Money.parse(product.quantityOnHand) ?? 0
        : spread.at(branchId);
    final status = spread == null
        ? (product.stockStatus ?? 'ok')
        : stock.statusFor(product.id, branchId);
    final where = branchId == null
        ? (many
            ? tr('across {count} branches', {'count': stock.branches.length})
            : tr('on hand'))
        : tr('at {branch}', {
            'branch': stock.branches
                    .where((b) => b.id == branchId)
                    .map((b) => b.name)
                    .firstOrNull ??
                tr('this branch'),
          });

    final mayReceive = (session?.can('purchase:create') ?? false) &&
        (session?.can('stock:receive') ?? false);
    final mayAdjust = session?.can('stock:adjust') ?? false;
    final mayAsk = (session?.can('stock:transfer') ?? false) && many;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _photo(context, product, session?.can('product:manage') ?? false),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.quantity(here),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: status == 'ok'
                          ? null
                          : EstockTheme.statusColour(
                              status, theme.colorScheme),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '$unit $where',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        product.defaultVariant?.sellingPrice == null
                            ? tr('No price yet')
                            : tr('Sells for {price} a {unit}', {
                                'price': Money.format(
                                    product.defaultVariant?.sellingPrice,
                                    currency: currency),
                                'unit': unit,
                              }),
                        if (product.categoryName != null) product.categoryName!,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  // The change made most often, beside the figure it
                  // changes.
                  if (session?.can('product:manage') ?? false)
                    TextButton.icon(
                      key: const Key('changePrice'),
                      onPressed: () => _changePrice(product),
                      icon: const Icon(Icons.sell_outlined, size: 18),
                      label: Text(product.defaultVariant?.sellingPrice == null
                          ? tr('Set a price')
                          : tr('Change price')),
                    ),
                ],
              ),
            ],
          ),
        ),
        // What somebody does to one product, starting from the product.
        // Three across: stacked full-width they pushed everything worth
        // reading off the first screen.
        if (mayReceive || mayAdjust || mayAsk)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            // One height for all three, whichever label runs to two lines.
            child: IntrinsicHeight(
              child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (mayReceive)
                  _ActionTile(
                    icon: Icons.inventory_outlined,
                    label: tr('Delivery'),
                    onTap: () => _go(StockReceiveScreen(
                      productId: product.id,
                      branchId: branchId,
                    )),
                  ),
                if (mayAdjust)
                  _ActionTile(
                    icon: Icons.report_gmailerrorred_outlined,
                    label: tr('Broke or missing'),
                    onTap: () => _go(StockAdjustScreen(
                      productId: product.id,
                      branchId: branchId,
                    )),
                  ),
                if (mayAsk)
                  _ActionTile(
                    icon: Icons.swap_horiz,
                    label: tr('Ask a branch'),
                    onTap: () => Navigator.of(context).pushNamed(
                      '/stock/ask',
                      arguments: product.id,
                    ),
                  ),
              ],
              ),
            ),
          ),
        if (spread != null && many) ...[
          const Divider(height: 1),
          _section(context, tr('Where it is')),
          for (final branch in stock.branches)
            _branchRow(context, stock, product, branch, spread),
        ],
        const Divider(height: 1),
        _section(context, tr('What happened to it')),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_offline)
          _muted(context, tr('The history needs a connection.'))
        else if (_moves.isEmpty)
          _muted(context, tr('Nothing has happened to it yet.'))
        else ...[
          for (final move in _moves) _moveRow(context, move, unit, many),
          if (_moves.length < _total)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: OutlinedButton(
                onPressed: _loadingMore ? null : () => _load(more: true),
                child: Text(_loadingMore ? tr('Loading…') : tr('Show earlier')),
              ),
            ),
        ],
      ],
    );
  }

  Widget _branchRow(
    BuildContext context,
    StockByBranch stock,
    Product product,
    StockBranch branch,
    StockSpread spread,
  ) {
    final theme = Theme.of(context);
    final carried = spread.carriedAt(branch.id);
    final status = stock.statusFor(product.id, branch.id);
    final atHand = branch.id == widget.branchId;
    return ListTile(
      dense: true,
      title: Text(
        atHand ? tr('{branch} (here)', {'branch': branch.name}) : branch.name,
        style: atHand ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
      trailing: !carried
          ? Text(
              tr('does not stock it'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (status != 'ok') ...[
                  StatusChip(status: status, label: stockLabel(status)),
                  const SizedBox(width: 8),
                ],
                Text(
                  Money.quantity(spread.at(branch.id)),
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
    );
  }

  /// One line of the product's story: what, how many, and what was left.
  Widget _moveRow(
    BuildContext context,
    Map<String, dynamic> move,
    String unit,
    bool many,
  ) {
    final theme = Theme.of(context);
    final quantity = Money.parse(move['quantity']) ?? 0;
    final came = quantity > 0;
    final reason = move['reason'] as String? ?? '';
    final note = move['note'] as String?;
    // Counting a shelf goes on the ledger as an opening balance when the
    // figure goes up and as a correction when it goes down, each carrying
    // a note the system wrote.  To whoever did the counting it was one
    // thing both times.
    final counted = (note ?? '').startsWith('Opening stock for');
    return ListTile(
      dense: true,
      title: Text(
        counted
            ? tr('Counted')
            : tr(_reasons[reason] ?? reason.replaceAll('_', ' ')),
      ),
      subtitle: Text(
        [
          Money.dateTime(move['occurred_at']),
          if (many && move['branch_name'] != null) '${move['branch_name']}',
          if (move['by_name'] != null) '${move['by_name']}',
          // The system's own notes ("Purchase P-2026-000002") say again
          // what the title said; a person's note says something new.
          if (note != null &&
              note.isNotEmpty &&
              !counted &&
              note != _reasons[reason] &&
              const {'adjustment', 'damage', 'loss'}.contains(reason))
            '“$note”',
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${came ? '+' : '−'}${Money.quantity(quantity.abs())}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: came
                  ? EstockTheme.statusColour('ok', theme.colorScheme)
                  : theme.colorScheme.error,
            ),
          ),
          Text(
            tr('{quantity} left',
                {'quantity': Money.quantity(move['balance_after'])}),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String label) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _muted(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
}

/// One thing to do to the product: an icon over a word or two.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: theme.colorScheme.onSecondaryContainer),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
