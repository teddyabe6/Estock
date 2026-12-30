import '../core/money.dart';
import '../l10n/strings.dart';

/// How a day went, and who reads it every evening on Telegram, as the server
/// tells it (docs/evening-message.md).

T? _named<T extends Enum>(List<T> values, Object? name) =>
    values.where((value) => value.name == name).firstOrNull;

/// How the day went, in one word.
enum DayState {
  /// Something is to be looked at.
  look,

  /// All of it was looked at, and it is right.
  good,

  /// What was looked at is right; something else was not looked at.
  fine,

  /// Nothing was looked at: what was sold, and no more.
  plain,

  /// Nothing was sold.
  empty,
}

/// What one line of the answer is.
enum LineKind {
  /// The one answer, first.
  answer,

  /// Which shop, which day.
  shop,
  look,
  good,
  unchecked,

  /// What the day came to.
  figure,

  /// Somebody waits for the reader.
  waiting,
  note,
}

/// Where in the app a line is looked into.
enum LinePlace {
  drawer,
  moneyIn,
  sales,

  /// The sales cancelled that day, whenever they were made.
  cancelled,

  /// The day's five items.
  shelf,

  /// What was changed in the stock by hand that day.
  stock,
  debts,
  orders,

  /// What sells too cheaply since it was last bought.
  prices,
  restock;

  /// Null for a place this version does not know: the line is read, and
  /// leads nowhere.
  static LinePlace? of(Object? said) => switch (said) {
        'cash' => drawer,
        'money_in' => moneyIn,
        _ => _named(values, said),
      };
}

class AnswerLine {
  const AnswerLine({required this.kind, required this.text, this.place});

  factory AnswerLine.fromJson(Map<String, dynamic> json) => AnswerLine(
        kind: _named(LineKind.values, json['kind']) ?? LineKind.note,
        text: json['text'] as String? ?? '',
        place: LinePlace.of(json['place']),
      );

  final LineKind kind;
  final String text;
  final LinePlace? place;

  /// There is something to do about it, so it should lead somewhere.  What
  /// is right, and what the day came to, is only read.
  bool get asksForMore => switch (kind) {
        LineKind.look || LineKind.unchecked || LineKind.waiting => true,
        _ => place == LinePlace.restock,
      };
}

/// The one answer to how a day went, in the app's language.
class DayAnswer {
  const DayAnswer({
    required this.day,
    required this.today,
    required this.state,
    required this.lines,
    this.isOver = true,
  });

  factory DayAnswer.fromJson(Map<String, dynamic> json) => DayAnswer(
        day: DateTime.parse(json['day'] as String),
        today: DateTime.parse(json['today'] as String),
        state: _named(DayState.values, json['state']) ?? DayState.plain,
        isOver: json['is_over'] as bool? ?? true,
        lines: [
          for (final line in (json['lines'] as List?) ?? const [])
            AnswerLine.fromJson(Map<String, dynamic>.from(line as Map)),
        ],
      );

  final DateTime day;

  /// Today in the shop's own time, by the server's clock.
  final DateTime today;
  final DayState state;

  /// False while the shop is still selling: the answer is only so far.
  final bool isOver;
  final List<AnswerLine> lines;

  bool get isToday => day == today;

  String get headline => _first(LineKind.answer) ?? '';
  String? get shop => _first(LineKind.shop);

  String? _first(LineKind kind) =>
      lines.where((line) => line.kind == kind).firstOrNull?.text;

  Iterable<AnswerLine> _of(Set<LineKind> kinds) =>
      lines.where((line) => kinds.contains(line.kind));

  /// The rest, in the groups a message has: what to look at, what was looked
  /// at, what the day came to, and who waits.
  List<List<AnswerLine>> get groups => [
        for (final kinds in const [
          {LineKind.look, LineKind.note},
          {LineKind.good, LineKind.unchecked},
          {LineKind.figure},
          {LineKind.waiting},
        ])
          _of(kinds).toList(),
      ].where((group) => group.isNotEmpty).toList();
}

