import 'package:estock_mobile/l10n/strings.dart';

/// How a day went, as the server tells it, in the app's language of now.
Map<String, Object?> dayAnswer({
  String state = 'look',
  String day = '2026-12-29',
  String today = '2026-12-29',
  bool isOver = true,
  List<(String kind, String text, String? place)>? lines,
}) {
  final am = currentLanguage == AppLanguage.am;
  return {
    'day': day,
    'today': today,
    'state': state,
    'is_over': isOver,
    'looks': 2,
    'lines': [
      for (final (kind, text, place) in lines ?? (am ? _amharic : _english))
        {'kind': kind, 'text': text, 'place': place},
    ],
  };
}

/// Every kind of line, and every place one can lead to.
const _english = [
  ('answer', 'Look at 4 things.', null),
  ('shop', 'Merkato Wholesale · Tuesday, 29 December', null),
  (
    'look',
    'Bole Branch: the drawer is 500 birr short. Counted 12,540 birr, and 13,040 birr should be there.',
    'cash',
  ),
  ('look', '1,250 birr came in without a sale.', 'money_in'),
  ('look', '2 sales were cancelled: 3,400 birr.', 'cancelled'),
  ('look', 'Taken off the stock by hand: 2 pcs Coffee beans 1kg, 1 bag Cement bag 50kg.', 'stock'),
  ('good', 'Merkato Main: the drawer is right.', 'cash'),
  ('unchecked', 'Not checked: 1,350 birr by CBE Birr.', 'money_in'),
  ('figure', '14 sales: cash 13,750 · Telebirr 6,200 · on credit 26,000', 'sales'),
  ('figure', 'Paid out: 20,090 birr (suppliers 20,000, given back 90)', 'cash'),
  ('figure', 'Running out: Cement bag 50kg, Sugar 50kg and 3 more', 'restock'),
  ('waiting', '1 customer says they have paid: 900 birr.', 'debts'),
  ('waiting', '2 online orders need you.', 'orders'),
];
const _amharic = [
  ('answer', '4 ነገሮችን ይመልከቱ።', null),
  ('shop', 'Merkato Wholesale · ማክሰኞ፣ ታህሳስ 20', null),
  ('look', 'Bole Branch፦ ከመሳቢያው 500 ብር ጎድሏል። የተቆጠረው 12,540 ብር፣ የሚጠበቀው 13,040 ብር።', 'cash'),
  ('look', '1,250 ብር ያለ ሽያጭ ገብቷል።', 'money_in'),
  ('look', '2 ሽያጭ ተሰርዟል፦ 3,400 ብር።', 'cancelled'),
  ('look', 'በእጅ የተቀነሰ ዕቃ፦ 2 ፍሬ ቡና 1 ኪ.ግ፣ 1 ከረጢት ሲሚንቶ 50 ኪ.ግ።', 'stock'),
  ('good', 'Merkato Main፦ መሳቢያው ልክ ነው።', 'cash'),
  ('unchecked', 'ያልተረጋገጠ፦ በሲቢኢ ብር 1,350 ብር።', 'money_in'),
  ('figure', '14 ሽያጭ፦ በጥሬ ገንዘብ 13,750 · በቴሌብር 6,200 · በዱቤ 26,000', 'sales'),
  ('figure', 'የወጣ ገንዘብ፦ 20,090 ብር (ለአቅራቢ 20,000፣ የተመለሰ 90)', 'cash'),
  ('figure', 'እያለቀ ያለ ዕቃ፦ ሲሚንቶ 50 ኪ.ግ፣ ስኳር 50 ኪ.ግ እና ሌሎች 3', 'restock'),
  ('waiting', '1 ደንበኛ እንደከፈለ ገልጿል፦ 900 ብር።', 'debts'),
  ('waiting', '2 የኦንላይን ትዕዛዞች እርስዎን ይጠብቃሉ።', 'orders'),
];

/// Who reads it on Telegram, and when it comes.
Map<String, Object?> eveningState({
  bool hasBot = true,
  bool isWorking = true,
  bool isConnected = false,
  bool isOn = true,
  bool wasBlocked = false,
  String chatName = 'Tigist B.',
  String linkedAt = '2026-12-28T09:41:00Z',
  int sendAt = 20 * 60,
  String language = 'am',
  String nextDay = '2026-12-29',
  List<Map<String, Object?>>? others,
}) =>
    {
      'bot': hasBot
          ? {'username': 'suqe_test_bot', 'name': 'ሱቄ', 'is_working': isWorking}
          : null,
      'times': [for (var time = 17 * 60; time <= 23 * 60; time += 30) time],
      'mine': {
        'is_connected': isConnected,
        'is_on': isConnected && isOn && !wasBlocked,
        'was_blocked': wasBlocked,
        'chat_name': isConnected ? chatName : null,
        'linked_at': isConnected ? linkedAt : null,
        'send_at': sendAt,
        'language': language,
        'next_day': isConnected && isOn && !wasBlocked ? nextDay : null,
        'told_day': null,
        'told_at': null,
      },
      'others': others,
    };

Map<String, Object?> otherReader(
  String id, {
  String name = 'Hana Tesfaye',
  String chatName = 'Hana',
  bool isOn = true,
}) =>
    {'id': id, 'name': name, 'chat_name': chatName, 'is_on': isOn, 'send_at': 21 * 60};

/// What connects a Telegram.  The scan code is a real one, of this link.
const connectCode = <String, Object?>{
  'code': '48203715',
  'until': '2026-12-29T10:00:00Z',
  'minutes': 15,
  'link': 'https://t.me/suqe_test_bot?start=48203715',
  'username': 'suqe_test_bot',
  'scan': [
    '11111110000000100100101111111',
    '10000010000010010100001000001',
    '10111010101010000000101011101',
    '10111010100111011100101011101',
    '10111010110010100011101011101',
    '10000010110101010110101000001',
    '11111110101010101010101111111',
    '00000000111100110011000000000',
    '10111110011001001100101111100',
    '10110001111000100111111010001',
    '00011011000011110100101110000',
    '01110101001100111000101111010',
    '11110011100111011100000001100',
    '10010100011100100001101110001',
    '01100111000100011000010111100',
    '11100100010110111010101100010',
    '01011011001101001110100001100',
    '11100000001000100101101110101',
    '10011111110110110100100000100',
    '10010000011100111001100100010',
    '10100111111000011101111110111',
    '00000000110110001001100011111',
    '11111110001000010110101011100',
    '10000010110100000001100010000',
    '10111010100010011100111110111',
    '10111010110010001001000001111',
    '10111010111010111001001011110',
    '10000010000001110010110011010',
    '11111110100010010101000111100',
  ],
};

/// A change of the stock made by hand.
Map<String, Object?> byHand(
  String product, {
  String quantity = '-2.000',
  String reason = 'damage',
  String? note = 'Dropped by the door',
  String by = 'Hana Tesfaye',
}) =>
    {
      'id': product,
      'product_id': 'p1',
      'product_name': product,
      'branch_name': 'Merkato Main',
      'by_name': by,
      'quantity': quantity,
      'balance_after': '48.000',
      'reason': reason,
      'note': note,
      'occurred_at': '2026-12-29T13:20:00Z',
    };
