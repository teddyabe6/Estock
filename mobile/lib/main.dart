import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/api_client.dart';
import 'core/app_state.dart';
import 'core/server_address.dart';
import 'core/theme.dart';
import 'l10n/strings.dart';
import 'screens/branches_screen.dart';
import 'screens/business_screen.dart';
import 'screens/credit_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/five_items_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/pending_screen.dart';
import 'screens/prices_screen.dart';
import 'screens/pricing_screen.dart';
import 'screens/product_form_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/shell_screen.dart';
import 'screens/shop_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/stock_adjust_screen.dart';
import 'screens/stock_count_screen.dart';
import 'screens/stock_receive_screen.dart';
import 'screens/stock_request_screen.dart';
import 'screens/stock_screen.dart';
import 'screens/stock_transfers_screen.dart';
import 'screens/subscription_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/team_screen.dart';
import 'screens/update_screen.dart';

/// Where the API lives. Set at build time:
///
///   flutter run --dart-define=API_BASE_URL=https://api.example.et/api/v1
///
/// Left out, the app looks for one written in afterwards (deploy/app.sh, for
/// the app that is handed out).  With neither it asks for its server at
/// sign-in — for trying it on a phone against a computer on the same Wi-Fi,
/// whose address is not known when the app is built.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Month and day names in Amharic as well as English, bundled with intl.
  await initializeDateFormatting();
  final server = await builtInServer(defined: apiBaseUrl);
  final state = AppState(api: ApiClient(baseUrl: server));
  await state.start();
  runApp(EstockApp(state: state));
}

class EstockApp extends StatelessWidget {
  const EstockApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      // Rebuilt from the top when the language changes — keyed on it, so
      // every screen is built again in the new one rather than only those
      // that happen to depend on it.
      child: ListenableBuilder(
        listenable: Listenable.merge([state.languageChanges, state.calendarChanges]),
        builder: (context, _) => MaterialApp(
        key: ValueKey('${state.language.name}/${state.calendar.name}'),
        title: state.language == AppLanguage.am ? 'ሱቄ' : 'Suqe',
        locale: state.language.locale,
        supportedLocales: [for (final each in AppLanguage.values) each.locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        // Small text a size bigger in Amharic (EstockTheme.sized).
        theme: EstockTheme.light(amharic: state.language == AppLanguage.am),
        darkTheme: EstockTheme.dark(amharic: state.language == AppLanguage.am),
        builder: (context, child) => _ClearBars(child: _UpdateGate(child: child!)),
        routes: {
          '/credit': (_) => const CreditScreen(),
          '/customers': (_) => const CustomersScreen(),
          '/suppliers': (_) => const SuppliersScreen(),
          '/purchases': (_) => const PurchasesScreen(),
          '/expenses': (_) => const ExpensesScreen(),
          '/team': (_) => const TeamScreen(),
          '/reports': (_) => const ReportsScreen(),
          '/branches': (_) => const BranchesScreen(),
          '/pricing': (_) => const PricingScreen(),
          '/prices': (_) => const PricesScreen(),
          '/business': (_) => const BusinessScreen(),
          '/subscription': (_) => const SubscriptionScreen(),
          '/credit/payables': (_) => const CreditScreen(payables: true),
          '/notifications': (_) => const NotificationsScreen(),
          '/pending': (_) => const PendingScreen(),
          '/stock/transfers': (_) => const StockTransfersScreen(),
          // Both take the thing they were opened for: the branch that needs
          // counting, or the product somebody has run out of.
          '/stock/count': (context) => StockCountScreen(
                branchId:
                    ModalRoute.of(context)?.settings.arguments as String?,
              ),
          '/stock/ask': (context) => StockRequestScreen(
                productId:
                    ModalRoute.of(context)?.settings.arguments as String?,
              ),
          '/stock/receive': (_) => const StockReceiveScreen(),
          '/stock/five': (_) => const FiveItemsScreen(),
          // What somebody searched for and did not find, to start from.
          '/products/new': (context) => ProductFormScreen(
                name: ModalRoute.of(context)?.settings.arguments as String?,
              ),
          '/stock/adjust': (_) => const StockAdjustScreen(),
          // The stock list on its own, already narrowed to what is short:
          // where "see all" on the home screen leads.
          '/shop': (context) => Scaffold(
                appBar: AppBar(title: Text(tr('Online shop'))),
                body: SafeArea(
                  child: ShopScreen(
                    openEnquiryId:
                        ModalRoute.of(context)?.settings.arguments as String?,
                  ),
                ),
              ),
          '/stock/low': (context) => Scaffold(
                appBar: AppBar(title: Text(tr('Needs restocking'))),
                body: const SafeArea(child: StockScreen(lowOnly: true)),
              ),
        },
        home: const _Root(),
        ),
      ),
    );
  }
}

/// The phone's own bars in the app's colours.  Left alone, Android lays a
/// grey band behind the clock on a page with no title bar, such as sign-in,
/// and a black one behind the buttons at the bottom.
class _ClearBars extends StatelessWidget {
  const _ClearBars({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icons = theme.brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        // The same thing, the way an iPhone says it: how bright the bar is.
        statusBarBrightness: theme.brightness,
        systemNavigationBarColor: theme.scaffoldBackgroundColor,
        systemNavigationBarIconBrightness: icons,
      ),
      child: child,
    );
  }
}

/// Over every screen, not only the first: once the platform says this
/// version may not be used, whatever was open gives way to the update screen.
class _UpdateGate extends StatelessWidget {
  const _UpdateGate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      AppScope.of(context).update.required ? const UpdateScreen() : child;
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // A cached session means the app opens straight into work, even offline.
    return state.isSignedIn ? const ShellScreen() : const SignInScreen();
  }
}
