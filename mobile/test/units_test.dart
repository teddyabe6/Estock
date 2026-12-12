import 'package:estock_mobile/core/units.dart';
import 'package:estock_mobile/models/sale.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('a line comes to what the server will make it', () {
    test('to the cent, rounding a half up as the server does', () {
      // 50 birr of sugar at 45 is 1.111 kg, which is 49.995: 50.00.
      expect(lineTotal(1.111, 45), 50.00);
      expect(lineTotal(1.5, 45), 67.50);
      expect(lineTotal(3, 0.1), 0.30);
      expect(lineTotal(0.333, 33.33), 11.10);
      expect(lineTotal(24, 25), 600.00);
    });

    test('its tax too, a half rounded up, and none where there is no rate',
        () {
      expect(lineTax(100, 0.15), 15.00);
      // 33.33 at 15% is 4.9995: 5.00, as the server makes it.
      expect(lineTax(33.33, 0.15), 5.00);
      // 0.10 at 15% is a cent and a half: two cents.
      expect(lineTax(0.10, 0.15), 0.02);
      expect(lineTax(0.03, 0.15), 0.00);
      expect(lineTax(4750, 0.15), 712.50);
      expect(lineTax(720, null), 0);
      expect(lineTax(720, 0), 0);
    });

    test('quantities keep the three decimals a gram needs', () {
      expect(roundQuantity(50 / 45), 1.111);
      expect(roundQuantity(2.25), 2.25);
      expect(roundQuantity(0.0005), 0.001);
    });
  });

  test('what is weighed or measured is told from what is counted', () {
    for (final unit in ['kg', 'g', 'litre', 'l', 'ml', 'm', 'metre', 'KG']) {
      expect(isMeasured(unit), isTrue, reason: unit);
    }
    for (final unit in ['pcs', 'bag', 'carton', 'pack', 'sack', '']) {
      expect(isMeasured(unit), isFalse, reason: unit);
    }
  });

  test('a receipt line says what it counts', () {
    SaleLine line(Map<String, dynamic> json) => SaleLine.fromJson({
          'description': 'Soap',
          'unit_price': '1',
          'line_total': '1',
          ...json,
        });
    expect(
      line({
        'quantity': '2.000',
        'pack_name': 'Carton',
        'units_per_pack': '24.000',
        'unit': 'pcs',
      }).howMuch,
      '2 Carton (24 pcs)',
    );
    expect(line({'quantity': '1.500', 'unit': 'kg'}).howMuch, '1.5 kg');
    expect(line({'quantity': '3.000', 'unit': 'pcs'}).howMuch, '3');
    // A receipt from before the server said units reads as it did.
    expect(line({'quantity': '3'}).howMuch, '3');
  });

  test('what can come back off a carton is known in single pieces', () {
    final line = ReturnableLine.fromJson({
      'sale_line_id': 'l1',
      'description': 'Soap',
      'quantity_sold': '1.000',
      'quantity_returned': '0.250',
      'quantity_returnable': '0.750',
      'unit_price': '550.00',
      'pack_name': 'Carton',
      'units_per_pack': '24.000',
      'unit': 'pcs',
      'base_quantity_returnable': '18.000',
    });
    expect(line.inPacks, isTrue);
    expect(line.piecesReturnable, 18);
    expect(line.piecePrice, closeTo(22.9167, 0.0001));
  });
}
