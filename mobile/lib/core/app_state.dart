import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import '../models/about.dart';
import '../models/customer.dart';
import '../models/prices.dart' show PriceNow;
import '../models/product.dart';
import '../models/product_group.dart';
import '../models/session.dart';
import '../models/stock.dart';
import 'api_client.dart';
import 'bank_messages.dart';
import 'calendar.dart';
import 'offline/catalogue_cache.dart';
import 'offline/outbox.dart';
import 'offline/sync_service.dart';
import 'server_address.dart';
import 'version.dart';
import 'voice.dart';

/// Application state: who is signed in, the cached catalogue, and the outbox.
///
/// The session is cached on the device so the app opens straight into work
/// after a restart, even with no connection.
class AppState extends ChangeNotifier {
  AppState({required this.api, Outbox? outbox, CatalogueCache? catalogue})
      : asksForServer = api.baseUrl.isEmpty,
        outbox = outbox ?? Outbox(),
        catalogue = catalogue ?? CatalogueCache() {
    sync = SyncService(api: api, outbox: this.outbox, signedIn: _signedIn);
    sync.addListener(notifyListeners);
    api.onUpdateRequired = (_) => _mustUpdate();
  }

  /// What the platform says about this version of the app: whether it must
  /// be updated before anything else works, or only may be.
  AppUpdate update = const AppUpdate();

  /// Ask the server about this version.  Offline, or a server from before
  /// versions were asked about, and the app simply carries on.
  Future<void> checkForUpdate() async {
    if (api.baseUrl.isEmpty) return;
    try {
      final dynamic reply = await api.get('/app/version', anonymous: true);
      if (reply is Map<String, dynamic>) {
        update = AppUpdate.fromJson(reply, dismissed: update.dismissed);
        notifyListeners();
      }
    } on ApiException {
      // Not reachable now; the next request that is refused will say so.
    }
  }

  /// Who runs Suqe and how to reach support: the last copy the server
  /// gave, so the help screen has a number to call with no connection.
  About about = const About();

