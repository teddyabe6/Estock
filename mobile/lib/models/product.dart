import '../core/money.dart';
import '../core/units.dart' show lineTotal;
import '../l10n/strings.dart';

/// A pack a product also comes in: a carton of 24, a sack of 50 kg.
///
/// Stock is always counted in the product's own unit — pieces, kg, litres —
/// and a pack is just so many of it.  The till sells a pack whole, at its
/// own price, and a delivery can arrive in it.
class Pack {
  const Pack({
    required this.id,
    required this.name,
    required this.units,
    this.barcode,
    this.sellingPrice,
    this.price,
    this.purchasePrice,
  });

  final String id;

  /// What the shop calls it: "Carton", "ካርቶን".
  final String name;

  /// How many of the product's own unit are in one.
  final double units;
  final String? barcode;

  /// Its own price, when it has one.
  final String? sellingPrice;

  /// What one sells for: its own price, else its pieces'.
  final String? price;

  /// What one last cost to buy, for somebody allowed to see cost.
  final String? purchasePrice;

  /// The same pack with another price: [own], or what its pieces come to.
  Pack selling({required String? own, required String? asPieces}) => Pack(
        id: id,
        name: name,
        units: units,
        barcode: barcode,
        sellingPrice: own,
        price: own ?? asPieces,
        purchasePrice: purchasePrice,
      );

  factory Pack.fromJson(Map<String, dynamic> json) => Pack(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        units: double.tryParse('${json['units']}') ?? 1,
        barcode: json['barcode'] as String?,
        sellingPrice: json['selling_price']?.toString(),
        price: json['price']?.toString(),
        purchasePrice: json['purchase_price']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'units': units.toString(),
        'barcode': barcode,
        'selling_price': sellingPrice,
        'price': price,
        'purchase_price': purchasePrice,
      };
}

/// A sellable unit. Every product has at least one variant; simple products
/// have exactly one, created for them by the server.
class Variant {
  const Variant({
    required this.id,
    this.name,
    this.sku,
    this.barcode,
    this.sellingPrice,
    this.purchasePrice,
    this.quantityOnHand,
    this.reorderLevel,
    this.taxRate,
    this.packs = const [],
  });

  final String id;
  final String? name;
  final String? sku;
  final String? barcode;
  final String? sellingPrice;

  /// This product's own tax, as a share ("0.1500" is 15%); null to take the
  /// shop's.
  final String? taxRate;

  /// What it last cost to buy in.  Only present for somebody allowed to see
  /// cost (PRD 5.1); the server leaves it out for everybody else.
  final String? purchasePrice;

  final String? quantityOnHand;

  /// The level at which this is "running low" — the warning a shopkeeper
  /// sets for themselves.
  final String? reorderLevel;

  /// The packs it also comes in, smallest first.
  final List<Pack> packs;

  /// The same goods at new [prices], each kept under its variant and pack.
  Variant priced(Map<(String, String?), String> prices) {
    final price = prices[(id, null)] ?? sellingPrice;
    final piece = Money.parse(price);
    return Variant(
      id: id,
      name: name,
      sku: sku,
      barcode: barcode,
      sellingPrice: price,
      purchasePrice: purchasePrice,
      quantityOnHand: quantityOnHand,
      reorderLevel: reorderLevel,
      taxRate: taxRate,
      packs: [
        for (final pack in packs)
          pack.selling(
            own: prices[(id, pack.id)] ?? pack.sellingPrice,
            asPieces: piece == null ? null : lineTotal(pack.units, piece).toStringAsFixed(2),
          ),
      ],
    );
  }

