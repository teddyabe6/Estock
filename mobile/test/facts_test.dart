import 'package:estock_mobile/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a row of an online order says under the customer's name.
const _order = ['2 items', '29,350.00 ETB', '12 Dec, 10:26'];

/// The three pieces as they are drawn: each fact but the last ends in a dot.
const _pieces = ['2 items · ', '29,350.00 ETB · ', '12 Dec, 10:26'];

/// The facts in a row exactly [width] wide, however narrow the screen the
/// test is run on: the row may be wider than the phone, and is scrolled.
Future<void> _show(WidgetTester tester, List<String> parts, double width) {
  return tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(width: width, child: Facts(parts)),
      ),
    ),
  ));
}

void main() {
  testWidgets('a row too narrow breaks between two facts, never inside one',
      (tester) async {
    // With all the room it wants, to learn how wide each fact is.
    await _show(tester, _order, 4000);
    final whole = [for (final piece in _pieces) tester.getSize(find.text(piece))];
    final line = whole.first.height;
    expect(tester.getSize(find.byType(Wrap)).height, line,
        reason: 'one line when there is room for it');

    // A little too narrow for the three of them, as beside a wide label.
    final narrow = whole.fold<double>(0, (sum, size) => sum + size.width) - 4;
    await _show(tester, _order, narrow);
    for (var i = 0; i < _pieces.length; i++) {
      expect(tester.getSize(find.text(_pieces[i])), whole[i],
          reason: '"${_pieces[i]}" is still in one piece');
    }
    expect(tester.getSize(find.byType(Wrap)).height, line * 2,
        reason: 'the date went under the others, whole');
    // The date starts its own line, at the edge the row starts at.
    expect(tester.getTopLeft(find.text(_pieces[2])).dx,
        tester.getTopLeft(find.text(_pieces[0])).dx);
  });

  testWidgets('a fact wider than the row by itself wraps as a sentence does',
      (tester) async {
    const sentence = 'Deliver to the blue gate behind the old bus station in Bole';
    await _show(tester, const ['0911 22 33 44', sentence], 4000);
    final whole = tester.getSize(find.text(sentence));

    await _show(tester, const ['0911 22 33 44', sentence], whole.width / 2);
    expect(tester.getSize(find.text(sentence)).height,
        greaterThan(whole.height));
    expect(tester.takeException(), isNull, reason: 'nothing runs off the side');
  });

  testWidgets('it is read aloud as the one line it looks like',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await _show(tester, const ['2 items', '', '29,350.00 ETB'], 4000);
    expect(find.bySemanticsLabel('2 items · 29,350.00 ETB'), findsOneWidget);
    // An empty fact leaves no dot behind.
    expect(find.text('2 items · '), findsOneWidget);
    expect(find.text('29,350.00 ETB'), findsOneWidget);
    expect(find.textContaining(' ·  · '), findsNothing);
    semantics.dispose();
  });
}
