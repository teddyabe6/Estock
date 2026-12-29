import '../core/money.dart';
import '../l10n/strings.dart';

DateTime? _moment(Object? value) =>
    value == null ? null : DateTime.tryParse('$value')?.toLocal();

List<Map<String, dynamic>> _rows(Object? list) => [
      for (final row in (list as List?) ?? const []) Map<String, dynamic>.from(row as Map),
    ];

/// The ways that end in a message from the bank.
const transfers = {'telebirr', 'cbe_birr', 'bank_transfer'};

/// The ways of paying, in a shopkeeper's words.
String wayOfPaying(String? method) => switch (method) {
      'telebirr' => tr('Telebirr'),
      'cbe_birr' => tr('CBE Birr'),
      'bank_transfer' => tr('Bank transfer'),
      'mobile_money' => tr('Mobile money'),
      _ => tr('Other'),
    };

/// Money that came into the owner's account, as the bank's message told it.
class MoneyArrival {
  const MoneyArrival({
    required this.id,
    required this.amount,
    this.bankName,
    this.method,
    this.payerName,
    this.payerNumber,
    this.reference,
    this.arrivedAt,
    this.minutesAgo = 0,
    this.isOtherWay = false,
  });

  factory MoneyArrival.fromJson(Map<String, dynamic> json) => MoneyArrival(
        id: json['id'] as String,
        amount: Money.parse(json['amount']) ?? 0,
        bankName: json['bank_name'] as String?,
        method: json['method'] as String?,
        payerName: json['payer_name'] as String?,
        payerNumber: json['payer_number'] as String?,
        reference: json['reference'] as String?,
        arrivedAt: _moment(json['arrived_at']),
        minutesAgo: (json['minutes_ago'] as num?)?.toInt() ?? 0,
        isOtherWay: json['is_other_way'] as bool? ?? false,
      );

  final String id;
  final double amount;
  final String? bankName;
  final String? method;
  final String? payerName;

  /// The last four digits of the payer's phone.
  final String? payerNumber;

  /// The number the bank gave the payment.
  final String? reference;
  final DateTime? arrivedAt;
  final int minutesAgo;

  /// By another way than the till asked for.
  final bool isOtherWay;

  /// Who paid, as well as the bank said it.
  String get payer {
    final number = payerNumber == null ? null : '…$payerNumber';
    return [payerName, number].nonNulls.join(' · ').ifEmptyText(tr('No name'));
  }

  String get bank => bankName ?? wayOfPaying(method);
}

/// What the server says of an amount the till is waiting for.
class MoneyLook {
  const MoneyLook({
    this.isWatched = true,
    this.isQuiet = false,
    this.lastSeenAt,
    this.taken,
    this.arrivals = const [],
  });

  factory MoneyLook.fromJson(Map<String, dynamic> json) => MoneyLook(
        isWatched: json['is_watched'] as bool? ?? false,
        isQuiet: json['is_quiet'] as bool? ?? false,
        lastSeenAt: _moment(json['last_seen_at']),
        taken: json['taken'] as String?,
        arrivals: _rows(json['arrivals']).map(MoneyArrival.fromJson).toList(),
      );

  /// Whether any phone reads that bank's messages at all.
  final bool isWatched;

  /// The phones that do have not been heard from for hours.
  final bool isQuiet;
  final DateTime? lastSeenAt;

  /// The one of [arrivals] that is this customer's beyond asking.
  final String? taken;
  final List<MoneyArrival> arrivals;
}

/// A message that has money in it and could not be read, with every name and
/// number in it already hidden.
class UnreadMessage {
  const UnreadMessage({required this.bank, required this.text, this.at});

  factory UnreadMessage.fromJson(Map<String, dynamic> json) => UnreadMessage(
        bank: json['bank'] as String? ?? '',
        text: json['text'] as String? ?? '',
        at: json['at'] is num
            ? DateTime.fromMillisecondsSinceEpoch((json['at'] as num).toInt())
            : null,
      );

  final String bank;
  final String text;
  final DateTime? at;
}

/// What this phone, the owner's, does with the bank's messages.
class Reading {
  const Reading({
    this.isOn = false,
    this.hasPermission = false,
    this.phone,
    this.shop,
    this.name = '',
    this.banks = const [],
    this.toldAt,
    this.trouble,
    this.waiting = 0,
    this.read = 0,
    this.unread = const [],
    this.worksAsleep = true,
    this.mayBeRestricted = false,
  });

  factory Reading.fromJson(Map<String, dynamic> json) => Reading(
        isOn: json['is_on'] as bool? ?? false,
        hasPermission: json['has_permission'] as bool? ?? false,
        phone: json['phone'] as String?,
        shop: json['shop'] as String?,
        name: json['name'] as String? ?? '',
        banks: ((json['banks'] as List?) ?? const []).cast<String>(),
        toldAt: json['told_at'] is num
            ? DateTime.fromMillisecondsSinceEpoch((json['told_at'] as num).toInt())
            : null,
        trouble: json['trouble'] as String?,
        waiting: (json['waiting'] as num?)?.toInt() ?? 0,
        read: (json['read'] as num?)?.toInt() ?? 0,
        unread: _rows(json['unread']).map(UnreadMessage.fromJson).toList(),
        worksAsleep: json['works_asleep'] as bool? ?? true,
        mayBeRestricted: json['may_be_restricted'] as bool? ?? false,
      );

