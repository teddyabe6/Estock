import '../core/money.dart';
import '../core/phone.dart';
import '../l10n/strings.dart';

/// What the shop does about what a customer owes, as the server tells it
/// (docs/debt-page.md): their own page, the message that sends it, what they
/// say they paid, and where they pay.

/// A customer said on their page that they paid, and nobody has looked for
/// the money yet.
class PaymentClaim {
  const PaymentClaim({
    required this.id,
    required this.customerId,
    this.customerName,
    required this.amount,
    this.method,
    required this.number,
    this.at,
    this.receiptUrl,
  });

  factory PaymentClaim.fromJson(Map<String, dynamic> json) => PaymentClaim(
        id: json['id'] as String,
        customerId: json['customer_id'] as String,
        customerName: json['customer_name'] as String?,
        amount: Money.parse(json['amount']) ?? 0,
        method: json['method'] as String?,
        number: json['number'] as String? ?? '',
        at: json['at'] as String?,
        receiptUrl: json['receipt_url'] as String?,
      );

  static List<PaymentClaim> listOf(Object? json) => [
        for (final row in (json as List<dynamic>?) ?? const [])
          PaymentClaim.fromJson(Map<String, dynamic>.from(row as Map)),
      ];

  final String id;
  final String customerId;

  /// Only in the list of everybody's.
  final String? customerName;
  final double amount;
  final String? method;

  /// The number of the payment, as they gave it.
  final String number;
  final String? at;

  /// The bank's own page about this payment.
  final String? receiptUrl;
}

/// When a customer was last written to, and when they last looked.
class SeenByCustomer {
  const SeenByCustomer({this.lastMessageAt, this.openedAt});

  factory SeenByCustomer.fromJson(Map<String, dynamic> json) => SeenByCustomer(
        lastMessageAt: json['last_message_at'] as String?,
        openedAt: json['opened_at'] as String?,
      );

  final String? lastMessageAt;
  final String? openedAt;

  /// A fact each, for a line of them.
  List<String> get facts => [
        if (lastMessageAt != null)
          tr('Last message: {when}', {'when': Money.dayMonth(lastMessageAt)}),
        if (openedAt != null)
          tr('They opened their page: {when}', {'when': Money.dateTime(openedAt)}),
      ];
}

/// A customer's own page, as the shop sees to it.
class CustomerPage {
  const CustomerPage({this.link, this.seen = const SeenByCustomer(), this.claims = const []});

  /// Null for the walk-in customer, who has none, and for somebody who may
  /// not see credit.
  static CustomerPage? of(Object? json) {
    if (json == null) return null;
    final map = Map<String, dynamic>.from(json as Map);
    return CustomerPage(
      link: map['link'] as String?,
      seen: SeenByCustomer.fromJson(map),
      claims: PaymentClaim.listOf(map['claims']),
    );
  }

  /// Null until the first message, and once it is closed.
  final String? link;
  final SeenByCustomer seen;
  final List<PaymentClaim> claims;
}

/// What a message to a customer is about.
enum MessageKind {
  /// What they owe.
  reminder,

  /// What they took just now.
  taken,

  /// What they paid just now.
  thanks,
}

/// What to send a customer, in both languages.
class DebtMessage {
  const DebtMessage({
    required this.language,
    required this.link,
    required this.texts,
    required this.mayKeepWords,
    required this.hasAccounts,
    this.phone,
    this.telegram,
    this.seen = const SeenByCustomer(),
  });

  factory DebtMessage.fromJson(Map<String, dynamic> json) => DebtMessage(
        language: AppLanguage.fromCode(json['language'] as String?),
        link: json['link'] as String,
        texts: {
          for (final language in AppLanguage.values)
            language: _text((json['texts'] as Map)[language.locale.languageCode] as Map),
        },
        mayKeepWords: json['may_keep_words'] as bool? ?? false,
        hasAccounts: json['has_accounts'] as bool? ?? false,
        phone: json['phone'] as String?,
        telegram: json['telegram_username'] as String?,
        seen: SeenByCustomer.fromJson(json),
      );

  static ({String opening, String? words}) _text(Map<dynamic, dynamic> json) => (
        opening: json['opening'] as String,
        words: json['words'] as String?,
      );

  /// The one they were last written to in.
  final AppLanguage language;
  final String link;

  /// The [words] at the end of a reminder are the shop's own to change.
  final Map<AppLanguage, ({String opening, String? words})> texts;

  /// The owner: may keep their words for every reminder.
  final bool mayKeepWords;

  /// Whether their page says where to pay.
  final bool hasAccounts;
  final String? phone;
  final String? telegram;
  final SeenByCustomer seen;
}

/// An account that customers pay into.
class PayAccount {
  const PayAccount({required this.bank, required this.bankName, this.name, required this.number});

  factory PayAccount.fromJson(Map<String, dynamic> json) => PayAccount(
        bank: json['bank'] as String,
        bankName: json['bank_name'] as String? ?? json['bank'] as String,
        name: json['account_name'] as String?,
        number: json['account_number'] as String,
      );

  /// A bank's key, or the name the owner typed for one we do not know.
  final String bank;
  final String bankName;
  final String? name;

  /// As the owner typed it.
  final String number;

  /// The ways to pay whose account is somebody's phone number.
  static const paidByPhone = {'telebirr', 'cbe_birr'};

  /// As it is read out.  A bank's stays as it was typed: nine digits of one
  /// can look like a phone number without its zero.
  String get spoken => paidByPhone.contains(bank) ? localPhone(number) : number;

  /// As a bank's app takes it.
  String get bare => number.replaceAll(RegExp(r'\s+'), '');

  Map<String, String> toJson() => {
        'bank': bank,
        'account_name': name ?? '',
        'account_number': number,
      };
}

/// Where the customers of this shop pay.
class PayTo {
  const PayTo({this.accounts = const [], this.banks = const [], this.mayChange = false});

  factory PayTo.fromJson(Map<String, dynamic> json) => PayTo(
        accounts: [
          for (final row in (json['accounts'] as List<dynamic>?) ?? const [])
            PayAccount.fromJson(Map<String, dynamic>.from(row as Map)),
        ],
        banks: [
          for (final row in (json['banks'] as List<dynamic>?) ?? const [])
            (key: (row as Map)['key'] as String, name: row['name'] as String),
        ],
        mayChange: json['may_change'] as bool? ?? false,
      );

  /// The most a shop lists.  The server's MOST_ACCOUNTS.
  static const most = 6;

  final List<PayAccount> accounts;

  /// The banks to choose from, in the reader's language.
  final List<({String key, String name})> banks;
  final bool mayChange;
}

/// Somebody who owes, and why some money may be from them.
class LikelyPayer {
  const LikelyPayer({required this.customerId, required this.name, required this.owes, this.why = const []});

  factory LikelyPayer.fromJson(Map<String, dynamic> json) => LikelyPayer(
        customerId: json['customer_id'] as String,
        name: json['name'] as String,
        owes: Money.parse(json['owed']) ?? 0,
        why: [
          for (final why in (json['why'] as List<dynamic>?) ?? const [])
            if (_reasons['$why'] case final say?) say(),
        ],
      );

  static final _reasons = <String, String Function()>{
    'paid_before': () => tr('paid like this before'),
    'phone': () => tr('the same phone'),
    'name': () => tr('the same name'),
    'amount': () => tr('owes just this'),
  };

  final String customerId;
  final String name;
  final double owes;
  final List<String> why;
}
