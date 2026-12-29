import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/bank_messages.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_server.dart';

/// Money that came in, as the server tells it.
Map<String, Object?> arrival(
  String id, {
  String amount = '1250.00',
  String payer = 'ABEBE KEBEDE',
  int minutesAgo = 0,
  String reference = 'DAB1C2D3E4',
  String bankName = 'telebirr',
  String method = 'telebirr',
}) =>
    {
      'id': id,
      'bank': 'telebirr',
      'bank_name': bankName,
      'method': method,
      'amount': amount,
      'payer_name': payer,
      'payer_number': '4567',
      'reference': reference,
      'arrived_at': '2026-12-28T09:41:00Z',
      'minutes_ago': minutesAgo,
      'is_other_way': false,
    };

/// What the till is told of an amount it waits for.
Map<String, Object?> look({
  String? taken,
  List<Map<String, Object?>> arrivals = const [],
  bool isWatched = true,
  bool isQuiet = false,
}) =>
    {
      'is_watched': isWatched,
      'is_quiet': isQuiet,
      'last_seen_at': '2026-12-28T05:10:00Z',
      'taken': taken,
      'arrivals': arrivals,
    };

/// A phone of a shop whose till waits for telebirr and bank transfers, or,
/// with [asksForNumber], of one where no phone reads the messages.
Future<AppState> shopPhone(
  FakeServer server, {
  Set<String> watched = const {'telebirr', 'bank_transfer'},
  bool asksForNumber = false,
  bool isReadOnly = false,
  List<String> permissions = const [
    'sale:create',
    'sale:view',
    'report:sales',
    'settings:manage',
    'credit:view',
    'credit:payment',
  ],
}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: 'u1',
    fullName: 'Tigist Bekele',
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
    checkedWays: asksForNumber ? const {} : watched,
    asksForNumber: asksForNumber,
    readOnly: isReadOnly,
  );
  state.products = [
    Product.fromJson(const {
      'id': 'p1',
      'name': 'Coffee beans 1kg',
      'unit_of_measure': 'pcs',
      'track_stock': true,
      'quantity_on_hand': '50.000',
      'stock_status': 'ok',
      'variants': [
        {'id': 'v1', 'name': null, 'selling_price': '1250.00'},
      ],
    }),
  ];
  return state;
}

Future<void> show(WidgetTester tester, AppState state, Widget screen) async {
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(theme: EstockTheme.light(), home: screen),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// The part of the owner's app that reads messages, answering in its place.
class FakeBankMessages {
  FakeBankMessages(this.answers) {
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final given = call.arguments == null
          ? const <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(call.arguments as String) as Map);
      asked.add((call.method, given));
      final answer = answers[call.method];
      if (answer == null) throw MissingPluginException();
      final Object? said = answer(given);
      return call.method == 'ask' ? said : jsonEncode(said);
    });
    BankMessages.isHere = true;
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      BankMessages.isHere = false;
    });
  }

  static const _channel = MethodChannel('suqe/bank_messages');

  final Map<String, Object? Function(Map<String, dynamic> given)> answers;
  final asked = <(String, Map<String, dynamic>)>[];

  bool wasAsked(String what) => asked.any((one) => one.$1 == what);
  Map<String, dynamic> last(String what) => asked.lastWhere((one) => one.$1 == what).$2;
}

/// The shop's payment check as the server tells it.
Map<String, Object?> checkSettings({
  bool atTill = false,
  List<Map<String, Object?>> phones = const [],
  String? ownerApp,
}) =>
    {
      'at_till': atTill,
      'ways': phones.isEmpty ? <String>[] : ['telebirr'],
      'phones': phones,
      'banks': [
        for (final (key, name, isKnown) in const [
          ('telebirr', 'telebirr', true),
          ('cbe', 'CBE', true),
          ('awash', 'Awash Bank', true),
          ('boa', 'Bank of Abyssinia', true),
          ('dashen', 'Dashen Bank', true),
          ('zemen', 'Zemen Bank', true),
          ('hibret', 'Hibret Bank', false),
          ('wegagen', 'Wegagen Bank', false),
        ])
          {
            'key': key,
            'name': name,
            'method': key == 'telebirr' ? 'telebirr' : 'bank_transfer',
            'is_known': isKnown,
          },
      ],
      'owner_app_url': ownerApp,
    };

Map<String, Object?> readingPhone(String id, {String name = 'Tecno Spark 10', bool isQuiet = false}) => {
      'id': id,
      'name': name,
      'owner_name': 'Tigist Bekele',
      'is_mine': true,
      'banks': [
        {'key': 'telebirr', 'name': 'telebirr'},
      ],
      'started_at': '2026-12-20T05:00:00Z',
      'last_seen_at': '2026-12-28T05:10:00Z',
      'is_quiet': isQuiet,
    };