  final bool isOn;
  final bool hasPermission;

  /// Which of the shop's phones this is, and which shop it reads for.
  final String? phone;
  final String? shop;

  /// What this phone calls itself: "Tecno Spark 10".
  final String name;

  /// The banks its owner chose, by their keys.
  final List<String> banks;

  /// When the server was last told anything.
  final DateTime? toldAt;

  /// Why the server could not be told, or why it stopped.
  final String? trouble;

  /// Money the server has not been told of yet.
  final int waiting;
  final int read;
  final List<UnreadMessage> unread;
  final bool worksAsleep;

  /// Android may have greyed the permission out, as it does for an app that
  /// did not come from its store.
  final bool mayBeRestricted;
}

/// How well the last month's messages on this phone are read.
class LookBack {
  const LookBack({this.read = 0, this.last = const [], this.unread = const []});

  factory LookBack.fromJson(Map<String, dynamic> json) => LookBack(
        read: (json['read'] as num?)?.toInt() ?? 0,
        last: [
          for (final row in _rows(json['last']))
            (
              amount: Money.parse(row['amount']) ?? 0,
              payer: row['payer_name'] as String?,
              at: DateTime.fromMillisecondsSinceEpoch((row['at'] as num).toInt()),
            ),
        ],
        unread: _rows(json['unread']).map(UnreadMessage.fromJson).toList(),
      );

  final int read;

  /// The last few, for their owner to know them again.
  final List<({double amount, String? payer, DateTime at})> last;
  final List<UnreadMessage> unread;
}

/// A phone that passes on what the bank says, as the shop's owner sees it.
class PaymentPhone {
  const PaymentPhone({
    required this.id,
    required this.name,
    this.ownerName,
    this.isMine = false,
    this.banks = const [],
    this.lastSeenAt,
    this.isQuiet = false,
  });

  factory PaymentPhone.fromJson(Map<String, dynamic> json) => PaymentPhone(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        ownerName: json['owner_name'] as String?,
        isMine: json['is_mine'] as bool? ?? false,
        banks: [for (final bank in _rows(json['banks'])) bank['name'] as String],
        lastSeenAt: _moment(json['last_seen_at']),
        isQuiet: json['is_quiet'] as bool? ?? false,
      );

  final String id;
  final String name;
  final String? ownerName;
  final bool isMine;

  /// By their names.
  final List<String> banks;
  final DateTime? lastSeenAt;
  final bool isQuiet;
}

/// A bank whose messages can be read.
class BankChoice {
  const BankChoice({required this.key, required this.name, this.isKnown = true});

  factory BankChoice.fromJson(Map<String, dynamic> json) => BankChoice(
        key: json['key'] as String,
        name: json['name'] as String,
        isKnown: json['is_known'] as bool? ?? true,
      );

  final String key;
  final String name;

  /// Its wording has been seen; for the others it is a good guess.
  final bool isKnown;
}

/// The shop's payment check: the switch, the phones and the banks.
class PaymentCheck {
  const PaymentCheck({
    this.atTill = false,
    this.phones = const [],
    this.banks = const [],
    this.ownerAppUrl,
  });

  factory PaymentCheck.fromJson(Map<String, dynamic> json) => PaymentCheck(
        atTill: json['at_till'] as bool? ?? false,
        phones: _rows(json['phones']).map(PaymentPhone.fromJson).toList(),
        banks: _rows(json['banks']).map(BankChoice.fromJson).toList(),
        ownerAppUrl: json['owner_app_url'] as String?,
      );

  final bool atTill;
  final List<PaymentPhone> phones;
  final List<BankChoice> banks;
  final String? ownerAppUrl;
}

/// So many, and what they come to.
class CountAndTotal {
  const CountAndTotal([this.count = 0, this.total = 0]);

  factory CountAndTotal.fromJson(Object? json) {
    final map = (json as Map?) ?? const {};
    return CountAndTotal(
      (map['count'] as num?)?.toInt() ?? 0,
      Money.parse(map['total']) ?? 0,
    );
  }

  final int count;
  final double total;
}

/// A payment written in the books, on a sale or on a debt.
class BookedPayment {
  const BookedPayment({
    required this.id,
    required this.amount,
    this.saleId,
    this.saleNumber,
    this.isDebt = false,
    this.debtReference,
    this.customerId,
    this.customerName,
    this.fromMoney = false,
    this.takenBy,
    this.branchName,
    this.method,
    this.at,
    this.reference,
    this.isNew = false,
    this.cameIn,
  });

