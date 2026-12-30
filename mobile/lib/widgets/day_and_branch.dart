import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';

/// Which day a page is about and, in a shop with several, which branch.
class DayAndBranch extends StatelessWidget {
  const DayAndBranch({
    super.key,
    required this.name,
    required this.day,
    required this.onDay,
    required this.branchId,
    required this.onBranch,
  });

  /// Tells one page's pair from another's: "cash" makes "cashDay".
  final String name;
  final DateTime day;

  /// Null where only one day may be seen: there is nothing to choose.
  final ValueChanged<DateTime>? onDay;

  /// Null for all of them together.
  final String? branchId;
  final ValueChanged<String?> onBranch;

  Future<void> _pickDay(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
    );
    if (picked != null) onDay?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final branches = AppScope.of(context).session?.branches ?? const [];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onDay != null)
          ActionChip(
            key: Key('${name}Day'),
            avatar: const Icon(Icons.event_outlined, size: 18),
            label: Text(Money.date(day)),
            onPressed: () => _pickDay(context),
          ),
        if (branches.length > 1)
          DropdownButton<String?>(
            key: Key('${name}Branch'),
            value: branchId,
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(value: null, child: Text(tr('All branches'))),
              for (final branch in branches)
                DropdownMenuItem(value: branch.id, child: Text(branch.name)),
            ],
            onChanged: onBranch,
          ),
      ],
    );
  }
}
