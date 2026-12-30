import '../core/money.dart';
import '../l10n/strings.dart';
import 'product.dart';

/// The few goods a day that the app picks, counted against the books, as the
/// server tells it (docs/five-items.md).

/// What one of them came to.
enum CountState {
  toCount,

  /// The first number does not fit: count it once more.
  again,
  right,
  missing,
  more;

  /// Something is still to be counted.
  bool get isOpen => this == toCount || this == again;
  bool get isWrong => this == missing || this == more;

  static CountState of(Object? said) => switch (said) {
        'again' => again,
        'right' => right,
        'missing' => missing,
        'more' => more,
        _ => toCount,
      };
}

DateTime? _time(Object? said) => DateTime.tryParse('${said ?? ''}');

/// One of the goods, and what was counted of it.
class CountedItem {
  const CountedItem({
    required this.id,
    required this.productId,
    required this.name,
    this.unit = 'pcs',
    this.imageUrl,
    this.pack,
    this.state = CountState.toCount,
    this.tries = 0,
    this.counted,
    this.shouldBe,
    this.difference,
    this.worth,
    this.firstCounted,
    this.explained,
    this.fitsSinceTold = false,
    this.countedAt,
    this.countedBy,
    this.note,
    this.putRightAt,
    this.putRightBy,
    this.mayPutRight = false,
    this.rightBefore,
  });

  factory CountedItem.fromJson(Map<String, dynamic> json) {
    final pack = json['pack'] as Map?;
    final before = json['right_before'] as Map?;
    final kind = json['variant_name'] as String?;
    final name = Product(
      id: '',
      name: json['name'] as String? ?? '',
      localName: json['local_name'] as String?,
      variants: const [],
    ).shownName;
    return CountedItem(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      name: kind == null || kind.isEmpty ? name : '$name — $kind',
      unit: json['unit'] as String? ?? 'pcs',
      imageUrl: json['image_url'] as String?,
      pack: pack == null
          ? null
          : (name: pack['name'] as String? ?? '', units: Money.parse(pack['units']) ?? 1),
      state: CountState.of(json['state']),
      tries: (json['tries'] as num?)?.toInt() ?? 0,
      counted: Money.parse(json['counted']),
      shouldBe: Money.parse(json['should_be']),
      difference: Money.parse(json['difference']),
      worth: Money.parse(json['worth']),
      firstCounted: Money.parse(json['first_counted']),
      explained: Money.parse(json['explained']),
      fitsSinceTold: json['fits_since_told'] as bool? ?? false,
      countedAt: _time(json['counted_at']),
      countedBy: json['counted_by'] as String?,
      note: json['note'] as String?,
      putRightAt: _time(json['put_right_at']),
      putRightBy: json['put_right_by'] as String?,
      mayPutRight: json['may_put_right'] as bool? ?? false,
      rightBefore: before == null
          ? null
          : (day: DateTime.parse(before['day'] as String), by: before['by'] as String?),
    );
  }

  final String id;
  final String productId;

  /// As this app's language calls it, with its kind where it has several.
  final String name;
  final String unit;
  final String? imageUrl;

  /// The largest pack it comes in, to count whole ones by.
  final ({String name, double units})? pack;

  final CountState state;

  /// How often it was counted.
  final int tries;
  final double? counted;

  /// What the books say.  Null, and [difference] with it, until whoever
  /// counts may be told: after the second count, or when the first one fits.
  final double? shouldBe;
  final double? difference;

  /// What the missing ones sell for.
  final double? worth;

  /// The first number, where the last one is another.
  final double? firstCounted;

  /// How many a sale explains that was made before the count, on a phone
  /// without a connection, and came in after it.
  final double? explained;

  /// It fits, but only since the app said what should be there.
  final bool fitsSinceTold;
  final DateTime? countedAt;
  final String? countedBy;
  final String? note;
  final DateTime? putRightAt;
  final String? putRightBy;
  final bool mayPutRight;

  /// The last day before that it was right, and who counted then.
  final ({DateTime day, String? by})? rightBefore;

  /// What the books say is known here, and it is not what was counted.
  bool get isTold => difference != null;

  /// "2 Carton + 3 pcs": so many, the way they stand on the shelf.  Null for
  /// what comes in no pack, and for less than one.
  String? inPacks(double quantity) {
    final pack = this.pack;
    if (pack == null || quantity.abs() < pack.units) return null;
    final rest = quantity.abs() % pack.units;
    return [
      '${Money.quantity(quantity.abs() ~/ pack.units)} ${pack.name}',
      if (rest > 0) '${Money.quantity(rest)} ${unitLabel(unit)}',
    ].join(' + ');
  }
}

/// One branch's goods on one day.
class BranchCount {
  const BranchCount({
    required this.id,
    required this.name,
    this.isStarted = false,
    this.countedAt,
    this.countedBy,
    this.items = const [],
  });

  factory BranchCount.fromJson(Map<String, dynamic> json) => BranchCount(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        isStarted: json['is_started'] as bool? ?? false,
        countedAt: _time(json['counted_at']),
        countedBy: json['counted_by'] as String?,
        items: [
          for (final item in (json['items'] as List?) ?? const [])
            CountedItem.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
      );

  final String id;
  final String name;
  final bool isStarted;

  /// The last time anything was counted, and by whom.
  final DateTime? countedAt;
  final String? countedBy;
  final List<CountedItem> items;

  int get left => items.where((item) => item.state.isOpen).length;
  int get wrong => items.where((item) => item.state.isWrong).length;
  int get done => items.length - left;
  bool get isDone => isStarted && left == 0;

  /// What to count after the item [id]: the next one down, or one left out
  /// before it.
  CountedItem? after(String id) {
    final at = items.indexWhere((item) => item.id == id);
    return [...items.skip(at + 1), ...items.take(at < 0 ? 0 : at)]
        .where((item) => item.state.isOpen)
        .firstOrNull;
  }
}

/// One day's counts, at the branches this person sees.
class FiveItems {
  const FiveItems({
    required this.day,
    required this.today,
    this.currency = 'ETB',
    this.mayCount = false,
    this.mayLookBack = false,
    this.branches = const [],
  });

  factory FiveItems.fromJson(Map<String, dynamic> json) => FiveItems(
        day: DateTime.parse(json['day'] as String),
        today: DateTime.parse(json['today'] as String),
        currency: json['currency'] as String? ?? 'ETB',
        mayCount: json['may_count'] as bool? ?? false,
        mayLookBack: json['may_look_back'] as bool? ?? false,
        branches: [
          for (final branch in (json['branches'] as List?) ?? const [])
            BranchCount.fromJson(Map<String, dynamic>.from(branch as Map)),
        ],
      );

  final DateTime day;

  /// Today in the shop's own time, by the server's clock.
  final DateTime today;
  final String currency;

  /// Whether this person may count goods of this day.
  final bool mayCount;

  /// And look at who counted what, on any day.
  final bool mayLookBack;
  final List<BranchCount> branches;

  bool get isToday => day == today;

  /// The same day, with one branch's goods as they are now.
  FiveItems having(BranchCount fresh) => FiveItems(
        day: day,
        today: today,
        currency: currency,
        mayCount: mayCount,
        mayLookBack: mayLookBack,
        branches: [
          for (final branch in branches) branch.id == fresh.id ? fresh : branch,
        ],
      );
}
