import '../core/money.dart';
import '../core/units.dart';
import '../l10n/strings.dart';
// What was sold, what came back, and the receipt to hand over.
//
// A sale is the one thing this app records that a customer also holds a copy
// of, so the phone has to be able to show it again, give it back, and take
// the goods back (PRD 10).

/// One line of a sale, as the receipt prints it.
class SaleLine {
  const SaleLine({
    required this.description,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.id,
    this.discount = 0,
    this.packName,
    this.unitsPerPack = 1,
    this.unit,
  });

  /// Null on a receipt line: the receipt is for reading, not for acting on.
  final String? id;
  final String description;

  /// In what it was sold in: cartons when [packName] says so, else the
  /// product's own unit.  [unitPrice] is per the same.
  final double quantity;
  final double unitPrice;
  final double lineTotal;
  final double discount;

  /// The pack it was sold in — "Carton" — or null for the product's own unit.
  final String? packName;

  /// How many of the product's own unit one of [quantity] is.
  final double unitsPerPack;

  /// The product's own unit — pcs, kg — where the server said.
  final String? unit;

  /// "2 Carton (24)", "1.5 kg", or just "3": the quantity with what it
  /// counts, where that is not plain pieces.
  String get howMuch {
    final count = Money.quantity(quantity);
    final own = unit == null ? '' : unitLabel(unit!);
    if (packName != null) {
      return '$count $packName (${Money.quantity(unitsPerPack)}${own.isEmpty ? '' : ' $own'})';
    }
    if (unit != null && isMeasured(unit!)) return '$count $own';
    return count;
  }

  factory SaleLine.fromJson(Map<String, dynamic> json) => SaleLine(
        id: json['id'] as String?,
        description: json['description'] as String? ?? '',
        quantity: double.tryParse('${json['quantity']}') ?? 0,
        unitPrice: double.tryParse('${json['unit_price']}') ?? 0,
        lineTotal: double.tryParse('${json['line_total']}') ?? 0,
        discount: double.tryParse('${json['discount_amount']}') ?? 0,
        packName: json['pack_name'] as String?,
        unitsPerPack: double.tryParse('${json['units_per_pack']}') ?? 1,
        unit: json['unit'] as String?,
      );
}

class SalePayment {
  const SalePayment({
    required this.method,
    required this.amount,
    this.isRefund = false,
    this.moneySeenAt,
  });

  final String method;
  final double amount;

  /// Money going the other way. A refund is a payment on the sale too, and a
  /// receipt that lists it as money taken reads as if the customer paid twice.
  final bool isRefund;

  /// When the money itself was seen to come in, in the bank's message or by
  /// the owner's own eyes; null for cash, and for money nobody saw.
  final DateTime? moneySeenAt;

  String get label => tr(method.replaceAll('_', ' '));

  factory SalePayment.fromJson(Map<String, dynamic> json) => SalePayment(
        method: json['method'] as String? ?? '',
        amount: double.tryParse('${json['amount']}') ?? 0,
        isRefund: json['direction'] == 'out',
        moneySeenAt: DateTime.tryParse('${json['money_seen_at'] ?? ''}'),
      );
}

/// Goods that came back off a sale.
class SaleReturn {
  const SaleReturn({
    required this.id,
    required this.number,
    required this.returnedAt,
    required this.reason,
    required this.total,
    required this.refunded,
    required this.credited,
  });

  final String id;
  final String number;
  final DateTime? returnedAt;
  final String reason;
  final double total;

  /// Money handed back, against value taken off what was still owed.
  final double refunded;
  final double credited;

  factory SaleReturn.fromJson(Map<String, dynamic> json) => SaleReturn(
        id: json['id'] as String,
        number: json['number'] as String? ?? '',
        returnedAt: DateTime.tryParse('${json['returned_at']}'),
        reason: json['reason'] as String? ?? '',
        total: double.tryParse('${json['total_amount']}') ?? 0,
        refunded: double.tryParse('${json['refunded_amount']}') ?? 0,
        credited: double.tryParse('${json['credited_amount']}') ?? 0,
      );
}

