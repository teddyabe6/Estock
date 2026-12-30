import '../core/money.dart';
import 'product.dart';

/// What sells too cheaply since the shop last bought it, and raising prices,
/// as the server tells it (docs/price-warning.md).

Map<String, dynamic> _map(Object? said) => Map<String, dynamic>.from(said! as Map);

List<T> _list<T>(Object? said, T Function(Map<String, dynamic> json) read) => [
      for (final one in (said as List<dynamic>?) ?? const []) read(_map(one)),
    ];

/// Something with a price: a product's own unit, or a pack that has a price
/// of its own.
class Priced {
  const Priced({
    required this.variantId,
    required this.name,
    this.productId = '',
    this.packId,
    this.packName,
    this.units = 1,
    this.unit = 'pcs',
  });

  factory Priced.fromJson(Map<String, dynamic> json) {
    final kind = json['variant_name'] as String?;
    final name = Product(
      id: '',
      name: json['name'] as String? ?? '',
      localName: json['local_name'] as String?,
      variants: const [],
    ).shownName;
    return Priced(
      productId: json['product_id'] as String? ?? '',
      variantId: json['variant_id'] as String? ?? '',
      packId: json['pack_id'] as String?,
      name: kind == null || kind.isEmpty ? name : '$name — $kind',
      packName: json['pack_name'] as String?,
      units: Money.parse(json['units']) ?? 1,
      unit: json['unit_of_measure'] as String? ?? 'pcs',
    );
  }

  final String productId;
  final String variantId;
  final String? packId;

  /// As this app's language calls it, with its kind where it has several.
  /// Empty for goods that are no longer there.
  final String name;
  final String? packName;

  /// How many of the product's own unit are in one.
  final double units;
  final String unit;

  /// Tells this price from every other.
  String get key => packId == null ? variantId : '$variantId/$packId';

  /// "Soap · Carton".
  String get title => packName == null ? name : '$name · $packName';

  Map<String, Object?> toJson() => {
        'variant_id': variantId,
        if (packId != null) 'pack_id': packId,
      };
}

/// Why something sells too cheaply.
enum PriceReason {
  /// It sells for what it costs, or for less.
  loss,

  /// It earns much less than it did when its price was set.
  less,
}

/// One of the goods that sell too cheaply, and a better price for it.
class TooCheap {
  const TooCheap({
    required this.of,
    required this.reason,
    required this.price,
    required this.cost,
    this.withTransport = false,
    this.earned,
    this.proposed,
    this.isDoubtful = false,
    this.boughtAt,
    this.purchase,
    this.kind,
  });

  factory TooCheap.fromJson(Map<String, dynamic> json) {
    final purchase = json['purchase'] as Map?;
    final kind = json['category_name'] as String?;
    return TooCheap(
      of: Priced.fromJson(json),
      reason: json['reason'] == 'loss' ? PriceReason.loss : PriceReason.less,
      price: Money.parse(json['price']) ?? 0,
      cost: Money.parse(json['cost']) ?? 0,
      withTransport: json['with_transport'] as bool? ?? false,
      earned: Money.parse(json['earned']),
      proposed: Money.parse(json['proposed']),
      isDoubtful: json['is_doubtful'] as bool? ?? false,
      boughtAt: DateTime.tryParse('${json['bought_at'] ?? ''}'),
      purchase: purchase == null
          ? null
          : (
              id: purchase['id'] as String,
              number: purchase['number'] as String? ?? '',
              supplier: purchase['supplier'] as String?,
            ),
      kind: kind == null ? null : (id: json['category_id'] as String, name: kind),
    );
  }

  static List<TooCheap> listFrom(Object? said) => _list(said, TooCheap.fromJson);

  final Priced of;
  final PriceReason reason;
  final double price;

  /// What one cost the last time it was bought.
  final double cost;

  /// Its share of the transport is part of [cost].
  final bool withTransport;

  /// What it earned on each when its price was set; null where it did not.
  final double? earned;
  final double? proposed;

  /// The cost at least doubled: more often a slip of the finger.
  final bool isDoubtful;
  final DateTime? boughtAt;

  /// The purchase [cost] comes from, for somebody who may open it.
  final ({String id, String number, String? supplier})? purchase;

  /// The kind of goods it is, to raise all of them.
  final ({String id, String name})? kind;

  /// What is missing on each when it is bought again; nothing, or less, where
  /// it still earns.
  double get short => cost - price;

  /// The same at another [cost], once a slip of the finger was put right.
  TooCheap at(double cost) => TooCheap(
        of: of,
        reason: reason,
        price: price,
        cost: cost,
        withTransport: withTransport,
        earned: earned,
        proposed: proposed,
        isDoubtful: isDoubtful,
        boughtAt: boughtAt,
        purchase: purchase,
        kind: kind,
      );
}

/// Which goods a raise is for.
enum RaiseScope {
  picked('picked'),
  kind('kind'),
  noKind('no_kind'),
  all('all');

  const RaiseScope(this.code);

  /// What the server calls it.
  final String code;

  static RaiseScope of(Object? said) =>
      values.where((scope) => scope.code == said).firstOrNull ?? picked;
}

/// Prices that were raised in one go, and can still be put back.
class PriceRaise {
  const PriceRaise({
    required this.id,
    required this.madeAt,
    required this.scope,
    required this.count,
    this.by,
    this.name,
    this.rate,
    this.only,
  });

