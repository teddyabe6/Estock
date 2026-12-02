/// A kind of goods the shop sells — drinks, building materials — that its
/// products are grouped under (PRD 8).  A new shop starts with a few; the
/// owner renames them, removes them and adds their own.
class ProductGroup {
  const ProductGroup({
    required this.id,
    required this.name,
    this.productCount = 0,
  });

  final String id;
  final String name;

  /// How many products are in it, as the server last said.
  final int productCount;

  factory ProductGroup.fromJson(Map<String, dynamic> json) => ProductGroup(
        id: json['id'] as String,
        name: json['name'] as String,
        productCount: (json['product_count'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'product_count': productCount,
      };
}
