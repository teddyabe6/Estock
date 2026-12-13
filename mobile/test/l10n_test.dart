import 'dart:io';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/calendar.dart';
import 'package:estock_mobile/core/money.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/am.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/widgets/common.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every literal the code hands to tr(), as the string it is at run time.
Map<String, String> translatedLiterals() {
  final found = <String, String>{};
  final call = RegExp(r"""\btr\(\s*'((?:[^'\\]|\\.)*)'""");
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    // Code only: examples in comments are not on any screen.
    final code = file
        .readAsLinesSync()
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
    for (final match in call.allMatches(code)) {
      // A key built at run time, like a unit's, is not a literal: the
      // words it can be are checked where they are used.
      if (RegExp(r'(?<!\\)\$').hasMatch(match.group(1)!)) continue;
      final text = match.group(1)!.replaceAllMapped(
            RegExp(r'\\(.)'),
            (escape) => escape.group(1)!,
          );
      found[text] = file.path;
    }
  }
  return found;
}

Set<String> placeholders(String text) =>
    RegExp(r'\{(\w+)\}').allMatches(text).map((m) => m.group(1)!).toSet();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('the Amharic', () {
    test('covers everything the code asks to translate', () {
      final literals = translatedLiterals();
      expect(literals, isNotEmpty);
      final missing = [
        for (final entry in literals.entries)
          if (!amharic.containsKey(entry.key)) '${entry.value}: ${entry.key}',
      ];
      expect(missing, isEmpty, reason: 'no Amharic for:\n${missing.join('\n')}');
    });

    test('keeps every placeholder of the English', () {
      final broken = [
        for (final entry in amharic.entries)
          if (!setEquals(placeholders(entry.key), placeholders(entry.value)))
            entry.key,
      ];
      expect(broken, isEmpty, reason: broken.join('\n'));
    });

    test('is never left empty', () {
      expect(amharic.entries.where((e) => e.value.trim().isEmpty), isEmpty);
    });
  });

  group('tr', () {
    test('fills placeholders, in either language', () {
      expect(tr('Sending {items}…', {'items': '3 items'}), 'Sending 3 items…');
      currentLanguage = AppLanguage.am;
      expect(tr('Sending {items}…', {'items': '3 ዕቃ'}), '3 ዕቃ በመላክ ላይ…');
    });

    test('falls back to the English for anything not translated', () {
      currentLanguage = AppLanguage.am;
      expect(tr('Nobody has translated this'), 'Nobody has translated this');
    });

    test('never shows a |context, which only tells two Amharic words apart',
        () {
      expect(tr('Change|money'), 'Change');
      expect(tr('Untranslated|anything'), 'Untranslated');
      currentLanguage = AppLanguage.am;
      expect(tr('Change|money'), 'መልስ', reason: 'the money handed back');
      expect(tr('Change'), 'ይቀይሩ', reason: 'the button');
      expect(tr('Untranslated|anything'), 'Untranslated');
    });
  });

  test('a count keeps its context out of the English', () {
    expect(countOf(1, 'item|queued'), '1 item');
    expect(countOf(3, 'item|queued'), '3 items');
    currentLanguage = AppLanguage.am;
    expect(countOf(3, 'item|queued'), '3 መዝገብ',
        reason: 'a record waiting to be sent, not three products');
  });

  test('birr is ብር in Amharic, in the box a price is typed into too', () {
    expect(Money.symbol('ETB'), 'ETB');
    currentLanguage = AppLanguage.am;
    expect(Money.symbol('ETB'), 'ብር');
    expect(Money.symbol('USD'), 'USD');
  });

  test('every role the server hands out has an Amharic name', () {
    // backend/app/core/permissions.py RoleName, as More shows it.
    for (final role in ['owner', 'manager', 'salesperson', 'stock_user']) {
      expect(amharic.containsKey(role.replaceAll('_', ' ')), isTrue,
          reason: '$role has no Amharic');
    }
  });

  test('units are said in Amharic, and a shop\'s own unit as typed', () {
    expect(unitLabel('kg'), 'kg');
    currentLanguage = AppLanguage.am;
    expect(unitLabel('kg'), 'ኪ.ግ');
    expect(unitLabel('pcs'), 'ፍሬ');
    expect(unitLabel('crate of 24'), 'crate of 24');
    expect(unitLabel(''), '');
  });

  test('the walk-in customer is named in the language it is read in', () {
    // backend/app/services/onboarding.py WALK_IN_CUSTOMER_NAMES: a shop's
    // walk-in customer is named once, in the language the shop was opened
    // in.  A shop opened in Amharic, read in English:
    expect(customerName('አላፊ ደንበኛ'), 'Walk-in customer');
    expect(customerName('Hana Tesfaye'), 'Hana Tesfaye');
    currentLanguage = AppLanguage.am;
    // And one opened in English, read in Amharic.
    expect(customerName('Walk-in customer'), 'አላፊ ደንበኛ');
    expect(customerName('አላፊ ደንበኛ'), 'አላፊ ደንበኛ');
    // A name the shop gave it itself is the shop's, in any language.
    expect(customerName('Cash sales'), 'Cash sales');
    expect(customerName('Hana Tesfaye'), 'Hana Tesfaye');
  });

  test('every Amharic sentence is short, and says what to do', () {
    // Read at a counter by someone with grade-10 schooling: one sentence of
    // at most twelve words at a time, about what to do rather than how the
    // app works inside — no server, no ledger, no audit trail.  The server
    // address a tester types into a build without one is the exception.
    final tooLong = <String>[];
    final jargon = <String>[];
    amharic.forEach((english, value) {
      final plain = value.replaceAll(RegExp(r'\{\w+\}'), 'X');
      for (final sentence in plain.split(RegExp('[።?!]'))) {
        final words = sentence.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        if (words.length > 12) tooLong.add(value);
      }
      final aboutTheAddress = english == 'Server' || english.contains('server address');
      // And the everyday word where a formal one exists: ሊንክ, not ማስፈንጠሪያ.
      if (!aboutTheAddress &&
          RegExp('ሰርቨር|ኦዲት|በመዝገቡ ላይ|ማስፈንጠሪያ|ማጣቀሻ|ምድብ|ያዘምኑ').hasMatch(value)) {
        jargon.add(value);
      }
    });
    expect(tooLong, isEmpty, reason: 'too long:\n${tooLong.join('\n')}');
    expect(jargon, isEmpty, reason: 'how it works, not what to do:\n${jargon.join('\n')}');
  });

  test('dates use Amharic month names in Amharic', () async {
    await initializeDateFormatting('am');
    expect(Money.date(DateTime(2026, 11, 30)), '30 Nov 2026');
    currentLanguage = AppLanguage.am;
    expect(Money.date(DateTime(2026, 11, 30)), 'ህዳር 21, 2019',
        reason: 'Amharic counts in the Ethiopian calendar unless told not to');
    chosenCalendar = CalendarChoice.gregorian;
    addTearDown(() => chosenCalendar = null);
    expect(Money.date(DateTime(2026, 11, 30)), contains('ኖቬም'));
  });

  testWidgets('the sign-in screen switches to Amharic and back',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final state = AppState(
      api: ApiClient(
        baseUrl: 'http://test/api/v1',
        httpClient: MockClient((_) async => throw http.ClientException('offline')),
      ),
      outbox: Outbox(preferences: prefs),
      catalogue: CatalogueCache(preferences: prefs),
    );
    state.loading = false;
    await tester.pumpWidget(EstockApp(state: state));
    await tester.pump();

    expect(find.text('Sign in'), findsOneWidget);
    await tester.tap(find.byKey(const Key('signInLanguage')));
    await tester.pumpAndSettle();

    expect(find.text('ይግቡ'), findsOneWidget);
    expect(find.text('የይለፍ ቃል'), findsOneWidget);
    expect(prefs.getString('estock.language.v1'), 'am',
        reason: 'the choice is kept for next time');

    await tester.tap(find.byKey(const Key('signInLanguage')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });
}
