import '../l10n/strings.dart';
import '../models/product.dart';
import 'money.dart';

/// Units a shop weighs or measures rather than counts, so sells in parts:
/// 1.5 kg of sugar, half a litre of oil, 2.25 metres of cloth.
const _measured = {
  'kg', 'g', 'gram', 'grams', //
  'l', 'litre', 'liter', 'ml', //
  'm', 'metre', 'meter', 'cm',
};

/// Whether [unit] is weighed or measured: the till asks how much, and takes
/// an amount of money for it too.
bool isMeasured(String unit) => _measured.contains(unit.trim().toLowerCase());

/// The amounts most often asked for, as one-tap choices.
List<double> commonAmounts(String unit) => switch (unit.trim().toLowerCase()) {
      'kg' => const [0.25, 0.5, 1, 2, 5],
      'g' || 'gram' || 'grams' => const [100, 250, 500],
      'l' || 'litre' || 'liter' => const [0.5, 1, 2, 3, 5],
      'ml' => const [250, 500, 1000],
      'm' || 'metre' || 'meter' => const [0.5, 1, 1.5, 2, 3],
      'cm' => const [10, 50, 100],
      _ => const [0.5, 1, 2, 5],
    };

/// "Carton (24 pcs)", "Sack (50 kg)": the pack and what is in it.
String packLabel(Pack pack, String unit) =>
    '${pack.name} (${Money.quantity(pack.units)} ${unitLabel(unit)})';

/// A quantity as the server keeps it: three decimals, a gram in a kilo.
///
/// Rounded here so the phone sums the same quantity the server stores, and
/// the total it shows is the total the sale is recorded at.
double roundQuantity(double quantity) => (quantity * 1000).round() / 1000;

/// What [quantity] at [price] comes to, rounded to the cent the way the
/// server rounds it — half up — in whole numbers, so 1.111 kg at 45 is
/// 50.00 here as it is there, not 49.99 from a float that fell short.
double lineTotal(double quantity, double price) {
  final thousandths = (quantity * 1000).round();
  final cents = (price * 100).round();
  final product = thousandths * cents; // in hundred-thousandths
  return ((product + 500) ~/ 1000) / 100;
}

/// The tax a line adds, to the cent, as the server works it out.
///
/// [rate] is a share — 0.15 for 15% — and the server keeps four decimals of
/// it.  The line's amount times the rate is rounded half up in whole
/// numbers, so 33.33 at 15% is 5.00 here as it is there.
double lineTax(double lineAmount, double? rate) {
  if (rate == null || rate <= 0) return 0;
  final cents = (lineAmount * 100).round();
  final tenThousandths = (rate * 10000).round();
  return ((cents * tenThousandths + 5000) ~/ 10000) / 100;
}