Map<String, Object?> notReading({bool hasPermission = false, String? trouble}) => {
      'is_on': false,
      'has_permission': hasPermission,
      'name': 'Tecno Spark 10',
      'banks': <String>[],
      'waiting': 0,
      'read': 0,
      'unread': <Object>[],
      'trouble': trouble,
      'works_asleep': true,
      'may_be_restricted': true,
    };

Map<String, Object?> reading({
  bool hasPermission = true,
  String? trouble,
  int waiting = 0,
  bool worksAsleep = true,
  List<String> banks = const ['telebirr'],
  String shop = 't1',
}) =>
    {
      ...notReading(hasPermission: hasPermission, trouble: trouble),
      'is_on': true,
      'phone': 'ph1',
      'shop': shop,
      'banks': banks,
      'told_at': DateTime(2026, 12, 28, 9, 41).millisecondsSinceEpoch,
      'waiting': waiting,
      'works_asleep': worksAsleep,
    };

Map<String, Object?> lookBack({int read = 12, List<Map<String, Object?>> unread = const []}) => {
      'read': read,
      'last': [
        if (read > 0)
          {
            'amount': '1250.00',
            'payer_name': 'ABEBE KEBEDE',
            'at': DateTime(2026, 12, 28, 9, 41).millisecondsSinceEpoch,
          },
      ],
      'unread': unread,
    };

Map<String, Object?> sum([int count = 0, String total = '0.00']) =>
    {'count': count, 'total': total};

Map<String, Object?> booked(
  String id, {
  String amount = '1250.00',
  String sale = 'S-2026-000012',
  bool isNew = false,
  String? cameIn,
}) =>
    {
      'payment_id': id,
      'sale_id': 's-$id',
      'sale_number': sale,
      'is_debt': false,
      'taken_by': 'Hana',
      'method': 'telebirr',
      'amount': amount,
      'at': '2026-12-28T09:40:00Z',
      'is_new': isNew,
      'came_in': cameIn,
    };

/// A payment on what Abebe owes.
Map<String, Object?> bookedOnDebt(String id, {String? takenBy, bool fromMoney = true}) => {
      ...booked(id),
      'sale_id': null,
      'sale_number': null,
      'is_debt': true,
      'debt_reference': 'CR-2026-000001',
      'customer_id': 'c1',
      'customer_name': 'Abebe Kebede',
      'taken_by': takenBy,
      'from_money': fromMoney,
    };

Map<String, Object?> moneyDay({
  bool isOn = true,
  bool mayDecide = true,
  List<Map<String, Object?>> arrivals = const [],
  List<Map<String, Object?>> payments = const [],
  Map<String, Object?>? withSale,
  Map<String, Object?>? noSale,
  Map<String, Object?>? noMoney,
  bool isQuiet = false,
}) =>
    {
      'is_on': isOn,
      'day': '2026-12-28',
      'today': '2026-12-28',
      'currency': 'ETB',
      'phones': [
        if (isOn)
          {'name': 'Tecno', 'last_seen_at': '2026-12-28T05:10:00Z', 'is_quiet': isQuiet},
      ],
      'came_in': sum(arrivals.length, '1250.00'),
      'with_sale': withSale ?? sum(),
      'no_sale': noSale ?? sum(),
      'no_money': noMoney ?? sum(),
      'waiting': sum(),
      'set_aside': sum(),
      'seen_by_hand': sum(),
      'may_decide': mayDecide,
      'arrivals': arrivals,
      'payments': payments,
    };

Map<String, Object?> cameIn(String id, String state,
        {String amount = '1250.00', Map<String, Object?>? payment, String payer = 'ABEBE KEBEDE'}) =>
    {
      ...arrival(id, amount: amount, payer: payer),
      'state': state,
      'how': null,
      'payment': payment,
      'over': null,
    };

/// The drawer's day, with a transfer in it.
Map<String, Object?> cashDay({String telebirr = '1250.00'}) {
  Map<String, Object?> way(String method, String moneyIn) => {
        'method': method,
        'sales': moneyIn,
        'debts': '0.00',
        'refunds': '0.00',
        'suppliers': '0.00',
        'expenses': '0.00',
        'money_in': moneyIn,
        'money_out': '0.00',
        'net': moneyIn,
      };
  return {
    'day': '2026-12-28',
    'today': '2026-12-28',
    'currency': 'ETB',
    'branch_id': 'b1',
    'branch_name': 'Merkato Main',
    'branches': null,
    'methods': [way('cash', '270.00'), way('telebirr', telebirr)],
    'totals': way('all', '1520.00'),
    'cash_in': '270.00',
    'cash_out': '0.00',
    'usual_float': '500.00',
    'count': null,
  };
}
