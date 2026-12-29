import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/stock.dart';
import 'common.dart';

/// One change of the stock: what happened, how many, when, who and why.
class StockMoveTile extends StatelessWidget {
  const StockMoveTile(
    this.move, {
    super.key,
    this.showsProduct = false,
    this.showsBranch = false,
    this.onTap,
  });

  final StockMove move;

  /// Named by the product, in a list of many products.
  final bool showsProduct;
  final bool showsBranch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (product, branch, by, left) = (move.product, move.branch, move.by, move.left);
    return ListTile(
      dense: !showsProduct,
      title: Text(showsProduct && product != null ? product : move.what),
      subtitle: Facts([
        if (showsProduct) move.what,
        Money.dateTime(move.at),
        if (showsBranch && branch != null) branch,
        if (by != null) by,
        if (move.words != null) move.words!,
      ]),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${move.cameIn ? '+' : '−'}${Money.quantity(move.quantity.abs())}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: move.cameIn
                  ? EstockTheme.statusColour('ok', theme.colorScheme)
                  : theme.colorScheme.error,
            ),
          ),
          if (left != null)
            Text(
              tr('{quantity} left', {'quantity': Money.quantity(left)}),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}