/// The evening message on Telegram: whether it can come at all, when it comes
/// to this person and, for an owner, who else has it.
class EveningMessage {
  const EveningMessage({
    this.isReady = false,
    this.isWorking = true,
    this.times = const [],
    this.isConnected = false,
    this.isOn = false,
    this.wasBlocked = false,
    this.chatName,
    this.linkedAt,
    this.sendAt = 20 * 60,
    this.language = AppLanguage.am,
    this.nextDay,
    this.others = const [],
  });

  factory EveningMessage.fromJson(Map<String, dynamic> json) {
    final bot = json['bot'] as Map?;
    final mine = Map<String, dynamic>.from(json['mine'] as Map);
    return EveningMessage(
      isReady: bot != null,
      isWorking: bot?['is_working'] as bool? ?? true,
      times: [for (final time in (json['times'] as List?) ?? const []) (time as num).toInt()],
      isConnected: mine['is_connected'] as bool? ?? false,
      isOn: mine['is_on'] as bool? ?? false,
      wasBlocked: mine['was_blocked'] as bool? ?? false,
      chatName: mine['chat_name'] as String?,
      linkedAt: mine['linked_at'] as String?,
      sendAt: (mine['send_at'] as num?)?.toInt() ?? 20 * 60,
      language: AppLanguage.fromCode(mine['language'] as String?),
      nextDay: DateTime.tryParse('${mine['next_day'] ?? ''}'),
      others: [
        for (final row in (json['others'] as List?) ?? const [])
          OtherReader.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }

  /// Suqe has a bot on Telegram to send it.
  final bool isReady;

  /// That bot and Telegram hear each other.
  final bool isWorking;

  /// When it may come, in minutes after midnight.
  final List<int> times;

  final bool isConnected;
  final bool isOn;

  /// This person blocked the bot there: only pressing START helps.
  final bool wasBlocked;

  /// Whose Telegram it goes to, as they are called there.
  final String? chatName;

  /// When that Telegram was connected.  Another moment: another number was
  /// used.
  final String? linkedAt;

  /// Minutes after midnight, where the shop is.
  final int sendAt;
  final AppLanguage language;

  /// The day the next one comes, where the shop is.
  final DateTime? nextDay;
  final List<OtherReader> others;
}

/// Somebody else of the shop who gets it.
class OtherReader {
  const OtherReader({
    required this.id,
    required this.name,
    this.chatName,
    required this.isOn,
    required this.sendAt,
  });

  factory OtherReader.fromJson(Map<String, dynamic> json) => OtherReader(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        chatName: json['chat_name'] as String?,
        isOn: json['is_on'] as bool? ?? false,
        sendAt: (json['send_at'] as num?)?.toInt() ?? 20 * 60,
      );

  final String id;
  final String name;
  final String? chatName;
  final bool isOn;
  final int sendAt;
}

/// What connects a Telegram, once and for a short while: a link, the same as
/// a scan code, and a number to write to the bot.
class ConnectCode {
  const ConnectCode({
    required this.number,
    required this.link,
    required this.username,
    required this.scan,
    required this.lasts,
  });

  factory ConnectCode.fromJson(Map<String, dynamic> json) => ConnectCode(
        number: json['code'] as String,
        link: json['link'] as String,
        username: json['username'] as String,
        scan: [for (final row in (json['scan'] as List?) ?? const []) row as String],
        lasts: Duration(minutes: (json['minutes'] as num?)?.toInt() ?? 15),
      );

  final String number;
  final String link;

  /// The bot's, without the @.
  final String username;

  /// A row of ones and zeros at a time.
  final List<String> scan;
  final Duration lasts;

  /// "1234 5678": read off one screen and typed on another.
  String get spaced => number.replaceAllMapped(
      RegExp(r'\d{4}(?=\d)'), (four) => '${four[0]} ');
}

/// "20:00", or "ማታ 2:00", from minutes after midnight.
String sayTime(int minutes) =>
    Money.time(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

/// "Today", "Yesterday", or the date.  [today] is the shop's, which a phone
/// abroad would have wrong.
String sayDay(DateTime day, DateTime today) {
  final days = DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
  return switch (days) {
    0 => tr('Today'),
    -1 => tr('Yesterday'),
    1 => tr('Tomorrow'),
    _ => Money.date(day),
  };
}