  factory Variant.fromJson(Map<String, dynamic> json) => Variant(
        id: json['id'] as String,
        name: json['name'] as String?,
        sku: json['sku'] as String?,
        barcode: json['barcode'] as String?,
        sellingPrice: json['selling_price']?.toString(),
        purchasePrice: json['purchase_price']?.toString(),
        quantityOnHand: json['quantity_on_hand']?.toString(),
        reorderLevel: json['reorder_level']?.toString(),
        taxRate: json['tax_rate']?.toString(),
        packs: ((json['packs'] as List<dynamic>?) ?? const [])
            .map((item) => Pack.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sku': sku,
        'barcode': barcode,
        'selling_price': sellingPrice,
        'purchase_price': purchasePrice,
        'quantity_on_hand': quantityOnHand,
        'reorder_level': reorderLevel,
        'tax_rate': taxRate,
        'packs': packs.map((pack) => pack.toJson()).toList(),
      };
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.variants,
    this.localName,
    this.sku,
    this.categoryName,
    this.unitOfMeasure = 'pcs',
    this.trackStock = true,
    this.isPublished = false,
    this.quantityOnHand,
    this.stockStatus,
    this.imageUrl,
    this.relatedIds,
  });

  final String id;
  final String name;

  /// Its photo, shown in the online shop and on the phone; null for none.
  final String? imageUrl;

  /// Its name in the other language — ጤፍ ዱቄት beside "Teff flour", or the
  /// other way round — when the shop gave one.
  final String? localName;
  final String? sku;
  final String? categoryName;
  final String unitOfMeasure;
  final bool trackStock;
  final bool isPublished;
  final String? quantityOnHand;
  final String? stockStatus;
  final List<Variant> variants;

  /// What goes with it, best first: the owner's picks, then what is bought
  /// with it, then the rest of its group. Kept with the catalogue, so the
  /// till can suggest them offline too.  Null where the server was not
  /// asked: a product fetched on its own, or the till's suggestions off.
  final List<String>? relatedIds;

  /// The same product, saying [ids] go with it.
  Product withRelated(List<String>? ids) => _having(variants, ids);

  /// The same product at new [prices], each kept under its variant and pack.
  Product priced(Map<(String, String?), String> prices) {
    final isIn = {for (final (variant, _) in prices.keys) variant};
    if (!variants.any((variant) => isIn.contains(variant.id))) return this;
    return _having([for (final variant in variants) variant.priced(prices)], relatedIds);
  }

  Product _having(List<Variant> variants, List<String>? relatedIds) => Product(
        id: id,
        name: name,
        variants: variants,
        localName: localName,
        sku: sku,
        categoryName: categoryName,
        unitOfMeasure: unitOfMeasure,
        trackStock: trackStock,
        isPublished: isPublished,
        quantityOnHand: quantityOnHand,
        stockStatus: stockStatus,
        imageUrl: imageUrl,
        relatedIds: relatedIds,
      );

  Variant? get defaultVariant => variants.isEmpty ? null : variants.first;

  bool get _hasLocalName => (localName ?? '').trim().isNotEmpty;

  static final _ethiopic = RegExp(r'[\u1200-\u137F]');

  /// The name to lead with: the one in Ethiopic letters on an Amharic
  /// screen, the other on an English one — whichever box it was typed in.
  String get shownName {
    if (!_hasLocalName) return name;
    final other = localName!.trim();
    final nameInAmharic = _ethiopic.hasMatch(name);
    final otherInAmharic = _ethiopic.hasMatch(other);
    if (nameInAmharic == otherInAmharic) return name;
    final wantAmharic = currentLanguage == AppLanguage.am;
    return wantAmharic == nameInAmharic ? name : other;
  }

  /// The other of the two names, shown small under [shownName] so whoever
  /// knows the product by either recognises it; null when there is one name.
  String? get otherName {
    if (!_hasLocalName) return null;
    return shownName == name ? localName!.trim() : name;
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        name: json['name'] as String,
        localName: json['local_name'] as String?,
        sku: json['sku'] as String?,
        categoryName: json['category_name'] as String?,
        unitOfMeasure: json['unit_of_measure'] as String? ?? 'pcs',
        trackStock: json['track_stock'] as bool? ?? true,
        isPublished: json['is_published'] as bool? ?? false,
        quantityOnHand: json['quantity_on_hand']?.toString(),
        stockStatus: json['stock_status'] as String?,
        imageUrl: json['image_url'] as String?,
        variants: ((json['variants'] as List<dynamic>?) ?? const [])
            .map((item) => Variant.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
        relatedIds: (json['related_ids'] as List<dynamic>?)
            ?.map((id) => id.toString())
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'local_name': localName,
        'sku': sku,
        'category_name': categoryName,
        'unit_of_measure': unitOfMeasure,
        'track_stock': trackStock,
        'is_published': isPublished,
        'quantity_on_hand': quantityOnHand,
        'stock_status': stockStatus,
        'image_url': imageUrl,
        'variants': variants.map((variant) => variant.toJson()).toList(),
        'related_ids': relatedIds,
      };
}