  factory BookedPayment.fromJson(Map<String, dynamic> json) => BookedPayment(
        id: json['payment_id'] as String,
        amount: Money.parse(json['amount']) ?? 0,
        saleId: json['sale_id'] as String?,
        saleNumber: json['sale_number'] as String?,
        isDebt: json['is_debt'] as bool? ?? false,
        debtReference: json['debt_reference'] as String?,
        customerId: json['customer_id'] as String?,
        customerName: json['customer_name'] as String?,
        fromMoney: json['from_money'] as bool? ?? false,
        takenBy: json['taken_by'] as String?,
        branchName: json['branch_name'] as String?,
        method: json['method'] as String?,
        at: _moment(json['at']),
        reference: json['reference'] as String?,
        isNew: json['is_new'] as bool? ?? false,
        cameIn: Money.parse(json['came_in']),
      );

  final String id;
  final double amount;
  final String? saleId;
  final String? saleNumber;
  final bool isDebt;

  /// Null when it went to several debts at once.
  final String? debtReference;
  final String? customerId;
  final String? customerName;

  /// Written out of the money that came in, not taken at the counter: taken
  /// apart from it, the payment is gone.
  final bool fromMoney;

  /// Null when it wrote itself down.
  final String? takenBy;
  final String? branchName;
  final String? method;
  final DateTime? at;

  /// The bank's number, when the till was given one.
  final String? reference;

  /// Its money may still be on the way.
  final bool isNew;

  /// Part of it, when only that much came in.
  final double? cameIn;

  /// What it was for: the sale's number, or whose debt.
  String get what => isDebt
      ? tr('Debt paid · {number}', {'number': customerName ?? debtReference ?? saleNumber ?? ''})
          .trim()
      : saleNumber ?? tr('Sale');
}

/// Money that came in on a day, and what became of it.
class DayArrival {
  const DayArrival({required this.money, required this.state, this.how, this.payment, this.over});

  factory DayArrival.fromJson(Map<String, dynamic> json) => DayArrival(
        money: MoneyArrival.fromJson(json),
        state: json['state'] as String? ?? 'alone',
        how: json['how'] as String?,
        payment: json['payment'] == null
            ? null
            : BookedPayment.fromJson(Map<String, dynamic>.from(json['payment'] as Map)),
        over: Money.parse(json['over']),
      );

  final MoneyArrival money;

  /// "tied" to a sale, "new" and looked for still, "alone" with no sale, or
  /// put "aside" as not the shop's.
  final String state;
  final String? how;
  final BookedPayment? payment;

  /// More came in than the sale was for.
  final double? over;
}

/// One day's money that came in, against that day's sales.
class MoneyDay {
  const MoneyDay({
    this.isOn = false,
    this.currency = 'ETB',
    this.phones = const [],
    this.cameIn = const CountAndTotal(),
    this.withSale = const CountAndTotal(),
    this.noSale = const CountAndTotal(),
    this.noMoney = const CountAndTotal(),
    this.waiting = const CountAndTotal(),
    this.seenByHand = const CountAndTotal(),
    this.mayDecide = false,
    this.arrivals = const [],
    this.payments = const [],
  });

  factory MoneyDay.fromJson(Map<String, dynamic> json) => MoneyDay(
        isOn: json['is_on'] as bool? ?? false,
        currency: json['currency'] as String? ?? 'ETB',
        phones: [
          for (final phone in _rows(json['phones']))
            (
              name: phone['name'] as String? ?? '',
              lastSeenAt: _moment(phone['last_seen_at']),
              isQuiet: phone['is_quiet'] as bool? ?? false,
            ),
        ],
        cameIn: CountAndTotal.fromJson(json['came_in']),
        withSale: CountAndTotal.fromJson(json['with_sale']),
        noSale: CountAndTotal.fromJson(json['no_sale']),
        noMoney: CountAndTotal.fromJson(json['no_money']),
        waiting: CountAndTotal.fromJson(json['waiting']),
        seenByHand: CountAndTotal.fromJson(json['seen_by_hand']),
        mayDecide: json['may_decide'] as bool? ?? false,
        arrivals: _rows(json['arrivals']).map(DayArrival.fromJson).toList(),
        payments: _rows(json['payments']).map(BookedPayment.fromJson).toList(),
      );

  /// Whether any phone was reading the bank's messages, ever.
  final bool isOn;
  final String currency;
  final List<({String name, DateTime? lastSeenAt, bool isQuiet})> phones;
  final CountAndTotal cameIn;
  final CountAndTotal withSale;
  final CountAndTotal noSale;
  final CountAndTotal noMoney;
  final CountAndTotal waiting;
  final CountAndTotal seenByHand;

  /// The owner: may say that money is not the shop's, or that they saw it.
  final bool mayDecide;
  final List<DayArrival> arrivals;

  /// Payments whose money was not seen.
  final List<BookedPayment> payments;

  /// Nothing came in for the shop, and nothing was waited for.
  bool get isEmpty =>
      payments.isEmpty &&
      seenByHand.count == 0 &&
      arrivals.every((one) => one.state == 'aside');

  /// Every payment has its money and all money its sale, with nothing still
  /// being looked for.
  bool get isAllMatched =>
      withSale.count + seenByHand.count > 0 &&
      payments.isEmpty &&
      arrivals.every((one) => one.state == 'tied' || one.state == 'aside');
}

extension on String {
  String ifEmptyText(String other) => isEmpty ? other : this;
}