/// A sale, as the list shows it and as one screen opens it.
class Sale {
  const Sale({
    required this.id,
    required this.number,
    required this.status,
    required this.total,
    required this.amountPaid,
    required this.balanceDue,
    required this.currency,
    this.branchId,
    this.customerId,
    this.customerName,
    this.salespersonId,
    this.salespersonName,
    this.soldAt,
    this.subtotal = 0,
    this.discountTotal = 0,
    this.taxTotal = 0,
    this.returnedTotal = 0,
    this.effectiveTotal,
    this.costTotal,
    this.grossProfit,
    this.lines = const [],
    this.payments = const [],
    this.returns = const [],
    this.cancelledAt,
    this.cancelledBy,
    this.cancelledWhy,
  });

  final String id;
  final String number;
  final String status;
  final double total;
  final double amountPaid;
  final double balanceDue;
  final String currency;
  final String? branchId;
  final String? customerId;

  /// Whose sale it was.  A list of numbers and times is not something
  /// anybody can read their own day out of.
  final String? customerName;

  /// Who made it: the person signed in at the till.
  final String? salespersonId;
  final String? salespersonName;

  final DateTime? soldAt;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;

  /// Value taken back, and what the sale is worth once it has been.
  final double returnedTotal;
  final double? effectiveTotal;

  /// Only present for somebody allowed to see cost (PRD 5.1).
  final double? costTotal;
  final double? grossProfit;

  final List<SaleLine> lines;
  final List<SalePayment> payments;
  final List<SaleReturn> returns;

  /// Of a sale that was cancelled: when, by whom, and what they gave as why.
  final DateTime? cancelledAt;
  final String? cancelledBy;
  final String? cancelledWhy;

  bool get isVoided => status == 'voided';
  bool get hasReturns => returns.isNotEmpty;

