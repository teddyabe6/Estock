import 'dart:convert';

import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:http/http.dart' as http;

import 'fake_server.dart';
import 'payment_check.dart' show shopPhone;

/// Something with a price of its own: what it sells for, what it cost the
/// last time, and what the server would ask for it.
class Ware {
  Ware(
    this.id,
    this.name, {
    required this.price,
    required this.cost,
    this.proposed,
    this.earned,
    this.localName,
    this.variantName,
    this.unit = 'pcs',
    this.pack,
    this.kind,
    this.isDoubtful = false,
    this.withTransport = false,
    this.supplier,
    this.boughtAt = '2026-12-29T08:15:00Z',
    this.isDearer = true,
    this.justChanged = false,
    this.isTooCheap = true,
  });

  final String id;
  final String name;
  final String? localName;
  final String? variantName;
  final String unit;
  final (String name, int units)? pack;

  /// The id and the name of its kind of goods.
  final (String, String)? kind;
  double price;
  double cost;
  final double? proposed;
  final double? earned;
  bool isDoubtful;
  final bool withTransport;
  final String? supplier;
  final String boughtAt;
  final bool isDearer;
  final bool justChanged;

  /// Whether it is among those to look at.
  bool isTooCheap;
  bool isGone = false;

  String get variantId => 'v-$id';
  String? get packId => pack == null ? null : 'pack-$id';

  Map<String, Object?> get names => {
        'product_id': 'p-$id',
        'variant_id': variantId,
        'pack_id': packId,
        'name': name,
        'local_name': localName,
        'variant_name': variantName,
        'pack_name': pack?.$1,
        'units': '${pack?.$2 ?? 1}.000',
        'unit_of_measure': unit,
      };

  Map<String, Object?> get toLookAt => {
        ...names,
        'category_id': kind?.$1,
        'category_name': kind?.$2,
        'reason': cost >= price ? 'loss' : 'less',
        'price': _money(price),
        'cost': _money(cost),
        'with_transport': withTransport,
        'earned': earned == null ? null : _money(earned!),
        'proposed': proposed == null ? null : _money(proposed!),
        'is_doubtful': isDoubtful,
        'bought_at': boughtAt,
        'purchase': {'id': 'pur-$id', 'number': 'PUR-000123', 'supplier': supplier},
      };

  Product get product => Product.fromJson({
        'id': 'p-$id',
        'name': name,
        'local_name': localName,
        'unit_of_measure': unit,
        'track_stock': true,
        'quantity_on_hand': '10.000',
        'stock_status': 'ok',
        'variants': [
          {
            'id': variantId,
            'name': variantName,
            'selling_price': pack == null ? _money(price) : '5.00',
            'purchase_price': pack == null ? _money(cost) : '4.00',
            'packs': [
              if (pack != null)
                {
                  'id': packId,
                  'name': pack!.$1,
                  'units': '${pack!.$2}',
                  'selling_price': _money(price),
                  'price': _money(price),
                  'purchase_price': _money(cost),
                },
            ],
          },
        ],
      });
}

String _money(double amount) => amount.toStringAsFixed(2);

/// Cement that costs more than it sells for; nails that lost most of what
/// they earned; soap by the carton, with a cost that may be a slip.
List<Ware> wares() => [
      Ware('cement', 'Cement PPC',
          localName: 'ሲሚንቶ PPC',
          unit: 'quintal',
          price: 2150,
          cost: 2180,
          proposed: 2300,
          earned: 100,
          supplier: 'Derba',
          withTransport: true,
          kind: ('k1', 'Building')),
      Ware('nails', 'Nails 8 cm',
          localName: 'ምስማር 8 ሳ.ሜ',
          unit: 'kg',
          price: 120,
          cost: 112,
          proposed: 135,
          earned: 20,
          kind: ('k1', 'Building')),
      Ware('soap', 'Lifebuoy soap',
          localName: 'ላይፍቦይ ሳሙና',
          unit: 'bar',
          pack: ('Carton', 24),
          price: 480,
          cost: 960,
          proposed: 1060,
          earned: 40,
          isDoubtful: true),
    ];

