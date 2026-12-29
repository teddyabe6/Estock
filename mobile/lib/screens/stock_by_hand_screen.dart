import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../models/stock.dart';
import '../widgets/common.dart';
import '../widgets/stock_move.dart';
import 'stock_product_screen.dart';

/// What somebody changed in the stock by hand on one day: who, when and why.
///
/// A sale or a delivery explains itself.  A figure somebody corrected, or
/// goods written off as broken or lost, is what an owner asks about; the
/// evening message leads here.
class StockByHandScreen extends StatefulWidget {
  const StockByHandScreen({super.key, required this.day});

  final DateTime day;

  @override
  State<StockByHandScreen> createState() => _StockByHandScreenState();
}

class _StockByHandScreenState extends State<StockByHandScreen> {
  static const _page = 50;

  List<StockMove>? _moves;
  int _total = 0;
  bool _loadingMore = false;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool more = false}) async {
    final before = more ? _moves ?? const <StockMove>[] : const <StockMove>[];
    final day = widget.day.toIso8601String().substring(0, 10);
    if (more) setState(() => _loadingMore = true);
    try {
      final dynamic page = await AppScope.of(context).api.get('/stock/movements', query: {
        'by_hand': 'true',
        'since': day,
        'until': day,
        'limit': '$_page',
        'offset': '${before.length}',
      });
      if (!mounted) return;
      setState(() {
        _moves = [
          ...before,
          for (final row in (page as Map)['items'] as List)
            StockMove.fromJson(Map<String, dynamic>.from(row as Map)),
        ];
        _total = (page['total'] as num?)?.toInt() ?? _moves!.length;
        _offline = false;
        _error = null;
        _loadingMore = false;
      });
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Stock changed by hand'))),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final moves = _moves;
    if (moves == null) {
      if (_offline) return NeedsConnection(onRetry: _load);
      if (_error != null) return EmptyState(icon: Icons.error_outline, title: _error!);
      return const Center(child: CircularProgressIndicator());
    }
    if (moves.isEmpty) {
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: tr('Nothing was changed by hand on this day'),
      );
    }
    final many = (AppScope.of(context).session?.branches.length ?? 0) > 1;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SectionTitle(Money.date(widget.day)),
          TileGroup(
            children: [
              for (final move in moves)
                StockMoveTile(
                  move,
                  showsProduct: true,
                  showsBranch: many,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => StockProductScreen(productId: move.productId!),
                    ),
                  ),
                ),
            ],
          ),
          if (moves.length < _total)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: OutlinedButton(
                onPressed: _loadingMore ? null : () => _load(more: true),
                child: Text(_loadingMore ? tr('Loading…') : tr('Show earlier')),
              ),
            ),
        ],
      ),
    );
  }
}
