import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the server tells of a customer who owes (docs/debt-page.md).

const customerLink = 'https://suqe.test/d/k3jq9mzt2c';

Map<String, Object?> customer({
  String name = 'Abebe Kebede',
  String? phone = '+251911234567',
  String? telegram,
  bool isWalkIn = false,
}) =>
    {
      'id': 'c1',
      'name': name,
      'phone': phone,
      'telegram_username': telegram,
      'company': null,
      'address': null,
      'notes': null,
      'email': null,
      'credit_limit': null,
      'credit_limit_behaviour': null,
      'is_walk_in': isWalkIn,
    };

Map<String, Object?> debt(
  String id, {
  String balance = '800.00',
  String? original,
  String? whatFor,
  String? saleId,
  bool isOverdue = false,
  bool mayTakeBack = false,
  String name = 'Abebe Kebede',
}) =>
    {
      'id': id,
      'reference': 'CR-2026-00000$id',
      'kind': 'receivable',
      'status': 'outstanding',
      'branch_id': 'b1',
      'customer_id': 'c1',
      'sale_id': saleId,
      'original_amount': original ?? balance,
      'amount_paid': '0.00',
      'balance': balance,
      'currency': 'ETB',
      'issued_on': '2026-12-01',
      'due_date': '2027-01-05',
      'agreement_note': null,
      'counterparty_name': name,
      'is_overdue': isOverdue,
      'days_overdue': isOverdue ? 3 : null,
      'what_for': whatFor,
      'may_take_back': mayTakeBack,
    };

Map<String, Object?> claim(
  String id, {
  String amount = '300.00',
  String number = 'DAB1C2D3E4',
  String? customerName,
  String? receiptUrl,
}) =>
    {
      'id': id,
      'customer_id': 'c1',
      if (customerName != null) 'customer_name': customerName,
      'amount': amount,
      'method': 'telebirr',
      'number': number,
      'state': 'waiting',
      'at': '2026-12-28T09:41:00Z',
      'receipt_url': receiptUrl,
    };

/// Their screen's answer.  With no [page] they are the walk-in customer, or
/// whoever looks may not see credit.
Map<String, Object?> history({
  Map<String, Object?>? of,
  String owes = '1200.00',
  List<Map<String, Object?>>? debts,
  Map<String, Object?>? page = const {},
}) =>
    {
      'customer': of ?? customer(),
      'outstanding_balance': owes,
      'credit_transactions': debts ??
          [debt('1', isOverdue: true), debt('2', balance: '400.00', whatFor: 'Sugar and oil')],
      'sales': <Object>[],
      'debt_page': page == null
          ? null
          : {
              'link': null,
              'has_accounts': false,
              'last_message_at': null,
              'opened_at': null,
              'claims': <Object>[],
              ...page,
            },
    };

/// A message ready to send.
Map<String, Object?> message({
  String language = 'am',
  bool mayKeepWords = true,
  bool hasAccounts = true,
  bool canChange = true,
  String? phone = '+251911234567',
  String? telegram,
  String? lastMessageAt,
  String? openedAt,
}) =>
    {
      'kind': 'reminder',
      'language': language,
      'link': customerLink,
      'texts': {
        'am': {
          'opening': 'ሰላም አበበ፣ በአልማዝ ሱቅ 1,200.00 ብር ዕዳ አለብዎት።',
          'words': canChange ? 'ሲመችዎ ይክፈሉ። እናመሰግናለን!' : null,
          'our_words': canChange ? 'ሲመችዎ ይክፈሉ። እናመሰግናለን!' : null,
        },
        'en': {
          'opening': 'Hello Abebe, you owe Almaz Suq 1,200.00 birr.',
          'words': canChange ? 'Please pay when you can. Thank you!' : null,
          'our_words': canChange ? 'Please pay when you can. Thank you!' : null,
        },
      },
      'may_keep_words': mayKeepWords,
      'phone': phone,
      'telegram_username': telegram,
      'has_accounts': hasAccounts,
      'last_message_at': lastMessageAt,
      'opened_at': openedAt,
    };

Map<String, Object?> payTo({
  bool mayChange = true,
  List<Map<String, Object?>> accounts = const [],
}) =>
    {
      'accounts': accounts,
      'banks': [
        {'key': 'telebirr', 'name': 'telebirr'},
        {'key': 'cbe', 'name': 'Commercial Bank of Ethiopia'},
        {'key': 'cbe_birr', 'name': 'CBE Birr'},
        {'key': 'abyssinia', 'name': 'Bank of Abyssinia'},
      ],
      'may_change': mayChange,
    };

Map<String, Object?> account(String bank, String bankName, String number, {String? name}) => {
      'bank': bank,
      'bank_name': bankName,
      'account_name': name,
      'account_number': number,
    };

/// Every message this phone was asked to write, in place of the phone itself.
List<Map<String, String>> writtenMessages(WidgetTester tester, {bool canWrite = true}) {
  final written = <Map<String, String>>[];
  const channel = MethodChannel('suqe/text_message');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (canWrite) written.add(Map<String, String>.from(call.arguments as Map));
    return canWrite;
  });
  addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return written;
}

/// An iPhone, which has no such part of ours in it.
void onAnIPhone(WidgetTester tester) {
  const channel = 'suqe/text_message';
  tester.binding.defaultBinaryMessenger.setMockMessageHandler(channel, (_) async => null);
  addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMessageHandler(channel, null));
}

/// Every address the app hands to the phone to open, from now on.
List<String> openedLinks(WidgetTester tester) {
  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
    return true;
  });
  addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return opened;
}

/// Everything the app puts on the clipboard, from now on.
List<String> copiedTexts(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
      (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}