  factory Sale.fromJson(Map<String, dynamic> json) => Sale(
        id: json['id'] as String,
        number: json['number'] as String? ?? '',
        status: json['status'] as String? ?? 'completed',
        total: double.tryParse('${json['total_amount']}') ?? 0,
        amountPaid: double.tryParse('${json['amount_paid']}') ?? 0,
        balanceDue: double.tryParse('${json['balance_due']}') ?? 0,
        currency: json['currency'] as String? ?? 'ETB',
        branchId: json['branch_id'] as String?,
        customerId: json['customer_id'] as String?,
        customerName: json['customer_name'] as String?,
        salespersonId: json['salesperson_id'] as String?,
        salespersonName: json['salesperson_name'] as String?,
        soldAt: DateTime.tryParse('${json['sold_at']}'),
        subtotal: double.tryParse('${json['subtotal']}') ?? 0,
        discountTotal: double.tryParse('${json['discount_total']}') ?? 0,
        taxTotal: double.tryParse('${json['tax_total']}') ?? 0,
        returnedTotal: double.tryParse('${json['returned_total']}') ?? 0,
        effectiveTotal: double.tryParse('${json['effective_total']}'),
        costTotal: double.tryParse('${json['cost_total']}'),
        grossProfit: double.tryParse('${json['gross_profit']}'),
        lines: ((json['lines'] as List<dynamic>?) ?? const [])
            .map((item) => SaleLine.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
        payments: ((json['payments'] as List<dynamic>?) ?? const [])
            .map((item) => SalePayment.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
        returns: ((json['returns'] as List<dynamic>?) ?? const [])
            .map((item) => SaleReturn.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
        cancelledAt: DateTime.tryParse('${json['voided_at']}'),
        cancelledBy: json['voided_by_name'] as String?,
        cancelledWhy: json['void_reason'] as String?,
      );

  /// "Cancelled by Hana, 29 Dec, 14:10": a fact each, for a line of them.
  List<String> get cancelling => [
        if (cancelledAt != null)
          cancelledBy == null
              ? tr('Cancelled: {when}', {'when': Money.dateTime(cancelledAt)})
              : tr('Cancelled by {name}, {when}', {
                  'name': cancelledBy,
                  'when': Money.dateTime(cancelledAt),
                }),
        if (cancelledWhy?.isNotEmpty ?? false) '“$cancelledWhy”',
      ];
}

/// The receipt: the sale plus who sold it, for the copy the customer keeps.
class Receipt {
  const Receipt({
    required this.businessName,
    required this.lines,
    required this.payments,
    required this.number,
    required this.currency,
    required this.total,
    this.branchName,
    this.address,
    this.phone,
    this.tin,
    this.logoUrl,
    this.customerName,
    this.customerPhone,
    this.salespersonName,
    this.soldAt,
    this.subtotal = 0,
    this.discountTotal = 0,
    this.taxTotal = 0,
    this.balanceDue = 0,
    this.taxNotice = true,
  });

  final String businessName;
  final String? branchName;
  final String? address;
  final String? phone;
  final String? tin;
  /// The shop's own logo, at the top of the receipt when it has one.
  final String? logoUrl;
  final String? customerName;
  final String? customerPhone;

  /// Who made the sale.
  final String? salespersonName;
  final String number;
  final DateTime? soldAt;
  final String currency;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final double total;
  final double balanceDue;
  final List<SaleLine> lines;
  final List<SalePayment> payments;

  /// Say "This is not a tax receipt." on it: on unless the platform turned
  /// it off, with an accountant's word that Suqe's receipts may stand alone.
  final bool taxNotice;

  factory Receipt.fromJson(Map<String, dynamic> json) {
    final business = Map<String, dynamic>.from((json['business'] as Map?) ?? const {});
    final branch = Map<String, dynamic>.from((json['branch'] as Map?) ?? const {});
    final sale = Map<String, dynamic>.from((json['sale'] as Map?) ?? const {});
    final customer = json['customer'] == null
        ? null
        : Map<String, dynamic>.from(json['customer'] as Map);
    return Receipt(
      businessName: business['name'] as String? ?? '',
      branchName: branch['name'] as String?,
      address: business['address'] as String?,
      phone: business['phone'] as String?,
      tin: business['tin'] as String?,
      logoUrl: business['logo_url'] as String?,
      customerName: customer?['name'] as String?,
      customerPhone: customer?['phone'] as String?,
      salespersonName: sale['salesperson_name'] as String?,
      number: sale['number'] as String? ?? '',
      soldAt: DateTime.tryParse('${sale['sold_at']}'),
      currency: sale['currency'] as String? ?? 'ETB',
      subtotal: double.tryParse('${sale['subtotal']}') ?? 0,
      discountTotal: double.tryParse('${sale['discount_total']}') ?? 0,
      taxTotal: double.tryParse('${sale['tax_total']}') ?? 0,
      total: double.tryParse('${sale['total_amount']}') ?? 0,
      balanceDue: double.tryParse('${sale['balance_due']}') ?? 0,
      lines: ((json['lines'] as List<dynamic>?) ?? const [])
          .map((item) => SaleLine.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      payments: ((json['payments'] as List<dynamic>?) ?? const [])
          .map((item) => SalePayment.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      taxNotice: json['tax_notice'] as bool? ?? true,
    );
  }
}

/// One line of a sale with how much of it can still come back.
class ReturnableLine {
  const ReturnableLine({
    required this.saleLineId,
    required this.description,
    required this.sold,
    required this.returned,
    required this.returnable,
    required this.unitPrice,
    this.packName,
    this.unitsPerPack = 1,
    this.unit,
    double? piecesReturnable,
  }) : _piecesReturnable = piecesReturnable;

  final String saleLineId;
  final String description;

  /// In what the line was sold in: cartons, for a line sold by the carton.
  final double sold;
  final double returned;
  final double returnable;

  /// The price of one of what the line counts.
  final double unitPrice;

  /// The pack it was sold in, or null for the product's own unit.
  final String? packName;
  final double unitsPerPack;

  /// The product's own unit — pcs, kg — where the server said.
  final String? unit;
  final double? _piecesReturnable;

  /// What can still come back in the product's own unit: 18 bars of a carton.
  double get piecesReturnable =>
      _piecesReturnable ?? returnable * unitsPerPack;

  /// Sold by the pack, so part of one can come back as single pieces.
  bool get inPacks => packName != null && unitsPerPack != 1;

  /// The price of one piece of it: a 24th of the carton's.
  double get piecePrice => unitPrice / unitsPerPack;

  factory ReturnableLine.fromJson(Map<String, dynamic> json) => ReturnableLine(
        saleLineId: json['sale_line_id'] as String,
        description: json['description'] as String? ?? '',
        sold: double.tryParse('${json['quantity_sold']}') ?? 0,
        returned: double.tryParse('${json['quantity_returned']}') ?? 0,
        returnable: double.tryParse('${json['quantity_returnable']}') ?? 0,
        unitPrice: double.tryParse('${json['unit_price']}') ?? 0,
        packName: json['pack_name'] as String?,
        unitsPerPack: double.tryParse('${json['units_per_pack']}') ?? 1,
        unit: json['unit'] as String?,
        piecesReturnable:
            double.tryParse('${json['base_quantity_returnable']}'),
      );
}
