import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/calendar.dart';
import 'package:estock_mobile/core/money.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    chosenCalendar = null;
  });
  tearDown(() {
    currentLanguage = AppLanguage.en;
    chosenCalendar = null;
  });

  group('the Ethiopian calendar', () {
    // Days everybody knows: new year, the last day of ጳጉሜ, today.
    const known = {
      (2023, 9, 12): (2016, 1, 1),
      (2023, 9, 11): (2015, 13, 6),
      (2025, 9, 11): (2018, 1, 1),
      (2026, 9, 10): (2018, 13, 5),
      (2026, 9, 11): (2019, 1, 1),
      (2026, 12, 1): (2019, 3, 22),
      (2027, 9, 12): (2020, 1, 1),
      (2000, 1, 1): (1992, 4, 22),
    };

    test('agrees with the days everybody knows', () {
      known.forEach((gregorian, ethiopian) {
        final (y, m, d) = gregorian;
        final (ey, em, ed) = ethiopian;
        expect(EthiopianDate.fromGregorian(DateTime(y, m, d)),
            EthiopianDate(ey, em, ed),
            reason: '$gregorian');
        expect(EthiopianDate(ey, em, ed).toGregorian(), DateTime(y, m, d),
            reason: '$ethiopian');
      });
    });

    test('counts every day of forty years one at a time, both ways', () {
      var day = DateTime(2000, 1, 1);
      var before = EthiopianDate.fromGregorian(day.subtract(const Duration(days: 1)));
      while (day.isBefore(DateTime(2040, 1, 1))) {
        final today = EthiopianDate.fromGregorian(day);
        expect(today.toGregorian(), day);
        if (today.day == 1) {
          final lastDay = EthiopianDate.daysInMonth(before.year, before.month);
          expect(before.day, lastDay, reason: '$before then $today');
          expect(lastDay, before.month == 13 ? anyOf(5, 6) : 30);
        } else {
          expect(today.day, before.day + 1);
        }
        before = today;
        day = DateTime(day.year, day.month, day.day + 1);
      }
    });

    test('has six days of ጳጉሜ in a leap year and five otherwise', () {
      expect(EthiopianDate.daysInMonth(2015, 13), 6);
      expect(EthiopianDate.daysInMonth(2018, 13), 5);
      expect(EthiopianDate.daysInMonth(2019, 13), 6);
    });
  });

  group('the Ethiopian clock', () {
    String at(int hour, int minute) =>
        ethiopianClock(DateTime(2026, 12, 1, hour, minute));

    test('counts from dawn and from dusk', () {
      currentLanguage = AppLanguage.am;
      expect(at(6, 0), 'ጠዋት 12:00');
      expect(at(7, 0), 'ጠዋት 1:00');
      expect(at(9, 56), 'ጠዋት 3:56');
      expect(at(12, 30), 'ቀን 6:30');
      expect(at(14, 0), 'ከሰዓት 8:00');
      expect(at(18, 0), 'ማታ 12:00');
      expect(at(20, 5), 'ማታ 2:05');
      expect(at(0, 0), 'ሌሊት 6:00');
      expect(at(2, 0), 'ሌሊት 8:00');
      expect(at(5, 59), 'ሌሊት 11:59');
    });

    test('says the part of the day after the time in English', () {
      expect(at(9, 56), '3:56 morning');
      expect(at(20, 5), '2:05 evening');
    });
  });

  group('dates on screen', () {
    final day = DateTime(2026, 12, 1, 9, 56);

    test('are Ethiopian in Amharic and Gregorian in English, unless chosen', () async {
      await initializeDateFormatting('am');
      expect(Money.date(day), '1 Dec 2026');
      expect(Money.dateTime(day), '1 Dec, 09:56');

      currentLanguage = AppLanguage.am;
      expect(Money.date(day), 'ህዳር 22, 2019');
      expect(Money.dateTime(day), 'ህዳር 22, ጠዋት 3:56');
      expect(Money.time(day), 'ጠዋት 3:56');

      chosenCalendar = CalendarChoice.gregorian;
      expect(Money.date(day), contains('2026'));
      expect(Money.time(day), '09:56');

      currentLanguage = AppLanguage.en;
      chosenCalendar = CalendarChoice.ethiopian;
      expect(Money.date(day), 'Hidar 22, 2019');
      expect(Money.dateTime(day), 'Hidar 22, 3:56 morning');
    });

    test('a due-date choice says the day it lands on', () {
      currentLanguage = AppLanguage.am;
      final today = DateTime(2026, 12, 1);
      expect(Money.dueChoice('7_days', 'In 7 days', today: today),
          '${tr('In 7 days')} · ህዳር 29');
      expect(Money.dueChoice('30_days', 'In 30 days', today: today),
          '${tr('In 30 days')} · ታህሳስ 22');
      expect(Money.dueChoice(null, 'No due date', today: today), tr('No due date'));
    });

    test('dates inside a sentence from the server are said the same way', () {
      currentLanguage = AppLanguage.am;
      expect(Money.datesIn('CR-2026-000003 በ2026-12-08 መከፈል አለበት'),
          'CR-2026-000003 በህዳር 29, 2019 መከፈል አለበት');
      expect(Money.datesIn('PF-2026-000002'), 'PF-2026-000002',
          reason: 'a document number is not a date');
    });
  });

  testWidgets('the calendar is chosen under More, and remembered',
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
    state.session = const UserSession(
      userId: 'u1',
      fullName: 'Almaz Kebede',
      tenantId: 't1',
      tenantName: 'Almaz Suq',
      currency: 'ETB',
      role: 'owner',
      permissions: [],
      branches: [],
    );
    await initializeDateFormatting('am');
    await state.setLanguage(AppLanguage.am);
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(EstockApp(state: state));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('ተጨማሪ'));
    await tester.pump(const Duration(seconds: 1));

    expect(state.calendar, CalendarChoice.ethiopian);
    await tester.ensureVisible(find.byKey(const Key('moreCalendar')));
    await tester.tap(find.byKey(const Key('moreCalendar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendar-gregorian')));
    await tester.pumpAndSettle();

    expect(state.calendar, CalendarChoice.gregorian);
    expect(prefs.getString('estock.calendar.v1'), 'gregorian');
    expect(Money.date(DateTime(2026, 12, 1)), contains('2026'));
  });
}