  /// Read the saved copy, then ask the server for a fresh one.
  Future<void> loadAbout() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_aboutKey);
    if (saved != null) {
      try {
        about = About.fromJson(Map<String, dynamic>.from(jsonDecode(saved) as Map));
      } catch (_) {
        // A copy this version cannot read; the server's answer replaces it.
      }
    }
    if (api.baseUrl.isEmpty) return;
    try {
      final dynamic reply = await api.get('/app/about', anonymous: true);
      if (reply is Map) {
        about = About.fromJson(Map<String, dynamic>.from(reply));
        await prefs.setString(_aboutKey, jsonEncode(about.toJson()));
        notifyListeners();
      }
    } catch (_) {
      // Offline, or a server from before this was asked: keep what we have.
    }
  }

  void _mustUpdate() {
    if (update.required) return;
    update = update.copyWith(required: true);
    notifyListeners();
    // Where the new version is, for the update screen's button.
    unawaited(checkForUpdate());
  }

  /// "Not now" to a newer version that this one does not need yet.
  void dismissUpdate() {
    update = update.copyWith(dismissed: true);
    notifyListeners();
  }

  static const _tokenKey = 'estock.token.v1';
  static const _sessionKey = 'estock.session.v1';
  static const _aboutKey = 'suqe.about.v1';
  static const _serverKey = 'estock.server.v1';
  static const _languageKey = 'estock.language.v1';
  static const _calendarKey = 'estock.calendar.v1';
  static const _guideHiddenKey = 'estock.guide.hidden.v1';
  static const _guideSkippedKey = 'estock.guide.skipped.v1';
  static const _tillBranchKey = 'estock.till.branch.v1';

  /// The language the app speaks. The app is rebuilt from the top when it
  /// changes, so it listens to this rather than to every change of state.
  final languageChanges = ValueNotifier<AppLanguage>(currentLanguage);

  AppLanguage get language => languageChanges.value;

  /// Speak [language] from now on, and remember it on this phone.
  Future<void> setLanguage(AppLanguage language) async {
    currentLanguage = language;
    languageChanges.value = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language.locale.languageCode);
    notifyListeners();
  }

  /// The calendar dates are shown in, once somebody has chosen one; until
  /// then it follows the language.  Rebuilds the app like a new language.
  final calendarChanges = ValueNotifier<CalendarChoice?>(chosenCalendar);

  /// The calendar in use now, chosen or not.
  CalendarChoice get calendar => usesEthiopianCalendar
      ? CalendarChoice.ethiopian
      : CalendarChoice.gregorian;

  /// Show dates in [calendar] from now on, and remember it on this phone.
  Future<void> setCalendar(CalendarChoice calendar) async {
    chosenCalendar = calendar;
    calendarChanges.value = calendar;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_calendarKey, calendar.name);
    notifyListeners();
  }

  /// Whether this copy of the app was built without a server, so whoever
  /// signs in says where it is: a phone trying Suqe against a computer on
  /// the same Wi-Fi.  A build for a shop names its server and never asks.
  final bool asksForServer;

  /// The server's API address; empty until somebody has said it.
  String get server => api.baseUrl;

  final ApiClient api;
  final Outbox outbox;
  final CatalogueCache catalogue;
  late final SyncService sync;

  UserSession? session;
  List<Product> products = const [];
  List<Customer> customers = const [];

  /// The kinds of goods products are grouped under — the few a new shop
  /// starts with, and its own.
  List<ProductGroup> groups = const [];

  /// The customer the till uses when nobody is chosen.  Null for a shop
  /// made before every new shop started with one.
  Customer? get walkInCustomer {
    for (final customer in customers) {
      if (customer.isWalkIn) return customer;
    }
    return null;
  }

  /// Set when this phone has just opened a new shop, for Home to welcome
  /// it, once.
  bool justOpenedShop = false;

  /// A bottom tab somebody asked for from inside a screen — "make your
  /// first sale" opens the till.  The shell listens and goes there.
  final tabRequests = ValueNotifier<String?>(null);

  void showTab(String label) {
    // Cleared first, so asking for the same tab twice is heard twice.
    tabRequests.value = null;
    tabRequests.value = label;
  }

  /// The getting-started guide on Home: put away for now, and the steps
  /// somebody said they do not need — kept per shop, on this phone.
  bool guideHidden = false;
  Set<String> guideSkipped = const {};

  /// What each branch holds, kept on the device so a lookup on the shop floor
  /// does not need a connection.  Empty for a business with one branch, where
  /// the catalogue's own figure already is the branch's.
  StockByBranch branchStock = const StockByBranch.empty();

  /// Branches with nothing recorded against them yet, for the prompt that
  /// offers to count them.  Not cached: it leads to a screen that needs a
  /// connection anyway, and a stale prompt is worse than none.
  List<BranchToCount> branchesToCount = const [];

  /// Transfers waiting on this user — requests they may decide, and approved
  /// requests their own branch has yet to take up.
  int transfersNeedingMe = 0;

  int _shopNeedsYou = 0;
  Map<String, int> _shopWaiting = const {};

  /// Online orders where the next move is the shop's — one to price and
  /// send, one the customer said yes to, one somebody says they have paid
  /// for — plus questions nobody has opened.  For the badge on the Shop tab.
  int get shopNeedsYou => _shopNeedsYou;

  /// The orders part of that, for Home to say in words.
  int get shopOrdersWaiting => _shopWaiting['orders'] ?? 0;

  /// Of those, the ones whose customer says they have paid.
  int get shopSlipsToCheck => _shopWaiting['slips'] ?? 0;

  /// Questions from customers nobody has opened.
  int get shopQuestions => _shopWaiting['questions'] ?? 0;

  DateTime? catalogueFetchedAt;
  bool loading = true;
  String? error;

  /// When the server was last asked for everything, so coming back to the
  /// app can catch up without asking again every time a call is answered.
  DateTime? _refreshedAt;

  /// Goes up each time the figures are fetched afresh, so a screen kept
  /// alive behind another one — Home, behind the till — knows that what it
  /// shows may be out of date.
  int dataVersion = 0;

  /// Say that the shop's figures have moved, so screens showing them —
  /// Home, kept alive behind the till — fetch them again.
  void figuresChanged() {
    dataVersion++;
    notifyListeners();
  }

  int _unreadNotifications = 0;

  /// How many notices are waiting, for the badge on the More tab.
  ///
  /// Refreshed with everything else rather than polled: the phone is often on
  /// a metered connection, and a count a refresh behind is better than one
  /// that costs a request a minute.
  int get unreadNotifications => _unreadNotifications;

  set unreadNotifications(int value) {
    if (value == _unreadNotifications) return;
    _unreadNotifications = value;
    notifyListeners();
  }

  bool get isSignedIn => session != null;

  /// True when the catalogue on screen came from the device, not the server.
  bool get showingCachedCatalogue => !sync.isOnline && products.isNotEmpty;

  /// Branches the signed-in user may look at, main branch first.
  List<Branch> get branches {
    final all = [...(session?.branches ?? const <Branch>[])];
    all.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return all;
  }

  /// Whether this shop has more than one branch to tell apart.  Everything
  /// branch-shaped on the phone stays out of the way until it does.
  bool get hasManyBranches => branches.length > 1;

  /// The branch chosen on this phone for the till, and whose choice it is:
  /// one person's choice is not the next person's.
  String? _chosenTillBranch;
  String? _tillBranchScope;

  String get _tillScope => '${session?.tenantId}.${session?.userId}';

  /// The branches the till may sell from: the open ones among those this
  /// person is assigned to.  A salesperson of one branch has one, and is
  /// never offered another; the server refuses any other all the same.
  List<Branch> get tillBranches =>
      branches.where((branch) => branch.isActive).toList();

  /// Where a sale on this phone comes out of: the branch chosen here while
  /// it is still one of this person's; otherwise the main branch, where it
  /// is one of theirs; otherwise their first.  Null with no open branch,
  /// and then the server picks this person's own.
  Branch? get tillBranch {
    final open = tillBranches;
    if (open.isEmpty) return null;
    return open.where((branch) => branch.id == _chosenTillBranch).firstOrNull ??
        open.where((branch) => branch.isDefault).firstOrNull ??
        open.first;
  }

  /// Sell from [branch] on this phone from now on, until changed.
  Future<void> chooseTillBranch(Branch branch) async {
    _chosenTillBranch = branch.id;
    _tillBranchScope = _tillScope;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_tillBranchKey.$_tillScope', branch.id);
    notifyListeners();
  }

  /// What this person chose on this phone before, once per person: read at
  /// start and with every fresh session.
  Future<void> loadTillBranch() async {
    final scope = _tillScope;
    if (session == null || scope == _tillBranchScope) return;
    final prefs = await SharedPreferences.getInstance();
    _chosenTillBranch = prefs.getString('$_tillBranchKey.$scope');
    _tillBranchScope = scope;
  }

  Future<void> start() async {
    final prefs = await SharedPreferences.getInstance();
    // What was chosen here before; otherwise the phone's own language, so a
    // phone set to Amharic opens in Amharic.
    final saved = prefs.getString(_languageKey);
    final phone =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    currentLanguage = AppLanguage.fromCode(saved ?? phone);
    languageChanges.value = currentLanguage;
    final calendar = prefs.getString(_calendarKey);
    chosenCalendar = CalendarChoice.values
        .where((each) => each.name == calendar)
        .firstOrNull;
    calendarChanges.value = chosenCalendar;
    // The server first: the saved session belongs to it.
    if (asksForServer) api.baseUrl = prefs.getString(_serverKey) ?? '';
    // Before anything is asked of it: every request says which app this is.
    await BankMessages.find(server: api.baseUrl);
    await Voice.load();
    api.token = prefs.getString(_tokenKey);

    final cachedSession = prefs.getString(_sessionKey);
    if (cachedSession != null && api.token != null) {
      try {
        session = UserSession.fromJson(
          Map<String, dynamic>.from(jsonDecode(cachedSession) as Map),
        );
      } catch (_) {
        session = null;
      }
    }

    products = await catalogue.load();
    customers = await catalogue.loadCustomers();
    groups = await catalogue.loadGroups();
    await _loadGuide();
    await loadTillBranch();
    branchStock = await catalogue.loadStock();
    catalogueFetchedAt = await catalogue.fetchedAt();
    loading = false;
    notifyListeners();

    await sync.start();
    unawaited(checkForUpdate());
    unawaited(loadAbout());
    if (api.token != null) unawaited(refresh());
  }

  /// Talk to the server at [typed] from now on, and remember it.
  ///
  /// Work waiting to be sent goes with it.  If this is the same server at a
  /// new address — a laptop handed a different one by the Wi-Fi — that is
  /// right; if it is another server, what it refers to is not there, so it
  /// is refused and shown to a person rather than recorded anywhere wrong.
  Future<void> useServer(String typed) async {
    final base = apiBaseFor(typed);
    if (base == null) {
      throw ArgumentError.value(typed, 'typed', 'not a server address');
    }
    if (base == api.baseUrl) return;
    api.baseUrl = base;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverKey, base);
    notifyListeners();
    unawaited(loadAbout());
  }

  /// Sign in with a phone number or an email, and the password.
  Future<void> signIn(String who, String password) async {
    final typed = who.trim();
    final dynamic response = await api.post(
      '/auth/login',
      body: {
        typed.contains('@') ? 'email' : 'phone': typed,
        'password': password,
      },
      anonymous: true,
    );
    await _begin(response);
  }

  /// Open a new business, and be signed in to it.
  ///
  /// Its language is the app's, so a shop that signs up in Amharic gets its
  /// first branch named in Amharic too.
  Future<void> register({
    required String businessName,
    required String fullName,
    required String phone,
    required String password,
    String? email,
    String? phoneToken,
  }) async {
    final dynamic response = await api.post(
      '/auth/register',
      body: {
        'business_name': businessName.trim(),
        'full_name': fullName.trim(),
        'phone': phone.trim(),
        'password': password,
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        'locale': currentLanguage.locale.languageCode,
        // The proof that an SMS code reached this number, when one was asked.
        if (phoneToken != null) 'phone_token': phoneToken,
      },
      anonymous: true,
    );
    // Before the first screen of the new shop is drawn, so Home sees it.
    justOpenedShop = true;
    await _begin(response);
  }

  /// Join a business, or choose a new password, with the code its owner
  /// handed over — and be signed in.
  Future<void> redeemCode({
    required String phone,
    required String code,
    required String password,
    String? fullName,
  }) async {
    final dynamic response = await api.post(
      '/auth/redeem-code',
      body: {
        'phone': phone.trim(),
        'code': code.trim(),
        'password': password,
        if (fullName != null && fullName.trim().isNotEmpty)
          'full_name': fullName.trim(),
      },
      anonymous: true,
    );
    await _begin(response);
  }

  /// Keep the token the server answered with, and load what it opens.
  Future<void> _begin(dynamic response) async {
    final token = (response as Map<String, dynamic>)['access_token'] as String;
    api.token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);

    await refresh();
    // Work captured before signing in replays now that there is a session.
    unawaited(sync.sync());
  }

  /// Who is signed in, as the outbox records the maker of what is queued.
  OutboxMaker? _signedIn() {
    final current = session;
    if (current == null) return null;
    return OutboxMaker(
      userId: current.userId,
      name: current.fullName,
      tenantId: current.tenantId,
      tenantName: current.tenantName,
    );
  }

  /// The owner's phone: catch up on messages missed while it was off, and
  /// say that it is still there.  It reads for the shop it is signed in to,
  /// and for no other.
  Future<void> _lookForMessages() async {
    if (!BankMessages.isHere) return;
    try {
      final reading = await BankMessages.state();
      if (!reading.isOn) return;
      if (reading.shop == session?.tenantId) {
        await BankMessages.look();
      } else if (session != null) {
        await BankMessages.stop();
      }
    } on PlatformException {
      // Its own screen says what is wrong; the till has nothing to do with it.
    }
  }

  /// Sign out.  A session that only ran out ([expired]) is not the owner
  /// leaving: money that comes in is told of all the same.
  Future<void> signOut({bool expired = false}) async {
    if (BankMessages.isHere && !expired) {
      unawaited(BankMessages.stop().catchError((_) {}, test: (e) => e is PlatformException));
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_sessionKey);
    api.token = null;
    session = null;
    // Nothing of the last person is left for the next one on this device.
    _unreadNotifications = 0;
    products = const [];
    customers = const [];
    groups = const [];
    justOpenedShop = false;
    guideHidden = false;
    guideSkipped = const {};
    branchStock = const StockByBranch.empty();
    // The choice stays saved for this person's next sign-in; it is simply
    // not theirs to the next person.
    _chosenTillBranch = null;
    _tillBranchScope = null;
    branchesToCount = const [];
    transfersNeedingMe = 0;
    _shopNeedsYou = 0;
    _shopWaiting = const {};
    _refreshedAt = null;
    await catalogue.clear();
    // The outbox is deliberately kept: unsynced work is not thrown away
    // because someone signed out.
    notifyListeners();
  }

  /// Refresh the session and catalogue from the server, falling back to the
  /// cached copies when there is no connection.
  Future<void> refresh() async {
    _refreshedAt = DateTime.now();
    try {
      final dynamic sessionJson = await api.get('/auth/session');
      session = UserSession.fromJson(Map<String, dynamic>.from(sessionJson as Map));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, jsonEncode(session!.toJson()));
      await loadTillBranch();
      unawaited(_lookForMessages());

      if (session!.can('product:view')) {
        final dynamic page = await api.get('/products', query: {
          'limit': '200',
          // What goes with each, kept with the catalogue so the till can
          // suggest it offline — only when the owner turned that on.
          if (session!.relatedAtTill) 'related': 'true',
        });
        final items = (page as Map<String, dynamic>)['items'] as List<dynamic>;
        products = items
            .map((item) => Product.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        await catalogue.save(products);
        catalogueFetchedAt = DateTime.now();
      }
      if (session!.can('customer:view')) {
        // Names and phones only, so a credit sale can name its customer with
        // no connection. Balances are deliberately not relied on offline.
        final dynamic page = await api.get('/customers', query: {'limit': '200'});
        final items = (page as Map<String, dynamic>)['items'] as List<dynamic>;
        customers = items
            .map((item) => Customer.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        await catalogue.saveCustomers(customers);
      }
      await _loadGuide();
      if (session!.can('product:view')) await refreshGroups();
      if (session!.can('stock:view')) await _refreshStock();
      await refreshShopWaiting();
      final dynamic notices =
          await api.get('/notifications', query: {'unread_only': 'true', 'limit': '1'});
      _unreadNotifications = ((notices as Map<String, dynamic>)['unread'] as num?)?.toInt() ?? 0;
      error = null;
      dataVersion++;
    } on ApiException catch (exception) {
      if (exception.isAuthError) {
        await signOut(expired: true);
        error = tr('Your session expired. Please sign in again.');
      } else if (exception.isUpdateRequired) {
        // The update screen says so, in place of everything else.
      } else if (!exception.isNetworkError) {
        error = exception.message;
      }
      // A network failure is not an error to show: the cached data still works.
    } finally {
      notifyListeners();
    }
  }

  /// Catch up after the app has been out of sight, unless it only just did.
  ///
  /// A phone spends the day in a pocket with the app behind something else.
  /// What it shows when it comes back should be now, not this morning — an
  /// order that arrived at noon is no use on a screen last drawn at nine.
  Future<void> refreshIfStale({
    Duration after = const Duration(minutes: 1),
  }) async {
    if (!isSignedIn) return;
    final last = _refreshedAt;
    if (last != null && DateTime.now().difference(last) < after) return;
    await refresh();
  }

  /// Ask the server again what is waiting on the online shop.
  ///
  /// Its own small request, so that answering one order does not cost a
  /// refresh of the whole catalogue to clear the badge it was behind.
  Future<void> refreshShopWaiting() async {
    final user = session;
    if (user == null || !user.can('shop:view')) return;
    try {
      final dynamic summary = await api.get('/shop/summary');
      final map = Map<String, dynamic>.from(summary as Map);
      int of(String key) => (map[key] as num?)?.toInt() ?? 0;
      // A server from before it counted these for us says less; what it
      // does say is still better than no badge.
      final seesOrders = user.can('quotation:view');
      final orders = !seesOrders
          ? 0
          : map.containsKey('orders_waiting')
              ? of('orders_waiting')
              : of('proforma_requests') + of('slips_to_check');
      final details = {
        'orders': orders,
        'slips': seesOrders ? of('slips_to_check') : 0,
        'questions': user.can('enquiry:view') ? of('new_enquiries') : 0,
      };
      final waiting = details['orders']! + details['questions']!;
      final changed = waiting != _shopNeedsYou ||
          details.entries.any((entry) => _shopWaiting[entry.key] != entry.value);
      if (changed) {
        _shopNeedsYou = waiting;
        _shopWaiting = details;
        notifyListeners();
      }
    } on ApiException catch (exception) {
      if (exception.isAuthError) rethrow;
      // The last count stands: no connection is not "nothing waiting".
    } on TypeError {
      // Nor is an answer in a shape this phone does not know.
    }
  }

  /// The branch picture, what still needs counting, and what is waiting on
  /// this user — all three together, because they are one screen's worth of
  /// context and a phone should ask for them in one go.
  ///
  /// A failure here is not a failure of the refresh: the catalogue and the
  /// session matter more, and the cached branch figures stay usable.
  Future<void> _refreshStock() async {
    if (hasManyBranches) {
      try {
        final dynamic overview =
            await api.get('/stock/overview', query: {'limit': '200'});
        branchStock =
            StockByBranch.fromJson(Map<String, dynamic>.from(overview as Map));
        await catalogue.saveStock(branchStock);
      } on ApiException catch (exception) {
        if (exception.isAuthError) rethrow;
      }
    }
    try {
      final dynamic waiting = await api.get('/stock/setup');
      branchesToCount = (waiting as List<dynamic>)
          .map((item) => BranchToCount.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    } on ApiException catch (exception) {
      if (exception.isAuthError) rethrow;
      branchesToCount = const [];
    }
    transfersNeedingMe = await _countTransfersNeedingMe();
  }

  /// Requests this user may decide, plus approved requests their own branch
  /// has still to take up.  Anything else is somebody else's move to make.
  Future<int> _countTransfersNeedingMe() async {
    final user = session;
    if (user == null || !user.can('stock:transfer')) return 0;
    try {
      // Both open statuses in one request: a phone on a metered connection
      // should not pay twice for one badge.
      final dynamic rows = await api.get('/stock/transfers', query: {
        'status': ['requested', 'approved'],
        'limit': '100',
      });
      final mine = user.branches.map((branch) => branch.id).toSet();
      return (rows as List<dynamic>)
          .map((item) => StockTransfer.fromJson(Map<String, dynamic>.from(item as Map)))
          .where((transfer) => transfer.needsAnswerFrom(user, mine))
          .length;
    } on ApiException catch (exception) {
      if (exception.isAuthError) rethrow;
      return 0;
    }
  }

  /// One product as the server now has it, into the catalogue on the phone,
  /// so a product just added — or a price just changed — is at the till at
  /// once, rather than after the whole catalogue has come down again.
  Future<void> putProduct(Product product) async {
    final index = products.indexWhere((p) => p.id == product.id);
    // A product fetched on its own does not say what goes with it: what the
    // catalogue knew stays, until the next refresh says otherwise.
    if (index >= 0 && product.relatedIds == null) {
      product = product.withRelated(products[index].relatedIds);
    }
    products = index < 0
        ? [...products, product]
        : ([...products]..[index] = product);
    await catalogue.save(products, whole: false);
    notifyListeners();
  }

  /// Prices as the server now has them, into the catalogue on the phone: the
  /// till sells at them at once, without asking for every product again.
  Future<void> putPrices(Iterable<PriceNow> now) async {
    final prices = {for (final one in now) (one.variantId, one.packId): one.price};
    if (prices.isEmpty) return;
    products = [for (final product in products) product.priced(prices)];
    await catalogue.save(products, whole: false);
    notifyListeners();
  }

  /// Search the catalogue held on the device, so it works with no connection.
  List<Product> search(String query) {
    final text = query.trim().toLowerCase();
    if (text.isEmpty) return products;
    return products.where((product) {
      // Either name: ጤፍ finds "Teff flour" when its Amharic name is ጤፍ ዱቄት.
      if (product.name.toLowerCase().contains(text)) return true;
      if ((product.localName ?? '').toLowerCase().contains(text)) return true;
      if ((product.sku ?? '').toLowerCase().contains(text)) return true;
      return product.variants.any((variant) =>
          (variant.barcode ?? '').toLowerCase().contains(text) ||
          (variant.sku ?? '').toLowerCase().contains(text) ||
          variant.packs
              .any((pack) => (pack.barcode ?? '').toLowerCase().contains(text)));
    }).toList();
  }

  /// Search the customers held on the device.
  List<Customer> searchCustomers(String query) {
    final text = query.trim().toLowerCase();
    if (text.isEmpty) return customers;
    return customers.where((customer) {
      if (customer.name.toLowerCase().contains(text)) return true;
      if ((customer.phone ?? '').contains(text)) return true;
      return (customer.company ?? '').toLowerCase().contains(text);
    }).toList();
  }

  /// Add a customer on the server. Needs a connection: a customer created
  /// only on the device would have no id for the sale to reference.
  Future<Customer> createCustomer({required String name, String? phone}) async {
    final dynamic created = await api.post(
      '/customers',
      body: {
        'name': name.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      },
    );
    final customer = Customer.fromJson(Map<String, dynamic>.from(created as Map));
    customers = [...customers, customer]..sort((a, b) => a.name.compareTo(b.name));
    await catalogue.saveCustomers(customers);
    notifyListeners();
    return customer;
  }

  /// One customer as the server now has them, into the list on the phone,
  /// so somebody just added or just changed is at the till straight away.
  /// Fetch the kinds of goods.  Quietly keeps the phone's copy when the
  /// server cannot be reached: they only label things.
  Future<void> refreshGroups() async {
    try {
      final dynamic rows = await api.get('/categories');
      groups = (rows as List<dynamic>)
          .map((row) => ProductGroup.fromJson(Map<String, dynamic>.from(row as Map)))
          .toList();
      await catalogue.saveGroups(groups);
    } on ApiException {
      return;
    }
  }

  /// A new kind of goods.  Needs a connection.
  Future<void> addGroup(String name) async {
    await api.post('/categories', body: {'name': name.trim()});
    await refreshGroups();
    notifyListeners();
  }

  /// A new name for a kind.  Its products move with it, so they are
  /// fetched again.
  Future<void> renameGroup(ProductGroup group, String name) async {
    await api.patch('/categories/${group.id}', body: {'name': name.trim()});
    await refresh();
  }

  /// Remove a kind; its products stay, in no kind.
  Future<void> removeGroup(ProductGroup group) async {
    await api.delete('/categories/${group.id}');
    await refresh();
  }

  String get _guideScope => session?.tenantId ?? '';

  Future<void> _loadGuide() async {
    final prefs = await SharedPreferences.getInstance();
    guideHidden = prefs.getBool('$_guideHiddenKey.$_guideScope') ?? false;
    guideSkipped =
        (prefs.getStringList('$_guideSkippedKey.$_guideScope') ?? const []).toSet();
  }

  /// Put the guide away, or bring it back with every skipped step.
  Future<void> hideGuide(bool hidden) async {
    final prefs = await SharedPreferences.getInstance();
    guideHidden = hidden;
    await prefs.setBool('$_guideHiddenKey.$_guideScope', hidden);
    if (!hidden) {
      guideSkipped = const {};
      await prefs.remove('$_guideSkippedKey.$_guideScope');
    }
    notifyListeners();
  }

  /// A step somebody does not need — "I work alone".
  Future<void> skipGuideStep(String key) async {
    final prefs = await SharedPreferences.getInstance();
    guideSkipped = {...guideSkipped, key};
    await prefs.setStringList('$_guideSkippedKey.$_guideScope', guideSkipped.toList());
    notifyListeners();
  }

  Future<void> putCustomer(Customer customer) async {
    final others = customers.where((c) => c.id != customer.id);
    customers = [...others, customer]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await catalogue.saveCustomers(customers);
    notifyListeners();
  }

  Product? findByBarcode(String barcode) => findCode(barcode)?.$1;

  /// What a scanned code is: a product, and the pack when the code was a
  /// pack's own — the carton's rather than the bar's.
  (Product, Pack?)? findCode(String barcode) {
    final code = barcode.trim().toLowerCase();
    if (code.isEmpty) return null;
    for (final product in products) {
      for (final variant in product.variants) {
        if ((variant.barcode ?? '').toLowerCase() == code) return (product, null);
        for (final pack in variant.packs) {
          if ((pack.barcode ?? '').toLowerCase() == code) return (product, pack);
        }
      }
    }
    return null;
  }

  @override
  void dispose() {
    sync.removeListener(notifyListeners);
    sync.dispose();
    tabRequests.dispose();
    super.dispose();
  }
}

/// Makes [AppState] available to the widget tree without another dependency.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree');
    return scope!.notifier!;
  }

  /// As [of], for a widget that can do without: null where there is none.
  static AppState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;
}