  factory PriceRaise.fromJson(Map<String, dynamic> json) {
    final only = json['only'] as Map?;
    return PriceRaise(
      id: json['id'] as String,
      madeAt: DateTime.parse(json['made_at'] as String),
      by: json['by'] as String?,
      scope: RaiseScope.of(json['scope']),
      name: json['name'] as String?,
      rate: Money.parse(json['rate']),
      count: (json['count'] as num?)?.toInt() ?? 0,
      only: only == null
          ? null
          : (
              title: Priced.fromJson(_map(only)).title,
              from: Money.parse(only['from']) ?? 0,
              to: Money.parse(only['to']) ?? 0,
            ),
    );
  }

  final String id;
  final DateTime madeAt;
  final String? by;
  final RaiseScope scope;

  /// The kind of goods, where it was for one.
  final String? name;

  /// 0.05 is 5%.
  final double? rate;
  final int count;

  /// The one price, where there was one.
  final ({String title, double from, double to})? only;
}

/// What there is to look at, and what can be put back.
class PricesToLookAt {
  const PricesToLookAt({
    this.items = const [],
    this.raises = const [],
    this.mayChange = false,
  });

  factory PricesToLookAt.fromJson(Map<String, dynamic> json) => PricesToLookAt(
        items: TooCheap.listFrom(json['items']),
        raises: _list(json['raises'], PriceRaise.fromJson),
        mayChange: json['may_change'] as bool? ?? false,
      );

  final List<TooCheap> items;
  final List<PriceRaise> raises;
  final bool mayChange;
}

/// A kind of goods whose prices can be raised together.
class PriceKind {
  const PriceKind({
    required this.scope,
    this.categoryId,
    this.name,
    this.goods = 0,
    this.dearer = 0,
  });

  factory PriceKind.fromJson(Map<String, dynamic> json) => PriceKind(
        scope: RaiseScope.of(json['scope']),
        categoryId: json['category_id'] as String?,
        name: json['name'] as String?,
        goods: (json['goods'] as num?)?.toInt() ?? 0,
        dearer: (json['dearer'] as num?)?.toInt() ?? 0,
      );

  static List<PriceKind> listFrom(Object? said) => _list(said, PriceKind.fromJson);

  final RaiseScope scope;
  final String? categoryId;
  final String? name;
  final int goods;

  /// How many of them cost more now than when their price was set.
  final int dearer;
}

/// One price of a kind of goods, as it is and so much higher.
class PriceLine {
  const PriceLine({
    required this.of,
    required this.price,
    this.to,
    this.cost,
    this.isDearer = false,
    this.justChanged = false,
  });

  factory PriceLine.fromJson(Map<String, dynamic> json) => PriceLine(
        of: Priced.fromJson(json),
        price: Money.parse(json['price']) ?? 0,
        to: Money.parse(json['to']),
        cost: Money.parse(json['cost']),
        isDearer: json['is_dearer'] as bool? ?? false,
        justChanged: json['just_changed'] as bool? ?? false,
      );

  final Priced of;
  final double price;

  /// Null where so little changes nothing: 3% of a 2 birr sweet.
  final double? to;
  final double? cost;
  final bool isDearer;

  /// Its price was changed in the last day.
  final bool justChanged;
}

/// The prices of a kind of goods, so much higher.
class PriceList {
  const PriceList({
    required this.rate,
    required this.lines,
    this.goods = 0,
    this.dearer = 0,
    this.rise,
  });

  factory PriceList.fromJson(Map<String, dynamic> json) => PriceList(
        rate: Money.parse(json['rate']) ?? 0.05,
        lines: _list(json['lines'], PriceLine.fromJson),
        goods: (json['goods'] as num?)?.toInt() ?? 0,
        dearer: (json['dearer'] as num?)?.toInt() ?? 0,
        rise: Money.parse(json['rise']),
      );

  /// 0.05 is 5%.
  final double rate;
  final List<PriceLine> lines;
  final int goods;

  /// How many of the goods cost more now, and by how much most of them do.
  final int dearer;
  final double? rise;
}

/// A price as the server has it now.
typedef PriceNow = ({String variantId, String? packId, String price});

/// What came of raising prices, or of putting them back.
class PricesChanged {
  const PricesChanged({this.id, this.prices = const [], this.leftOut = const []});

  factory PricesChanged.fromJson(Map<String, dynamic> json) => PricesChanged(
        id: json['id'] as String?,
        prices: _list(
          json['prices'],
          (one) => (
            variantId: one['variant_id'] as String,
            packId: one['pack_id'] as String?,
            price: '${one['price']}',
          ),
        ),
        leftOut: _list(
          json['skipped'],
          (one) => (of: Priced.fromJson(one), price: Money.parse(one['price'])),
        ),
      );

  /// Null where nothing was changed.
  final String? id;
  final List<PriceNow> prices;

  /// What somebody else had changed meanwhile, with its price now; without
  /// one where the goods are gone.
  final List<({Priced of, double? price})> leftOut;

  /// Every price there is news of, for the phone's own copy.
  List<PriceNow> get all => [
        ...prices,
        for (final one in leftOut)
          if (one.price != null)
            (
              variantId: one.of.variantId,
              packId: one.of.packId,
              price: one.price!.toStringAsFixed(2),
            ),
      ];
}
