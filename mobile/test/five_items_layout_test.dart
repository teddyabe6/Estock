import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/five_items_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show drawingError, phone, settle;
import 'support/five_items.dart';
import 'support/real_fonts.dart';

const _long = 'ኒቪያ የሰውነት ቅባት ለደረቅ ቆዳ 400 ሚሊ ሊትር ትልቁ';

/// The states a shop can meet, each with what is typed into, if anything.
typedef Look = ({
  String name,
  FiveServer Function() server,
  List<String> permissions,
  List<Branch> branches,
  Future<void> Function(WidgetTester tester)? then,
  String? typesInto,
});

List<Good> _goods() => [
      Good('socket', _long, 18, localName: _long, price: 180),
      Good('soap', 'Lifebuoy soap', 51,
          localName: 'ላይፍቦይ ሳሙና', unit: 'bar', pack: ('ትልቅ ካርቶን', 24), price: 1250),
      ...fiveGoods().skip(2),
    ];

FiveServer _counted(List<(String, int)> counts, {bool isOwner = false}) {
  final server = FiveServer(
    isStarted: true,
    mayLookBack: isOwner,
    mayPutRight: isOwner,
    goods: _goods(),
    rightBefore: isOwner ? {'day': '2026-12-12', 'by': 'Woldegebriel Gebremariam'} : null,
  );
  for (final (item, count) in counts) {
    server.count(server[item], count);
  }
  return server;
}

Future<void> _tapItem(WidgetTester tester, String id) async {
  final card = find.byKey(Key('fiveItem-$id'));
  await tester.ensureVisible(card);
  await tester.pump();
  await tester.tap(find.descendant(of: card, matching: find.byType(ListTile)));
  await settle(tester);
}

const _one = [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)];
const _two = [
  Branch(id: 'b1', name: 'Merkato Main', isDefault: true),
  Branch(id: 'b2', name: 'Bole Medhanialem ጎን ቁጥር 2'),
];

final looks = <Look>[
  (
    name: 'before it begins',
    server: () => FiveServer(),
    permissions: sells,
    branches: _one,
    then: null,
    typesInto: null,
  ),
  (
    name: 'nothing can be picked',
    server: () => FiveServer()
      ..refuses = 'በፍጥነት የሚቆጠር ዕቃ እዚህ የለም። በክብደት የሚሸጥ፣ ወይም ከ100 በላይ የሆነ ዕቃ አይመረጥም።',
    permissions: answersFor,
    branches: _one,
    then: (tester) async {
      await tester.ensureVisible(find.byKey(const Key('fiveBegin-b1')));
      await tester.tap(find.byKey(const Key('fiveBegin-b1')));
      await settle(tester);
    },
    typesInto: null,
  ),
  (
    name: 'the first one',
    server: () => _counted(const []),
    permissions: sells,
    branches: _one,
    then: null,
    typesInto: 'fiveLoose',
  ),
  (
    name: 'cartons and loose ones, once more',
    server: () => _counted(const [('socket', 18), ('soap', 50)]),
    permissions: sells,
    branches: _one,
    then: (tester) => tester.enterText(find.byKey(const Key('fivePacks')), '2'),
    typesInto: 'fiveLoose',
  ),
  (
    name: 'some missing, as whoever counted reads it',
    server: () => _counted(const [('socket', 18), ('soap', 3), ('soap', 3)]),
    permissions: sells,
    branches: _one,
    then: (tester) => _tapItem(tester, 'soap'),
    typesInto: null,
  ),
  (
    name: 'some missing, as the owner reads it',
    server: () {
      final server = _counted(const [('soap', 5), ('soap', 3)], isOwner: true);
      server['soap'].note = 'አልማዝ ጠዋት ሁለት ካርቶን ወደ ቦሌ ቅርንጫፍ ወስዳለች';
      return server;
    },
    permissions: answersFor,
    branches: _one,
    then: (tester) => _tapItem(tester, 'soap'),
    typesInto: null,
  ),
  (
    name: 'every branch',
    server: () {
      final server = _counted(const [('socket', 18), ('soap', 53), ('soap', 53)], isOwner: true);
      return FiveServer(
        isStarted: true,
        mayLookBack: true,
        goods: server.goods,
        others: [branchCount('b2', _two.last.name)],
      );
    },
    permissions: answersFor,
    branches: _two,
    then: (tester) async {
      await tester.tap(find.byKey(const Key('fiveBranch')));
      await settle(tester);
      await tester.tap(find.byType(DropdownMenuItem<String?>).last, warnIfMissed: false);
      await settle(tester);
    },
    typesInto: null,
  ),
  (
    name: 'all of them right',
    server: () => _counted(
        const [('socket', 18), ('soap', 51), ('bulb', 24), ('cable', 6), ('plug', 12)],
        isOwner: true),
    permissions: answersFor,
    branches: _one,
    then: null,
    typesInto: null,
  ),
];

Future<AppState> showLook(WidgetTester tester, Look look, AppLanguage language) async {
  await initializeDateFormatting('am');
  final state = await phoneOf(look.server(),
      permissions: look.permissions, branches: look.branches);
  await state.setLanguage(language);
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: EstockTheme.light(amharic: language == AppLanguage.am),
      home: const FiveItemsScreen(),
    ),
  ));
  await settle(tester);
  await look.then?.call(tester);
  await settle(tester);
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  for (final language in AppLanguage.values) {
    for (final look in looks) {
      for (final (height, keyboard, textScale) in [
        (740.0, 0.0, 1.0),
        (640.0, 280.0, 1.0),
        (740.0, 300.0, 1.3),
      ]) {
        testWidgets(
            '${look.name}: ${language.name}, $height tall, keyboard $keyboard, '
            'text x$textScale', (tester) async {
          phone(tester, height: height, textScale: textScale);
          await showLook(tester, look, language);
          final into = look.typesInto;
          if (into != null) {
            await tester.showKeyboard(find.byKey(Key(into)));
          }
          phone(tester, height: height, keyboard: keyboard, textScale: textScale);
          await settle(tester);
          expect(drawingError(tester), isNull);
          if (into != null) {
            // What is typed into, and the button that saves it.
            final box = tester.getRect(find.byKey(Key(into)));
            expect(box.top, greaterThan(56));
            final button = tester.getRect(find.byKey(const Key('fiveSave')));
            expect(button.bottom, lessThanOrEqualTo(height - keyboard));
          }
          // And all the way down.
          await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
          await settle(tester);
          expect(drawingError(tester), isNull);
        });
      }
    }
  }
}
