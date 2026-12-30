import 'dart:convert';

import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/models/session.dart';

import 'fake_server.dart';
import 'payment_check.dart' show shopPhone;

/// One of the goods, as it lies on the shelf and stands in the books.
class Good {
  Good(
    this.id,
    this.name,
    this.inBooks, {
    this.localName,
    this.unit = 'pcs',
    this.pack,
    this.price = 50,
  });

  final String id;
  final String name;
  final String? localName;
  final String unit;
  final (String name, int units)? pack;
  final int price;
  int inBooks;

  int tries = 0;
  int? first;
  int? counted;
  int? expected;
  int? told;
  String? note;
  String? putRightBy;

  Map<String, Object?> says({required bool isBlind, required bool mayPutRight, Object? before}) {
    final difference = tries == 0 ? 0 : counted! - expected!;
    final state = tries == 0
        ? 'to_count'
        : difference == 0
            ? 'right'
            : tries == 1
                ? 'again'
                : difference < 0
                    ? 'missing'
                    : 'more';
    final isTold = difference != 0 && !(state == 'again' && isBlind);
    return {
      'id': id,
      'product_id': 'p-$id',
      'variant_id': 'v-$id',
      'name': name,
      'local_name': localName,
      'variant_name': null,
      'unit': unit,
      'image_url': null,
      'pack': pack == null ? null : {'name': pack!.$1, 'units': '${pack!.$2}'},
      'state': state,
      'tries': tries,
      'counted': tries == 0 || (state == 'again' && isBlind) ? null : '$counted',
      'should_be': isTold ? '$expected' : null,
      'difference': isTold ? '$difference' : null,
      'worth': isTold && difference < 0 ? '${-difference * price}.00' : null,
      'first_counted': tries > 1 && first != counted ? '$first' : null,
      'explained': null,
      'fits_since_told': difference == 0 && told != null,
      'counted_at': tries == 0 ? null : '2026-12-29T16:40:00Z',
      'counted_by': tries == 0 ? null : 'Almaz Worku',
      'note': note,
      'put_right_at': putRightBy == null ? null : '2026-12-29T17:05:00Z',
      'put_right_by': putRightBy,
      'may_put_right': mayPutRight && isTold && tries > 1 && putRightBy == null,
      'right_before': isTold ? before : null,
    };
  }
}

/// [at] tells the goods of one branch from another's.
List<Good> fiveGoods([String at = '']) => [
      Good('${at}socket', 'Socket', 18, localName: 'ሶኬት', price: 180),
      Good('${at}soap', 'Lifebuoy soap', 51,
          localName: 'ላይፍቦይ ሳሙና', unit: 'bar', pack: ('Carton', 24)),
      Good('${at}bulb', 'Bulb 9 W', 24, localName: 'አምፖል 9 ዋት'),
      Good('${at}cable', 'Cable', 6),
      Good('${at}plug', 'Plug', 12),
    ];

/// A server that keeps the day's items the way the real one does: it picks
/// them when somebody begins, and says no number before it may.
class FiveServer extends FakeServer {
  FiveServer({
    this.isStarted = false,
    this.mayCount = true,
    this.mayLookBack = false,
    this.mayPutRight = false,
    this.countsThemself = false,
    this.day = '2026-12-29',
    this.rightBefore,
    this.others = const [],
    List<Good>? goods,
    Map<String, Object? Function(dynamic)> more = const {},
  })  : goods = goods ?? fiveGoods(),
        super({}) {
    routes['GET /stock/spot-check'] = (request) {
      final asked = request.url.queryParameters['day'];
      final branch = request.url.queryParameters['branch_id'];
      return {
        'day': asked ?? day,
        'today': day,
        'currency': 'ETB',
        'how_many': 5,
        'may_count': mayCount && (asked == null || asked == day),
        'may_put_right': mayPutRight,
        'may_look_back': mayLookBack,
        'branches': [
          for (final one in [_here(), ...others])
            if (branch == null || one['id'] == branch) one,
        ],
      };
    };
    routes['POST /stock/spot-check'] = (_) {
      if (refuses != null) return json({'code': 'conflict', 'message': refuses}, 409);
      isStarted = true;
      return _here();
    };
    for (final good in this.goods) {
      routes['PUT /stock/spot-check/items/${good.id}'] = (request) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['tries'] != good.tries) {
          return json({
            'code': 'conflict',
            'message': 'Somebody else has just counted this. Look at it again.',
          }, 409);
        }
        count(good, int.parse(body['counted'] as String));
        return _here();
      };
      routes['PUT /stock/spot-check/items/${good.id}/note'] = (request) {
        final note = (jsonDecode(request.body) as Map)['note'] as String;
        good.note = note.isEmpty ? null : note;
        return _here();
      };
      routes['POST /stock/spot-check/items/${good.id}/put-right'] = (_) {
        good.putRightBy = 'Tigist Bekele';
        return _here();
      };
    }
    more.forEach((route, answer) => routes[route] = answer);
  }

  final List<Good> goods;
  final List<Map<String, Object?>> others;
  final bool mayCount;
  final bool mayLookBack;
  final bool mayPutRight;

  /// Whoever looks is whoever counts: an owner is told no number either.
  final bool countsThemself;
  final String day;
  final Map<String, Object?>? rightBefore;
  bool isStarted;

  /// Why nothing can be picked here.
  String? refuses;

  Good operator [](String id) => goods.firstWhere((good) => good.id == id);

  void count(Good good, int counted) {
    good.first ??= counted;
    good.tries++;
    good.counted = counted;
    good.expected = good.inBooks;
    if (good.tries > 1 && counted != good.inBooks) good.told ??= counted;
  }

  Map<String, Object?> _here() => branchCount(
        'b1',
        'Merkato Main',
        goods: isStarted ? goods : null,
        isBlind: !mayLookBack || countsThemself,
        mayPutRight: mayPutRight,
        rightBefore: rightBefore,
      );
}

/// One branch, begun where there are [goods].
Map<String, Object?> branchCount(
  String id,
  String name, {
  List<Good>? goods,
  bool isBlind = true,
  bool mayPutRight = false,
  Map<String, Object?>? rightBefore,
}) {
  final isCounted = goods?.any((good) => good.tries > 0) ?? false;
  return {
    'id': id,
    'name': name,
    'is_started': goods != null,
    'started_at': goods == null ? null : '2026-12-29T16:35:00Z',
    'started_by': goods == null ? null : 'Almaz Worku',
    'counted_at': isCounted ? '2026-12-29T16:40:00Z' : null,
    'counted_by': isCounted ? 'Almaz Worku' : null,
    'items': [
      for (final good in goods ?? const <Good>[])
        good.says(isBlind: isBlind, mayPutRight: mayPutRight, before: rightBefore),
    ],
  };
}

/// Whoever serves: sells, and sees the stock.
const sells = ['sale:create', 'sale:view', 'stock:view'];

/// Whoever answers for the shop.
const answersFor = [...sells, 'stock:adjust', 'stock:count', 'report:sales'];

Future<AppState> phoneOf(
  FakeServer server, {
  List<String> permissions = sells,
  bool isReadOnly = false,
  List<Branch> branches = const [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
}) async {
  final state = await shopPhone(server, permissions: permissions, isReadOnly: isReadOnly);
  final session = state.session!;
  state.session = UserSession(
    userId: session.userId,
    fullName: session.fullName,
    tenantId: session.tenantId,
    tenantName: session.tenantName,
    currency: session.currency,
    role: permissions == sells ? 'salesperson' : 'owner',
    permissions: permissions,
    readOnly: isReadOnly,
    branches: branches,
  );
  return state;
}
