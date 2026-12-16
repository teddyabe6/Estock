import '../core/money.dart';
import '../l10n/strings.dart';

/// What money that bought no stock went on: a short fixed list, the same as
/// the server's and the web's, so every shop's totals read the same way.
const expenseCategories = <String>[
  'rent',
  'salaries',
  'utilities',
  'phone_internet',
  'transport',
  'tea_food',
  'taxes_fees',
  'repairs',
  'supplies',
  'other',
];

/// What an expense went on, in the reader's language.
String expenseCategoryLabel(String category) {
  switch (category) {
    case 'rent':
      return tr('Rent');
    case 'salaries':
      return tr('Salaries and wages');
    case 'utilities':
      return tr('Electricity and water');
    case 'phone_internet':
      return tr('Phone and internet');
    case 'transport':
      return tr('Transport and loading');
    case 'tea_food':
      return tr('Tea and food');
    case 'taxes_fees':
      return tr('Taxes and fees');
    case 'repairs':
      return tr('Repairs');
    case 'supplies':
      return tr('Shop supplies (bags, cleaning)');
    case 'other':
      return tr('Other|expense');
    default:
      return category.replaceAll('_', ' ');
  }
}

/// Money spent that bought no stock: rent, wages, transport, tea.
class Expense {
  const Expense({
    required this.id,
    required this.number,
    required this.category,
    required this.amount,
    required this.currency,
    required this.spentOn,
    required this.paymentMethod,
    required this.status,
    this.branchId,
    this.branchName,
    this.paidTo,
    this.note,
    this.recordedById,
    this.recordedByName,
    this.voidedByName,
    this.voidReason,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        number: json['number'] as String? ?? '',
        category: json['category'] as String? ?? 'other',
        amount: Money.parse(json['amount']) ?? 0,
        currency: json['currency'] as String? ?? 'ETB',
        spentOn: DateTime.tryParse('${json['spent_on']}'),
        paymentMethod: json['payment_method'] as String? ?? 'cash',
        status: json['status'] as String? ?? 'recorded',
        branchId: json['branch_id'] as String?,
        branchName: json['branch_name'] as String?,
        paidTo: json['paid_to'] as String?,
        note: json['note'] as String?,
        recordedById: json['recorded_by_id'] as String?,
        recordedByName: json['recorded_by_name'] as String?,
        voidedByName: json['voided_by_name'] as String?,
        voidReason: json['void_reason'] as String?,
      );

  final String id;
  final String number;
  final String category;
  final double amount;
  final String currency;

  /// The shop's calendar day it was spent.
  final DateTime? spentOn;
  final String paymentMethod;

  /// `voided` when cancelled: kept, and left out of every total.
  final String status;
  final String? branchId;
  final String? branchName;
  final String? paidTo;
  final String? note;
  final String? recordedById;
  final String? recordedByName;
  final String? voidedByName;
  final String? voidReason;

  bool get isCancelled => status == 'voided';
}