/// A server that keeps prices the way the real one does: it says what sells
/// too cheaply, raises prices that nobody changed meanwhile, and puts back
/// those that nobody changed since.
class PriceServer extends FakeServer {
  PriceServer({
    List<Ware>? goods,
    this.mayChange = true,
    this.kinds = const [
      {
        'scope': 'kind',
        'category_id': 'k1',
        'name': 'Building',
        'goods': 2,
        'dearer': 2,
      },
      {'scope': 'no_kind', 'category_id': null, 'name': null, 'goods': 1, 'dearer': 0},
      {'scope': 'all', 'category_id': null, 'name': null, 'goods': 3, 'dearer': 2},
    ],
    this.startsAt = 0.06,
    this.rise = 0.063,
    Map<String, Object? Function(http.Request)> more = const {},
  })  : goods = goods ?? wares(),
        super({}) {
    routes['GET /prices'] = (_) => {
          'items': [
            for (final one in this.goods)
              if (one.isTooCheap) one.toLookAt,
          ],
          'raises': raises.reversed.map(_raise).toList(),
          'may_change': mayChange,
        };
    routes['GET /prices/kinds'] = (_) => kinds;
    routes['GET /prices/list'] = (request) {
      final asked = request.url.queryParameters;
      final rate = double.parse(asked['rate'] ?? '$startsAt');
      final wanted = [
        for (final one in this.goods)
          if (switch (asked['scope']) {
            'kind' => one.kind?.$1 == asked['category_id'],
            'no_kind' => one.kind == null,
            _ => true,
          })
            one,
      ];
      return {
        'scope': asked['scope'],
        'category_id': asked['category_id'],
        'name': asked['scope'] == 'kind' ? 'Building' : null,
        'rate': rate.toStringAsFixed(4),
        'goods': wanted.length,
        'dearer': wanted.where((one) => one.isDearer).length,
        'rise': rise?.toStringAsFixed(3),
        'lines': [
          for (final one in wanted)
            {
              ...one.names,
              'price': _money(one.price),
              'to': _higher(one.price, rate),
              'cost': _money(one.cost),
              'is_dearer': one.isDearer,
              'just_changed': one.justChanged,
            },
        ],
      };
    };
    routes['POST /prices/raise'] = (request) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final key = body['idempotency_key'] as String;
      return _done.putIfAbsent(key, () => _change(body));
    };
    routes['POST /prices/leave'] = (request) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final one = _of(body)!..isTooCheap = body['cost'] == null || body['cost'] == '95.00';
      return {'variant_id': one.variantId, 'pack_id': one.packId, 'before': '95.00'};
    };
    routes['POST /prices/cost'] = (request) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final one = _of(body)!;
      final piece = double.parse(body['cost'] as String) / (one.pack?.$2 ?? 1);
      // Its pieces and its packs hang on the same number.
      final its = [
        for (final other in this.goods)
          if (other.variantId == one.variantId) other,
      ];
      for (final other in its) {
        other
          ..cost = piece * (other.pack?.$2 ?? 1)
          ..isDoubtful = false
          ..isTooCheap = other.cost >= other.price;
      }
      return {
        'variant_id': one.variantId,
        'pack_id': one.packId,
        'cost': body['cost'],
        'too_low': [
          for (final other in its)
            if (other.isTooCheap) other.toLookAt,
        ],
      };
    };
    for (final one in this.goods) {
      routes['GET /products/p-${one.id}'] = (_) => one.product.toJson();
      routes['GET /purchases/pur-${one.id}'] = (_) => {
            'id': 'pur-${one.id}',
            'number': 'PUR-000123',
            'currency': 'ETB',
            'total_amount': _money(one.cost * 10),
            'balance_due': '0.00',
            'amount_paid': _money(one.cost * 10),
            'transport_cost': '0.00',
            'other_costs': '0.00',
            'received_at': one.boughtAt,
            'supplier_name': one.supplier,
            'lines': [
              {
                'description': one.name,
                'quantity': '10.000',
                'unit_cost': _money(one.cost),
                'line_total': _money(one.cost * 10),
              },
            ],
          };
    }
    more.forEach((route, answer) => routes[route] = answer);
  }

  final List<Ware> goods;
  final bool mayChange;
  final List<Map<String, Object?>> kinds;
  final double startsAt;
  final double? rise;

  /// Each raise with what it changed, from and to.
  final raises = <({String id, Map<String, dynamic> asked, List<(Ware, double, double)> did})>[];
  final _done = <String, Object?>{};

  Ware operator [](String id) => goods.firstWhere((one) => one.id == id);

  Ware? _of(Map<String, dynamic> said) => goods
      .where((one) =>
          one.variantId == said['variant_id'] && one.packId == said['pack_id'] && !one.isGone)
      .firstOrNull;

  /// So much higher, to the next 5 birr; null where that is no change.
  static String? _higher(double price, double rate) {
    if (price < 5) return null;
    return _money(((price * (1 + rate)).round() / 5).ceil() * 5);
  }

  Map<String, Object?> _change(Map<String, dynamic> asked) {
    final did = <(Ware, double, double)>[];
    final skipped = <Map<String, Object?>>[];
    for (final line in (asked['lines'] as List).cast<Map<String, dynamic>>()) {
      final one = _of(line);
      final to = double.parse(line['to'] as String);
      if (one == null || _money(one.price) != line['price']) {
        skipped.add(one == null
            ? {
                'variant_id': line['variant_id'],
                'pack_id': line['pack_id'],
                'name': null,
                'local_name': null,
                'variant_name': null,
                'pack_name': null,
                'price': null,
              }
            : {...one.names, 'price': _money(one.price)});
        continue;
      }
      did.add((one, one.price, to));
      one
        ..price = to
        ..isTooCheap = false;
    }
    final id = did.isEmpty ? null : 'r${raises.length + 1}';
    if (id != null) {
      raises.add((id: id, asked: asked, did: did));
      routes['POST /prices/raises/$id/put-back'] = (_) => _putBack(id);
    }
    return {
      'id': id,
      'prices': [
        for (final (one, _, to) in did)
          {'variant_id': one.variantId, 'pack_id': one.packId, 'price': _money(to)},
      ],
      'skipped': skipped,
    };
  }

  Map<String, Object?> _putBack(String id) {
    final raise = raises.firstWhere((one) => one.id == id);
    raises.remove(raise);
    final back = [
      for (final (one, from, to) in raise.did)
        if (one.price == to) (one, from),
    ];
    for (final (one, from) in back) {
      one
        ..price = from
        ..isTooCheap = true;
    }
    final isBack = {for (final (one, _) in back) one};
    return {
      'id': id,
      'prices': [
        for (final (one, from) in back)
          {'variant_id': one.variantId, 'pack_id': one.packId, 'price': _money(from)},
      ],
      'skipped': [
        for (final (one, _, _) in raise.did)
          if (!isBack.contains(one)) {...one.names, 'price': _money(one.price)},
      ],
    };
  }

  Map<String, Object?> _raise(
    ({String id, Map<String, dynamic> asked, List<(Ware, double, double)> did}) raise,
  ) {
    final (one, from, to) = raise.did.first;
    return {
      'id': raise.id,
      'made_at': '2026-12-29T09:30:00Z',
      'by': 'Tigist Bekele',
      'scope': raise.asked['scope'] ?? 'picked',
      'name': raise.asked['scope'] == 'kind' ? 'Building' : null,
      'rate': raise.asked['rate'],
      'count': raise.did.length,
      'only': raise.did.length == 1
          ? {
              'name': one.name,
              'local_name': one.localName,
              'variant_name': one.variantName,
              'pack_name': one.pack?.$1,
              'from': _money(from),
              'to': _money(to),
            }
          : null,
    };
  }
}

/// Whoever answers for the shop: what an owner and a manager may do.
const setsPrices = [
  'sale:create',
  'sale:view',
  'stock:view',
  'product:view',
  'product:manage',
  'cost:view',
  'pricing:manage',
  'purchase:view',
  'purchase:create',
  'report:sales',
];

/// A phone of somebody who may do [permissions], with the server's goods.
Future<AppState> pricePhone(
  FakeServer server, {
  List<String> permissions = setsPrices,
  bool isReadOnly = false,
}) async {
  final state = await shopPhone(server, permissions: permissions, isReadOnly: isReadOnly);
  state.products = [
    if (server is PriceServer)
      for (final one in server.goods) one.product,
  ];
  return state;
}
