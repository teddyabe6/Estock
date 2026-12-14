import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/models/stock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'till_test.dart' show addCoffee, openTill, received, signedIn;

const mainBranch = Branch(id: 'b1', name: 'Merkato Main', isDefault: true);
const bole = Branch(id: 'b2', name: 'Bole');
const piassa = Branch(id: 'b3', name: 'Piassa');

/// Sell one coffee for its price, and return what the phone sent.
Future<Map<String, dynamic>> sellCoffee(
  WidgetTester tester,
  List<Map<String, dynamic>> posted,
) async {
  await addCoffee(tester);
  await received(tester, '720');
  await tester.tap(find.byKey(const Key('completeSale')));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return posted.single;
}

Future<void> chooseBranch(WidgetTester tester, Branch branch) async {
  await tester.tap(find.byKey(const Key('tillBranch')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('tillBranch-${branch.id}')));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a salesperson of one branch', () {
    testWidgets('is not offered another, and sells from their own',
        (tester) async {
      final (state, posted) = await signedIn(branches: const [bole]);
      await openTill(tester, state);

      expect(find.byKey(const Key('tillBranch')), findsNothing);
      final sale = await sellCoffee(tester, posted);

      expect(sale['branch_id'], 'b2');
    });
  });

  group('somebody with more than one branch', () {
    testWidgets('sees where the till sells from: the main branch at first',
        (tester) async {
      final (state, posted) = await signedIn(branches: const [bole, mainBranch]);
      await openTill(tester, state);

      expect(find.text('Selling from Merkato Main'), findsOneWidget);
      final sale = await sellCoffee(tester, posted);
      expect(sale['branch_id'], 'b1');
    });

    testWidgets('chooses another, and the sale goes from there',
        (tester) async {
      final (state, posted) = await signedIn(branches: const [mainBranch, bole]);
      await openTill(tester, state);

      await chooseBranch(tester, bole);

      expect(find.text('Selling from Bole'), findsOneWidget);
      final sale = await sellCoffee(tester, posted);
      expect(sale['branch_id'], 'b2');
    });

    testWidgets('sells with no connection, and the queued sale keeps its branch',
        (tester) async {
      final (state, posted) = await signedIn(
          branches: const [mainBranch, bole], offline: true);
      await openTill(tester, state);
      await chooseBranch(tester, bole);

      await addCoffee(tester);
      await received(tester, '720');
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // It never reached the server; it waits on the phone, still saying
      // which shelf the goods came off.
      expect(posted, isEmpty);
      final queued = await state.outbox.pending();
      expect(queued.single.body['branch_id'], 'b2');
    });

    testWidgets('is only offered their own open branches', (tester) async {
      const closed = Branch(id: 'b4', name: 'Kazanchis', isActive: false);
      final (state, _) =
          await signedIn(branches: const [mainBranch, bole, closed]);
      await openTill(tester, state);

      await tester.tap(find.byKey(const Key('tillBranch')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tillBranch-b1')), findsOneWidget);
      expect(find.byKey(const Key('tillBranch-b2')), findsOneWidget);
      expect(find.byKey(const Key('tillBranch-b4')), findsNothing);
      expect(find.text('Main branch'), findsOneWidget);
    });

    testWidgets('with one of them closed has nothing to choose',
        (tester) async {
      const closed = Branch(id: 'b2', name: 'Bole', isActive: false);
      final (state, posted) = await signedIn(branches: const [mainBranch, closed]);
      await openTill(tester, state);

      expect(find.byKey(const Key('tillBranch')), findsNothing);
      final sale = await sellCoffee(tester, posted);
      expect(sale['branch_id'], 'b1');
    });

    testWidgets('sees what is on the shelf of the branch the till sells from',
        (tester) async {
      final (state, _) = await signedIn(branches: const [mainBranch, bole]);
      state.branchStock = const StockByBranch(
        branches: [
          StockBranch(id: 'b1', name: 'Merkato Main', isDefault: true),
          StockBranch(id: 'b2', name: 'Bole'),
        ],
        spreads: {
          'p-coffee': StockSpread(
            productId: 'p-coffee',
            quantities: {'b1': 50, 'b2': 3},
            total: 53,
          ),
        },
      );
      await openTill(tester, state);

      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      expect(find.textContaining('50 pack on hand'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('productSearch')), '');
      await tester.pump();
      await chooseBranch(tester, bole);
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      expect(find.textContaining('3 pack on hand'), findsOneWidget);

      // Four coffees against three on Bole's shelf: said, though the
      // server is the one that decides.
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byIcon(Icons.add_circle_outline).first);
        await tester.pump();
      }
      expect(find.textContaining('only 3'), findsOneWidget);
    });
  });

  group('the branch chosen on this phone', () {
    testWidgets('is remembered for the same person', (tester) async {
      final (state, _) = await signedIn(branches: const [mainBranch, bole]);
      await state.chooseTillBranch(bole);

      final (again, _) = await signedIn(branches: const [mainBranch, bole]);
      await again.loadTillBranch();

      expect(again.tillBranch?.id, 'b2');
    });

    testWidgets('is not the next person\'s', (tester) async {
      final (state, _) = await signedIn(branches: const [mainBranch, bole]);
      await state.chooseTillBranch(bole);

      final (other, _) = await signedIn(branches: const [mainBranch, bole]);
      other.session = UserSession(
        userId: 'u2',
        fullName: 'Dawit Haile',
        tenantId: 't1',
        tenantName: 'Merkato Wholesale',
        currency: 'ETB',
        role: 'manager',
        permissions: const ['sale:view', 'sale:create'],
        branches: const [mainBranch, bole],
      );
      await other.loadTillBranch();

      expect(other.tillBranch?.id, 'b1');
    });

    testWidgets('gives way when it is no longer one of theirs',
        (tester) async {
      final (state, _) = await signedIn(branches: const [mainBranch, bole]);
      await state.chooseTillBranch(bole);

      final (moved, _) = await signedIn(branches: const [mainBranch, piassa]);
      await moved.loadTillBranch();

      expect(moved.tillBranch?.id, 'b1');
    });
  });
}
